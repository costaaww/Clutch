-- Filas de matchmaking: uma por modo. Todas as partidas contam para o MMR (não há modo casual).
-- O grupo inteiro entra na fila; o líder inicia, qualquer membro pode cancelar.
Matchmaking = {}

local T = Config.Text
local queues = {}     -- [key] = { entries por ordem de chegada }
local partyEntry = {} -- [partyId] = entry
local modes = {}
for _, mode in ipairs(Config.Modes) do modes[mode.id] = mode end

local function fail(message) return { ok = false, error = message } end


local function setStatus(members, status)
    for _, src in ipairs(members) do
        local p = PVP.Players[src]
        if p then p.status = status end
    end
end

local function removeEntry(entry)
    local list = queues[entry.key]
    for i = #list, 1, -1 do
        if list[i] == entry then table.remove(list, i) end
    end
    partyEntry[entry.partyId] = nil
end

--- Estado da procura do grupo (incluído no payload do grupo), ou nil.
function Matchmaking.QueueInfo(partyId)
    local entry = partyEntry[partyId]
    if not entry then return end
    return { mode = entry.mode, elapsed = os.time() - entry.joinedAt }
end

--- Jogadores à procura por modo: { ['5v5'] = n, ... }
function Matchmaking.Counts()
    local counts = {}
    for id in pairs(modes) do counts[id] = 0 end
    for modeId, list in pairs(queues) do
        for _, entry in ipairs(list) do counts[modeId] = counts[modeId] + entry.size end
    end
    return counts
end

function Matchmaking.Cancel(partyId, text)
    local entry = partyEntry[partyId]
    if not entry then return end
    removeEntry(entry)
    setStatus(entry.members, PVP.Status.Available)

    local party = Party.GetById(partyId)
    Party.Push(party)
    if text and party then
        for _, src in ipairs(party.members) do PVP.Notify(src, 'info', text) end
    end
end

--- Tira da fila as partes escolhidas pelo Matchmaker.FindSplit e devolve-as como entradas (a mesma forma de sempre).
--- Grupo inteiro: sai da fila. Grupo partido: os escolhidos vão para a partida (avisados) e os outros continuam na fila,
--- no mesmo lugar e com o mesmo grupo.
local function takeParts(parts)
    local out, taken = {}, {}
    for _, part in ipairs(parts) do
        local e = part.entry
        local members = {}
        for i = (part.offset or 0) + 1, (part.offset or 0) + part.count do members[#members + 1] = e.members[i] end
        local piece = {}
        for k, v in pairs(e) do piece[k] = v end
        piece.members, piece.size = members, #members
        if part.count < e.size then
            piece.split = true
            for _, src in ipairs(members) do PVP.Notify(src, 'info', T.PartySplit) end
        end
        out[#out + 1] = piece
        taken[e] = (taken[e] or {})
        for _, src in ipairs(members) do taken[e][src] = true end
    end
    for e, gone in pairs(taken) do
        local rest = {}
        for _, src in ipairs(e.members) do if not gone[src] then rest[#rest + 1] = src end end
        if #rest == 0 then removeEntry(e) else e.members, e.size = rest, #rest end
    end
    return out
end

--- Volta a pôr na fila grupos que aceitaram uma partida que não arrancou (alguém recusou ou não respondeu).
--- Mantém a hora de entrada original, por isso o grupo fica no mesmo lugar da fila.
function Matchmaking.Requeue(entries)
    for _, entry in ipairs(entries) do
        local party = Party.GetById(entry.partyId)
        -- Parte de um grupo partido cujo resto ainda procura: junta-se outra vez a esse resto (à frente na fila).
        local rest = entry.split and partyEntry[entry.partyId]
        if rest then
            for i, src in ipairs(entry.members) do
                local p = PVP.Players[src]
                if p and p.status == PVP.Status.Available then table.insert(rest.members, i, src) end
            end
            rest.size = #rest.members
            setStatus(rest.members, PVP.Status.Searching)
            Party.Push(party)
            goto continue
        end
        local valid = party and not partyEntry[entry.partyId] and modes[entry.mode] and (#party.members == entry.size or entry.split)
        if valid then
            for _, src in ipairs(entry.members) do
                local p = PVP.Players[src]
                local current = Party.Get(src)
                if not p or p.status ~= PVP.Status.Available or not current or current.id ~= entry.partyId then valid = false end
            end
        end
        if valid then
            local list = queues[entry.key] or {}
            queues[entry.key] = list
            local at = #list + 1
            for i, other in ipairs(list) do
                if other.joinedAt > entry.joinedAt then at = i break end
            end
            table.insert(list, at, entry)
            partyEntry[entry.partyId] = entry
            setStatus(entry.members, PVP.Status.Searching)
            Party.Push(party)
        end
        ::continue::
    end
end

function Matchmaking.OnPlayerDropped(src)
    local party = Party.Get(src)
    if party then Matchmaking.Cancel(party.id, T.QueueMemberLeft) end
end

lib.callback.register('pvp:mm:start', function(src, data)
    local player, party = PVP.Players[src], Party.Get(src)
    if not player or not party then return fail(T.NotLoaded) end
    data = type(data) == 'table' and data or {}

    local mode = modes[data.mode]
    if not mode then return fail(T.InvalidMode) end
    if party.leader ~= src then return fail(T.NotLeader) end
    if partyEntry[party.id] then return fail(T.AlreadySearching) end
    if #party.members > mode.teamSize then return fail(T.PartyTooBig) end
    if not Utils.Throttle(src, 'mm:start', Config.Matchmaking.StartCooldown) then return fail(T.TooFast) end

    local total = 0
    for _, member in ipairs(party.members) do
        local p = PVP.Players[member]
        if not p or p.status ~= PVP.Status.Available then return fail(T.MembersBusy) end
        if not p.named then return fail(T.NameRequired) end
        total = total + p.mmr
    end

    local entry = {
        partyId = party.id,
        members = { table.unpack(party.members) }, -- o grupo não pode mudar enquanto procura (estado "searching")
        size = #party.members,
        mmr = total / #party.members,
        joinedAt = os.time(),
        mode = mode.id,
        key = mode.id,
    }
    queues[entry.key] = queues[entry.key] or {}
    table.insert(queues[entry.key], entry)
    partyEntry[party.id] = entry

    setStatus(entry.members, PVP.Status.Searching)
    Party.Push(party)
    return { ok = true }
end)

lib.callback.register('pvp:mm:cancel', function(src)
    local player = PVP.Players[src]
    local party = player and Party.Get(src)
    if not party or not partyEntry[party.id] then return fail(T.NotSearching) end
    Matchmaking.Cancel(party.id, T.QueueCancelled:format(player.name))
    return { ok = true }
end)

-- Ciclo: tenta formar partidas em cada fila e difunde os contadores quando mudam.
CreateThread(function()
    local lastCounts
    while true do
        Wait(Config.Matchmaking.Tick)
        local now = os.time()

        for modeId, list in pairs(queues) do
            local mode = modes[modeId]
            while true do
                local teamA, teamB = Matchmaker.Find(list, mode.teamSize, now)
                if teamA then
                    for _, entry in ipairs(teamA) do removeEntry(entry) end
                    for _, entry in ipairs(teamB) do removeEntry(entry) end
                    Matches.Create(mode, teamA, teamB)
                else
                    teamA, teamB = Matchmaker.FindSplit(list, mode.teamSize, now)
                    if not teamA then break end
                    Matches.Create(mode, takeParts(teamA), takeParts(teamB))
                end
            end
        end

        local counts = Matchmaking.Counts()
        local encoded = json.encode(counts)
        if encoded ~= lastCounts then
            lastCounts = encoded
            TriggerClientEvent('pvp:mm:counts', -1, counts)
        end
    end
end)
