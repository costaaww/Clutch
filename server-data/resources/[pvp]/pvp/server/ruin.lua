-- Modo Ruína (servidor, autoritário). Entrar/sair, safe zones, corpos que se revistam (quem morre fora de uma safe zone
-- fica no chão), loja, teleporte, mercado entre jogadores, squads (usam os grupos do lobby), crews (gravadas, até 15, com
-- cargos), perfil e NPCs. Ver shared/ruin.lua (Config.Ruin).
-- O inventário, o dinheiro da mão, os stashes e as malas no chão são do ox_inventory (server/ruin_inv.lua). O banco está
-- em server/ruin_bank.lua, o stand e a garagem em server/ruin_cars.lua e a staff em server/ruin_staff.lua.
-- Os avisos vão para o client como texto e aparecem com as notificações do Clutch (as do lobby e das partidas).
local R = Config.Ruin
local T = Config.Text
local ITEMS = Ruin.Items
local I = Ruin.Inv -- inventário e dinheiro (server/ruin_inv.lua)

local players = {}  -- [src] = estado do jogador na Ruína
local market = {}   -- [id] = { id, seller, sellerName, item, price, sold }
local crews = {}    -- [id] = { id, name, members = { [identifier] = { pid, name, role } } } (gravadas na base de dados)
local crewOf = {}   -- [identifier] = id da crew
local crewInvites = {} -- [identifier convidado] = { [id da crew] = { from = nome de quem convidou, expires = os.time() } }
local ready = false -- tabelas criadas e mercado carregado
local npcPos = {}   -- [zona] = { [papel] = { x, y, z, h } } posições mudadas pela staff
local NPC_FILE = 'data/ruin_npcs.json'

local OK = { ok = true }
local function fail(message) return { ok = false, error = message } end
local function now() return GetGameTimer() end

function Ruin.Has(src) return players[src] ~= nil end

--- 1500000 → "1 500 000"
local function fmt(n)
    local s = tostring(math.floor(n)):reverse():gsub('(%d%d%d)', '%1 '):reverse()
    return (s:gsub('^ ', ''))
end

local function notify(src, text, kind) TriggerClientEvent('pvp:ruin:notify', src, text, kind or 'info') end

-- ------------------------------------------------------------------ base de dados

local function ensureColumn(tableName, column, ddl)
    local n = MySQL.scalar.await([[SELECT COUNT(*) FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?]], { tableName, column })
    if (tonumber(n) or 0) == 0 then MySQL.query.await(('ALTER TABLE %s ADD COLUMN %s'):format(tableName, ddl)) end
end

CreateThread(function()
    -- Aqui só se usam as mortes e o nome. As outras colunas são do inventário antigo (Points, itens, stash e atalhos):
    -- ficam guardadas como estavam e já não se leem; o inventário e o dinheiro são do ox_inventory.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin (
        identifier VARCHAR(64) NOT NULL PRIMARY KEY,
        money INT NOT NULL DEFAULT 0,
        xp INT NOT NULL DEFAULT 0,
        bag LONGTEXT NULL,
        pocket LONGTEXT NULL,
        stash LONGTEXT NULL,
        kills INT NOT NULL DEFAULT 0,
        deaths INT NOT NULL DEFAULT 0,
        zkills INT NOT NULL DEFAULT 0,
        base VARCHAR(32) NULL,
        updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
    )]])
    ensureColumn('pvp_ruin', 'shortcuts', 'shortcuts LONGTEXT NULL')
    ensureColumn('pvp_ruin', 'name', '`name` VARCHAR(64) NULL')
    ensureColumn('pvp_ruin', 'version', 'version INT NOT NULL DEFAULT 2')
    ensureColumn('pvp_ruin', 'last_car', 'last_car VARCHAR(80) NULL') -- último carro tirado: {"id"} da garagem ou {"free"} modelo (server/ruin_cars.lua)
    ensureColumn('pvp_ruin', 'v2_backup', 'v2_backup LONGTEXT NULL')
    ensureColumn('pvp_ruin', 'bank', ('bank BIGINT NOT NULL DEFAULT %d'):format(R.StartBank)) -- saldo do banco (server/ruin_bank.lua)
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_market (
        id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
        seller VARCHAR(64) NOT NULL,
        seller_name VARCHAR(64) NULL,
        item VARCHAR(32) NOT NULL,
        qty INT NOT NULL,
        price INT NOT NULL,
        created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        KEY idx_ruin_market_seller (seller)
    )]])
    -- Quem já entrou no inventário novo (server/ruin_inv.lua).
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_start (
        identifier VARCHAR(64) NOT NULL PRIMARY KEY,
        created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    )]])
    ensureColumn('pvp_ruin_start', 'kit', 'kit TINYINT NOT NULL DEFAULT 0') -- 1 = já recebeu o kit inicial
    -- state: open (à venda), sold (vendida, à espera de o vendedor resgatar), claimed, cancelled.
    -- ox = 1: ofertas do inventário novo. As antigas (0) ficam guardadas e não aparecem.
    ensureColumn('pvp_ruin_market', 'state', "state VARCHAR(10) NOT NULL DEFAULT 'open'")
    ensureColumn('pvp_ruin_market', 'buyer', 'buyer VARCHAR(64) NULL')
    ensureColumn('pvp_ruin_market', 'ox', 'ox TINYINT NOT NULL DEFAULT 0')
    ensureColumn('pvp_ruin_market', 'metadata', 'metadata LONGTEXT NULL') -- acessórios, balas e durabilidade da arma
    for _, row in ipairs(MySQL.query.await("SELECT * FROM pvp_ruin_market WHERE ox = 1 AND state IN ('open', 'sold')") or {}) do
        local it = ITEMS[row.item]
        if it and it.maxPrice then -- as ofertas da v2 (outros itens) ficam de fora
            market[row.id] = { id = row.id, seller = row.seller, sellerName = row.seller_name or '?', item = row.item,
                price = math.tointeger(tonumber(row.price)) or 1, sold = row.state == 'sold',
                metadata = type(row.metadata) == 'string' and json.decode(row.metadata) or nil }
        end
    end
    -- Crews: o nome não se repete (a comparação ignora maiúsculas) e cada jogador só está numa.
    -- role: -1 Recruta, 0 Membro, 1 Sub-Líder, 2 Líder.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_crews (
        id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(32) NOT NULL,
        created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        UNIQUE KEY uq_ruin_crews_name (`name`)
    )]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_crew_members (
        identifier VARCHAR(64) NOT NULL PRIMARY KEY,
        crew_id INT NOT NULL,
        pid INT NULL,
        `name` VARCHAR(64) NULL,
        role TINYINT NOT NULL DEFAULT 0,
        joined_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        KEY idx_ruin_crew_members_crew (crew_id)
    )]])
    for _, row in ipairs(MySQL.query.await('SELECT id, `name` FROM pvp_ruin_crews') or {}) do
        local id = math.tointeger(tonumber(row.id))
        if id then crews[id] = { id = id, name = row.name, members = {} } end
    end
    for _, row in ipairs(MySQL.query.await('SELECT identifier, crew_id, pid, `name`, role FROM pvp_ruin_crew_members') or {}) do
        local c = crews[math.tointeger(tonumber(row.crew_id)) or -1]
        if c then
            c.members[row.identifier] = { pid = math.tointeger(tonumber(row.pid)) or 0, name = row.name or '?',
                role = math.tointeger(tonumber(row.role)) or 0 }
            crewOf[row.identifier] = c.id
        end
    end
    if Ruin.Crew then Ruin.Crew.RegisterAll() end -- os stashes delas
    ready = true
end)

local function load(identifier, name)
    local row = MySQL.single.await('SELECT kills, deaths FROM pvp_ruin WHERE identifier = ?', { identifier })
    if not row then
        MySQL.insert.await('INSERT INTO pvp_ruin (identifier, `name`, version, bank) VALUES (?, ?, 3, ?)', { identifier, name, R.StartBank })
        return { kills = 0, deaths = 0, first = true }
    end
    return { kills = tonumber(row.kills) or 0, deaths = tonumber(row.deaths) or 0 }
end

local function save(st)
    st.dirty = false
    MySQL.update('UPDATE pvp_ruin SET kills = ?, deaths = ?, `name` = ? WHERE identifier = ?', { st.kills, st.deaths, st.name, st.identifier })
end
-- ------------------------------------------------------------------ corpos (morto fora de uma safe zone)

--- Acabou de estar no chão (renasceu, a staff reviveu-o, saiu): deixa de se poder revistar e fecha a quem o tinha aberto.
local function endDown(src, st)
    st.down, st.downUntil = nil, nil
    if Ruin.Body then Ruin.Body.StopCarry(src, st) end
    for other, o in pairs(players) do
        if o.robOpen == src then
            o.robOpen = nil
            I.Close(other)
        end
    end
    if GetPlayerPed(src) ~= 0 then Player(src).state:set('ruinDown', nil, true) end
end

--- src está a menos de range metros do NPC role da safe zone onde está?
local function nearRole(src, role, range)
    local st = players[src]
    if not st or not st.safe then return false end
    local x, y, z = Ruin.NpcSpot(st.safe, role, npcPos[st.safe] and npcPos[st.safe][role])
    if not x then return false end
    return #(GetEntityCoords(GetPlayerPed(src)) - vector3(x, y, z + 1.0)) <= range
end

--- Ao pé de uma caixa de stash ou do NPC GERAL.
local function nearStash(src, range)
    local pos = GetEntityCoords(GetPlayerPed(src))
    for _, s in ipairs(R.StashBoxes) do
        if #(pos - vector3(s.x, s.y, s.z)) <= range then return true end
    end
    return nearRole(src, 'geral', range)
end

-- ------------------------------------------------------------------ veículos

--- Tira do mundo os carros de src (ao sair). Continuam na garagem (server/ruin_cars.lua).
local function returnVehicles(src, st)
    if Ruin.Cars then Ruin.Cars.Left(src, st) end
end

-- ------------------------------------------------------------------ squads (os grupos do lobby, dentro da Ruína)

local function squadOf(src)
    local party = Party.Get(src)
    local out = {}
    if party then
        for _, m in ipairs(party.members) do
            local o = players[m]
            if o then out[#out + 1] = { id = m, pid = o.pid, name = o.name, leader = m == party.leader } end
        end
    end
    return out
end

--- Manda a cada jogador da Ruína a sua squad (só quando muda): HUD da squad, nomes por cima, mapa e marcador.
local function pushSquads()
    for src, st in pairs(players) do
        local squad = squadOf(src)
        local sig = {}
        for _, m in ipairs(squad) do sig[#sig + 1] = m.id .. (m.leader and '*' or '') end
        sig = table.concat(sig, ',')
        if sig ~= st.squadSig then
            st.squadSig = sig
            TriggerClientEvent('pvp:ruin:squad', src, #squad > 1 and squad or {})
        end
    end
end

local function sameSquad(a, b)
    local pa = Party.Get(a)
    return pa ~= nil and pa == Party.Get(b) and #pa.members > 1
end

--- O menu da squad (J): a squad do lobby com quem está na Ruína, os convites e quem se pode convidar.
--- "#12", "12" ou 12 → o jogador com esse ID permanente (o do /id), que é o único ID que se escreve ou mostra na Ruína.
--- Devolve o source e o estado dele, ou nil, nil e a mensagem de erro. Tudo o que recebe um ID de jogador passa por aqui.
function Ruin.Target(v)
    local pid = math.tointeger(tonumber((tostring(v or ''):gsub('^#', ''))))
    local src = pid and PVP.SourceFromPid(pid)
    if not src then return nil, nil, 'Esse jogador não está online.' end
    if not players[src] then return nil, nil, 'Esse jogador não está na Ruína.' end
    return src, players[src]
end

local function squadPayload(src)
    local party = Party.Get(src)
    local members, inParty = {}, {}
    if party then
        for _, m in ipairs(party.members) do
            inParty[m] = true
            local p = PVP.Players[m]
            if p then members[#members + 1] = { id = m, pid = p.pid, rank = m == party.leader and 'Dono' or 'Membro', name = p.name, online = players[m] ~= nil, me = m == src } end
        end
    end
    local candidates = {}
    for other, o in pairs(players) do
        if not inParty[other] then candidates[#candidates + 1] = { id = other, pid = o.pid, name = o.name } end
    end
    table.sort(candidates, function(a, b) return a.name:lower() < b.name:lower() end)
    local leader = party and PVP.Players[party.leader]
    local leaderName = leader and leader.name or (players[src] and players[src].name) or ''
    return {
        name = ('Squad de %s'):format(leaderName), owner = leaderName, members = #members, max = R.SquadMax,
        leader = party ~= nil and party.leader == src, players = members, candidates = candidates,
        invites = Party.PendingInvites(src),
    }
end

-- ------------------------------------------------------------------ crews (gravadas, até R.CrewMax membros)
-- Não são as squads: na mesma crew há fogo amigo e os membros não aparecem no mapa uns dos outros (isso é das squads).
-- O líder e os sub-líderes convidam, expulsam e mudam o cargo de quem está abaixo deles (até ao cargo abaixo do seu); só o
-- líder passa a liderança. Stashes, roupas, kills e registo: server/ruin_crew.lua.

local ROOKIE, MEMBER, SUBLEADER, LEADER = -1, 0, 1, 2 -- o Recruta (acabado de entrar) não abre os stashes da crew
local CREW_RANK = { [ROOKIE] = 'Recruta', [MEMBER] = 'Membro', [SUBLEADER] = 'Sub-Líder', [LEADER] = 'Líder' }
local STATUS_ORDER = { ruin = 0, lobby = 1, offline = 2 }
local NAME_MARKS = { [32] = true, [33] = true, [38] = true, [39] = true, [45] = true, [46] = true, [63] = true, [95] = true } -- espaço ! & ' - . ? _

--- Nome de uma crew sem espaços a mais, ou nil + o erro. Só letras (também com acentos), números, espaços e _ - . ' ! ? &
--- (nada de códigos de cor do GTA ~ nem do FiveM ^, nem < >).
function Ruin.CleanCrewName(text)
    if type(text) ~= 'string' then return nil, 'Nome inválido.' end
    local name = text:gsub('%s+', ' '):match('^ ?(.-) ?$')
    local len = utf8.len(name)
    if not len then return nil, 'Nome inválido.' end
    for _, c in utf8.codes(name) do
        local ok = (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or NAME_MARKS[c]
            or (c >= 0xC0 and c <= 0x24F and c ~= 0xD7 and c ~= 0xF7)
        if not ok then return nil, "O nome da crew só pode ter letras, números, espaços e _ - . ' ! ? &" end
    end
    if len < R.CrewName.Min or len > R.CrewName.Max then
        return nil, ('O nome da crew tem de ter entre %d e %d caracteres.'):format(R.CrewName.Min, R.CrewName.Max)
    end
    return name
end
assert(Ruin.CleanCrewName('  Os   Lobos  ') == 'Os Lobos' and Ruin.CleanCrewName('Águias do Sul') == 'Águias do Sul')
assert(Ruin.CleanCrewName('ab') == nil and Ruin.CleanCrewName('~r~Lobos') == nil and Ruin.CleanCrewName('<b>x</b>') == nil)
assert(Ruin.CleanCrewName(('x'):rep(R.CrewName.Max + 1)) == nil and Ruin.CleanCrewName('\255\254abc') == nil)

local function crewMember(identifier)
    local c = crews[crewOf[identifier] or -1]
    return c, c and c.members[identifier]
end

local function crewSize(c)
    local n = 0
    for _ in pairs(c.members) do n = n + 1 end
    return n
end

--- identifier e dados do membro de c com este ID permanente.
local function crewByPid(c, pid)
    if not pid then return nil end
    for identifier, m in pairs(c.members) do
        if m.pid == pid then return identifier, m end
    end
end

--- Membros de c que estão na Ruína: { [src] = identifier }.
local function crewOnline(c)
    local out = {}
    for src, st in pairs(players) do
        if c.members[st.identifier] then out[src] = st.identifier end
    end
    return out
end

--- Aviso aos membros de c que estão na Ruína (menos ao identifier except).
local function crewNotify(c, text, except)
    for src, identifier in pairs(crewOnline(c)) do
        if identifier ~= except then notify(src, text) end
    end
end

--- Convites por responder (os expirados e os de crews desfeitas saem).
local function crewInvitesOf(identifier)
    local out, t, list = {}, os.time(), crewInvites[identifier]
    for id, inv in pairs(list or {}) do
        if inv.expires < t or not crews[id] then
            list[id] = nil
        else
            out[#out + 1] = { crewId = id, name = crews[id].name, from = inv.from }
        end
    end
    table.sort(out, function(a, b) return a.crewId < b.crewId end)
    return out
end

--- O menu da crew: a minha crew (nome, o meu cargo, os membros com o estado), quem posso convidar e os convites que recebi.
--- Os membros vão pelo ID permanente (pid), nunca pelo identifier. Sem name: não estou numa crew.
local function crewPayload(st)
    local c, me = crewMember(st.identifier)
    local out = { max = R.CrewMax, role = me and me.role or -1, members = 0, players = {}, candidates = {},
        invites = crewInvitesOf(st.identifier) }
    if not c then return out end
    local online = {}
    for s, p in pairs(PVP.Players) do online[p.identifier] = s end
    for identifier, m in pairs(c.members) do
        local s = online[identifier]
        out.players[#out.players + 1] = { pid = m.pid, name = m.name, role = m.role, rank = CREW_RANK[m.role] or CREW_RANK[MEMBER],
            status = (s and players[s]) and 'ruin' or s and 'lobby' or 'offline', me = identifier == st.identifier }
    end
    table.sort(out.players, function(a, b)
        if a.role ~= b.role then return a.role > b.role end
        if a.status ~= b.status then return STATUS_ORDER[a.status] < STATUS_ORDER[b.status] end
        return a.name:lower() < b.name:lower()
    end)
    out.name, out.members, out.stats = c.name, #out.players, Ruin.Crew.Stats(c.id)
    if me.role >= SUBLEADER then
        for _, o in pairs(players) do
            if not crewOf[o.identifier] then out.candidates[#out.candidates + 1] = { pid = o.pid, name = o.name } end
        end
        table.sort(out.candidates, function(a, b) return a.name:lower() < b.name:lower() end)
    end
    return out
end

--- Ao entrar na Ruína o nome e o ID guardados na crew passam a ser os atuais; ao entrar e ao sair a crew vê o estado novo.
local function crewSeen(st)
    local c, m = crewMember(st.identifier)
    if not c then return end
    if m.name ~= st.name or m.pid ~= st.pid then
        m.name, m.pid = st.name, st.pid
        MySQL.update('UPDATE pvp_ruin_crew_members SET pid = ?, `name` = ? WHERE identifier = ?', { st.pid, st.name, st.identifier })
    end
end

-- ------------------------------------------------------------------ NPCs (posições mudadas pela staff)

do
    local text = LoadResourceFile(GetCurrentResourceName(), NPC_FILE)
    local ok, t = pcall(json.decode, text or '{}')
    npcPos = (ok and type(t) == 'table') and t or {}
end

-- ------------------------------------------------------------------ entrar / sair

SetRoutingBucketPopulationEnabled(R.Bucket, false)
SetRoutingBucketEntityLockdownMode(R.Bucket, 'inactive') -- os carros da garagem são criados pelo client

lib.callback.register('pvp:ruin:enter', function(src)
    local p = PVP.Players[src]
    if not R.Enabled or not p then return fail(T.ServerError) end
    if R.StaffOnly and not Admin.IsMod(src) then return fail(T.NoPermission) end
    if not ready then return fail('A Ruína ainda está a arrancar. Tenta daqui a uns segundos.') end
    if players[src] then return fail('Já estás na Ruína.') end
    if p.status ~= PVP.Status.Available then return fail(T.Busy) end
    if not Utils.Throttle(src, 'ruin:enter', 3000) then return fail(T.TooFast) end
    if not I.Ready(src) then return fail('O teu inventário ainda está a carregar. Tenta daqui a uns segundos.') end
    local st = load(p.identifier, p.name)
    if players[src] or not PVP.Players[src] then return fail(T.ServerError) end -- saiu ou entrou duas vezes durante a leitura
    st.identifier, st.name, st.pid = p.identifier, p.name, p.pid
    st.safe, st.protectUntil, st.combatUntil = R.SafeZones[1].id, 0, 0
    players[src] = st
    p.status = PVP.Status.InMatch -- não entra em filas enquanto está na Ruína
    SetPlayerRoutingBucket(src, R.Bucket)
    Player(src).state:set('ruin', { name = p.name, pid = p.pid }, true) -- nome nos marcadores
    Player(src).state:set('instance', R.Bucket, true) -- só se veem as malas do chão deste mundo
    Party.Push(Party.Get(src))
    crewSeen(st)
    print(('[pvp] ruína: %s entrou'):format(p.name))

    CreateThread(function()
        I.Prepare(src, st.identifier)
        local deadline = GetGameTimer() + 10000
        while players[src] == st and not st.arrived and GetGameTimer() < deadline do Wait(50) end -- o client está a chegar à safe zone
        if players[src] ~= st then return end
        pushSquads()
        I.StartKit(src, st)
        if st.first then notify(src, ('Bem-vindo à Ruína. Tens $%s no banco.'):format(fmt(R.StartBank)), 'success') end
    end)
    local z = R.SafeZones[1]
    return { ok = true, spawn = { x = z.x, y = z.y, z = z.z, h = z.h }, npcs = npcPos,
        staff = Admin.IsMod(src) }
end)

RegisterNetEvent('pvp:ruin:ready', function()
    local st = players[source]
    if st then st.arrived = true end
end)

--- Sai da Ruína (dropped = saiu do jogo). Grava tudo e devolve o jogador ao lobby.
local function leave(src, st, dropped)
    returnVehicles(src, st)
    endDown(src, st)
    if not dropped then
        -- Quem volta ao lobby sai da squad, se lá ficarem outros a jogar.
        local party = Party.Get(src)
        if party and #party.members > 1 then
            for _, m in ipairs(party.members) do
                if m ~= src and players[m] then Party.Do('leave', src, {}) break end
            end
        end
    end
    save(st)
    players[src] = nil
    Player(src).state:set('ruin', nil, true)
    Player(src).state:set('instance', nil, true)
    if not dropped then
        local ped = GetPlayerPed(src)
        if (st.radio or 0) ~= 0 and GetResourceState('pma-voice') == 'started' then exports['pma-voice']:setPlayerRadio(src, 0) end
        I.Close(src)
        I.Disarm(src)
        if ped ~= 0 then RemoveAllPedWeapons(ped, true); SetPedArmour(ped, 0) end
        local p = PVP.Players[src]
        if p then p.status = PVP.Status.Available end
        SetPlayerRoutingBucket(src, Config.Lobby.BucketOffset + src)
        Party.Push(Party.Get(src))
    end
    pushSquads()
end

local function inCombat(st, t)
    return (st.combatUntil or 0) > t or (st.lastAttackerAt ~= nil and st.lastAttackerAt + R.CombatSeconds * 1000 > t)
end

lib.callback.register('pvp:ruin:leave', function(src)
    local st = players[src]
    if not st then return OK end
    if not st.safe and not st.staffHidden then return fail('Só podes voltar ao lobby numa safe zone.') end
    leave(src, st)
    return OK
end)

-- Sair do jogo fora de uma safe zone: o inventário fica numa mala no chão (menos KeepOnQuit), para ninguém fugir de ser
-- revistado. O ox avisa antes de gravar e fechar o inventário dele. Com o servidor a desligar-se ninguém perde nada.
local shuttingDown = false
AddEventHandler('txAdmin:events:serverShuttingDown', function() shuttingDown = true end)
AddEventHandler('ox_inventory:playerLeaving', function(src)
    local st = players[src]
    if not st then return end
    local at = st.dead and st.deathPos or st.lastPos
    if not st.safe and not st.staffHidden and not shuttingDown and at and I.DropAll(src, at) then
        print(('[pvp] ruína: %s saiu do jogo fora de uma safe zone (o inventário ficou numa mala)'):format(st.name))
    end
end)

AddEventHandler('playerDropped', function()
    local src = source
    local st = players[src]
    if st then leave(src, st, true) end
end)

-- ------------------------------------------------------------------ ações do jogador

local function guard(src, key, ms)
    local st = players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:' .. key, ms or 250) then return nil, fail(T.TooFast) end
    return st
end


-- ------------------------------------------------------------------ teleporte

lib.callback.register('pvp:ruin:teleport', function(src, data)
    local st, err = guard(src, 'teleport', 1500)
    if not st then return err end
    if st.dead or st.testDrive or not nearRole(src, 'teleportar', 6.0) then return fail('Estás demasiado longe.') end
    local z = Ruin.ZoneById(type(data) == 'table' and data.id)
    if not z then return fail('Algo de errado aconteceu') end
    return { ok = true, pos = { x = z.x, y = z.y, z = z.z, h = z.h }, label = z.label }
end)

-- ------------------------------------------------------------------ mercado entre jogadores

-- O ecrã é o painel do ox_inventory (client/ruin_market.lua). Só se vendem armas, uma a uma e com o que têm montado.

--- Uma oferta como o ecrã a mostra.
local function listing(o)
    local m = o.metadata or {}
    return { id = o.id, name = o.item:upper(), label = ITEMS[o.item].label, price = o.price, seller = o.sellerName, sold = o.sold,
        durability = tonumber(m.durability), components = type(m.components) == 'table' and m.components or {} }
end

local function marketState(src, st)
    local listings, mine, earnings = {}, {}, 0
    for _, o in pairs(market) do
        if o.seller == st.identifier then
            mine[#mine + 1] = listing(o)
            if o.sold then earnings = earnings + o.price end
        elseif not o.sold then
            listings[#listings + 1] = listing(o)
        end
    end
    table.sort(listings, function(a, b) return a.price < b.price or (a.price == b.price and a.id < b.id) end)
    table.sort(mine, function(a, b) return a.id < b.id end)
    return { listings = listings, mine = mine, earnings = earnings, bank = Ruin.Bank.Get(st.identifier), cash = I.Money(src),
        maxListings = R.MarketMaxOffers, maxPrice = R.MarketMaxPrice }
end

--- Quem tem o mercado aberto vê logo a mudança.
local function marketChanged(except)
    for src in pairs(players) do if src ~= except then TriggerClientEvent('pvp:ruin:market:changed', src) end end
end

lib.callback.register('pvp:ruin:market', function(src)
    local st, err = guard(src, 'market', 150)
    if not st then return err end
    return { ok = true, state = marketState(src, st) }
end)

local MARKET = {}

--- Põe à venda a arma que está no slot, tal como está.
function MARKET.sell(src, st, slot, price)
    local open = 0
    for _, o in pairs(market) do if o.seller == st.identifier and not o.sold then open = open + 1 end end
    if open >= R.MarketMaxOffers then return fail(('Já tens %d ofertas por vender, o máximo.'):format(R.MarketMaxOffers)) end
    slot, price = math.tointeger(tonumber(slot)), math.tointeger(tonumber(price))
    if not price or price < 1 then return fail('Preço inválido') end
    local name
    for _, w in ipairs(I.Weapons(src)) do if w.slot == slot then name = w.name end end
    local it = name and ITEMS[name]
    if not it or not it.maxPrice then return fail('Já não tens essa arma aí.') end
    if price > it.maxPrice then return fail(('O preço máximo de %s é $%s'):format(it.label, fmt(it.maxPrice))) end
    local taken, metadata = I.TakeWeapon(src, name, slot)
    if not taken then return fail('Já não tens essa arma aí.') end
    local id = MySQL.insert.await("INSERT INTO pvp_ruin_market (seller, seller_name, item, qty, price, state, ox, metadata) VALUES (?, ?, ?, 1, ?, 'open', 1, ?)",
        { st.identifier, st.name, name, price, json.encode(metadata or {}) })
    if not id then -- a base de dados falhou: a arma volta
        if players[src] == st then I.Add(src, name, 1, metadata) end
        return fail(T.ServerError)
    end
    market[id] = { id = id, seller = st.identifier, sellerName = st.name, item = name, price = price, sold = false, metadata = metadata }
    return { ok = true, message = 'Item anunciado' }
end

--- Compra com o dinheiro da mão e, no que faltar, com o do banco. O vendedor recolhe-o depois.
function MARKET.buy(src, st, id)
    local o = market[math.tointeger(tonumber(id)) or -1]
    if not o or o.sold then return fail('Essa oferta já não existe') end
    if o.seller == st.identifier then return fail('Não podes comprar o que é teu') end
    if not I.Fits(src, o.item, 1) then return fail('Não tens espaço suficiente') end
    o.sold = true -- já ninguém a compra
    local refund, done = Ruin.Bank.Pay(src, st.identifier, o.price, 'Compra no marketplace')
    if not refund then
        o.sold = false
        return fail('Não tens dinheiro suficiente.')
    end
    if players[src] ~= st or not I.Add(src, o.item, 1, o.metadata) then
        o.sold = false
        refund()
        return fail('Não tens espaço suficiente')
    end
    done()
    MySQL.update("UPDATE pvp_ruin_market SET state = 'sold', buyer = ? WHERE id = ?", { st.identifier, o.id })
    return { ok = true, message = 'Compra realizada' }
end

--- Tira a oferta e devolve a arma.
function MARKET.cancel(src, st, id)
    local o = market[math.tointeger(tonumber(id)) or -1]
    if not o or o.seller ~= st.identifier or o.sold then return fail('Algo de errado aconteceu') end
    market[o.id] = nil
    if not I.Add(src, o.item, 1, o.metadata) then
        market[o.id] = o
        return fail('Não tens espaço suficiente')
    end
    MySQL.update("UPDATE pvp_ruin_market SET state = 'cancelled' WHERE id = ?", { o.id })
    return { ok = true, message = 'Oferta apagada' }
end

--- Passa para o banco o dinheiro de tudo o que se vendeu.
function MARKET.collect(_, st)
    local total, failed = 0, false
    local sold = {}
    for _, o in pairs(market) do if o.seller == st.identifier and o.sold then sold[#sold + 1] = o end end
    for _, o in ipairs(sold) do
        if market[o.id] == o then
            market[o.id] = nil
            if Ruin.Bank.Add(st.identifier, o.price) then
                total = total + o.price
                MySQL.update("UPDATE pvp_ruin_market SET state = 'claimed' WHERE id = ?", { o.id })
            else
                market[o.id], failed = o, true
            end
        end
    end
    if total == 0 then return fail(failed and T.ServerError or 'Não tens dinheiro para recolher.') end
    return { ok = true, message = 'Dinheiro resgatado para o banco' }
end

lib.callback.register('pvp:ruin:market:do', function(src, action, a, b)
    local st, err = guard(src, 'market:do', 400)
    if not st then return err end
    local fn = type(action) == 'string' and MARKET[action]
    if not fn or st.dead or st.testDrive then return fail('Algo de errado aconteceu') end
    if not st.safe then return fail('Não estás em uma safe zone') end
    if st.marketBusy then return fail(T.TooFast) end
    st.marketBusy = true
    local called, res = pcall(fn, src, st, a, b)
    st.marketBusy = nil
    if not called then
        print(('[pvp] ruína: erro no mercado (%s): %s'):format(action, tostring(res)))
        return fail(T.ServerError)
    end
    if res.ok then marketChanged(src) end
    res.state = marketState(src, st)
    return res
end)

-- ------------------------------------------------------------------ squad (menu J)

lib.callback.register('pvp:ruin:squad:info', function(src)
    local st, err = guard(src, 'squad', 150)
    if not st then return err end
    return { ok = true, squad = squadPayload(src) }
end)

--- Convidar para a squad (no menu J, com o ID permanente).
lib.callback.register('pvp:ruin:squad:invite', function(src, data)
    local st, err = guard(src, 'squad:invite', 500)
    if not st then return err end
    data = type(data) == 'table' and data or {}
    local target, _, why = Ruin.Target(data.pid)
    if not target then return fail(why) end
    local party = Party.Get(src)
    if party and #party.members >= R.SquadMax then return fail(('Squad já está com o número máximo de jogadores (%d)'):format(R.SquadMax)) end
    local theirs = Party.Get(target)
    if theirs and theirs ~= party and #theirs.members > 1 then return fail('O jogador já está em um squad!') end
    local res = Party.Do('invite', src, { target = target })
    if res.ok then res.message = 'Convite enviado' end
    return res
end)

lib.callback.register('pvp:ruin:squad:respond', function(src, data)
    local st, err = guard(src, 'squad:respond', 500)
    if not st then return err end
    data = type(data) == 'table' and data or {}
    local party = Party.GetById(math.tointeger(tonumber(data.partyId)) or -1)
    if data.accept == true and party and #party.members >= R.SquadMax then
        return fail(('Squad já está com o número máximo de jogadores (%d)'):format(R.SquadMax))
    end
    local res = Party.Do('respond', src, { partyId = data.partyId, accept = data.accept == true })
    pushSquads()
    return res
end)

for action, partyAction in pairs({ leave = 'leave', kick = 'kick', owner = 'promote' }) do
    lib.callback.register('pvp:ruin:squad:' .. action, function(src, data)
        local st, err = guard(src, 'squad:' .. action, 500)
        if not st then return err end
        data = type(data) == 'table' and data or {}
        local res = Party.Do(partyAction, src, { pid = math.tointeger(tonumber(data.pid)) or -1 })
        pushSquads()
        return res
    end)
end

-- ------------------------------------------------------------------ crew (menu da crew)

lib.callback.register('pvp:ruin:crew', function(src)
    local st, err = guard(src, 'crew', 150)
    if not st then return err end
    return { ok = true, crew = crewPayload(st) }
end)

local creating = {} -- nomes (em minúsculas) de crews que estão a ser gravadas

lib.callback.register('pvp:ruin:crew:create', function(src, data)
    local st, err = guard(src, 'crew:create', 2000)
    if not st then return err end
    if crewOf[st.identifier] then return fail('Já estás numa crew.') end
    local name, why = Ruin.CleanCrewName(type(data) == 'table' and data.name)
    if not name then return fail(why) end
    local key = name:lower()
    for _, c in pairs(crews) do
        if c.name:lower() == key then return fail('Já existe uma crew com esse nome.') end
    end
    if creating[key] then return fail('Já existe uma crew com esse nome.') end
    creating[key] = true
    local ok, id = pcall(MySQL.insert.await, 'INSERT INTO pvp_ruin_crews (`name`) VALUES (?)', { name })
    creating[key] = nil
    id = ok and math.tointeger(tonumber(id))
    if not id then return fail('Já existe uma crew com esse nome.') end -- a base de dados também não deixa repetir (acentos)
    if crewOf[st.identifier] or players[src] ~= st then -- entrou noutra crew ou saiu enquanto se gravava
        MySQL.update('DELETE FROM pvp_ruin_crews WHERE id = ?', { id })
        return fail(T.ServerError)
    end
    local c = { id = id, name = name, members = { [st.identifier] = { pid = st.pid, name = st.name, role = LEADER } } }
    crews[id], crewOf[st.identifier], crewInvites[st.identifier] = c, id, nil
    MySQL.insert([[INSERT INTO pvp_ruin_crew_members (identifier, crew_id, pid, `name`, role) VALUES (?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE crew_id = VALUES(crew_id), pid = VALUES(pid), `name` = VALUES(`name`), role = VALUES(role)]],
        { st.identifier, id, st.pid, st.name, LEADER })
    Ruin.Crew.Register(c)
    print(('[pvp] ruína: %s criou a crew %s'):format(st.name, name))
    return { ok = true, message = ('Criaste a crew %s.'):format(name) }
end)

--- Convidar para a crew (líder e sub-líderes): só quem está na Ruína e ainda não tem crew. O convite vale uns minutos.
lib.callback.register('pvp:ruin:crew:invite', function(src, data)
    local st, err = guard(src, 'crew:invite', 500)
    if not st then return err end
    local c, me = crewMember(st.identifier)
    if not c then return fail('Não estás numa crew.') end
    if me.role < SUBLEADER then return fail('Só o líder e os sub-líderes podem convidar.') end
    if crewSize(c) >= R.CrewMax then return fail(('A crew está cheia (%d membros).'):format(R.CrewMax)) end
    local target, ts, why = Ruin.Target(type(data) == 'table' and data.pid)
    if not target then return fail(why) end
    if target == src then return fail('Não te podes convidar a ti próprio.') end
    if crewOf[ts.identifier] then return fail('Esse jogador já está numa crew.') end
    crewInvites[ts.identifier] = crewInvites[ts.identifier] or {}
    crewInvites[ts.identifier][c.id] = { from = st.name, expires = os.time() + R.CrewInviteMinutes * 60 }
    notify(target, ('%s convidou-te para a crew %s. Aceita no menu da squad (J).'):format(st.name, c.name))
    return { ok = true, message = ('Convite enviado a %s.'):format(ts.name) }
end)

lib.callback.register('pvp:ruin:crew:respond', function(src, data)
    local st, err = guard(src, 'crew:respond', 500)
    if not st then return err end
    data = type(data) == 'table' and data or {}
    local id = math.tointeger(tonumber(data.crewId)) or -1
    local list = crewInvites[st.identifier]
    local inv, c = list and list[id], crews[id]
    if list then list[id] = nil end
    if not inv or not c or inv.expires < os.time() then return fail('O convite expirou ou já não é válido.') end
    if data.accept ~= true then return { ok = true, message = 'Convite recusado', kind = 'info' } end
    if crewOf[st.identifier] then return fail('Já estás numa crew.') end
    if crewSize(c) >= R.CrewMax then return fail(('A crew está cheia (%d membros).'):format(R.CrewMax)) end
    c.members[st.identifier] = { pid = st.pid, name = st.name, role = ROOKIE }
    crewOf[st.identifier], crewInvites[st.identifier] = c.id, nil
    MySQL.insert([[INSERT INTO pvp_ruin_crew_members (identifier, crew_id, pid, `name`, role) VALUES (?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE crew_id = VALUES(crew_id), pid = VALUES(pid), `name` = VALUES(`name`), role = VALUES(role)]],
        { st.identifier, c.id, st.pid, st.name, ROOKIE })
    crewNotify(c, ('%s entrou na crew.'):format(st.name), st.identifier)
    return { ok = true, message = ('Entraste na crew %s.'):format(c.name) }
end)

--- Sair da crew. O líder só sai sozinho (a crew desfaz-se); com mais membros passa primeiro a liderança.
lib.callback.register('pvp:ruin:crew:leave', function(src)
    local st, err = guard(src, 'crew:leave', 500)
    if not st then return err end
    local c, me = crewMember(st.identifier)
    if not c then return fail('Não estás numa crew.') end
    local size = crewSize(c)
    if me.role == LEADER and size > 1 then return fail('Passa a liderança a outro membro antes de saíres da crew.') end
    if size == 1 and not Ruin.Crew.Empty(c) then return fail('Esvazia os stashes da crew antes de a desfazeres.') end
    if crews[c.id] ~= c or c.members[st.identifier] ~= me or crewSize(c) ~= size then return fail(T.TooFast) end -- mudou entretanto
    c.members[st.identifier], crewOf[st.identifier] = nil, nil
    MySQL.update('DELETE FROM pvp_ruin_crew_members WHERE identifier = ?', { st.identifier })
    if size == 1 then
        crews[c.id] = nil
        MySQL.update('DELETE FROM pvp_ruin_crews WHERE id = ?', { c.id })
        print(('[pvp] ruína: a crew %s foi desfeita'):format(c.name))
        return { ok = true, message = ('A crew %s foi desfeita.'):format(c.name), kind = 'info' }
    end
    crewNotify(c, ('%s saiu da crew.'):format(st.name))
    return { ok = true, message = ('Saíste da crew %s.'):format(c.name), kind = 'info' }
end)

--- Expulsar (líder e sub-líderes): só quem tem um cargo abaixo do meu.
lib.callback.register('pvp:ruin:crew:kick', function(src, data)
    local st, err = guard(src, 'crew:kick', 500)
    if not st then return err end
    local c, me = crewMember(st.identifier)
    if not c then return fail('Não estás numa crew.') end
    local identifier, m = crewByPid(c, math.tointeger(tonumber(type(data) == 'table' and data.pid)))
    if not m or identifier == st.identifier then return fail('Esse jogador não está na tua crew.') end
    if me.role < SUBLEADER or m.role >= me.role then return fail('Não podes expulsar esse membro.') end
    c.members[identifier], crewOf[identifier] = nil, nil
    MySQL.update('DELETE FROM pvp_ruin_crew_members WHERE identifier = ?', { identifier })
    for s, o in pairs(players) do
        if o.identifier == identifier then
            notify(s, ('Foste expulso da crew %s.'):format(c.name), 'error')
        end
    end
    crewNotify(c, ('%s foi expulso da crew.'):format(m.name), st.identifier)
    return { ok = true, message = ('%s foi expulso da crew.'):format(m.name), kind = 'info' }
end)

--- Mudar o cargo de quem está abaixo de mim, até ao cargo abaixo do meu.
lib.callback.register('pvp:ruin:crew:rank', function(src, data)
    local st, err = guard(src, 'crew:rank', 500)
    if not st then return err end
    data = type(data) == 'table' and data or {}
    local c, me = crewMember(st.identifier)
    if not c then return fail('Não estás numa crew.') end
    if me.role < SUBLEADER then return fail('O teu cargo na crew não deixa fazer isto.') end
    local role = math.tointeger(tonumber(data.role))
    if not role or role < ROOKIE or role >= me.role then return fail('Cargo inválido.') end
    local identifier, m = crewByPid(c, math.tointeger(tonumber(data.pid)))
    if not m or identifier == st.identifier then return fail('Esse jogador não está na tua crew.') end
    if m.role >= me.role then return fail('O teu cargo na crew não deixa fazer isto.') end
    if m.role == role then return OK end
    m.role = role
    MySQL.update('UPDATE pvp_ruin_crew_members SET role = ? WHERE identifier = ?', { role, identifier })
    crewNotify(c, ('%s passou a ' .. CREW_RANK[role] .. ' da crew.'):format(m.name))
    return OK
end)

--- Passar a liderança (só o líder): o líder antigo fica Sub-Líder.
lib.callback.register('pvp:ruin:crew:owner', function(src, data)
    local st, err = guard(src, 'crew:owner', 500)
    if not st then return err end
    local c, me = crewMember(st.identifier)
    if not c then return fail('Não estás numa crew.') end
    if me.role ~= LEADER then return fail('Só o líder pode passar a liderança.') end
    local identifier, m = crewByPid(c, math.tointeger(tonumber(type(data) == 'table' and data.pid)))
    if not m or identifier == st.identifier then return fail('Esse jogador não está na tua crew.') end
    m.role, me.role = LEADER, SUBLEADER
    MySQL.update('UPDATE pvp_ruin_crew_members SET role = ? WHERE identifier = ?', { LEADER, identifier })
    MySQL.update('UPDATE pvp_ruin_crew_members SET role = ? WHERE identifier = ?', { SUBLEADER, st.identifier })
    crewNotify(c, ('%s é o novo líder da crew.'):format(m.name))
    return OK
end)

-- Ping da squad (Z): vai para os outros membros da squad que estão na Ruína.
RegisterNetEvent('pvp:ruin:marker', function(x, y, z, netId)
    local src = source
    local st = players[src]
    if not st or not Utils.Throttle(src, 'ruin:marker', 700) then return end
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not x or not y or not z then return end
    for _, m in ipairs(squadOf(src)) do
        TriggerClientEvent('pvp:ruin:marker', m.id, x, y, z, math.tointeger(tonumber(netId)) or 0, src, st.name)
    end
end)

--- Mudar o nome da crew (só o líder).
lib.callback.register('pvp:ruin:crew:rename', function(src, data)
    local st, err = guard(src, 'crew:rename', 2000)
    if not st then return err end
    local c, me = crewMember(st.identifier)
    if not c then return fail('Não estás numa crew.') end
    if me.role ~= LEADER then return fail('Só o líder pode mudar o nome da crew.') end
    local name, why = Ruin.CleanCrewName(type(data) == 'table' and data.name)
    if not name then return fail(why) end
    local key = name:lower()
    for _, o in pairs(crews) do
        if o ~= c and o.name:lower() == key then return fail('Já existe uma crew com esse nome.') end
    end
    if creating[key] then return fail('Já existe uma crew com esse nome.') end
    creating[key] = true
    local ok, done = pcall(MySQL.update.await, 'UPDATE pvp_ruin_crews SET `name` = ? WHERE id = ?', { name, c.id })
    creating[key] = nil
    if not ok or not done then return fail('Já existe uma crew com esse nome.') end -- a base de dados também não deixa repetir (acentos)
    c.name = name
    crewNotify(c, ('A crew chama-se agora %s.'):format(name), st.identifier)
    return { ok = true, message = ('A crew chama-se agora %s.'):format(name) }
end)

-- ------------------------------------------------------------------ chat (só na Ruína, tecla T)

--- Texto limpo para o chat: sem as cores do chat do FiveM (^1...), sem caracteres de controlo e com limite. nil se vazio.
function Ruin.CleanChat(text)
    if type(text) ~= 'string' then return nil end
    text = text:gsub('%^%d', ''):gsub('%c', ' '):match('^%s*(.-)%s*$')
    if text == '' then return nil end
    return Utils.Truncate(text, R.Chat.MaxLength)
end
assert(Ruin.CleanChat(' ^1olá\n^7mundo ') == 'olá mundo' and Ruin.CleanChat(' ^2 ') == nil and Ruin.CleanChat(3) == nil)

-- O chat é o recurso chat do FiveM: cada mensagem passa por aqui antes de seguir. Só fala quem está na Ruína (e a consola,
-- com say) e só a recebe quem lá está. No lobby, no veto e nas partidas não há chat.
local function onChat(src, message, ref)
    src = tonumber(src) or 0
    local st = players[src]
    local text = Ruin.CleanChat(message.args[#message.args])
    if not text or (src ~= 0 and (not st or text:sub(1, 1) == '/')) then return ref.cancel() end -- "/" = comando que não existe
    if st and not Utils.Throttle(src, 'ruin:chat', R.Chat.Cooldown) then
        notify(src, T.TooFast, 'error')
        return ref.cancel()
    end
    local name = st and ('%s%s (#%s)'):format(Admin.IsMod(src) and '[STAFF] ' or '', st.name:gsub('%^%d', ''), tostring(st.pid)) or 'Clutch'
    ref.updateMessage({ args = { name, text } })
    local ids = {}
    for id in pairs(players) do ids[#ids + 1] = id end
    ref.setRouting(ids)
end

local function hookChat()
    -- Quem entra e sai do servidor não aparece no chat.
    SetConvar('chat_showJoins', '0')
    SetConvar('chat_showQuits', '0')
    exports.chat:registerMessageHook(onChat)
end
if GetResourceState('chat') == 'started' then hookChat() end
AddEventHandler('onServerResourceStart', function(name) if name == 'chat' then hookChat() end end)

-- ------------------------------------------------------------------ rádio (menu radial)

local radioChecks = {} -- [canal] = true: só entra quem está na Ruína e o pediu aqui

local function setRadio(src, st, channel)
    if (st.radio or 0) == channel or GetResourceState('pma-voice') ~= 'started' then return end
    if channel ~= 0 and not radioChecks[channel] then
        radioChecks[channel] = true
        exports['pma-voice']:addChannelCheck(channel, function(id) return players[id] ~= nil and players[id].radio == channel end)
    end
    st.radio = channel
    exports['pma-voice']:setPlayerRadio(src, channel)
end

lib.callback.register('pvp:ruin:radio', function(src, data)
    local st = players[src]
    if not st then return fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:radio', 500) then return fail(T.TooFast) end
    if GetResourceState('pma-voice') ~= 'started' then return fail(T.VoiceUnavailable) end
    local n = type(data) == 'table' and math.tointeger(tonumber(data.channel))
    if not n or n < 0 or n > R.Radio.Max then return fail('Frequência inválida.') end
    setRadio(src, st, n == 0 and 0 or R.Radio.Base + n)
    return { ok = true, message = n == 0 and 'Rádio desligada.' or ('Rádio na frequência %d.'):format(n) }
end)

-- ------------------------------------------------------------------ dano entre jogadores e mortes

-- Dentro de um veículo não se dispara na Ruína (nem armas do veículo, nem drive-by): só atropelar e bater contam.
local VEHICLE_HITS = { [GetHashKey('WEAPON_RUN_OVER_BY_CAR') & 0xFFFFFFFF] = true, [GetHashKey('WEAPON_RAMMED_BY_CAR') & 0xFFFFFFFF] = true }

local function inVehicle(src)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and GetVehiclePedIsIn(ped, false) ~= 0
end

AddEventHandler('weaponDamageEvent', function(sender, data)
    sender = math.tointeger(tonumber(sender)) or sender
    local st = players[sender]
    if not st or type(data) ~= 'table' then return end
    local weapon = (math.tointeger(tonumber(data.weaponType)) or 0) & 0xFFFFFFFF
    if st.staffHidden or (not VEHICLE_HITS[weapon] and inVehicle(sender)) then
        CancelEvent()
        return
    end
    local netId = math.tointeger(tonumber(data.hitGlobalId or (type(data.hitGlobalIds) == 'table' and data.hitGlobalIds[1])))
    local victim = netId and NetworkGetEntityFromNetworkId(netId)
    if not victim or victim == 0 or not DoesEntityExist(victim) or not IsPedAPlayer(victim) then return end
    local target = NetworkGetEntityOwner(victim)
    local vt = players[target]
    if not vt or target == sender then return end
    if vt.staffHidden or vt.dead then CancelEvent() return end -- quem está no chão já não leva dano
    local t = now()
    -- Safe zones e os 5 s à saída delas: sem dano entre jogadores. Na mesma squad também não.
    if st.safe or vt.safe or (st.protectUntil or 0) > t or (vt.protectUntil or 0) > t or sameSquad(sender, target)
        or (not VEHICLE_HITS[weapon] and Ruin.Zones.WeaponBlocked(GetEntityCoords(GetPlayerPed(sender)), GetEntityCoords(victim), weapon)) then -- zona azul
        CancelEvent()
        return
    end
    st.combatUntil = t + R.CombatSeconds * 1000
    vt.lastAttacker, vt.lastAttackerAt = sender, t
    vt.hits = vt.hits or {}
    vt.hits[sender] = { weapon = weapon, head = data.hitComponent == 20, at = t }
end)

--- Quem matou, e com que tiro: { weapon, head, at } ou nil se não há registo. hits = { [quem acertou] = último tiro dele },
--- gta = quem o GTA diz (ou nil), tank = quem o jogo da vítima diz que lhe deu na cabeça (só vale com um tiro acabado de ver).
local function killerOf(hits, gta, tank, t)
    local h = tank and hits[tank]
    if h and t - h.at < 3000 then return tank, { weapon = h.weapon, head = true, at = h.at } end
    if gta then
        h = hits[gta]
        return gta, h and t - h.at < 10000 and h or nil
    end
    local best
    for id, x in pairs(hits) do
        if t - x.at < 10000 and (not best or x.at > hits[best].at) then best = id end
    end
    return best, best and hits[best]
end

--- Renasce na safe zone mais perto de onde morreu.
local function respawn(src, st)
    endDown(src, st)
    local pos = st.deathPos or GetEntityCoords(GetPlayerPed(src))
    local z = Ruin.RespawnFor(pos.x, pos.y, pos.z)
    st.safe, st.respawnAt = z.id, now()
    TriggerClientEvent('pvp:ruin:respawn', src, { x = z.x, y = z.y, z = z.z, h = z.h })
end

local function died(src, st, ped)
    st.dead, st.diedReport = true, nil
    st.deathId = (st.deathId or 0) + 1
    local deathId = st.deathId
    local pos = GetEntityCoords(ped)
    local killerPed = GetPedSourceOfDeath(ped)
    local killer
    if killerPed ~= 0 and DoesEntityExist(killerPed) and IsPedAPlayer(killerPed) then killer = NetworkGetEntityOwner(killerPed) end
    local shot
    killer, shot = killerOf(st.hits or {}, killer ~= src and killer or nil, st.tankKiller, now())
    local ks = killer and killer ~= src and players[killer] or nil

    st.streak = 0
    local down = not st.safe -- fora de uma safe zone: fica no chão e pode ser revistado
    st.combatUntil, st.lastAttacker, st.lastAttackerAt, st.robOpen = 0, nil, nil, nil
    I.Close(src)
    I.Disarm(src)
    RemoveAllPedWeapons(ped, true)
    Ruin.Bounty.Died(src, st, killer, ks)
    if ks then -- só as mortes entre jogadores contam no perfil
        st.deaths = st.deaths + 1
        ks.kills = ks.kills + 1
        ks.dirty = true
        ks.streak = (ks.streak or 0) + 1
        TriggerClientEvent('pvp:ruin:killReward', killer, ks.streak)
        Ruin.Body.Killed(st, killer, ks, pos, shot and shot.weapon or GetPedCauseOfDeath(ped), shot and shot.head)
        Ruin.Zones.Killed(killer, ks, pos)
        Ruin.Crew.Killed(ks, st)
        Ruin.Bounty.Kill(killer, ks, st)
        Ruin.Doms.Killed(killer, ks, st, pos)
    end
    st.hits, st.tankKiller = nil, nil
    st.dirty = true
    st.deathPos, st.respawnAt = pos, nil
    if down then
        st.down = true
        Player(src).state:set('ruinDown', true, true)
        local seconds = Ruin.Zones.DownSeconds(pos)
        st.downUntil = now() + seconds * 1000
        TriggerClientEvent('pvp:ruin:down', src, seconds)
        SetTimeout(R.DownMaxSeconds * 1000, function()
            if players[src] ~= st or st.deathId ~= deathId or not st.dead or st.respawnAt then return end
            respawn(src, st) -- nunca carregou no E
        end)
        return
    end
    SetTimeout(R.RespawnSeconds * 1000, function()
        if players[src] ~= st or st.deathId ~= deathId or not st.dead then return end -- saiu ou a staff já o reviveu
        respawn(src, st)
    end)
end

-- E para renascer, depois dos DownSeconds no chão.
lib.callback.register('pvp:ruin:respawnNow', function(src)
    local st = players[src]
    if not st or not st.dead or not st.down or st.respawnAt then return { ok = false } end
    if (st.downUntil or 0) > now() then return { ok = false } end
    respawn(src, st)
    return OK
end)

-- Revistar um corpo: barra de RobSeconds no client e o servidor confirma tudo outra vez ao abrir e em cada item que se
-- tira (server/ruin_inv.lua). O inventário aberto é o do próprio morto no ox.
local function robTarget(src, st, target)
    local vt = target and players[target]
    if not vt or target == src or not vt.dead or not vt.down or not vt.deathPos or vt.carriedBy and vt.carriedBy ~= src then return nil end
    if st.dead or st.safe or inVehicle(src) then return nil end
    local a, b = GetEntityCoords(GetPlayerPed(src)), GetEntityCoords(GetPlayerPed(target))
    local ax, ay = a.x - vt.deathPos.x, a.y - vt.deathPos.y
    if #(a - b) > R.RobRange + 1.0 and ax * ax + ay * ay > (R.RobRange + 1.0) ^ 2 then return nil end
    return vt
end

lib.callback.register('pvp:ruin:rob:start', function(src, data)
    local st, err = guard(src, 'rob', 1000)
    if not st then return err end
    local target = math.tointeger(tonumber(type(data) == 'table' and data.target))
    if st.work or st.reviving or st.carrying or not robTarget(src, st, target) then return fail('Não podes revistar este jogador.') end
    if Ruin.Zones.At(players[target].deathPos) == 'blue' then return fail('Na zona azul não se revista nem se carrega ninguém.') end
    st.robbing = { target = target, at = now() }
    return { ok = true, seconds = R.RobSeconds }
end)

lib.callback.register('pvp:ruin:rob:open', function(src, data)
    local st, err = guard(src, 'rob:open', 300)
    if not st then return err end
    local target = math.tointeger(tonumber(type(data) == 'table' and data.target))
    local r = st.robbing
    st.robbing = nil
    local waited = r and now() - r.at or 0
    if not r or r.target ~= target or waited < R.RobSeconds * 1000 - 500 or waited > R.RobSeconds * 1000 + 10000 then
        return fail('Algo de errado aconteceu')
    end
    local vt = robTarget(src, st, target)
    if not vt then return fail('Não podes revistar este jogador.') end
    -- Só um de cada vez: o ox recusa se outro já tiver este inventário aberto.
    st.robOpen = target
    if not I.OpenPlayer(src, target) then
        st.robOpen = nil
        return fail('Outro jogador já está a revistar este corpo.')
    end
    return { ok = true, at = { x = vt.deathPos.x, y = vt.deathPos.y } }
end)

-- O client avisa quando morre: com o aviso, vida 0 também conta como morte (ver o ciclo de baixo).
RegisterNetEvent('pvp:ruin:died', function(tank)
    local st = players[source]
    if st and not st.dead then st.diedReport, st.tankKiller = now(), math.tointeger(tonumber(tank)) end
end)

-- Zonas e mortes lidas no servidor (2x por segundo).
CreateThread(function()
    while true do
        Wait(500)
        local t = now()
        for src, st in pairs(players) do
            local ped = GetPlayerPed(src)
            if ped ~= 0 and DoesEntityExist(ped) then
                local hp = GetEntityHealth(ped)
                -- Morto = vida 100 ou menos. Quem morre pode ficar com 0, mas um ped acabado de criar também lê 0 até
                -- chegar a vida dele: 0 só conta depois de se ver este ped vivo (ou com o aviso do client).
                if ped ~= st.ped then st.ped, st.seenAlive = ped, false end
                if hp > 100 then st.seenAlive = true end
                if not st.dead and hp <= 100 and (hp > 0 or st.seenAlive or (st.diedReport or -1e9) > t - 5000) then
                    died(src, st, ped)
                elseif st.dead and st.respawnAt and t - st.respawnAt > 1000 and hp > 101 then -- 101 = ainda deitado (client/ruin_body.lua)
                    st.dead, st.respawnAt = false, nil
                elseif st.dead and st.respawnAt and t - st.respawnAt > 8000 then
                    respawn(src, st) -- o client não renasceu (perdeu o aviso?): manda outra vez
                elseif st.dead then
                    -- O corpo pode ser carregado: conta onde está agora (atrelado, a posição é a de quem o leva).
                    if st.down and not st.respawnAt then
                        st.deathPos = GetEntityCoords(st.carriedBy and GetPlayerPed(st.carriedBy) or ped)
                    end
                elseif not st.staffHidden then -- a staff em noclip ou spectate não muda de zona
                    local pos = GetEntityCoords(ped)
                    st.lastPos = pos
                    local z = Ruin.SafeZoneAt(pos.x, pos.y, pos.z)
                    local id = z and z.id or nil
                    if id ~= st.safe then
                        if st.safe and not id then st.protectUntil = t + R.ExitInvincible * 1000 end
                        st.safe = id
                    end
                end
            end
        end
    end
end)

-- Gravação e squads.
CreateThread(function()
    while true do
        Wait(5000)
        for _, st in pairs(players) do
            if st.dirty then save(st) end
        end
        pushSquads()
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for src, st in pairs(players) do
        returnVehicles(src, st)
        save(st)
    end
end)

-- ------------------------------------------------------------------ staff

--- /ruina npc <papel> [reset]: o NPC da safe zone onde a staff está passa para a posição dela.
local function setNpc(src, role, reset)
    local st = players[src]
    if not st then return false, 'Não estás na Ruína.' end
    local zone = st.safe
    if not zone then return false, 'Não estás em uma safe zone' end
    if not Ruin.NpcSpot(zone, role or '') then return false, 'Esse NPC não existe nesta safe zone.' end
    npcPos[zone] = npcPos[zone] or {}
    if reset then
        npcPos[zone][role] = nil
    else
        local ped = GetPlayerPed(src)
        local pos = GetEntityCoords(ped)
        local function r2(v) return math.floor(v * 100 + 0.5) / 100 end
        npcPos[zone][role] = { x = r2(pos.x), y = r2(pos.y), z = r2(pos.z - 1.0), h = r2(GetEntityHeading(ped)) }
    end
    SaveResourceFile(GetCurrentResourceName(), NPC_FILE, json.encode(npcPos, { indent = true }), -1)
    for other in pairs(players) do TriggerClientEvent('pvp:ruin:npcs', other, npcPos) end
    return true, (reset and 'NPC %s voltou ao sítio de origem (%s).' or 'NPC %s mudado para aqui (%s).'):format(role, zone)
end

-- Para o menu e os comandos da staff (server/ruin_staff.lua) e para o bot do Discord.
Ruin.Server = {
    players = players, save = save, leave = leave, notify = notify, fmt = fmt, fail = fail, now = now, setNpc = setNpc,
    pushSquads = pushSquads, returnVehicles = returnVehicles, endDown = endDown,
    crews = crews, crewMember = crewMember, CREW_ROLE = { ROOKIE = ROOKIE, MEMBER = MEMBER, SUBLEADER = SUBLEADER, LEADER = LEADER },
    sameSquad = sameSquad, ready = function() return ready end,
    inCombat = inCombat, nearStash = nearStash, nearRole = nearRole, robTarget = robTarget, -- para as regras do inventário (server/ruin_inv.lua)
    npcAt = function(zone, role) return npcPos[zone] and npcPos[zone][role] end, -- posição mudada pela staff, ou nil
}

-- Autoverificação: de quem é a morte
do
    local hits = { [2] = { weapon = 20, head = false, at = 9000 }, [3] = { weapon = 30, head = false, at = 9500 }, [4] = { weapon = 40, head = true, at = 100 } }
    local id, h = killerOf(hits, nil, nil, 12000)
    assert(id == 3 and h.weapon == 30) -- o último que acertou
    id, h = killerOf(hits, 2, nil, 12000)
    assert(id == 2 and h.weapon == 20) -- quem o GTA diz, com a arma dele e não a do último
    id, h = killerOf(hits, nil, 2, 11000)
    assert(id == 2 and h.head) -- anti tank
    id, h = killerOf(hits, 9, 7, 12000)
    assert(id == 9 and h == nil) -- um id inventado não conta; atropelado: sem tiro
    assert(killerOf({}, nil, 5, 100) == nil and killerOf(hits, nil, nil, 30000) == nil)
end
