-- Filas de matchmaking: uma por modo. Todas as partidas contam para o MMR (não há modo casual).
-- O grupo inteiro entra na fila; o líder inicia, qualquer membro pode cancelar.
Matchmaking = {}

local T = Config.Text
local queues = {}     -- [key] = { entries por ordem de chegada }
local partyEntry = {} -- [partyId] = entry
local lastJoin = {}   -- [key] = os.time() da última entrada nova na fila (apaga as recusas de partidas alternativas)
local altPending = {} -- [modeId] = partida alternativa à espera de aceitação (os jogadores continuam na fila, reservados)
local fillInvites = {} -- [partyId] = { mode, from, expiresAt }: pedido para completar uma partida de outra fila
local MM = Config.Matchmaking
local ALT = MM.Alternatives or {}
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
    fillInvites[entry.partyId] = nil
end

--- Insere na fila pela hora de entrada (quem chegou antes fica à frente).
local function insertOrdered(entry)
    local list = queues[entry.key] or {}
    queues[entry.key] = list
    local at = #list + 1
    for i, other in ipairs(list) do
        if other.joinedAt > entry.joinedAt then at = i break end
    end
    table.insert(list, at, entry)
    partyEntry[entry.partyId] = entry
end

local function playersIn(list)
    local n = 0
    for _, e in ipairs(list or {}) do n = n + e.size end
    return n
end

--- Entradas que não estão reservadas por uma proposta alternativa (as únicas que a procura normal usa).
local function freeEntries(list)
    local out = {}
    for _, e in ipairs(list) do if not e.reserved then out[#out + 1] = e end end
    return out
end

--- Quem pode receber uma proposta alternativa: livre e sem recusa recente (a recusa acaba ao fim de
--- AltDeclineCooldown s ou quando entra alguém novo na fila).
local function altEntries(list, key, now)
    local out = {}
    for _, e in ipairs(list) do
        local declined = e.altDeclinedAt and e.altDeclinedAt >= (lastJoin[key] or 0)
            and now - e.altDeclinedAt < (MM.AltDeclineCooldown or 60)
        if not e.reserved and not declined then out[#out + 1] = e end
    end
    return out
end

--- Estado da procura do grupo (incluído no payload do grupo), ou nil.
function Matchmaking.QueueInfo(partyId)
    local entry = partyEntry[partyId]
    if not entry then return end
    return { mode = entry.mode, elapsed = os.time() - entry.joinedAt, alt = ALT[entry.mode] ~= nil }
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
    -- A meio de uma proposta alternativa: a proposta cai (os outros continuam na fila).
    if entry.reserved then Matches.CancelAlt(entry.reserved, T.AltCancelled, { [partyId] = true }) end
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
            entry.reserved, entry.origin = nil, nil
            insertOrdered(entry)
            setStatus(entry.members, PVP.Status.Searching)
            Party.Push(party)
        end
        ::continue::
    end
end

-- ---------------------------------------------------------------------------
-- Partidas alternativas (ex.: 5v4). A proposta é uma partida na fase de aceitação, mas os jogadores NÃO saem da fila:
-- as entradas ficam reservadas e só saem quando todos aceitam (CommitAlt). Se não arrancar, voltam a estar livres.
-- ---------------------------------------------------------------------------

--- Partes do Matchmaker (entry, count, offset) → entradas para Matches.Create, sem mexer na fila.
local function altPieces(parts)
    local out = {}
    for _, part in ipairs(parts) do
        local e = part.entry
        local members = {}
        for i = (part.offset or 0) + 1, (part.offset or 0) + part.count do members[#members + 1] = e.members[i] end
        local piece = {}
        for k, v in pairs(e) do piece[k] = v end
        piece.members, piece.size, piece.origin = members, #members, e
        piece.split = part.count < e.size or nil
        out[#out + 1] = piece
    end
    return out
end

local function createAlt(mode, res)
    local A, B = altPieces(res.teamA), altPieces(res.teamB)
    local match = Matches.Create(mode, A, B, { alt = { format = res.format } })
    for _, list in ipairs({ A, B }) do
        for _, piece in ipairs(list) do piece.origin.reserved = match end
    end
    altPending[mode.id] = match
    return match
end

--- Todos aceitaram a proposta: os jogadores saem da fila (de um grupo partido, só os escolhidos).
function Matchmaking.CommitAlt(match)
    for _, piece in ipairs(match.entries) do
        local e = piece.origin
        if e then
            e.reserved = nil
            local gone = {}
            for _, src in ipairs(piece.members) do gone[src] = true end
            local rest = {}
            for _, src in ipairs(e.members) do if not gone[src] then rest[#rest + 1] = src end end
            if #rest == 0 then
                if partyEntry[e.partyId] == e then removeEntry(e) end
            else
                e.members, e.size = rest, #rest
                for _, src in ipairs(piece.members) do PVP.Notify(src, 'info', T.PartySplit) end
            end
        end
    end
    if altPending[match.mode] == match then altPending[match.mode] = nil end
end

--- A proposta não arrancou: todos continuam na fila no mesmo lugar. decliners = { [partyId] = true } ficam sem
--- propostas alternativas durante algum tempo. Corre depois de Matches.Finish (que os pôs "Disponível").
function Matchmaking.ReleaseAlt(match, decliners, text)
    if altPending[match.mode] == match then altPending[match.mode] = nil end
    local now, seen = os.time(), {}
    for _, piece in ipairs(match.entries) do
        local e = piece.origin
        if e and not seen[e] then
            seen[e] = true
            e.reserved = nil
            if decliners[e.partyId] then e.altDeclinedAt = now end
            if partyEntry[e.partyId] == e then
                setStatus(e.members, PVP.Status.Searching)
                Party.Push(Party.GetById(e.partyId))
            end
        end
        for _, src in ipairs(piece.members) do
            if PVP.Players[src] then PVP.Notify(src, 'info', decliners[piece.partyId] and T.AltWaiting or text) end
        end
    end
end

--- Pede a quem está sozinho (ou em dupla) noutras filas para completar uma partida a que faltam poucos jogadores.
local function askFill(mode, list, now)
    local f = ALT[mode.id] and ALT[mode.id].Fill
    local anchor = list[1]
    if not f or not anchor or now - anchor.joinedAt < (f.After or 0) then return end
    local need = mode.teamSize * 2 - playersIn(list)
    if need <= 0 or need > (f.MaxMissing or 1) then return end

    local open = 0
    for partyId, inv in pairs(fillInvites) do
        if inv.expiresAt <= now or not partyEntry[partyId] then fillInvites[partyId] = nil
        elseif inv.mode == mode.id then open = open + 1 end
    end
    local window = Matchmaker.Window(now - anchor.joinedAt)
    for _, from in ipairs(f.From or {}) do
        for _, e in ipairs(queues[from] or {}) do
            if open >= (f.Invites or 1) then return end
            local recent = e.fillDeclinedAt and now - e.fillDeclinedAt < (MM.AltDeclineCooldown or 60)
            if not e.reserved and not recent and not fillInvites[e.partyId] and e.size <= need
                and math.abs(e.mmr - anchor.mmr) <= window then
                local party = Party.GetById(e.partyId)
                if party then
                    fillInvites[e.partyId] = { mode = mode.id, from = from, expiresAt = now + (f.Time or 10) }
                    TriggerClientEvent('pvp:mm:fill', party.leader, {
                        mode = mode.id, label = mode.label, from = modes[from] and modes[from].label or from,
                        missing = need, expiresIn = f.Time or 10,
                    })
                    open = open + 1
                end
            end
        end
    end
end

-- Resposta ao pedido para completar uma partida: o grupo muda de fila (mantém a hora de entrada) e fica já com a
-- partida aceite (o pedido foi a aceitação).
lib.callback.register('pvp:mm:fillRespond', function(src, data)
    local party = Party.Get(src)
    local inv = party and fillInvites[party.id]
    if not inv or party.leader ~= src then return fail(T.FillExpired) end
    fillInvites[party.id] = nil
    local entry = partyEntry[party.id]
    local now = os.time()
    if not entry or entry.key ~= inv.from or entry.reserved or inv.expiresAt < now then return fail(T.FillExpired) end
    if not (type(data) == 'table' and data.accept == true) then
        entry.fillDeclinedAt = now
        return { ok = true }
    end
    local mode = modes[inv.mode]
    if not mode or entry.size > mode.teamSize * 2 - playersIn(queues[inv.mode]) then return fail(T.FillTaken) end

    removeEntry(entry)
    entry.key, entry.mode, entry.preAccepted = mode.id, mode.id, true
    insertOrdered(entry)
    lastJoin[mode.id] = now
    for _, member in ipairs(entry.members) do
        PVP.Notify(member, 'info', (member == src and T.FillMoved or T.FillLeaderMoved):format(mode.label))
    end
    Party.Push(party)
    return { ok = true }
end)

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
    insertOrdered(entry)
    lastJoin[entry.key] = entry.joinedAt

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

            -- Proposta alternativa pendente: se já há jogadores para a partida normal, a normal tem prioridade.
            local pending = altPending[modeId]
            if pending and (pending.closed or pending.phase ~= 'accept') then altPending[modeId], pending = nil, nil end
            if pending and playersIn(list) >= mode.teamSize * 2 then
                Matches.CancelAlt(pending, T.AltUpgraded, {})
            end

            -- Procura normal (sem alterações), só com quem não está reservado.
            while true do
                local free = freeEntries(list)
                local teamA, teamB = Matchmaker.Find(free, mode.teamSize, now)
                if teamA then
                    for _, entry in ipairs(teamA) do removeEntry(entry) end
                    for _, entry in ipairs(teamB) do removeEntry(entry) end
                    Matches.Create(mode, teamA, teamB)
                else
                    teamA, teamB = Matchmaker.FindSplit(free, mode.teamSize, now)
                    if not teamA then break end
                    Matches.Create(mode, takeParts(teamA), takeParts(teamB))
                end
            end

            -- Faltam poucos: pede a jogadores de outras filas; sem ninguém, propõe uma partida alternativa.
            local alt = ALT[modeId]
            if alt and #list > 0 then
                askFill(mode, list, now)
                if not altPending[modeId] then
                    local candidates = altEntries(list, modeId, now)
                    local anchor = candidates[1]
                    if anchor and now - anchor.joinedAt >= (alt.After or 18) then
                        local res = Matchmaker.FindAlternative(candidates, alt.Formats, now)
                        if res then createAlt(mode, res) end
                    end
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
