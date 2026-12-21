-- Partidas: criação a partir do matchmaking e fase de banimento de mapas.
-- Fluxo: accept (todos aceitam a partida) → draw (sorteia quem bane primeiro) → veto (2 rondas: a equipa sorteada bane
--        os 2 mapas mais votados, depois a outra bane mais 2; com 5 mapas sobra 1)
--        → ready (mostra o mapa) → Matches.Start (gameplay, etapa 3).
Matches = {}

local T = Config.Text
local SIDES = { 'attackers', 'defenders' }
local OTHER = { attackers = 'defenders', defenders = 'attackers' }
local matches = {}     -- [matchId] = match
local playerMatch = {} -- [src] = matchId
local nextId = 0
local watcherOf = {}   -- [src] = match: casters/staff a ver a aceitação e o banimento de mapas de uma partida do torneio

local function fail(message) return { ok = false, error = message } end

local function eachPlayer(match, fn)
    for _, side in ipairs(SIDES) do
        for _, src in ipairs(match.teams[side]) do fn(src, side) end
    end
end

local function flatten(entries)
    local list = {}
    for _, entry in ipairs(entries) do
        for _, src in ipairs(entry.members) do list[#list + 1] = src end
    end
    return list
end

--- Sorteia `count` mapas da lista do modo.
local function pickMaps(mode, count)
    local pool = { table.unpack(mode.maps) }
    for i = #pool, 2, -1 do
        local j = math.random(i)
        pool[i], pool[j] = pool[j], pool[i]
    end
    return { table.unpack(pool, 1, math.min(count, #pool)) }
end

local function remainingMaps(match)
    local list = {}
    for _, id in ipairs(match.maps) do
        if not match.bans[id] then list[#list + 1] = id end
    end
    return list
end

--- Quantos mapas a equipa da vez bane agora: reparte os banimentos que faltam pelas rondas que faltam, para sobrar 1 mapa
--- no fim da última ronda (5 mapas e 2 rondas: 2 + 2).
local function bansThisTurn(match)
    local remaining = #remainingMaps(match)
    local turnsLeft = math.max(1, (Config.Veto.Turns or 2) - (match.turnsDone or 0))
    return math.max(1, math.ceil((remaining - 1) / turnsLeft))
end
Matches.BansThisTurn = bansThisTurn

local function pushParties(match)
    local seen = {}
    eachPlayer(match, function(src)
        local party = Party.Get(src)
        if party and not seen[party] then
            seen[party] = true
            Party.Push(party)
        end
    end)
end

--- Estado da partida do ponto de vista de `src` (inclui a equipa dele).
function Matches.Payload(match, src)
    local teams = {}
    for _, side in ipairs(SIDES) do
        local list = {}
        for _, id in ipairs(match.teams[side]) do
            local p = PVP.Players[id]
            if p then
                list[#list + 1] = { id = id, name = p.name, avatar = p.avatar, rank = Ranks.FromMMR(p.mmr) }
            end
        end
        teams[side] = list
    end

    -- Votos da equipa da vez: só os colegas dessa equipa os veem (a outra equipa vê só que estão a votar).
    local showVotes = match.phase == 'veto' and match.side[src] == match.turn
    local maps = {}
    for _, id in ipairs(match.maps) do
        local def = Maps.ById[id]
        local voters
        if showVotes then
            voters = {}
            for voter, picks in pairs(match.votes or {}) do
                if picks[id] then voters[#voters + 1] = voter end
            end
            table.sort(voters)
        end
        maps[#maps + 1] = { id = id, label = def.label, description = def.description, color = def.color, bannedBy = match.bans[id], votes = voters }
    end

    local accepted, total = 0, 0
    eachPlayer(match, function(id)
        total = total + 1
        if match.accepted[id] then accepted = accepted + 1 end
    end)

    -- Partida alternativa (ex.: 5v4): formato, tamanho das equipas do ponto de vista de src e se o grupo dele é separado.
    local alt
    if match.alt then
        local mine = match.side[src] or 'attackers'
        local other = mine == 'attackers' and 'defenders' or 'attackers'
        alt = { format = match.alt.format, mine = #match.teams[mine], theirs = #match.teams[other], split = match.splitPlayers[src] == true }
    end

    -- Quem só assiste (casters/staff, Matches.Watch): vê o veto sem equipa; no torneio, com o nome de cada equipa.
    local watching = match.side[src] == nil
    local labels
    local info = match.tournament
    if watching and info and info.names and info.teamOf then
        labels = {}
        for _, side in ipairs(SIDES) do
            local first = match.teams[side][1]
            local teamId = first and info.teamOf[first]
            labels[side] = teamId and info.names[teamId] or nil
        end
    end

    return {
        id = match.id,
        mode = match.mode,
        watching = watching or nil,
        labels = labels,
        alt = alt,
        phase = match.phase,
        accepted = accepted,
        total = total,
        meAccepted = match.accepted[src] == true,
        acceptTime = Config.Matchmaking.AcceptSeconds,
        myTeam = match.side[src],
        turn = match.turn,
        firstBan = match.firstBan,
        votesPerPlayer = Config.Veto.VotesPerPlayer,
        turns = Config.Veto.Turns or 2,
        turnsDone = match.turnsDone or 0,
        bansThisTurn = match.phase == 'veto' and bansThisTurn(match) or nil,
        timeLeft = math.max(0, match.deadline - os.time()),
        maps = maps,
        map = match.map,
        teams = teams,
    }
end

--- Está numa partida/proposta ainda na fase de aceitação (o FFA da espera mantém-no lá até todos aceitarem).
function Matches.InAccept(src)
    local match = matches[playerMatch[src]]
    return match ~= nil and match.phase == 'accept'
end

function Matches.PayloadFor(src)
    local match = matches[playerMatch[src]]
    return match and Matches.Payload(match, src)
end

local function push(match)
    eachPlayer(match, function(src)
        TriggerClientEvent('pvp:match:update', src, Matches.Payload(match, src))
    end)
    for src in pairs(match.watchers or {}) do
        TriggerClientEvent('pvp:match:update', src, Matches.Payload(match, src))
    end
end

--- Caster/staff passa a ver a aceitação e o banimento de mapas desta partida (só a ver: não aceita, não vota).
--- Quando o jogo começa passa sozinho para o espectador (Matches.Start); se a partida cair, volta ao lobby.
--- Devolve nil ou a mensagem de erro.
function Matches.Watch(src, match)
    local p = PVP.Players[src]
    if not match or match.closed or not matches[match.id] then return T.MatchNotFound end
    if not p or p.status ~= PVP.Status.Available or playerMatch[src] or watcherOf[src] then return T.AdminBusy end
    match.watchers = match.watchers or {}
    match.watchers[src], watcherOf[src] = true, match
    p.status = PVP.Status.InMatch -- não entra na fila nem recebe convites enquanto vê
    TriggerClientEvent('pvp:match:update', src, Matches.Payload(match, src))
end

--- Deixa de ver o veto (botão "Sair" no ecrã do veto, ou desligou).
function Matches.Unwatch(src)
    local match = watcherOf[src]
    if not match then return end
    watcherOf[src] = nil
    if match.watchers then match.watchers[src] = nil end
    local p = PVP.Players[src]
    if p and p.status == PVP.Status.InMatch then p.status = PVP.Status.Available end
    TriggerClientEvent('pvp:match:ended', src)
end

function Matches.IsWatching(src) return watcherOf[src] ~= nil end

lib.callback.register('pvp:match:unwatch', function(src)
    Matches.Unwatch(src)
    return { ok = true }
end)

--- Liberta os jogadores (voltam a "Disponível") e fecha a partida na NUI.
function Matches.Finish(match, text)
    match.closed = true
    matches[match.id] = nil
    if match.tournament and Tournament then Tournament.OnMatchClosed(match) end -- torneio sem resultado: volta a "pronto"
    eachPlayer(match, function(src)
        playerMatch[src] = nil
        local p = PVP.Players[src]
        if p then p.status = PVP.Status.Available end
        TriggerClientEvent('pvp:match:ended', src)
        if text then PVP.Notify(src, 'info', text) end
    end)
    for src in pairs(match.watchers or {}) do -- quem via o veto volta ao lobby
        Matches.Unwatch(src)
        if text and PVP.Players[src] then PVP.Notify(src, 'info', text) end
    end
    pushParties(match)
end

--- A partida não arrancou: quem aceitou (com o grupo todo a aceitar) volta à fila no mesmo lugar; os outros saem.
--- Partida alternativa que não arranca: todos continuam na fila (Matchmaking.ReleaseAlt). decliners = { [partyId] = true }.
function Matches.CancelAlt(match, text, decliners)
    if match.closed then return end
    Matches.Finish(match)
    Matchmaking.ReleaseAlt(match, decliners or {}, text)
end

--- declinedBy: quem carregou em recusar/esperar. Sem ele (tempo esgotado), contam como recusa todos os que não aceitaram.
local function cancelAccept(match, declinedBy)
    -- Partida de torneio lançada pela staff (ou teste): ninguém volta à fila. As que vieram da fila "Torneio" (auto)
    -- seguem o caminho normal: quem aceitou (o grupo todo) volta à fila no mesmo lugar.
    if match.tournament and not match.tournament.auto then
        Matches.Finish(match)
        eachPlayer(match, function(src) PVP.Notify(src, 'error', T.MatchNotAccepted) end)
        return
    end
    if match.alt then
        local decliners = {}
        for _, entry in ipairs(match.entries) do
            for _, src in ipairs(entry.members) do
                if (declinedBy and src == declinedBy) or (not declinedBy and not match.accepted[src]) then
                    decliners[entry.partyId] = true
                end
            end
        end
        return Matches.CancelAlt(match, T.AltCancelled, decliners)
    end
    local requeue, back = {}, {}
    for _, entry in ipairs(match.entries) do
        local all = true
        for _, src in ipairs(entry.members) do
            if not match.accepted[src] then all = false end
        end
        if all then
            requeue[#requeue + 1] = entry
            for _, src in ipairs(entry.members) do back[src] = true end
        end
    end

    Matches.Finish(match)
    eachPlayer(match, function(src)
        PVP.Notify(src, back[src] and 'info' or 'error', back[src] and T.MatchRequeued or T.MatchNotAccepted)
    end)
    Matchmaking.Requeue(requeue)
end

local function ban(match, mapIds, side)
    for _, mapId in ipairs(mapIds) do match.bans[mapId] = side end
    match.votes = {} -- a ronda seguinte começa sem votos
    match.turnsDone = (match.turnsDone or 0) + 1
    local remaining = remainingMaps(match)
    if #remaining <= 1 or match.turnsDone >= (Config.Veto.Turns or 2) then
        -- Fim das rondas: se ainda sobrarem vários (pool pequeno ou config diferente), sorteia entre eles.
        match.phase, match.turn, match.map = 'ready', nil, remaining[math.random(#remaining)]
        match.deadline = os.time() + Config.Veto.ResultTime
    else
        match.turn = OTHER[side]
        match.deadline = os.time() + Config.Veto.BanTime
    end
    push(match)
end

--- Mapa escolhido: a partida sai da fase de banimento e passa para a gameplay (server/game.lua).
function Matches.Start(match)
    matches[match.id] = nil
    eachPlayer(match, function(src) playerMatch[src] = nil end)
    local watchers = match.watchers or {}
    match.watchers = {}
    Game.Start(match)
    -- Quem via o veto passa a assistir ao jogo (espectador no mundo).
    for src in pairs(watchers) do
        watcherOf[src] = nil
        local p = PVP.Players[src]
        if p then
            p.status = PVP.Status.Available
            TriggerClientEvent('pvp:match:ended', src)
            local err = Game.Spectate(src, match.id)
            if err then print(('[pvp] veto → espectador falhou para #%d: %s'):format(src, err)) end
        end
    end
end

--- opts.alt = { format = '5v4' }: partida alternativa (equipas desiguais; quem recusa continua na fila).
function Matches.Create(mode, entriesA, entriesB, opts)
    opts = opts or {}
    nextId = nextId + 1
    local teamA, teamB = flatten(entriesA), flatten(entriesB)
    if math.random(2) == 1 then teamA, teamB = teamB, teamA end

    local entries = {}
    for _, entry in ipairs(entriesA) do entries[#entries + 1] = entry end
    for _, entry in ipairs(entriesB) do entries[#entries + 1] = entry end

    local match = {
        id = nextId,
        mode = mode.id,
        teams = { attackers = teamA, defenders = teamB },
        side = {},
        phase = 'accept',
        accepted = {},
        entries = entries, -- entradas da fila, para devolver à fila quem aceitou se a partida não arrancar
        maps = pickMaps(mode, Config.Veto.MapsOffered),
        bans = {},
        deadline = os.time() + Config.Matchmaking.AcceptSeconds,
        alt = opts.alt,
        tournament = opts.tournament, -- { matchId, teamOf } (server/tournament.lua): sem fila e sem MMR
        format = opts.alt and opts.alt.format or mode.id, -- fica no histórico (ex.: '5v4')
        splitPlayers = {},
        watchers = {}, -- [src] = true: casters/staff a ver o veto (Matches.Watch)
    }
    -- Quem veio de outra fila para completar a partida já aceitou ao responder ao pedido.
    for _, entry in ipairs(entries) do
        for _, src in ipairs(entry.members) do
            if entry.preAccepted then match.accepted[src] = true end
            if entry.split then match.splitPlayers[src] = true end
        end
        entry.preAccepted = nil
        if entry.origin then entry.origin.preAccepted = nil end
    end
    match.firstBan = SIDES[math.random(2)]
    match.turn = match.firstBan
    matches[match.id] = match

    eachPlayer(match, function(src, side)
        match.side[src] = side
        playerMatch[src] = match.id
        local p = PVP.Players[src]
        if p then p.status = PVP.Status.InMatch end
    end)

    pushParties(match)
    push(match)
    return match
end

function Matches.OnPlayerDropped(src)
    if watcherOf[src] then
        local m = watcherOf[src]
        watcherOf[src] = nil
        if m.watchers then m.watchers[src] = nil end
    end
    local match = matches[playerMatch[src]]
    if not match then return end
    if match.phase == 'accept' then
        match.accepted[src] = nil
        cancelAccept(match)
    else
        Matches.Finish(match, T.MatchCancelledLeft:format(PVP.Players[src].name))
    end
end

-- Aceitar a partida encontrada: cada jogador só aceita por si. Com todos a aceitar, começa o sorteio do veto.
lib.callback.register('pvp:match:accept', function(src)
    local match = matches[playerMatch[src]]
    if not match or match.phase ~= 'accept' then return fail(T.MatchNotAccepting) end
    match.accepted[src] = true

    local all = true
    eachPlayer(match, function(id)
        if not match.accepted[id] then all = false end
    end)
    if all then
        if match.alt then Matchmaking.CommitAlt(match) end
        match.phase = 'draw'
        -- Todos aceitaram: saem do FFA da espera (voltam ao lobby para o veto); os outros continuam lá.
        if Ffa then eachPlayer(match, function(id) if Ffa.Has(id) then Ffa.Leave(id) end end) end
        match.deadline = os.time() + Config.Veto.DrawTime
    end
    push(match)
    return { ok = true }
end)

lib.callback.register('pvp:match:decline', function(src)
    local match = matches[playerMatch[src]]
    if not match or match.phase ~= 'accept' then return fail(T.MatchNotAccepting) end
    match.accepted[src] = nil
    cancelAccept(match, src)
    return { ok = true }
end)

--- Fim da vez: os `count` mapas mais votados pela equipa da vez (empate: sorteio entre os empatados; sem votos: aleatório).
function Matches.VoteWinners(options, votes, count)
    local n = {}
    for _, picks in pairs(votes or {}) do
        for id in pairs(picks) do n[id] = (n[id] or 0) + 1 end
    end
    -- Baralha primeiro e ordena só pelos votos: os empates ficam em ordem aleatória.
    local list = { table.unpack(options) }
    for i = #list, 2, -1 do
        local j = math.random(i)
        list[i], list[j] = list[j], list[i]
    end
    local pos = {}
    for i, id in ipairs(list) do pos[id] = i end
    table.sort(list, function(a, b)
        local va, vb = n[a] or 0, n[b] or 0
        if va ~= vb then return va > vb end
        return pos[a] < pos[b]
    end)
    return { table.unpack(list, 1, math.min(count or 1, #list)) }
end

local function resolveVotes(match)
    ban(match, Matches.VoteWinners(remainingMaps(match), match.votes, bansThisTurn(match)), match.turn)
end

-- Voto da equipa: cada jogador da equipa da vez marca até Config.Veto.VotesPerPlayer mapas (clicar outra vez desmarca).
lib.callback.register('pvp:match:ban', function(src, data)
    local match = matches[playerMatch[src]]
    if not match or match.phase ~= 'veto' then return fail(T.NotInMatch) end
    if match.side[src] ~= match.turn then return fail(T.NotYourTurn) end

    local mapId = type(data) == 'table' and data.map
    local options = remainingMaps(match)
    local valid = false
    for _, id in ipairs(options) do
        if id == mapId then valid = true end
    end
    if not valid then return fail(T.InvalidMap) end

    match.votes = match.votes or {}
    local picks = match.votes[src] or {}
    match.votes[src] = picks
    if picks[mapId] then
        picks[mapId] = nil
    else
        local used = 0
        for _ in pairs(picks) do used = used + 1 end
        if used >= Config.Veto.VotesPerPlayer then return fail(T.VetoVotesUsed) end
        picks[mapId] = true
    end

    -- Todos os da equipa já usaram os votos (ou os que há para usar): bane já, sem esperar pelo tempo.
    local maxVotes = math.max(1, math.min(Config.Veto.VotesPerPlayer, #options - 1))
    local all = true
    for _, id in ipairs(match.teams[match.turn]) do
        local used = 0
        for _ in pairs(match.votes[id] or {}) do used = used + 1 end
        if used < maxVotes then all = false end
    end
    if all then resolveVotes(match) else push(match) end
    return { ok = true }
end)

do -- Autoverificação do voto (só aviso se falhar)
    local ok, err = pcall(function()
        local w = Matches.VoteWinners({ 'a', 'b', 'c', 'd', 'e' }, { [1] = { a = true, b = true }, [2] = { b = true, c = true }, [3] = { a = true, b = true } }, 2)
        assert(#w == 2 and w[1] == 'b' and w[2] == 'a')
        w = Matches.VoteWinners({ 'a', 'b', 'c' }, { [1] = { a = true }, [2] = { b = true } }, 1)
        assert(#w == 1 and (w[1] == 'a' or w[1] == 'b'))
        assert(#Matches.VoteWinners({ 'a', 'b', 'c' }, {}, 2) == 2)
        assert(Matches.VoteWinners({ 'c' }, {}, 1)[1] == 'c')
    end)
    if not ok then print('^3[pvp] autoverificação do voto de mapas falhou: ' .. tostring(err) .. '^7') end
end

-- Tempo limite: banimento automático aleatório e passagem para a gameplay.
CreateThread(function()
    while true do
        Wait(500)
        local now = os.time()
        for _, match in pairs(matches) do
            if now >= match.deadline then
                if match.phase == 'accept' then
                    cancelAccept(match)
                elseif match.phase == 'draw' then
                    match.phase = 'veto'
                    match.deadline = now + Config.Veto.BanTime
                    push(match)
                elseif match.phase == 'veto' then
                    resolveVotes(match)
                elseif match.phase == 'ready' then
                    Matches.Start(match)
                end
            end
        end
    end
end)
