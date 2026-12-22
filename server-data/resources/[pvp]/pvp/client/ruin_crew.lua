-- Ruína (client): menu da crew (ox_lib) — stashes, roupas e registo. O servidor (server/ruin_crew.lua) decide o que cada
-- cargo pode fazer; os membros e os convites estão na aba Crew do painel J.
local worn = false -- está com uma roupa da crew

local function T(text) return PVP.T(text) end

local function ask(name, data)
    local res = PVP.Localize(lib.callback.await(name, false, data))
    if type(res) == 'table' and res.ok then return res end
    Ruin.Feed(type(res) == 'table' and res.error or Config.Text.ServerError, 'error')
    return nil
end

local function wear(id)
    local res = ask('pvp:ruin:crew:clothes:wear', { id = id })
    if not res or not Ruin.active or Ruin.IsDead() then return end
    Appearance.Apply(PlayerPedId(), res.skin)
    worn = not res.own
end

--- Veste uma roupa que não é a do jogador, até sair da Ruína (/copiarpreset).
function Ruin.WearSkin(skin)
    if not Ruin.active or Ruin.IsDead() then return end
    Appearance.Apply(PlayerPedId(), skin)
    worn = true
end

--- Ao sair da Ruína volta a roupa própria.
function Ruin.CrewStop()
    if not worn then return end
    worn = false
    CreateThread(function()
        local res = lib.callback.await('pvp:ruin:crew:clothes:wear', false, {})
        if type(res) == 'table' and res.ok and not Ruin.active then Appearance.Apply(PlayerPedId(), res.skin) end
    end)
end

local function askName(title, default)
    local input = lib.inputDialog(T(title), { { type = 'input', label = T('Nome'), required = true, min = 1, max = 24, default = default } })
    return input and input[1] or nil
end

local function send(name, data)
    local res = ask(name, data)
    if res then Ruin.Feed(res.message, 'success') end
end

local function run(fn) return function() CreateThread(fn) end end

local function openOutfit(o, manage)
    if not manage then return wear(o.id) end
    lib.registerContext({ id = 'ruin_crew_outfit', title = o.name, menu = 'ruin_crew_clothes', options = {
        { title = T('Vestir'), icon = 'shirt', onSelect = run(function() wear(o.id) end) },
        { title = T('Mudar o nome'), icon = 'pen', onSelect = run(function()
            local name = askName('Mudar o nome', o.name)
            if name then send('pvp:ruin:crew:clothes:rename', { id = o.id, name = name }) end
        end) },
        { title = T('Apagar'), icon = 'trash', onSelect = run(function() send('pvp:ruin:crew:clothes:remove', { id = o.id }) end) },
    } })
    lib.showContext('ruin_crew_outfit')
end

local function openClothes(info)
    local options = { { title = T('A minha roupa'), icon = 'user', onSelect = run(function() wear() end) } }
    for _, o in ipairs(info.clothes) do
        options[#options + 1] = { title = o.name, icon = 'shirt', description = T(o.sex == 1 and 'Feminino' or 'Masculino'),
            onSelect = run(function() openOutfit(o, info.manage) end) }
    end
    if info.manage then
        options[#options + 1] = { title = T('Guardar a roupa que uso no lobby'), icon = 'plus', onSelect = run(function()
            local name = askName('Nova roupa da crew')
            if name then send('pvp:ruin:crew:clothes:add', { name = name }) end
        end) }
    end
    lib.registerContext({ id = 'ruin_crew_clothes', title = T('Roupas da crew'), menu = 'ruin_crew', options = options })
    lib.showContext('ruin_crew_clothes')
end

local function openLog()
    local res = ask('pvp:ruin:crew:log')
    if not res then return end
    local options = {}
    for _, r in ipairs(res.rows) do
        options[#options + 1] = { title = ('%s: %s %dx %s'):format(r.name, T(r.taken and 'tirou' or 'pôs'), r.count, r.item),
            icon = r.taken and 'arrow-up' or 'arrow-down', description = ('%s · %s'):format(T(r.stash), r.at), readOnly = true }
    end
    if #options == 0 then options[1] = { title = T('Ainda ninguém mexeu nos stashes.'), readOnly = true } end
    lib.registerContext({ id = 'ruin_crew_log', title = T('Registo dos stashes'), menu = 'ruin_crew', options = options })
    lib.showContext('ruin_crew_log')
end

function Ruin.OpenCrew(menu)
    local info = ask('pvp:ruin:crew:menu')
    if not info or not Ruin.active then return end
    local options = {}
    for _, s in ipairs(info.stashes) do
        options[#options + 1] = { title = T(s.label), icon = 'box-open', onSelect = function()
            if Ruin.active and not Ruin.IsDead() then exports.ox_inventory:openInventory('stash', s.id) end
        end }
    end
    options[#options + 1] = { title = T('Roupas da crew'), icon = 'shirt', onSelect = run(function() openClothes(info) end) }
    if info.manage then options[#options + 1] = { title = T('Registo dos stashes'), icon = 'list', onSelect = run(openLog) } end
    lib.registerContext({ id = 'ruin_crew', title = info.name, menu = menu, options = options })
    lib.showContext('ruin_crew')
end
