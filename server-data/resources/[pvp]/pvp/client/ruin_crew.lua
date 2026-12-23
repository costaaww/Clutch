-- Ruína (client): menu da crew, aberto no NPC CREW, no menu da squad e nas caixas dos stashes: criar, convites,
-- membros e cargos, stashes, roupas, estatísticas e registo. O servidor (server/ruin.lua e server/ruin_crew.lua) decide o
-- que cada cargo pode fazer.
local worn = false -- está com uma roupa da crew
local ROOKIE, SUBLEADER, LEADER = -1, 1, 2
local RANK = { [-1] = 'Recruta', [0] = 'Membro', [1] = 'Sub-Líder', [2] = 'Líder' }
local STATUS = { ruin = 'Na Ruína', lobby = 'Lobby', offline = 'Offline' }

local function T(text) return PVP.T(text) end
local M = Ruin.Menu -- ajudas dos menus (client/ruin_squad.lua)
local ask, send, run = M.ask, M.send, M.run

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

local function openOutfit(o, manage)
    if not manage then return wear(o.id) end
    Ruin.RegisterMenu({ id = 'ruin_crew_outfit', title = o.name, menu = 'ruin_crew_clothes', options = {
        { title = T('Vestir'), onSelect = run(function() wear(o.id) end) },
        { title = T('Mudar o nome'), onSelect = run(function()
            local name = askName('Mudar o nome', o.name)
            if name then send('pvp:ruin:crew:clothes:rename', { id = o.id, name = name }) end
        end) },
        { title = T('Apagar'), onSelect = run(function() send('pvp:ruin:crew:clothes:remove', { id = o.id }) end) },
    } })
    Ruin.ShowMenu('ruin_crew_outfit')
end

local function openClothes(info)
    local options = { { title = T('A minha roupa'), onSelect = run(function() wear() end) } }
    for _, o in ipairs(info.clothes) do
        options[#options + 1] = { title = o.name, description = T(o.sex == 1 and 'Feminino' or 'Masculino'),
            arrow = info.manage, onSelect = run(function() openOutfit(o, info.manage) end) }
    end
    if info.manage then
        options[#options + 1] = { title = T('Guardar a roupa que uso no lobby'), onSelect = run(function()
            local name = askName('Nova roupa da crew')
            if name then send('pvp:ruin:crew:clothes:add', { name = name }) end
        end) }
    end
    Ruin.RegisterMenu({ id = 'ruin_crew_clothes', title = T('Roupas da crew'), menu = 'ruin_crew', options = options })
    Ruin.ShowMenu('ruin_crew_clothes')
end

local function openLog()
    local res = ask('pvp:ruin:crew:log')
    if not res then return end
    local options = {}
    for _, r in ipairs(res.rows) do
        options[#options + 1] = { title = ('%s: %s %dx %s'):format(r.name, T(r.taken and 'tirou' or 'pôs'), r.count, r.item), description = ('%s · %s'):format(T(r.stash), r.at), readOnly = true }
    end
    if #options == 0 then options[1] = { title = T('Ainda ninguém mexeu nos stashes.'), readOnly = true } end
    Ruin.RegisterMenu({ id = 'ruin_crew_log', title = T('Registo dos stashes'), menu = 'ruin_crew', options = options })
    Ruin.ShowMenu('ruin_crew_log')
end

local function line(title, value) return { title = T(title), description = tostring(value), readOnly = true } end

local function openStats(info)
    local s = info.stats or {}
    local k, d = s.kills or 0, s.deaths or 0
    Ruin.RegisterMenu({ id = 'ruin_crew_stats', title = T('Estatísticas'), menu = 'ruin_crew', options = {
        line('Kills', k), line('Mortes', d), line('K/D', ('%.2f'):format(k / math.max(1, d))),
        line('Este mês', ('%d / %d'):format(s.monthKills or 0, s.monthDeaths or 0)),
    } })
    Ruin.ShowMenu('ruin_crew_stats')
end

--- Faz o pedido e volta a abrir o menu da crew com o estado novo.
local function act(menu, name, data) if send(name, data) then Ruin.OpenCrew(menu) end end

local function openMember(info, p, menu)
    local options = {}
    if p.role + 1 < info.role then
        options[#options + 1] = { title = T('Subir de cargo'), description = T(RANK[p.role + 1]),
            onSelect = run(function() act(menu, 'pvp:ruin:crew:rank', { pid = p.pid, role = p.role + 1 }) end) }
    end
    if p.role > ROOKIE then
        options[#options + 1] = { title = T('Descer de cargo'), description = T(RANK[p.role - 1]),
            onSelect = run(function() act(menu, 'pvp:ruin:crew:rank', { pid = p.pid, role = p.role - 1 }) end) }
    end
    if info.role == LEADER then
        options[#options + 1] = { title = T('Passar a liderança'), onSelect = run(function()
            if M.sure('Passar a liderança a este membro?') then act(menu, 'pvp:ruin:crew:owner', { pid = p.pid }) end
        end) }
    end
    options[#options + 1] = { title = T('Expulsar'), onSelect = run(function()
        if M.sure('Expulsar este jogador?') then act(menu, 'pvp:ruin:crew:kick', { pid = p.pid }) end
    end) }
    Ruin.RegisterMenu({ id = 'ruin_crew_member', title = p.name, menu = 'ruin_crew_members', options = options })
    Ruin.ShowMenu('ruin_crew_member')
end

local function openMembers(info, menu)
    local options = {}
    for _, p in ipairs(info.players) do
        local manage = info.role >= SUBLEADER and not p.me and p.role < info.role
        options[#options + 1] = { title = ('%s #%s'):format(p.name, p.pid or '?'),
            description = ('%s · %s'):format(T(RANK[p.role] or 'Membro'), T(STATUS[p.status] or 'Offline')), readOnly = not manage, arrow = manage,
            onSelect = manage and run(function() openMember(info, p, menu) end) or nil }
    end
    Ruin.RegisterMenu({ id = 'ruin_crew_members', title = T('Membros da crew'), menu = 'ruin_crew', options = options })
    Ruin.ShowMenu('ruin_crew_members')
end

local function openInvite(info)
    local options = { { title = T('Convidar pelo ID'), onSelect = run(function()
        local pid = M.askId('Convidar jogador')
        if pid then send('pvp:ruin:crew:invite', { pid = pid }) end
    end) } }
    for _, c in ipairs(info.candidates) do
        options[#options + 1] = { title = ('%s #%s'):format(c.name, c.pid),
            onSelect = run(function() send('pvp:ruin:crew:invite', { pid = c.pid }) end) }
    end
    Ruin.RegisterMenu({ id = 'ruin_crew_add', title = T('Convidar jogador'), menu = 'ruin_crew', options = options })
    Ruin.ShowMenu('ruin_crew_add')
end

local function openInvites(info, menu)
    local options = {}
    for _, i in ipairs(info.invites) do
        options[#options + 1] = { title = i.name, description = T('Convite de %s'):format(i.from), arrow = true, onSelect = run(function()
            Ruin.RegisterMenu({ id = 'ruin_crew_invite', title = i.name, menu = 'ruin_crew_invites', options = {
                { title = T('Aceitar'), onSelect = run(function() act(menu, 'pvp:ruin:crew:respond', { crewId = i.crewId, accept = true }) end) },
                { title = T('Recusar'), onSelect = run(function() act(menu, 'pvp:ruin:crew:respond', { crewId = i.crewId, accept = false }) end) },
            } })
            Ruin.ShowMenu('ruin_crew_invite')
        end) }
    end
    Ruin.RegisterMenu({ id = 'ruin_crew_invites', title = T('Convites'), menu = 'ruin_crew', options = options })
    Ruin.ShowMenu('ruin_crew_invites')
end

--- Sem crew: criar uma ou aceitar um convite.
local function openNoCrew(info, menu)
    Ruin.RegisterMenu({ id = 'ruin_crew', title = T('Crew'), menu = menu, options = {
        { title = T('Criar crew'), onSelect = run(function()
            local name = askName('Criar crew')
            if name then act(menu, 'pvp:ruin:crew:create', { name = name }) end
        end) },
        { title = T('Convites'), description = tostring(#info.invites), disabled = #info.invites == 0, arrow = #info.invites > 0,
            onSelect = run(function() openInvites(info, menu) end) },
    } })
    Ruin.ShowMenu('ruin_crew')
end

--- menu: o menu a que se volta (nil quando se abre no NPC CREW).
function Ruin.OpenCrew(menu)
    local res = ask('pvp:ruin:crew')
    local info = res and res.crew
    if not info or not Ruin.active or Ruin.IsDead() then return end
    if not info.name then return openNoCrew(info, menu) end
    local more = ask('pvp:ruin:crew:menu')
    if not more or not Ruin.active or Ruin.IsDead() then return end
    local options = { { title = T('Membros da crew'), description = ('%d/%d'):format(info.members, info.max), arrow = true,
        onSelect = run(function() openMembers(info, menu) end) } }
    if info.role >= SUBLEADER then
        options[#options + 1] = { title = T('Convidar jogador'), arrow = true, onSelect = run(function() openInvite(info) end) }
    end
    for _, s in ipairs(more.stashes) do
        options[#options + 1] = { title = T(s.label), onSelect = function()
            if Ruin.active and not Ruin.IsDead() then exports.ox_inventory:openInventory('stash', s.id) end
        end }
    end
    options[#options + 1] = { title = T('Territórios'), arrow = true, onSelect = run(Ruin.OpenTerritories) }
    options[#options + 1] = { title = T('Roupas da crew'), arrow = true, onSelect = run(function() openClothes(more) end) }
    options[#options + 1] = { title = T('Estatísticas'), arrow = true, onSelect = run(function() openStats(info) end) }
    if more.manage then options[#options + 1] = { title = T('Registo dos stashes'), arrow = true, onSelect = run(openLog) } end
    if info.role == LEADER then
        options[#options + 1] = { title = T('Mudar o nome da crew'), onSelect = run(function()
            local name = askName('Mudar o nome da crew', info.name)
            if name then act(menu, 'pvp:ruin:crew:rename', { name = name }) end
        end) }
    end
    local last = info.members == 1
    options[#options + 1] = { title = T(last and 'Desfazer a crew' or 'Sair da crew'), onSelect = run(function()
        if M.sure(last and 'Desfazer a crew?' or 'Sair da crew?') then send('pvp:ruin:crew:leave') end
    end) }
    Ruin.RegisterMenu({ id = 'ruin_crew', title = info.name, menu = menu, options = options })
    Ruin.ShowMenu('ruin_crew')
end
