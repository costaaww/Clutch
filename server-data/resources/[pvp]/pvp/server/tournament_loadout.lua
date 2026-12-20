-- Loadout do torneio (sub-aba Loadout da aba Torneio): skins e acessórios das armas do torneio (TournamentRules.Pistol
-- e TournamentRules.Weapons), tudo desbloqueado, sem precisar de nível nem de ter comprado.
-- É separado do loadout normal: não mexe em pvp_attachments, pvp_equipped nem no inventário, e não dá itens.
-- Guardado em pvp_tournament_loadouts (identifier, data JSON; sem FKs). Só se aplica nas partidas do torneio
-- (server/game.lua: acessórios em giveWeapons, skins no state bag pvpSkins durante a partida).
TournamentLoadout = {}
local TL = TournamentLoadout
local T = Config.Text
local TR = TournamentRules

local ORDER = { TR.Pistol }
for _, id in ipairs(TR.Weapons) do ORDER[#ORDER + 1] = id end
local ALLOWED = {}
for _, id in ipairs(ORDER) do ALLOWED[id] = true end

local cache = {} -- [identifier] = { [arma] = { skin = item id | nil, att = { [slot] = id } } }

--- Escolha válida? kind = 'skin' (value = item da loja) ou um slot de acessório (value = id do acessório).
function TL.Valid(weaponId, kind, value)
    if not ALLOWED[weaponId] or type(kind) ~= 'string' or type(value) ~= 'string' then return false end
    if kind == 'skin' then
        local item = Shop.ById[value]
        return item ~= nil and item.weapon == weaponId and item.model ~= nil
    end
    local a = Loadout.ById[weaponId] and Loadout.ById[weaponId][value]
    return a ~= nil and a.slot == kind
end

--- Só o que existe na config (o resto é ignorado: uma skin ou acessório que saiu do catálogo deixa de contar).
function TL.Sanitize(raw)
    local out = {}
    if type(raw) ~= 'table' then return out end
    for weaponId, entry in pairs(raw) do
        if ALLOWED[weaponId] and type(entry) == 'table' then
            local clean = { att = {} }
            if TL.Valid(weaponId, 'skin', entry.skin) then clean.skin = entry.skin end
            for slot, id in pairs(type(entry.att) == 'table' and entry.att or {}) do
                if TL.Valid(weaponId, slot, id) then clean.att[slot] = id end
            end
            out[weaponId] = clean
        end
    end
    return out
end

local function entry(data, weaponId)
    data[weaponId] = data[weaponId] or { att = {} }
    return data[weaponId]
end

--- Loadout do jogador (lê da base de dados na 1.ª vez; depois fica em memória).
local function load(identifier)
    if not identifier then return {} end
    if cache[identifier] then return cache[identifier] end
    local raw = MySQL.scalar.await('SELECT data FROM pvp_tournament_loadouts WHERE identifier = ?', { identifier })
    local ok, decoded = pcall(json.decode, raw or '{}')
    cache[identifier] = TL.Sanitize(ok and decoded or {})
    return cache[identifier]
end

local function save(identifier, data)
    return MySQL.query.await('INSERT INTO pvp_tournament_loadouts (identifier, data) VALUES (?, ?) ON DUPLICATE KEY UPDATE data = VALUES(data)',
        { identifier, json.encode(data) }) ~= nil
end

local function skinsOf(data)
    local out = {}
    for weaponId, e in pairs(data) do if e.skin then out[weaponId] = e.skin end end
    return out
end

--- Hashes dos acessórios do loadout do torneio para uma arma (sem await: usa a cópia em memória de TL.Prepare).
function TL.Components(src, weaponId)
    local p, list = PVP.Players[src], {}
    local data = p and cache[p.identifier]
    local e = data and data[weaponId]
    for _, id in pairs(e and e.att or {}) do
        local a = Loadout.ById[weaponId][id]
        if a then list[#list + 1] = a.hash end
    end
    return list
end

--- Início de uma partida do torneio: carrega o loadout e mostra as skins do torneio (state bag pvpSkins).
--- Chamar dentro de uma thread (lê da base de dados).
function TL.Prepare(src)
    local p = PVP.Players[src]
    if not p then return end
    local data = load(p.identifier)
    local skins = {}
    for weaponId, itemId in pairs(skinsOf(data)) do
        local item = Shop.ById[itemId]
        if item and item.model then skins[weaponId] = item.model end
    end
    Player(src).state:set('pvpSkins', skins, true)
end

--- Fim (ou cancelamento) da partida do torneio: volta às skins normais do jogador.
function TL.Restore(src)
    local p = PVP.Players[src]
    if p and p.equipped then PVP.ShareSkins(src, p.equipped) end
end

AddEventHandler('playerDropped', function()
    local p = PVP.Players[source]
    if p and p.identifier then cache[p.identifier] = nil end
end)

CreateThread(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_tournament_loadouts` (
  `identifier` VARCHAR(64) NOT NULL,
  `data` TEXT NOT NULL,
  `atualizado_em` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`)
)]])
end)

-- Armas do torneio, todas no nível máximo, com todos os acessórios (nível 1 = livres) e todas as skins.
lib.callback.register('pvp:tournament:loadout:get', function(src)
    local p = PVP.Players[src]
    if not p or not p.identifier then return { ok = false, error = T.NotLoaded } end
    local data = load(p.identifier)
    local weapons = {}
    for _, weaponId in ipairs(ORDER) do
        local w = Weapons.ById[weaponId]
        local slots = {}
        for _, s in ipairs(Loadout.Slots) do
            local options = {}
            for _, a in ipairs(Loadout.Weapons[weaponId] or {}) do
                if a.slot == s.id then options[#options + 1] = { id = a.id, label = a.label, level = 1 } end
            end
            if #options > 0 then slots[#slots + 1] = { id = s.id, label = s.label, options = options } end
        end
        local e = data[weaponId]
        weapons[#weapons + 1] = { id = w.id, label = w.label, category = w.category, slots = slots, equipped = e and e.att or {},
            level = Loadout.MaxLevel, xp = Loadout.Levels[Loadout.MaxLevel], from = Loadout.Levels[Loadout.MaxLevel] }
    end
    local skins = {}
    for _, item in ipairs(Shop.List) do
        if ALLOWED[item.weapon] and item.model then
            local copy = { owned = true }
            for k, v in pairs(item) do copy[k] = v end
            copy.price, copy.vip = nil, nil
            skins[#skins + 1] = copy
        end
    end
    return { ok = true, weapons = weapons, maxLevel = Loadout.MaxLevel, skins = skins, equipped = skinsOf(data) }
end)

-- data = { weapon, slot, attachment = id | nil (tira) }
lib.callback.register('pvp:tournament:loadout:attach', function(src, data)
    local p = PVP.Players[src]
    if not p or not p.identifier then return { ok = false, error = T.NotLoaded } end
    if not Utils.Throttle(src, 'tournament:loadout', 100) then return { ok = false, error = T.TooFast } end
    if type(data) ~= 'table' or not ALLOWED[data.weapon] or type(data.slot) ~= 'string' then return { ok = false, error = T.ItemNotFound } end
    if data.attachment ~= nil and not TL.Valid(data.weapon, data.slot, data.attachment) then return { ok = false, error = T.ItemNotFound } end
    local all = load(p.identifier)
    local e = entry(all, data.weapon)
    local before = e.att[data.slot]
    e.att[data.slot] = data.attachment
    if not save(p.identifier, all) then e.att[data.slot] = before return { ok = false, error = T.ServerError } end
    return { ok = true, equipped = e.att }
end)

-- data = { weapon, item = id da skin | nil (de origem) }
lib.callback.register('pvp:tournament:loadout:skin', function(src, data)
    local p = PVP.Players[src]
    if not p or not p.identifier then return { ok = false, error = T.NotLoaded } end
    if not Utils.Throttle(src, 'tournament:loadout', 100) then return { ok = false, error = T.TooFast } end
    if type(data) ~= 'table' or not ALLOWED[data.weapon] then return { ok = false, error = T.ItemNotFound } end
    if data.item ~= nil and not TL.Valid(data.weapon, 'skin', data.item) then return { ok = false, error = T.ItemNotFound } end
    local all = load(p.identifier)
    local e = entry(all, data.weapon)
    local before = e.skin
    e.skin = data.item
    if not save(p.identifier, all) then e.skin = before return { ok = false, error = T.ServerError } end
    return { ok = true, message = data.item and T.Equipped or T.Unequipped, equipped = skinsOf(all) }
end)

-- Autoverificações: só armas do torneio, só skins/acessórios dessa arma.
do
    local rifle = TR.Weapons[1]
    local att = Loadout.Weapons[rifle] and Loadout.Weapons[rifle][1]
    local skin
    for _, item in ipairs(Shop.List) do if item.weapon == rifle and item.model then skin = item.id break end end
    assert(not TL.Valid('combatpdw', 'skin', skin or ''), 'arma fora do torneio')
    if att then
        assert(TL.Valid(rifle, att.slot, att.id) and not TL.Valid(rifle, att.slot == 'sight' and 'grip' or 'sight', att.id))
    end
    if skin then assert(TL.Valid(rifle, 'skin', skin) and not TL.Valid(TR.Pistol, 'skin', skin)) end
    local clean = TL.Sanitize({ [rifle] = { skin = skin, att = att and { [att.slot] = att.id, bogus = 'x' } or {} }, combatpdw = { skin = 'x' } })
    assert(clean.combatpdw == nil and clean[rifle].skin == skin and clean[rifle].att.bogus == nil)
    assert(next(TL.Sanitize('lixo')) == nil)
end
