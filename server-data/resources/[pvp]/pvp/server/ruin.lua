-- Modo Ruína (servidor, autoritário): porte do extinction da LATINOS. Entrar/sair, safe zones, inventário de 40 kg,
-- contentor protegido de 25 kg, stash, atalhos 1–7 (armas e veículos), K para guardar o veículo, malas no chão de quem
-- morre fora de uma safe zone, lojas de armas e carros, teleporte, Farm Zone com zombies, mercado entre jogadores,
-- squads (usam os grupos do lobby), crews (gravadas, até 15, com cargos), perfil e comandos da staff. Ver shared/ruin.lua
-- (Config.Ruin).
-- Os avisos vão para o client como texto e aparecem com as notificações nativas do GTA (nunca na NUI).
local R = Config.Ruin
local T = Config.Text
local ITEMS = Ruin.Items

local players = {}  -- [src] = estado do jogador na Ruína
local bags = {}     -- [id] = { id, items = { [nome] = n }, x, y, z, expires }
local nextBag = 0
local vehicles = {} -- [netId] = { item, owner } veículos tirados dos atalhos (guardam-se com K)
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

local function cleanInv(text)
    local ok, t = pcall(json.decode, text or '{}')
    local inv = {}
    if ok and type(t) == 'table' then
        for name, n in pairs(t) do
            n = math.tointeger(tonumber(n))
            if type(name) == 'string' and ITEMS[name] and n and n > 0 then inv[name] = n end
        end
    end
    return inv
end

local function cleanFast(text)
    local ok, t = pcall(json.decode, text or '[]')
    local out = {}
    for i = 1, R.FastSlots do
        local name = ok and type(t) == 'table' and t[i]
        out[i] = (type(name) == 'string' and ITEMS[name]) and name or ''
    end
    return out
end

local function ensureColumn(tableName, column, ddl)
    local n = MySQL.scalar.await([[SELECT COUNT(*) FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?]], { tableName, column })
    if (tonumber(n) or 0) == 0 then MySQL.query.await(('ALTER TABLE %s ADD COLUMN %s'):format(tableName, ddl)) end
end

CreateThread(function()
    -- pvp_ruin vem da Ruína v2 (mesmas colunas): money = points, bag = inventário, pocket = contentor protegido,
    -- shortcuts = atalhos 1–7. version 2 = linha da v2 (outros itens), que passa a v3 no primeiro load.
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
    ensureColumn('pvp_ruin', 'v2_backup', 'v2_backup LONGTEXT NULL')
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
    -- state: open (à venda), sold (vendida, à espera de o vendedor resgatar), claimed, cancelled.
    ensureColumn('pvp_ruin_market', 'state', "state VARCHAR(10) NOT NULL DEFAULT 'open'")
    ensureColumn('pvp_ruin_market', 'buyer', 'buyer VARCHAR(64) NULL')
    for _, row in ipairs(MySQL.query.await("SELECT * FROM pvp_ruin_market WHERE state IN ('open', 'sold')") or {}) do
        local it = ITEMS[row.item]
        if it and it.maxPrice then -- as ofertas da v2 (outros itens) ficam de fora
            market[row.id] = { id = row.id, seller = row.seller, sellerName = row.seller_name or '?', item = row.item,
                price = math.tointeger(tonumber(row.price)) or 1, sold = row.state == 'sold' }
        end
    end
    -- Crews (aba Crew): o nome não se repete (a comparação ignora maiúsculas) e cada jogador só está numa.
    -- role: 0 Membro, 1 Sub-Líder, 2 Líder.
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
    ready = true
end)

local function load(identifier, name)
    local row = MySQL.single.await('SELECT * FROM pvp_ruin WHERE identifier = ?', { identifier })
    if not row then
        MySQL.insert.await('INSERT INTO pvp_ruin (identifier, money, bag, pocket, stash, shortcuts, `name`, version) VALUES (?, ?, ?, ?, ?, ?, ?, 3)',
            { identifier, R.StartPoints, '{}', '{}', '{}', '[]', name })
        return { points = R.StartPoints, inv = {}, prot = {}, stash = {}, fast = cleanFast(nil), kills = 0, deaths = 0, first = true }
    end
    if (tonumber(row.version) or 2) < 3 then
        -- Linha da Ruína v2 (outros itens): o que tinha fica guardado em v2_backup e começa como na primeira entrada.
        MySQL.update.await('UPDATE pvp_ruin SET v2_backup = ?, money = ?, bag = ?, pocket = ?, stash = ?, shortcuts = ?, version = 3 WHERE identifier = ?', {
            json.encode({ money = row.money, xp = row.xp, bag = row.bag, pocket = row.pocket, stash = row.stash, shortcuts = row.shortcuts }),
            R.StartPoints, '{}', '{}', '{}', '[]', identifier,
        })
        return { points = R.StartPoints, inv = {}, prot = {}, stash = {}, fast = cleanFast(nil),
            kills = tonumber(row.kills) or 0, deaths = tonumber(row.deaths) or 0, first = true }
    end
    return {
        points = math.max(0, math.tointeger(tonumber(row.money)) or 0),
        inv = cleanInv(row.bag), prot = cleanInv(row.pocket), stash = cleanInv(row.stash), fast = cleanFast(row.shortcuts),
        kills = tonumber(row.kills) or 0, deaths = tonumber(row.deaths) or 0,
    }
end

local function save(st)
    st.dirty = false
    local function enc(t) return next(t) and json.encode(t) or '{}' end
    MySQL.update('UPDATE pvp_ruin SET money = ?, bag = ?, pocket = ?, stash = ?, shortcuts = ?, kills = ?, deaths = ?, `name` = ? WHERE identifier = ?',
        { st.points, enc(st.inv), enc(st.prot), enc(st.stash), json.encode(st.fast), st.kills, st.deaths, st.name, st.identifier })
end

-- ------------------------------------------------------------------ inventário

local function add(inv, name, n) inv[name] = (inv[name] or 0) + n end
local function take(inv, name, n)
    local have = inv[name] or 0
    if n < 1 or have < n then return false end
    inv[name] = have > n and have - n or nil
    return true
end
local function fits(inv, max, name, n) return Ruin.Weight(inv) + ITEMS[name].weight * n <= max end

--- { [nome] = n } → lista para a NUI, pela ordem da loja.
local function list(inv)
    local out = {}
    for name, n in pairs(inv) do
        local it = ITEMS[name]
        if it and n > 0 then
            out[#out + 1] = { name = name, label = it.label, count = n, type = it.type, weight = it.weight, order = it.order }
        end
    end
    table.sort(out, function(a, b) return ITEMS[a.name].order < ITEMS[b.name].order end)
    return out
end

--- Atalho cujo item saiu do inventário fica vazio.
local function cleanSlots(st)
    for i = 1, R.FastSlots do
        if st.fast[i] ~= '' and not st.inv[st.fast[i]] then st.fast[i] = '' end
    end
end

local function invPayload(st)
    cleanSlots(st)
    return { inventory = list(st.inv), protected = list(st.prot), fast = st.fast, weight = Ruin.Weight(st.inv),
        maxWeight = R.MaxWeight, protWeight = Ruin.Weight(st.prot), protMax = R.MaxProtected }
end

--- Depois de mexer no inventário: grava, tira da mão as armas que saíram e manda o inventário ao client.
local function changed(src, st)
    st.dirty = true
    local ped = GetPlayerPed(src)
    if ped ~= 0 then
        for name in pairs(st.given) do
            if not st.inv[name] then
                RemoveWeaponFromPed(ped, GetHashKey(name))
                st.given[name] = nil
            end
        end
    end
    TriggerClientEvent('pvp:ruin:inv', src, invPayload(st))
end

-- ------------------------------------------------------------------ malas no chão

local function bagPayload(bag) return { kind = 'bag', id = bag.id, items = list(bag.items) } end

local function sendBags(src)
    local out = {}
    for _, b in pairs(bags) do out[#out + 1] = { id = b.id, x = b.x, y = b.y, z = b.z } end
    TriggerClientEvent('pvp:ruin:bags', src, out)
end

local function dropBag(items, pos)
    nextBag = nextBag + 1
    local bag = { id = nextBag, items = {}, x = pos.x, y = pos.y, z = pos.z, expires = os.time() + R.BagSeconds }
    for name, n in pairs(items) do bag.items[name] = n end
    bags[bag.id] = bag
    for src, st in pairs(players) do
        if not st.farm then TriggerClientEvent('pvp:ruin:bag:add', src, { id = bag.id, x = bag.x, y = bag.y, z = bag.z }) end
    end
end

local function removeBag(bag)
    bags[bag.id] = nil
    for src, st in pairs(players) do
        if st.viewBag == bag.id then st.viewBag = nil end
        TriggerClientEvent('pvp:ruin:bag:remove', src, bag.id)
    end
end

local function nearBag(src, bag, range)
    local pos = GetEntityCoords(GetPlayerPed(src))
    local dx, dy = pos.x - bag.x, pos.y - bag.y
    return dx * dx + dy * dy <= range * range
end

local function nearStash(src, range)
    local pos = GetEntityCoords(GetPlayerPed(src))
    for _, s in ipairs(R.Stashes) do
        local dx, dy, dz = pos.x - s.x, pos.y - s.y, pos.z - s.z
        if dx * dx + dy * dy + dz * dz <= range * range then return true end
    end
    return false
end

-- ------------------------------------------------------------------ veículos

--- Apaga os veículos de src que ainda existem e devolve-os ao inventário (ao sair, ao ir para a Farm Zone...).
local function returnVehicles(src, st)
    for netId, v in pairs(vehicles) do
        if v.owner == src then
            vehicles[netId] = nil
            local veh = NetworkGetEntityFromNetworkId(netId)
            if veh and veh ~= 0 and DoesEntityExist(veh) then
                DeleteEntity(veh)
                add(st.inv, v.item, 1)
                st.dirty = true
            end
        end
    end
    if st.pendingVehicle then
        add(st.inv, st.pendingVehicle.item, 1)
        st.pendingVehicle = nil
        st.dirty = true
    end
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

--- O painel da squad (J): a squad do lobby com quem está na Ruína, os convites e quem se pode convidar.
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
-- O líder e os sub-líderes convidam e expulsam quem tem cargo abaixo do seu; só o líder muda cargos e passa a
-- liderança. A personalização (níveis, baú, nomes dos cargos, país) fica para mais tarde.

local MEMBER, SUBLEADER, LEADER = 0, 1, 2
local CREW_RANK = { [MEMBER] = 'Membro', [SUBLEADER] = 'Sub-Líder', [LEADER] = 'Líder' }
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

--- Aviso do GTA aos membros de c que estão na Ruína (menos ao identifier except).
local function crewNotify(c, text, except)
    for src, identifier in pairs(crewOnline(c)) do
        if identifier ~= except then notify(src, text) end
    end
end

--- Quem da crew está na Ruína e tem a aba Crew aberta volta a pedi-la.
local function crewChanged(c)
    for src in pairs(crewOnline(c)) do TriggerClientEvent('pvp:ruin:crew:changed', src) end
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

--- A aba Crew: a minha crew (nome, o meu cargo, os membros com o estado), quem posso convidar e os convites que recebi.
--- Os membros vão pelo ID permanente (pid), nunca pelo identifier. role = -1: não estou numa crew.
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
    out.name, out.members = c.name, #out.players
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
    crewChanged(c)
end

-- ------------------------------------------------------------------ NPCs (posições mudadas pela staff)

do
    local text = LoadResourceFile(GetCurrentResourceName(), NPC_FILE)
    local ok, t = pcall(json.decode, text or '{}')
    npcPos = (ok and type(t) == 'table') and t or {}
end

-- ------------------------------------------------------------------ entrar / sair

SetRoutingBucketPopulationEnabled(R.Bucket, false)
SetRoutingBucketPopulationEnabled(R.FarmBucket, false)
SetRoutingBucketEntityLockdownMode(R.Bucket, 'inactive') -- os veículos dos atalhos são criados pelo client
SetRoutingBucketEntityLockdownMode(R.FarmBucket, 'inactive')

local function links()
    local tebex = Config.TebexStore
    if type(tebex) ~= 'string' or tebex:find('a-tua-loja', 1, true) then tebex = nil end -- loja ainda por configurar
    return { discord = R.Discord, tebex = tebex }
end

lib.callback.register('pvp:ruin:enter', function(src)
    local p = PVP.Players[src]
    if not R.Enabled or not p then return fail(T.ServerError) end
    if R.StaffOnly and not Admin.IsMod(src) then return fail(T.NoPermission) end
    if not ready then return fail('A Ruína ainda está a arrancar. Tenta daqui a uns segundos.') end
    if players[src] then return fail('Já estás na Ruína.') end
    if p.status ~= PVP.Status.Available then return fail(T.Busy) end
    if not Utils.Throttle(src, 'ruin:enter', 3000) then return fail(T.TooFast) end

    local st = load(p.identifier, p.name)
    if players[src] or not PVP.Players[src] then return fail(T.ServerError) end -- saiu ou entrou duas vezes durante a leitura
    st.identifier, st.name, st.pid = p.identifier, p.name, p.pid
    st.given, st.loots = {}, {}
    st.safe, st.protectUntil, st.combatUntil = R.SafeZones[1].id, 0, 0
    st.dirty = st.first == true
    players[src] = st
    p.status = PVP.Status.InMatch -- não entra em filas enquanto está na Ruína
    SetPlayerRoutingBucket(src, R.Bucket)
    Player(src).state:set('ruin', { name = p.name, pid = p.pid }, true) -- nome nos marcadores e na câmara da morte
    Party.Push(Party.Get(src))
    crewSeen(st)
    print(('[pvp] ruína: %s entrou'):format(p.name))

    CreateThread(function()
        Wait(1500) -- o client já está na safe zone
        if players[src] ~= st then return end
        sendBags(src)
        pushSquads()
        if st.first then notify(src, ('Bem-vindo à Ruína. Tens %s Points para começar.'):format(fmt(R.StartPoints)), 'success') end
    end)
    local z = R.SafeZones[1]
    return { ok = true, spawn = { x = z.x, y = z.y, z = z.z, h = z.h }, inv = invPayload(st), npcs = npcPos, links = links(),
        staff = Admin.IsMod(src) }
end)

--- Sai da Ruína (dropped = saiu do jogo). Grava tudo e devolve o jogador ao lobby.
local function leave(src, st, dropped)
    returnVehicles(src, st)
    if not dropped then
        -- Como na LATINOS: quem volta ao lobby sai da squad, se lá ficarem outros a jogar.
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
    if not dropped then
        local ped = GetPlayerPed(src)
        if ped ~= 0 then RemoveAllPedWeapons(ped, true); SetPedArmour(ped, 0) end
        local p = PVP.Players[src]
        if p then p.status = PVP.Status.Available end
        SetPlayerRoutingBucket(src, Config.Lobby.BucketOffset + src)
        Party.Push(Party.Get(src))
    end
    pushSquads()
    local c = crewMember(st.identifier)
    if c then crewChanged(c) end
end

local function inCombat(st, t)
    return (st.combatUntil or 0) > t or (st.lastAttackerAt ~= nil and st.lastAttackerAt + R.CombatSeconds * 1000 > t)
end

lib.callback.register('pvp:ruin:leave', function(src)
    local st = players[src]
    if not st then return OK end
    if not st.dead and not st.safe and not st.farm and inCombat(st, now()) then return fail('Estás em combat mode.') end
    leave(src, st)
    return OK
end)

AddEventHandler('playerDropped', function()
    local src = source
    local st = players[src]
    if not st then return end
    -- Sair do jogo a meio de um combate fora de uma safe zone: o inventário fica numa mala, como se morresse.
    if not st.dead and not st.safe and not st.farm and inCombat(st, now()) and next(st.inv) and st.lastPos then
        dropBag(st.inv, st.lastPos)
        st.inv = {}
        cleanSlots(st)
        print(('[pvp] ruína: %s saiu do jogo em combate (o inventário ficou numa mala)'):format(st.name))
    end
    leave(src, st, true)
end)

-- ------------------------------------------------------------------ ações do jogador

local function guard(src, key, ms)
    local st = players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:' .. key, ms or 250) then return nil, fail(T.TooFast) end
    return st
end

local function count(data, max)
    local n = math.tointeger(tonumber(type(data) == 'table' and data.count))
    return (n and n > 0) and math.min(n, max or 1000) or 1
end

local function slotOf(v)
    local i = math.tointeger(tonumber(v))
    return (i and i >= 1 and i <= R.FastSlots) and i or nil
end

local function itemOf(data)
    local name = type(data) == 'table' and type(data.item) == 'string' and data.item:lower() or ''
    return ITEMS[name] and name or nil
end

--- Stash ou mala aberta: manda o conteúdo atualizado a quem o está a ver.
local function pushOther(src, st)
    if st.viewStash then TriggerClientEvent('pvp:ruin:other', src, { kind = 'stash', id = 1, items = list(st.stash) }) end
end
local function pushBag(bag)
    for other, o in pairs(players) do
        if o.viewBag == bag.id then TriggerClientEvent('pvp:ruin:other', other, bagPayload(bag)) end
    end
end

-- A NUI manda as jogadas uma a uma (espera pela resposta de cada), por isso o limite é baixo: só trava abusos.
lib.callback.register('pvp:ruin:move', function(src, data)
    local st, err = guard(src, 'move', 25)
    if not st then return err end
    if st.dead or type(data) ~= 'table' then return fail('Algo de errado aconteceu') end
    local action, name, n = data.action, itemOf(data), count(data)

    if action == 'putFast' then
        -- A mesma arma pode estar em vários atalhos; arrastada de outro atalho, sai de lá.
        local slot = slotOf(data.slot)
        if not slot or not name or not st.inv[name] then return fail('Algo de errado aconteceu') end
        local from = slotOf(data.fromSlot)
        if from then st.fast[from] = '' end
        st.fast[slot] = name
        st.dirty = true
        TriggerClientEvent('pvp:ruin:inv', src, invPayload(st))
        return OK
    elseif action == 'takeFast' then
        local from = slotOf(data.fromSlot)
        if from then
            local was = st.fast[from]
            st.fast[from] = ''
            st.dirty = true
            if was ~= '' then TriggerClientEvent('pvp:ruin:unequip', src, was) end -- arma na mão: fica desarmado
        end
        TriggerClientEvent('pvp:ruin:inv', src, invPayload(st))
        return OK
    end

    if not name then return fail('Algo de errado aconteceu') end
    if action == 'putProtected' then
        if inCombat(st, now()) then return fail('Estas em combat mode.') end
        if (st.inv[name] or 0) < n then return fail('Algo de errado aconteceu') end
        if not fits(st.prot, R.MaxProtected, name, n) then return fail('Não tens espaço suficiente') end
        take(st.inv, name, n)
        add(st.prot, name, n)
        local from = slotOf(data.fromSlot)
        if from then st.fast[from] = '' end -- arrastada de um atalho para o contentor protegido: o atalho fica vazio
        changed(src, st)
    elseif action == 'takeProtected' then
        if (st.prot[name] or 0) < n then return fail('Algo de errado aconteceu') end
        if not fits(st.inv, R.MaxWeight, name, n) then return fail('Não tens espaço suficiente') end
        take(st.prot, name, n)
        add(st.inv, name, n)
        changed(src, st)
    elseif action == 'putStash' or action == 'takeStash' then
        if not st.viewStash or not nearStash(src, 4.5) then return fail('Algo de errado aconteceu') end
        if action == 'putStash' then
            if not take(st.inv, name, n) then return fail('Algo de errado aconteceu') end
            add(st.stash, name, n)
        else
            if (st.stash[name] or 0) < n then return fail('Algo de errado aconteceu') end
            if not fits(st.inv, R.MaxWeight, name, n) then return fail('Não tens espaço suficiente') end
            take(st.stash, name, n)
            add(st.inv, name, n)
        end
        changed(src, st)
        pushOther(src, st)
    elseif action == 'takeBag' then
        local bag = bags[math.tointeger(tonumber(data.id)) or -1]
        if not bag or st.viewBag ~= bag.id or st.farm or not nearBag(src, bag, 3.5) then return fail('Algo de errado aconteceu') end
        if (bag.items[name] or 0) < n then return fail('Algo de errado aconteceu') end
        if not fits(st.inv, R.MaxWeight, name, n) then return fail('Não tens espaço suficiente') end
        take(bag.items, name, n)
        add(st.inv, name, n)
        changed(src, st)
        if next(bag.items) then pushBag(bag) else removeBag(bag) end
    else
        return fail('Algo de errado aconteceu')
    end
    return OK
end)

-- Stash (E perto da caixa) e mala no chão (E a 2 m). O servidor confirma a distância.
lib.callback.register('pvp:ruin:stash:open', function(src)
    local st, err = guard(src, 'stash', 400)
    if not st then return err end
    if st.dead or not nearStash(src, 4.0) then return fail('Algo de errado aconteceu') end
    st.viewStash, st.viewBag = true, nil
    return { ok = true, inv = invPayload(st), other = { kind = 'stash', id = 1, items = list(st.stash) } }
end)

lib.callback.register('pvp:ruin:bag:open', function(src, data)
    local st, err = guard(src, 'bag', 400)
    if not st then return err end
    local bag = bags[math.tointeger(tonumber(type(data) == 'table' and data.id)) or -1]
    if st.dead or st.farm or not bag or not nearBag(src, bag, 3.0) then return fail('Algo de errado aconteceu') end
    st.viewBag, st.viewStash = bag.id, false
    return { ok = true, inv = invPayload(st), other = bagPayload(bag) }
end)

lib.callback.register('pvp:ruin:closed', function(src)
    local st = players[src]
    if st then st.viewStash, st.viewBag = false, nil end
    return OK
end)

lib.callback.register('pvp:ruin:inv', function(src)
    local st, err = guard(src, 'inv', 100)
    if not st then return err end
    return { ok = true, inv = invPayload(st) }
end)

-- Atalhos 1–7: arma = tira/põe na mão (999 balas, como na LATINOS); veículo = sai do inventário e o client cria-o.
local function sameHash(a, b) return (a & 0xFFFFFFFF) == (b & 0xFFFFFFFF) end

lib.callback.register('pvp:ruin:slot', function(src, data)
    local st, err = guard(src, 'slot', 200)
    if not st then return err end
    local slot = slotOf(type(data) == 'table' and data.slot)
    local name = slot and st.fast[slot]
    if st.dead or not name or name == '' or not st.inv[name] then return { ok = false } end
    local it = ITEMS[name]
    local ped = GetPlayerPed(src)
    if it.type == 'weapon' then
        local hash = GetHashKey(name)
        if sameHash(GetSelectedPedWeapon(ped), hash) then
            RemoveAllPedWeapons(ped, true)
            st.given = {}
        else
            GiveWeaponToPed(ped, hash, 999, false, true)
            st.given[name] = true
        end
        return OK
    end
    if GetVehiclePedIsIn(ped, false) ~= 0 then return { ok = false } end
    if (st.vehicleCooldown or 0) > now() then return fail('Estás em cooldown') end
    take(st.inv, name, 1)
    st.vehicleCooldown = now() + R.VehicleCooldown * 1000
    local token = ('%d-%d'):format(math.random(100000, 999999), now())
    st.pendingVehicle = { token = token, item = name, at = now() }
    changed(src, st)
    return { ok = true, vehicle = name, token = token }
end)

-- O client criou o veículo: fica registado para se poder guardar com K (por quem o estiver a conduzir).
-- O aviso do client chega muitas vezes antes do próprio veículo (a rede ainda não o passou ao servidor), por isso
-- espera-se até 5 s por ele. Se nunca aparecer, volta ao inventário e o client apaga o dele: nunca ficam dois.
local SPAWN_WAIT = 5000

RegisterNetEvent('pvp:ruin:vehicleSpawned', function(token, netId)
    local src = source
    local st = players[src]
    local pending = st and st.pendingVehicle
    if not pending or pending.token ~= token then return end
    st.pendingVehicle = nil
    netId = math.tointeger(tonumber(netId)) or 0
    st.spawning = netId
    CreateThread(function()
        local veh, deadline = 0, now() + SPAWN_WAIT
        while netId ~= 0 and players[src] == st do
            local e = NetworkGetEntityFromNetworkId(netId)
            if e and e ~= 0 and DoesEntityExist(e) then veh = e break end
            if now() >= deadline then break end
            Wait(100)
        end
        if st.spawning == netId then st.spawning = nil end
        local cur = players[src]
        if cur ~= st then
            -- Saiu da Ruína (ou do jogo) enquanto se esperava: o veículo não fica no mundo e volta ao inventário.
            if veh ~= 0 then DeleteEntity(veh) end
            if cur then
                add(cur.inv, pending.item, 1)
                changed(src, cur)
            else
                add(st.inv, pending.item, 1)
                save(st)
            end
            return
        end
        if veh ~= 0 and GetEntityType(veh) == 2 and sameHash(GetEntityModel(veh), GetHashKey(pending.item)) and not vehicles[netId] then
            vehicles[netId] = { item = pending.item, owner = src }
            return
        end
        if netId ~= 0 then TriggerClientEvent('pvp:ruin:vehicleGone', src, netId) end
        add(st.inv, pending.item, 1) -- não apareceu: volta ao inventário
        changed(src, st)
    end)
end)

lib.callback.register('pvp:ruin:storeVehicle', function(src)
    local st, err = guard(src, 'store', 400)
    if not st then return err end
    local ped = GetPlayerPed(src)
    local veh = GetVehiclePedIsIn(ped, false)
    if st.dead or veh == 0 or GetPedInVehicleSeat(veh, -1) ~= ped then return { ok = false } end
    local netId = NetworkGetNetworkIdFromEntity(veh)
    local v = vehicles[netId]
    if not v and st.spawning == netId then return fail('O veículo ainda está a carregar. Tenta outra vez.') end
    if not v then return fail('Este veículo não pode ser guardado') end
    if #GetEntityVelocity(veh) * 3.6 >= R.StoreMaxSpeed then return fail('Estás a andar demasiado rápido!') end
    if not fits(st.inv, R.MaxWeight, v.item, 1) then return fail('Não tens espaço suficiente') end
    vehicles[netId] = nil
    DeleteEntity(veh)
    add(st.inv, v.item, 1)
    -- Como na LATINOS: guardar dá 5 s de espera antes de tirar outro veículo (se não houver já uma espera maior).
    if (st.vehicleCooldown or 0) < now() then st.vehicleCooldown = now() + R.StoreCooldown * 1000 end
    changed(src, st)
    return OK
end)

-- ------------------------------------------------------------------ lojas (NPCs ARMAS e CARROS)

lib.callback.register('pvp:ruin:shop', function(src, data)
    local st, err = guard(src, 'shop', 300)
    if not st then return err end
    if not st.safe then return fail('Não estás em uma safe zone') end
    local shopType = type(data) == 'table' and data.type == 'vehicles' and 'vehicles' or 'weapons'
    local items = {}
    for _, it in ipairs(Ruin.ShopItems(shopType)) do items[#items + 1] = { name = it.name, label = it.label, price = it.price } end
    return { ok = true, type = shopType, items = items }
end)

local function sellList(st, shopType)
    local kind = shopType == 'vehicles' and 'vehicle' or 'weapon'
    local out = {}
    for _, e in ipairs(list(st.inv)) do
        local it = ITEMS[e.name]
        if it.type == kind and it.price then out[#out + 1] = { name = e.name, label = e.label, price = math.floor(it.price / 2), count = e.count } end
    end
    return out
end

lib.callback.register('pvp:ruin:shop:sellList', function(src, data)
    local st, err = guard(src, 'shop:list', 150)
    if not st then return err end
    return { ok = true, items = sellList(st, type(data) == 'table' and data.type) }
end)

lib.callback.register('pvp:ruin:shop:buy', function(src, data)
    local st, err = guard(src, 'shop:buy', 250)
    if not st then return err end
    if not st.safe then return fail('Não estás em uma safe zone') end
    local name = itemOf(data)
    local it = name and ITEMS[name]
    if not it or not it.price then return fail('Algo de errado aconteceu') end
    local n = count(data, 100)
    local total = it.price * n
    if st.points < total then return fail('Não tens points para isso') end
    if not fits(st.inv, R.MaxWeight, name, n) then return fail('Não tens espaço suficiente') end
    st.points = st.points - total
    add(st.inv, name, n)
    changed(src, st)
    return { ok = true, message = 'Compra feita com sucesso' }
end)

lib.callback.register('pvp:ruin:shop:sell', function(src, data)
    local st, err = guard(src, 'shop:sell', 250)
    if not st then return err end
    if not st.safe then return fail('Não estás em uma safe zone') end
    local name = itemOf(data)
    local it = name and ITEMS[name]
    local n = count(data, 1000)
    if not it or not it.price or not take(st.inv, name, n) then return fail('Algo de errado aconteceu') end
    st.points = st.points + math.floor(it.price / 2) * n
    changed(src, st)
    return { ok = true, message = 'Venda feita com sucesso', items = sellList(st, it.type == 'vehicle' and 'vehicles' or 'weapons') }
end)

-- ------------------------------------------------------------------ teleporte e Farm Zone

lib.callback.register('pvp:ruin:teleport', function(src, data)
    local st, err = guard(src, 'teleport', 1500)
    if not st then return err end
    if st.dead or st.farm or not st.safe then return fail('Não estás em uma safe zone') end
    local z = Ruin.ZoneById(type(data) == 'table' and data.id)
    if not z then return fail('Algo de errado aconteceu') end
    return { ok = true, pos = { x = z.x, y = z.y, z = z.z, h = z.h }, label = z.label }
end)

lib.callback.register('pvp:ruin:farm', function(src, data)
    local st, err = guard(src, 'farm', 1500)
    if not st then return err end
    if st.dead then return fail('Algo de errado aconteceu') end
    if type(data) == 'table' and data.enter == true then
        if st.farm or not st.safe then return fail('Não estás em uma safe zone') end
        returnVehicles(src, st) -- os veículos não passam para a Farm Zone (voltam ao inventário)
        changed(src, st)
        st.farm, st.viewBag = true, nil
        SetPlayerRoutingBucket(src, R.FarmBucket)
        pushSquads()
        return { ok = true, pos = R.Farm }
    end
    if not st.farm then return fail('Algo de errado aconteceu') end
    returnVehicles(src, st)
    changed(src, st)
    st.farm = false
    local z = R.SafeZones[1]
    st.safe = z.id
    SetPlayerRoutingBucket(src, R.Bucket)
    sendBags(src)
    return { ok = true, pos = { x = z.x, y = z.y, z = z.z, h = z.h } }
end)

-- Vasculhar um zombie (os zombies são criados no client, por isso o servidor limita o ritmo).
lib.callback.register('pvp:ruin:loot', function(src)
    local st, err = guard(src, 'loot', 300)
    if not st then return err end
    if not st.farm or st.dead then return { ok = false } end
    local t, recent = os.time(), {}
    for _, at in ipairs(st.loots) do if t - at < 60 then recent[#recent + 1] = at end end
    st.loots = recent
    if #recent >= R.LootPerMinute then return { ok = false } end
    recent[#recent + 1] = t
    if math.random(1, 3) <= 2 then
        local pts = math.random(R.LootPoints[1], R.LootPoints[2])
        st.points = st.points + pts
        st.dirty = true
        notify(src, ('Encontraste %d Points'):format(pts))
    else
        local name = Ruin.LootItem(math.random())
        if fits(st.inv, R.MaxWeight, name, 1) then
            add(st.inv, name, 1)
            changed(src, st)
            notify(src, ('Encontraste 1x %s'):format(ITEMS[name].label))
        end
    end
    return OK
end)

-- ------------------------------------------------------------------ mercado entre jogadores

local function marketRows()
    local counts = {}
    for _, o in pairs(market) do
        if not o.sold then counts[o.item] = (counts[o.item] or 0) + 1 end
    end
    local rows = {}
    for _, it in ipairs(Ruin.MarketList) do
        rows[#rows + 1] = { item = it.name, label = it.label, type = it.type == 'weapon' and 'arma' or 'carro', offers = counts[it.name] or 0 }
    end
    return rows
end

local function myOffers(st)
    local out = {}
    for _, o in pairs(market) do
        if o.seller == st.identifier then
            local it = ITEMS[o.item]
            out[#out + 1] = { offerId = o.id, item = o.item, label = it.label, type = it.type == 'weapon' and 'arma' or 'carro', price = o.price, sold = o.sold }
        end
    end
    table.sort(out, function(a, b) return a.offerId < b.offerId end)
    return out
end

local function offersOf(name)
    local out = {}
    for _, o in pairs(market) do
        if o.item == name and not o.sold then out[#out + 1] = { offerId = o.id, item = o.item, sellerName = o.sellerName, price = o.price } end
    end
    table.sort(out, function(a, b) return a.price < b.price or (a.price == b.price and a.offerId < b.offerId) end)
    return out
end

--- Como o UpdateMercadoForAllPlayer da LATINOS: quem tem o mercado aberto vê logo a mudança.
local function marketChanged()
    for src in pairs(players) do TriggerClientEvent('pvp:ruin:market:changed', src) end
end

lib.callback.register('pvp:ruin:market', function(src)
    local st, err = guard(src, 'market', 150)
    if not st then return err end
    return { ok = true, items = marketRows(), mine = myOffers(st) }
end)

lib.callback.register('pvp:ruin:market:offers', function(src, data)
    local st, err = guard(src, 'market:offers', 100)
    if not st then return err end
    local name = itemOf(data)
    return { ok = true, item = name or '', items = name and offersOf(name) or {} }
end)

lib.callback.register('pvp:ruin:market:publish', function(src, data)
    local st, err = guard(src, 'market:publish', 800)
    if not st then return err end
    if not st.safe then return fail('Não estás em uma safe zone') end
    local name = itemOf(data)
    local it = name and ITEMS[name]
    if not it or not it.maxPrice then return fail('Algo de errado aconteceu') end
    local n = count(data, 25)
    local price = math.tointeger(tonumber(data.price))
    if not price or price < 1 then return fail('Preço inválido') end
    if price > it.maxPrice then return fail(('O preço máximo de %s é %s Points'):format(it.label, fmt(it.maxPrice))) end
    if not take(st.inv, name, n) then return fail('Algo de errado aconteceu') end
    changed(src, st)
    for _ = 1, n do -- uma oferta por unidade, como na LATINOS
        local id = MySQL.insert.await("INSERT INTO pvp_ruin_market (seller, seller_name, item, qty, price, state) VALUES (?, ?, ?, 1, ?, 'open')",
            { st.identifier, st.name, name, price })
        if id then
            market[id] = { id = id, seller = st.identifier, sellerName = st.name, item = name, price = price, sold = false }
        elseif players[src] == st then
            add(st.inv, name, 1) -- a base de dados falhou: o item volta
            changed(src, st)
        end
    end
    marketChanged()
    return { ok = true, message = 'Item anunciado' }
end)

lib.callback.register('pvp:ruin:market:buy', function(src, data)
    local st, err = guard(src, 'market:buy', 400)
    if not st then return err end
    if not st.safe then return fail('Não estás em uma safe zone') end
    local o = market[math.tointeger(tonumber(type(data) == 'table' and data.offerId)) or -1]
    if not o or o.sold then return fail('Essa oferta já não existe') end
    if o.seller == st.identifier then return fail('Não podes comprar o que é teu') end
    if st.points < o.price then return fail('Não tens Points para comprar isso') end
    if not fits(st.inv, R.MaxWeight, o.item, 1) then return fail('Não tens espaço suficiente') end
    o.sold = true -- o vendedor resgata os Points nas "Minhas ofertas"
    st.points = st.points - o.price
    add(st.inv, o.item, 1)
    MySQL.update("UPDATE pvp_ruin_market SET state = 'sold', buyer = ? WHERE id = ?", { st.identifier, o.id })
    changed(src, st)
    marketChanged()
    return { ok = true, message = 'Compra realizada' }
end)

lib.callback.register('pvp:ruin:market:claim', function(src, data)
    local st, err = guard(src, 'market:claim', 300)
    if not st then return err end
    if not st.safe then return fail('Não estás em uma safe zone') end
    local o = market[math.tointeger(tonumber(type(data) == 'table' and data.offerId)) or -1]
    if not o or o.seller ~= st.identifier or not o.sold then return fail('Algo de errado aconteceu') end
    market[o.id] = nil
    st.points = st.points + o.price
    st.dirty = true
    MySQL.update("UPDATE pvp_ruin_market SET state = 'claimed' WHERE id = ?", { o.id })
    marketChanged()
    return { ok = true, message = 'Points resgatados' }
end)

lib.callback.register('pvp:ruin:market:delete', function(src, data)
    local st, err = guard(src, 'market:delete', 300)
    if not st then return err end
    if not st.safe then return fail('Não estás em uma safe zone') end
    local o = market[math.tointeger(tonumber(type(data) == 'table' and data.offerId)) or -1]
    if not o or o.seller ~= st.identifier or o.sold then return fail('Algo de errado aconteceu') end
    if not fits(st.inv, R.MaxWeight, o.item, 1) then return fail('Não tens espaço suficiente') end
    market[o.id] = nil
    add(st.inv, o.item, 1)
    MySQL.update("UPDATE pvp_ruin_market SET state = 'cancelled' WHERE id = ?", { o.id })
    changed(src, st)
    marketChanged()
    return { ok = true, message = 'Oferta apagada', kind = 'error' }
end)

-- ------------------------------------------------------------------ squad (painel J) e perfil

lib.callback.register('pvp:ruin:squad:info', function(src)
    local st, err = guard(src, 'squad', 150)
    if not st then return err end
    return { ok = true, squad = squadPayload(src) }
end)

--- Convidar para a squad (no painel J, com o source da lista ou com o ID permanente).
lib.callback.register('pvp:ruin:squad:invite', function(src, data)
    local st, err = guard(src, 'squad:invite', 500)
    if not st then return err end
    data = type(data) == 'table' and data or {}
    local pid = math.tointeger(tonumber(data.pid))
    local target = pid and PVP.SourceFromPid(pid) or math.tointeger(tonumber(data.target))
    if not target or not PVP.Players[target] then return fail('Nenhum jogador online com esse id') end
    if not players[target] then return fail('Esse jogador não está no mesmo modo que tu') end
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
        local res = Party.Do(partyAction, src, { target = math.tointeger(tonumber(data.target)) })
        pushSquads()
        return res
    end)
end

-- ------------------------------------------------------------------ crew (aba Crew do inventário)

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
    local pid = math.tointeger(tonumber(type(data) == 'table' and data.pid))
    local target = pid and PVP.SourceFromPid(pid)
    local ts = target and players[target]
    if not ts then return fail('Esse jogador não está na Ruína.') end
    if target == src then return fail('Não te podes convidar a ti próprio.') end
    if crewOf[ts.identifier] then return fail('Esse jogador já está numa crew.') end
    crewInvites[ts.identifier] = crewInvites[ts.identifier] or {}
    crewInvites[ts.identifier][c.id] = { from = st.name, expires = os.time() + R.CrewInviteMinutes * 60 }
    notify(target, ('%s convidou-te para a crew %s. Aceita na aba Crew do inventário (TAB).'):format(st.name, c.name))
    TriggerClientEvent('pvp:ruin:crew:changed', target)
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
    c.members[st.identifier] = { pid = st.pid, name = st.name, role = MEMBER }
    crewOf[st.identifier], crewInvites[st.identifier] = c.id, nil
    MySQL.insert([[INSERT INTO pvp_ruin_crew_members (identifier, crew_id, pid, `name`, role) VALUES (?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE crew_id = VALUES(crew_id), pid = VALUES(pid), `name` = VALUES(`name`), role = VALUES(role)]],
        { st.identifier, c.id, st.pid, st.name, MEMBER })
    crewNotify(c, ('%s entrou na crew.'):format(st.name), st.identifier)
    crewChanged(c)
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
    c.members[st.identifier], crewOf[st.identifier] = nil, nil
    MySQL.update('DELETE FROM pvp_ruin_crew_members WHERE identifier = ?', { st.identifier })
    if size == 1 then
        crews[c.id] = nil
        MySQL.update('DELETE FROM pvp_ruin_crews WHERE id = ?', { c.id })
        print(('[pvp] ruína: a crew %s foi desfeita'):format(c.name))
        return { ok = true, message = ('A crew %s foi desfeita.'):format(c.name), kind = 'info' }
    end
    crewNotify(c, ('%s saiu da crew.'):format(st.name))
    crewChanged(c)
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
            TriggerClientEvent('pvp:ruin:crew:changed', s)
        end
    end
    crewNotify(c, ('%s foi expulso da crew.'):format(m.name), st.identifier)
    crewChanged(c)
    return { ok = true, message = ('%s foi expulso da crew.'):format(m.name), kind = 'info' }
end)

--- Mudar o cargo de um membro (só o líder): Membro ou Sub-Líder.
lib.callback.register('pvp:ruin:crew:rank', function(src, data)
    local st, err = guard(src, 'crew:rank', 500)
    if not st then return err end
    data = type(data) == 'table' and data or {}
    local c, me = crewMember(st.identifier)
    if not c then return fail('Não estás numa crew.') end
    if me.role ~= LEADER then return fail('Só o líder pode mudar os cargos.') end
    local role = math.tointeger(tonumber(data.role))
    if role ~= MEMBER and role ~= SUBLEADER then return fail('Cargo inválido.') end
    local identifier, m = crewByPid(c, math.tointeger(tonumber(data.pid)))
    if not m or identifier == st.identifier then return fail('Esse jogador não está na tua crew.') end
    if m.role == role then return OK end
    m.role = role
    MySQL.update('UPDATE pvp_ruin_crew_members SET role = ? WHERE identifier = ?', { role, identifier })
    crewNotify(c, (role == SUBLEADER and '%s passou a Sub-Líder da crew.' or '%s passou a Membro da crew.'):format(m.name))
    crewChanged(c)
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
    crewChanged(c)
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

lib.callback.register('pvp:ruin:profile', function(src)
    local st, err = guard(src, 'profile', 150)
    if not st then return err end
    local kd = st.deaths > 0 and st.kills / st.deaths or st.kills
    return { ok = true, profile = { points = st.points, kills = st.kills, deaths = st.deaths, kd = (('%.2f'):format(kd):gsub('%.?0+$', '')) } }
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

-- Vai para todos os jogadores da Ruína (o mundo e a Farm Zone). No lobby, no veto e nas partidas não há chat.
RegisterNetEvent('pvp:ruin:chat', function(text)
    local src = source
    local st = players[src]
    text = st and Ruin.CleanChat(text)
    if not text then return end
    if not Utils.Throttle(src, 'ruin:chat', R.Chat.Cooldown) then return notify(src, T.TooFast, 'error') end
    local msg = { id = src, pid = st.pid, name = st.name, text = text, staff = Admin.IsMod(src) == true }
    for other in pairs(players) do TriggerClientEvent('pvp:ruin:chat', other, msg) end
    print(('[pvp] ruína chat %s (#%s): %s'):format(st.name, tostring(st.pid), text))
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
    if vt.staffHidden then CancelEvent() return end
    local t = now()
    -- Safe zones, os 5 s à saída delas e a Farm Zone: sem dano entre jogadores. Na mesma squad também não.
    if st.safe or vt.safe or st.farm or vt.farm or (st.protectUntil or 0) > t or (vt.protectUntil or 0) > t or sameSquad(sender, target) then
        CancelEvent()
        return
    end
    st.combatUntil = t + R.CombatSeconds * 1000
    vt.lastAttacker, vt.lastAttackerAt = sender, t
end)

--- Renasce na safe zone de renascer mais perto de onde morreu (MAIN ou PALETO); na Farm Zone, no início dela.
local function respawn(src, st)
    local pos = st.deathPos or GetEntityCoords(GetPlayerPed(src))
    local z = (not st.farm) and Ruin.RespawnFor(pos.x, pos.y) or nil
    local spawn = z and { x = z.x, y = z.y, z = z.z, h = z.h } or R.Farm
    if z then st.safe = z.id end
    st.respawnAt = now()
    TriggerClientEvent('pvp:ruin:respawn', src, spawn)
end

local function died(src, st, ped)
    st.dead, st.diedReport = true, nil
    st.deathId = (st.deathId or 0) + 1
    local deathId = st.deathId
    local pos = GetEntityCoords(ped)
    local killerPed = GetPedSourceOfDeath(ped)
    local killer
    if killerPed ~= 0 and DoesEntityExist(killerPed) and IsPedAPlayer(killerPed) then killer = NetworkGetEntityOwner(killerPed) end
    if (not killer or killer == src) and st.lastAttacker and now() - (st.lastAttackerAt or 0) < 10000 then killer = st.lastAttacker end
    local ks = killer and killer ~= src and players[killer] or nil

    -- Fora de uma safe zone (e da Farm Zone) o inventário fica numa mala no chão. O contentor protegido e o stash ficam.
    if not st.safe and not st.farm and next(st.inv) then
        dropBag(st.inv, pos)
        st.inv = {}
    end
    st.given, st.combatUntil, st.lastAttacker, st.lastAttackerAt, st.viewBag, st.viewStash = {}, 0, nil, nil, nil, false
    RemoveAllPedWeapons(ped, true)
    if ks then -- só as mortes entre jogadores contam no perfil (como na LATINOS)
        st.deaths = st.deaths + 1
        ks.kills = ks.kills + 1
        ks.dirty = true
        TriggerClientEvent('pvp:ruin:killReward', killer)
    end
    changed(src, st)
    st.deathPos, st.respawnAt = pos, nil
    SetTimeout(R.RespawnSeconds * 1000, function()
        if players[src] ~= st or st.deathId ~= deathId or not st.dead then return end -- saiu ou a staff já o reviveu
        respawn(src, st)
    end)
end

-- O client avisa quando morre: com o aviso, vida 0 também conta como morte (ver o ciclo de baixo).
RegisterNetEvent('pvp:ruin:died', function()
    local st = players[source]
    if st and not st.dead then st.diedReport = now() end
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
                elseif st.dead and st.respawnAt and t - st.respawnAt > 1000 and hp > 100 then
                    st.dead, st.respawnAt = false, nil
                elseif st.dead and st.respawnAt and t - st.respawnAt > 8000 then
                    respawn(src, st) -- o client não renasceu (perdeu o aviso?): manda outra vez
                elseif not st.dead and not st.staffHidden then -- a staff em noclip ou spectate não muda de zona
                    local pos = GetEntityCoords(ped)
                    st.lastPos = pos
                    if not st.farm then
                        local z = Ruin.SafeZoneAt(pos.x, pos.y)
                        local id = z and z.id or nil
                        if id ~= st.safe then
                            if st.safe and not id then st.protectUntil = t + R.ExitInvincible * 1000 end
                            st.safe = id
                        end
                    end
                end
            end
            if st.pendingVehicle and t - st.pendingVehicle.at > 15000 then -- o client nunca disse que criou o veículo
                add(st.inv, st.pendingVehicle.item, 1)
                st.pendingVehicle = nil
                changed(src, st)
            end
        end
    end
end)

-- Gravação, malas que expiram, veículos que desapareceram e squads.
CreateThread(function()
    while true do
        Wait(5000)
        for _, st in pairs(players) do
            if st.dirty then save(st) end
        end
        local t = os.time()
        for _, bag in pairs(bags) do
            if bag.expires <= t then removeBag(bag) end
        end
        for netId in pairs(vehicles) do
            local veh = NetworkGetEntityFromNetworkId(netId)
            if not veh or veh == 0 or not DoesEntityExist(veh) then vehicles[netId] = nil end -- destruído ou apagado: perdeu-se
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

--- /ruina npc <papel> [reset]: o NPC da safe zone (ou da Farm Zone) onde a staff está passa para a posição dela.
local function setNpc(src, role, reset)
    local st = players[src]
    if not st then return false, 'Não estás na Ruína.' end
    if not (Ruin.NpcRoles[role or ''] or role == R.FarmNpc.role) then return false, 'Papel desconhecido.' end
    local zone = st.farm and 'farm' or st.safe
    if not zone then return false, 'Tens de estar numa safe zone ou na Farm Zone.' end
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
    players = players, add = add, take = take, fits = fits, changed = changed, save = save, leave = leave,
    notify = notify, fmt = fmt, list = list, fail = fail, now = now, setNpc = setNpc, sendBags = sendBags,
    pushSquads = pushSquads, returnVehicles = returnVehicles,
}
