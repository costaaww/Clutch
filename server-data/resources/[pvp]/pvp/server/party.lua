-- Sistema de grupos. Todos os jogadores carregados pertencem sempre a exatamente um grupo
-- (um grupo de 1 = jogador sozinho). Isto elimina o caso "sem grupo" e impede pertencer a dois grupos.
Party = {}

local T = Config.Text
local parties = {}     -- [partyId] = { id, leader, members = { src, ... } }
local playerParty = {} -- [src] = partyId
local invites = {}     -- [targetSrc] = { [partyId] = expiresAt (os.time) }
local voice = {}       -- [src] = true se está no chat de voz do grupo
local nextId = 0

local function indexOf(list, value)
    for i = 1, #list do
        if list[i] == value then return i end
    end
end

local function newParty(src)
    nextId = nextId + 1
    local party = { id = nextId, leader = src, members = { src } }
    parties[party.id] = party
    playerParty[src] = party.id
    return party
end

--- Remove src do grupo atual. Devolve o grupo antigo se ainda tiver membros.
local function detach(src)
    local party = Party.Get(src)
    playerParty[src] = nil
    if not party then return end

    table.remove(party.members, indexOf(party.members, src))
    if #party.members == 0 then
        parties[party.id] = nil
        return
    end
    if party.leader == src then party.leader = party.members[1] end
    return party
end

local function voiceReady() return GetResourceState('pma-voice') == 'started' end

--- Põe o jogador no canal de chamada do pma-voice do seu grupo (ou tira-o). Corre a cada mudança de grupo.
local function syncVoice(src)
    if not voiceReady() or not PVP.Players[src] then return end
    local party = Party.Get(src)
    exports['pma-voice']:setPlayerCall(src, (voice[src] and party) and (Config.Party.VoiceChannelBase + party.id) or 0)
end

local function notifyParty(party, text, except)
    for _, src in ipairs(party.members) do
        if src ~= except then PVP.Notify(src, 'info', text) end
    end
end

function Party.Get(src)
    local id = playerParty[src]
    return id and parties[id]
end

function Party.GetById(partyId)
    return parties[partyId]
end

function Party.Payload(party)
    local members = {}
    for _, src in ipairs(party.members) do
        local p = PVP.Players[src]
        if p then
            members[#members + 1] = {
                id = src,
                pid = p.pid,
                name = p.name,
                avatar = p.avatar,
                status = p.status,
                isLeader = src == party.leader,
                voice = voice[src] == true,
                rank = Ranks.FromMMR(p.mmr),
                skin = p.skin,
                skinRev = p.skinRev,
            }
        end
    end
    return {
        id = party.id,
        leader = party.leader,
        maxSize = Config.Party.MaxSize,
        members = members,
        queue = Matchmaking.QueueInfo(party.id),
    }
end

function Party.Push(party)
    if not party then return end
    local payload = Party.Payload(party)
    for _, src in ipairs(party.members) do
        TriggerClientEvent('pvp:party:update', src, payload)
    end
end

function Party.OnPlayerLoaded(src)
    Party.Push(Party.Get(src) or newParty(src))
end

function Party.OnPlayerDropped(src)
    invites[src] = nil
    voice[src] = nil
    local name = PVP.Players[src].name
    local party = detach(src)
    if party then
        notifyParty(party, T.MemberLeft:format(name))
        Party.Push(party)
    end
end

-- ---------------------------------------------------------------------------
-- Ações pedidas pela NUI. O servidor valida tudo; o client só envia intenções.
-- ---------------------------------------------------------------------------

local OK = { ok = true }
local function fail(message) return { ok = false, error = message } end
local actions = {} -- [ação] = handler, para Party.Do

--- Corre uma ação de grupo com as regras de sempre (player carregado, grupo atual).
local function run(action, src, data)
    local player = PVP.Players[src]
    if not player then return fail(T.NotLoaded) end
    local party = Party.Get(src) or newParty(src)
    return actions[action](src, type(data) == 'table' and data or {}, player, party)
end

local function register(action, handler)
    actions[action] = handler
    lib.callback.register('pvp:party:' .. action, function(src, data) return run(action, src, data) end)
end

--- Ação de grupo pedida por outro módulo do servidor (a Ruína usa os grupos como squads), com as mesmas regras da NUI.
function Party.Do(action, src, data)
    if not actions[action] then return fail(T.ServerError) end
    return run(action, src, data)
end

--- Convites por responder que src recebeu: { { partyId, from = nome do líder } }, do mais antigo para o mais recente.
function Party.PendingInvites(src)
    local out, now = {}, os.time()
    for partyId, expiresAt in pairs(invites[src] or {}) do
        local party = parties[partyId]
        local leader = party and PVP.Players[party.leader]
        if expiresAt >= now and leader then out[#out + 1] = { partyId = partyId, from = leader.name } end
    end
    table.sort(out, function(a, b) return a.partyId < b.partyId end)
    return out
end

-- Na Ruína (mundo aberto) os grupos são as squads: lá convida-se, entra-se e sai-se a meio do jogo.
local function inRuin(src) return Ruin ~= nil and Ruin.Has ~= nil and Ruin.Has(src) end
--- src pode mexer no grupo: está livre no lobby ou está na Ruína.
local function free(src) return PVP.Players[src].status == PVP.Status.Available or inRuin(src) end
--- a e b estão no mesmo sítio: os dois na Ruína, ou os dois livres no lobby.
local function together(a, b)
    if inRuin(a) or inRuin(b) then return inRuin(a) and inRuin(b) end
    return PVP.Players[a].status == PVP.Status.Available and PVP.Players[b].status == PVP.Status.Available
end

--- Converte data.target (source) ou data.pid (ID permanente escrito pelo jogador) num jogador carregado, ou nil.
local function targetFrom(data)
    local pid = math.tointeger(tonumber(data.pid))
    if pid then return PVP.SourceFromPid(pid) end
    local id = math.tointeger(tonumber(data.target))
    return id and PVP.Players[id] and id
end

register('invite', function(src, data, player, party)
    if not Utils.Throttle(src, 'invite', Config.Party.InviteCooldown) then return fail(T.TooFast) end

    local target = targetFrom(data)
    if not target then return fail(T.PlayerNotFound) end
    if target == src then return fail(T.CannotInviteSelf) end
    if party.leader ~= src then return fail(T.NotLeader) end
    if #party.members >= Config.Party.MaxSize then return fail(T.PartyFull) end
    if not free(src) then return fail(T.Busy) end
    if playerParty[target] == party.id then return fail(T.AlreadyInParty) end
    if not together(src, target) then return fail(T.TargetBusy) end
    if Friends.IsBlocked(player.identifier, PVP.Players[target].identifier) then return fail(T.PlayerBlocked) end

    invites[target] = invites[target] or {}
    invites[target][party.id] = os.time() + Config.Party.InviteTimeout

    TriggerClientEvent('pvp:party:invited', target, {
        partyId = party.id,
        from = { id = src, pid = player.pid, name = player.name },
        expiresIn = Config.Party.InviteTimeout,
    })
    return { ok = true, message = T.InviteSent:format(PVP.Players[target].name) }
end)

register('respond', function(src, data, player, current)
    local partyId = tonumber(data.partyId)
    partyId = partyId and math.tointeger(partyId)
    local pending = invites[src]
    local expiresAt = partyId and pending and pending[partyId]
    if expiresAt then pending[partyId] = nil end

    local party = partyId and parties[partyId]
    if not expiresAt or expiresAt < os.time() or not party then return fail(T.InviteExpired) end

    if data.accept ~= true then
        PVP.Notify(party.leader, 'info', T.InviteDeclined:format(player.name))
        return OK
    end

    if party == current then return fail(T.AlreadyInParty) end
    if #party.members >= Config.Party.MaxSize then return fail(T.PartyFull) end
    if not PVP.Players[party.leader] or not together(src, party.leader) then return fail(T.Busy) end

    local old = detach(src)
    if old then
        notifyParty(old, T.MemberLeft:format(player.name))
        Party.Push(old)
    end

    party.members[#party.members + 1] = src
    playerParty[src] = party.id
    syncVoice(src)
    notifyParty(party, T.MemberJoined:format(player.name), src)
    Party.Push(party)
    return OK
end)

register('kick', function(src, data, player, party)
    if party.leader ~= src then return fail(T.NotLeader) end
    if not free(src) then return fail(T.Busy) end

    local target = targetFrom(data)
    if not target or target == src or playerParty[target] ~= party.id then return fail(T.NotInYourParty) end

    detach(target)
    Party.Push(newParty(target))
    syncVoice(target)
    PVP.Notify(target, 'error', T.Kicked)
    notifyParty(party, T.MemberLeft:format(PVP.Players[target].name), src)
    Party.Push(party)
    return OK
end)

register('leave', function(src, _, player, party)
    if #party.members <= 1 then return fail(T.NotInParty) end
    if not free(src) then return fail(T.Busy) end

    detach(src)
    notifyParty(party, T.MemberLeft:format(player.name))
    Party.Push(party)
    Party.Push(newParty(src))
    syncVoice(src)
    return OK
end)

register('promote', function(src, data, _, party)
    if party.leader ~= src then return fail(T.NotLeader) end

    local target = targetFrom(data)
    if not target or target == src or playerParty[target] ~= party.id then return fail(T.NotInYourParty) end

    party.leader = target
    notifyParty(party, T.NewLeader:format(PVP.Players[target].name))
    Party.Push(party)
    return OK
end)


-- Chat de voz do grupo (pma-voice, canal de chamada: fala-se com a tecla normal de voz).
register('voice', function(src, data, _, party)
    if not voiceReady() then return fail(T.VoiceUnavailable) end
    if not Utils.Throttle(src, 'party:voice', 150) then return fail(T.TooFast) end
    voice[src] = data.on == true or nil
    syncVoice(src)
    Party.Push(party)
    return OK
end)

--- Mensagem limpa para o chat: sem caracteres de controlo, sem espaços nas pontas, com limite. nil se vazia.
function Party.CleanMessage(text)
    if type(text) ~= 'string' then return nil end
    text = text:gsub('%c', ' '):match('^%s*(.-)%s*$')
    if text == '' then return nil end
    return Utils.Truncate(text, Config.Party.ChatMax)
end

-- Chat de texto do grupo (só o lobby mostra; o servidor reenvia a todos os membros).
register('chat', function(src, data, player, party)
    local text = Party.CleanMessage(data.text)
    if not text then return OK end -- mensagem vazia: ignora
    if not Utils.Throttle(src, 'party:chat', Config.Party.ChatCooldown) then return fail(T.TooFast) end
    local message = { id = src, pid = player.pid, name = player.name, text = text }
    for _, member in ipairs(party.members) do TriggerClientEvent('pvp:party:chat', member, message) end
    return OK
end)

assert(Party.CleanMessage('  olá\n mundo ') == 'olá  mundo' and Party.CleanMessage('   ') == nil and Party.CleanMessage(5) == nil)
assert(utf8.len(Party.CleanMessage(('ã'):rep(500))) == Config.Party.ChatMax)
