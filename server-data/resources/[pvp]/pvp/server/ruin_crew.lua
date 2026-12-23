-- Ruína: o que uma crew tem em comum — dois stashes (o geral e o da liderança), roupas, kills e mortes, e o registo do que
-- entra e sai dos stashes. Criar, convidar, expulsar e cargos estão em server/ruin.lua.
local R = Config.Ruin
local S = Ruin.Server
local I = Ruin.Inv
local fail, players = S.fail, S.players
local ROLE = S.CREW_ROLE -- ROOKIE, MEMBER, SUBLEADER, LEADER

Ruin.Crew = {}
local C = Ruin.Crew

-- ------------------------------------------------------------------ stashes

local KIND = {
    { id = 'ruinacrew', label = 'Stash da crew', role = ROLE.MEMBER },
    { id = 'ruinacrewlider', label = 'Stash da liderança', role = ROLE.SUBLEADER },
}
local function stashId(kind, crewId) return ('%s-%d'):format(kind.id, crewId) end

--- Regista os stashes de uma crew no ox (ao arrancar, ao criar a crew e se reiniciarem o ox).
function C.Register(c)
    for _, k in ipairs(KIND) do I.RegisterStash(stashId(k, c.id), k.label) end
end
function C.RegisterAll() for _, c in pairs(S.crews) do C.Register(c) end end

--- Os stashes da crew que este jogador pode abrir: { id, label }.
function C.Stashes(st)
    local c, me = S.crewMember(st.identifier)
    local out = {}
    for _, k in ipairs(KIND) do
        if c and me.role >= k.role then out[#out + 1] = { id = stashId(k, c.id), label = k.label } end
    end
    return out
end

function C.CanStash(st, id)
    for _, s in ipairs(C.Stashes(st)) do if s.id == id then return true end end
    return false
end

--- Os dois stashes estão vazios? (só assim a crew se pode desfazer)
function C.Empty(c)
    for _, k in ipairs(KIND) do if not I.StashEmpty(stashId(k, c.id)) then return false end end
    return true
end

--- Prémio da crew: vai para o stash da liderança. Devolve se coube.
function C.Reward(crewId, item, n) return S.crews[crewId] ~= nil and I.StashAdd(stashId(KIND[2], crewId), item, n) end

--- Rendimento de um território: vai para o stash da crew e fica no registo com o nome do sítio. Devolve se coube.
function C.Income(crewId, n, place)
    if not S.crews[crewId] or not I.StashAdd(stashId(KIND[1], crewId), 'black_money', n) then return false end
    MySQL.insert('INSERT INTO pvp_ruin_crew_log (crew_id, `name`, leader, taken, item, qty) VALUES (?, ?, 0, 0, ?, ?)',
        { crewId, ('Território %s'):format(place), 'black_money', n })
    return true
end

--- Mexeram num stash da crew (server/ruin_inv.lua): fica no registo.
function C.Log(st, id, taken, item, n)
    local c = S.crewMember(st.identifier)
    if not c then return end
    MySQL.insert('INSERT INTO pvp_ruin_crew_log (crew_id, `name`, leader, taken, item, qty) VALUES (?, ?, ?, ?, ?, ?)',
        { c.id, st.name, id:find('^ruinacrewlider') and 1 or 0, taken and 1 or 0, item, n })
end

-- ------------------------------------------------------------------ kills e mortes

local stats = {} -- [crewId] = { kills, deaths, month, mkills, mdeaths }

local function statsOf(crewId)
    local s = stats[crewId] or { kills = 0, deaths = 0, mkills = 0, mdeaths = 0 }
    stats[crewId] = s
    local month = Ruin.Body.Month()
    if s.month ~= month then s.month, s.mkills, s.mdeaths = month, 0, 0 end
    return s
end

--- Para o menu da crew.
function C.Stats(crewId)
    local s = statsOf(crewId)
    return { kills = s.kills, deaths = s.deaths, monthKills = s.mkills, monthDeaths = s.mdeaths }
end

local function count(identifier, field, mfield)
    local c = S.crewMember(identifier)
    if not c then return end
    local s = statsOf(c.id)
    s[field], s[mfield] = s[field] + 1, s[mfield] + 1
    MySQL.update(([[INSERT INTO pvp_ruin_crew_month (crew_id, month, %s) VALUES (?, ?, 1)
        ON DUPLICATE KEY UPDATE %s = %s + 1]]):format(field, field, field), { c.id, s.month })
end

--- ks matou st. Entre membros da mesma crew não conta.
function C.Killed(ks, st)
    local a, b = S.crewMember(ks.identifier), S.crewMember(st.identifier)
    if a and a == b then return end
    count(ks.identifier, 'kills', 'mkills')
    count(st.identifier, 'deaths', 'mdeaths')
end

-- ------------------------------------------------------------------ roupas da crew

local CLOTHES = { 'arms', 'arms_2' } -- os campos de roupa de uma skin (a cara e o cabelo são sempre os de cada um)
for _, k in ipairs({ 'tshirt', 'torso', 'decals', 'pants', 'shoes', 'mask', 'bproof', 'chain', 'bags', 'helmet', 'glasses', 'ears', 'watches', 'bracelets' }) do
    CLOTHES[#CLOTHES + 1] = k .. '_1'
    CLOTHES[#CLOTHES + 1] = k .. '_2'
end

local clothes = {} -- [crewId] = { [id] = { name, sex, skin } }

local function ownSkin(src) return PVP.WithDefaultClothes(PVP.Players[src] and PVP.Players[src].skin) end

--- A roupa que src traz vestida: a dele ou, por cima, a que vestiu na Ruína (st.outfit).
function C.Wearing(src)
    local own, st = ownSkin(src), players[src]
    for k, v in pairs(st and st.outfit or {}) do own[k] = v end
    return own
end

--- Veste a src a roupa de skin (a cara e o cabelo ficam os dele). nil se for do outro sexo.
function C.Dress(src, skin)
    local own, outfit = ownSkin(src), {}
    if (skin.sex or 0) ~= (own.sex or 0) then return nil end
    for _, k in ipairs(CLOTHES) do own[k], outfit[k] = skin[k], skin[k] end
    if players[src] then players[src].outfit = outfit end
    return own
end

local function guard(src, key, role)
    local st = players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:crew:' .. key, 500) then return nil, fail(Config.Text.TooFast) end
    local c, me = S.crewMember(st.identifier)
    if not c then return nil, fail('Não estás numa crew.') end
    if me.role < role then return nil, fail('O teu cargo na crew não deixa fazer isto.') end
    return st, c, me
end

local function cleanName(data)
    local name = Ruin.CleanChat(type(data) == 'table' and data.name)
    if not name or (utf8.len(name) or 99) > 24 or name:find('[~<>]') then return nil end
    return name
end

lib.callback.register('pvp:ruin:crew:menu', function(src)
    local st, c, me = guard(src, 'menu', ROLE.ROOKIE)
    if not st then return c end
    local list = {}
    for id, o in pairs(clothes[c.id] or {}) do list[#list + 1] = { id = id, name = o.name, sex = o.sex } end
    table.sort(list, function(a, b) return a.id < b.id end)
    return { ok = true, name = c.name, stashes = C.Stashes(st), clothes = list, manage = me.role >= ROLE.SUBLEADER }
end)

--- Guarda a roupa que o líder ou sub-líder tem no lobby (a gravada, que é a que ele pode usar).
lib.callback.register('pvp:ruin:crew:clothes:add', function(src, data)
    local st, c = guard(src, 'clothes', ROLE.SUBLEADER)
    if not st then return c end
    local name = cleanName(data)
    if not name then return fail('Nome inválido.') end
    local n = 0
    for _ in pairs(clothes[c.id] or {}) do n = n + 1 end
    if n >= R.CrewClothes then return fail(('A crew já tem %d roupas, o máximo.'):format(R.CrewClothes)) end
    local own, skin = ownSkin(src), {}
    for _, k in ipairs(CLOTHES) do skin[k] = own[k] end
    local id = MySQL.insert.await('INSERT INTO pvp_ruin_crew_clothes (crew_id, `name`, sex, skin) VALUES (?, ?, ?, ?)', { c.id, name, own.sex, json.encode(skin) })
    if not id then return fail(Config.Text.ServerError) end
    clothes[c.id] = clothes[c.id] or {}
    clothes[c.id][id] = { name = name, sex = own.sex, skin = skin }
    return { ok = true, message = 'Roupa guardada para a crew.' }
end)

lib.callback.register('pvp:ruin:crew:clothes:rename', function(src, data)
    local st, c = guard(src, 'clothes', ROLE.SUBLEADER)
    if not st then return c end
    local name, id = cleanName(data), math.tointeger(tonumber(type(data) == 'table' and data.id))
    if not name then return fail('Nome inválido.') end
    local o = clothes[c.id] and clothes[c.id][id or -1]
    if not o then return fail('Essa roupa já não existe.') end
    o.name = name
    MySQL.update('UPDATE pvp_ruin_crew_clothes SET `name` = ? WHERE id = ? AND crew_id = ?', { name, id, c.id })
    return { ok = true, message = 'Nome mudado.' }
end)

lib.callback.register('pvp:ruin:crew:clothes:remove', function(src, data)
    local st, c = guard(src, 'clothes', ROLE.SUBLEADER)
    if not st then return c end
    local id = math.tointeger(tonumber(type(data) == 'table' and data.id)) or -1
    if not clothes[c.id] or not clothes[c.id][id] then return fail('Essa roupa já não existe.') end
    clothes[c.id][id] = nil
    MySQL.update('UPDATE pvp_ruin_crew_clothes SET removed = 1 WHERE id = ? AND crew_id = ?', { id, c.id })
    return { ok = true, message = 'Roupa apagada.' }
end)

--- Vestir uma roupa da crew, ou a própria (sem id). Só muda na Ruína: a roupa gravada no lobby fica igual.
lib.callback.register('pvp:ruin:crew:clothes:wear', function(src, data)
    local id = math.tointeger(tonumber(type(data) == 'table' and data.id))
    local own = ownSkin(src)
    if not id then
        if not Utils.Throttle(src, 'ruin:crew:own', 500) then return fail(Config.Text.TooFast) end
        if players[src] then players[src].outfit = nil end
        return { ok = true, skin = own, own = true }
    end
    local st, c = guard(src, 'clothes', ROLE.ROOKIE)
    if not st then return c end
    local o = clothes[c.id] and clothes[c.id][id]
    if not o then return fail('Essa roupa já não existe.') end
    if o.sex ~= own.sex then return fail('Esta roupa é para o outro sexo.') end
    local skin = { sex = o.sex }
    for _, k in ipairs(CLOTHES) do skin[k] = o.skin[k] end
    return { ok = true, skin = C.Dress(src, skin) }
end)

--- As últimas mexidas nos stashes (líder e sub-líderes).
lib.callback.register('pvp:ruin:crew:log', function(src)
    local st, c = guard(src, 'log', ROLE.SUBLEADER)
    if not st then return c end
    local rows = MySQL.query.await([[SELECT `name`, leader, taken, item, qty, DATE_FORMAT(created_at, '%d/%m %H:%i') AS at
        FROM pvp_ruin_crew_log WHERE crew_id = ? ORDER BY id DESC LIMIT 40]], { c.id }) or {}
    local out = {}
    local function yes(v) return v == 1 or v == true end
    for _, r in ipairs(rows) do
        local it = Ruin.Items[tostring(r.item)]
        out[#out + 1] = { name = r.name, at = r.at, count = r.qty, taken = yes(r.taken), item = it and it.label or r.item == 'black_money' and 'Dinheiro sujo' or r.item,
            stash = KIND[yes(r.leader) and 2 or 1].label }
    end
    return { ok = true, rows = out }
end)

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_crew_month (
        crew_id INT NOT NULL, month INT NOT NULL, kills INT NOT NULL DEFAULT 0, deaths INT NOT NULL DEFAULT 0,
        PRIMARY KEY (crew_id, month)
    )]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_crew_clothes (
        id INT NOT NULL AUTO_INCREMENT PRIMARY KEY, crew_id INT NOT NULL, `name` VARCHAR(64) NOT NULL,
        sex TINYINT NOT NULL DEFAULT 0, skin TEXT NOT NULL, removed TINYINT NOT NULL DEFAULT 0,
        KEY idx_ruin_crew_clothes (crew_id)
    )]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_crew_log (
        id INT NOT NULL AUTO_INCREMENT PRIMARY KEY, crew_id INT NOT NULL, `name` VARCHAR(64) NOT NULL,
        leader TINYINT NOT NULL, taken TINYINT NOT NULL, item VARCHAR(64) NOT NULL, qty INT NOT NULL,
        created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        KEY idx_ruin_crew_log (crew_id, id)
    )]])
    local month = Ruin.Body.Month()
    local function n(v) return math.floor(tonumber(v) or 0) end
    for _, r in ipairs(MySQL.query.await([[SELECT crew_id, SUM(kills) AS kills, SUM(deaths) AS deaths,
        SUM(IF(month = ?, kills, 0)) AS mkills, SUM(IF(month = ?, deaths, 0)) AS mdeaths FROM pvp_ruin_crew_month GROUP BY crew_id]], { month, month }) or {}) do
        stats[r.crew_id] = { kills = n(r.kills), deaths = n(r.deaths), month = month, mkills = n(r.mkills), mdeaths = n(r.mdeaths) }
    end
    for _, r in ipairs(MySQL.query.await('SELECT id, crew_id, `name`, sex, skin FROM pvp_ruin_crew_clothes WHERE removed = 0') or {}) do
        local ok, skin = pcall(json.decode, r.skin)
        if ok and type(skin) == 'table' then
            clothes[r.crew_id] = clothes[r.crew_id] or {}
            clothes[r.crew_id][r.id] = { name = r.name, sex = n(r.sex), skin = skin }
        end
    end
end)
