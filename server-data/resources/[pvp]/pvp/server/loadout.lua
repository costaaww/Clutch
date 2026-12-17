-- Loadout: XP por arma (das kills validadas em server/game.lua) e acessórios que o nível da arma desbloqueia.
local T = Config.Text

--- XP e nível de uma arma: { xp, level, from (XP do nível atual), to (XP do seguinte; nil no máximo) }.
local function progress(xp)
    local level = Loadout.Level(xp)
    return { xp = xp, level = level, from = Loadout.Levels[level], to = Loadout.Levels[level + 1] }
end

--- Kill validada com a arma weaponId. Grava o XP e avisa quando a arma sobe de nível.
function PVP.GrantWeaponXp(src, weaponId, headshot)
    local p = PVP.Players[src]
    if not p or not p.weaponXp or not Weapons.ById[weaponId] then return end
    local amount = Loadout.XpKill + (headshot and Loadout.XpHeadshot or 0)
    if Progression.IsPremium(p) then amount = math.floor(amount * Config.BattlePass.PremiumWeaponXp) end
    local before = p.weaponXp[weaponId] or 0
    p.weaponXp[weaponId] = before + amount
    DB.AddWeaponXp(p.identifier, weaponId, amount)
    local level = Loadout.Level(before + amount)
    if level > Loadout.Level(before) then
        PVP.Notify(src, 'success', T.WeaponLevelUp:format(Weapons.ById[weaponId].label, level))
    end
end

--- Hashes dos acessórios equipados numa arma (para GiveWeaponComponentToPed). Volta a confirmar o nível.
function PVP.WeaponComponents(src, weaponId)
    local p, list = PVP.Players[src], {}
    if not p or not p.attachments or not p.attachments[weaponId] then return list end
    local level = Loadout.Level(p.weaponXp[weaponId] or 0)
    for _, id in pairs(p.attachments[weaponId]) do
        local a = Loadout.ById[weaponId][id]
        if a and a.level <= level then list[#list + 1] = a.hash end
    end
    return list
end

-- Todas as armas com o progresso do jogador, os acessórios (por slot) e os equipados.
lib.callback.register('pvp:loadout:get', function(src)
    local p = PVP.Players[src]
    if not p or not p.weaponXp then return { ok = false, error = T.NotLoaded } end
    local weapons = {}
    for _, w in ipairs(Weapons.List) do
        local slots = {}
        for _, s in ipairs(Loadout.Slots) do
            local options = {}
            for _, a in ipairs(Loadout.Weapons[w.id] or {}) do
                if a.slot == s.id then options[#options + 1] = { id = a.id, label = a.label, level = a.level } end
            end
            if #options > 0 then slots[#slots + 1] = { id = s.id, label = s.label, options = options } end
        end
        local entry = progress(p.weaponXp[w.id] or 0)
        entry.id, entry.label, entry.category, entry.slots = w.id, w.label, w.category, slots
        entry.equipped = p.attachments[w.id] or {}
        entry.stats = p.weaponStats and p.weaponStats[w.id] or { kills = 0, headshots = 0, hits = 0 }
        weapons[#weapons + 1] = entry
    end
    return { ok = true, weapons = weapons, maxLevel = Loadout.MaxLevel }
end)

-- data = { weapon = 'combatpdw', slot = 'sight', attachment = 'scope' | nil (tira) }
lib.callback.register('pvp:loadout:attach', function(src, data)
    local p = PVP.Players[src]
    if not p or not p.weaponXp then return { ok = false, error = T.NotLoaded } end
    if not Utils.Throttle(src, 'loadout:attach', 100) then return { ok = false, error = T.TooFast } end
    if type(data) ~= 'table' or not Weapons.ById[data.weapon] or type(data.slot) ~= 'string' then return { ok = false, error = T.ItemNotFound } end

    local id = data.attachment
    if id ~= nil then
        local a = Loadout.ById[data.weapon][id]
        if not a or a.slot ~= data.slot then return { ok = false, error = T.ItemNotFound } end
        if a.level > Loadout.Level(p.weaponXp[data.weapon] or 0) then return { ok = false, error = T.AttachmentLocked:format(a.level) } end
    end

    if not DB.SetAttachment(p.identifier, data.weapon, data.slot, id) then return { ok = false, error = T.ServerError } end
    p.attachments[data.weapon] = p.attachments[data.weapon] or {}
    p.attachments[data.weapon][data.slot] = id
    return { ok = true, equipped = p.attachments[data.weapon] }
end)

-- Autoverificação: o nível bloqueia acessórios e o XP soma.
do
    local saved = PVP.Players
    PVP.Players = { [1] = { identifier = 'x', weaponXp = { combatpdw = 650 }, attachments = { combatpdw = { sight = 'scope', grip = 'grip' } } } }
    local list = PVP.WeaponComponents(1, 'combatpdw') -- nível 2 (650 XP): a mira (nível 3) e o punho (nível 5) ainda não contam
    assert(#list == 0)
    PVP.Players[1].weaponXp.combatpdw = 1200 -- nível 4: a mira conta, o punho não
    list = PVP.WeaponComponents(1, 'combatpdw')
    assert(#list == 1 and list[1] == Loadout.ById.combatpdw.scope.hash)
    PVP.Players = saved
end

-- Só consola ou admins (ace "command.pvp_setweaponlevel"). Uso: pvp_setweaponlevel <ID fixo do jogador> <arma | all> <nível>
-- Ex.: pvp_setweaponlevel 3 combatpdw 10   ·   pvp_setweaponlevel 3 all 5
RegisterCommand('pvp_setweaponlevel', function(source, args)
    local function reply(text)
        if source == 0 then print(text) else PVP.Notify(source, 'info', text) end
    end
    local target, which, level = PVP.SourceFromPid(tonumber(args[1])), args[2], math.tointeger(tonumber(args[3]))
    if not target or not which or not level then return reply('Uso: pvp_setweaponlevel <ID fixo> <arma | all> <nível 1-' .. Loadout.MaxLevel .. '>') end
    if level < 1 or level > Loadout.MaxLevel then return reply(('Nível inválido (1 a %d).'):format(Loadout.MaxLevel)) end
    local p = PVP.Players[target]
    if not p or not p.weaponXp then return reply(T.PlayerNotFound) end

    local weapons = {}
    if which == 'all' then
        for _, w in ipairs(Weapons.List) do weapons[#weapons + 1] = w end
    elseif Weapons.ById[which] then
        weapons[1] = Weapons.ById[which]
    else
        local ids = {}
        for _, w in ipairs(Weapons.List) do ids[#ids + 1] = w.id end
        return reply('Arma desconhecida. Armas: ' .. table.concat(ids, ', '))
    end

    local xp = Loadout.Levels[level]
    for _, w in ipairs(weapons) do
        if not DB.SetWeaponXp(p.identifier, w.id, xp) then return reply('Falhou a gravar na base de dados.') end
        p.weaponXp[w.id] = xp
    end
    PVP.Notify(target, 'success', T.WeaponLevelSet:format(level))
    reply(('%s: %d arma(s) no nível %d.'):format(p.name, #weapons, level))
end, true)
