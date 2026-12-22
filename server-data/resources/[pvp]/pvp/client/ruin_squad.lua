-- Ruína (client): menu da squad, na tecla J (ou no K, longe de um carro: client/ruin_vehicles.lua). As squads são
-- os grupos do lobby: convidar, aceitar, sair, expulsar e passar a líder. O servidor confirma tudo.
local function T(text) return PVP.T(text) end

local function ask(name, data)
    local res = PVP.Localize(lib.callback.await(name, false, data))
    if type(res) == 'table' and res.ok then return res end
    Ruin.Feed(type(res) == 'table' and res.error or Config.Text.ServerError, 'error')
    return nil
end

--- Pede e mostra a mensagem da resposta. Devolve se correu bem.
local function send(name, data)
    local res = ask(name, data)
    if res and res.message then Ruin.Feed(res.message, res.kind or 'success') end
    return res ~= nil
end

local function run(fn) return fn end -- cada escolha já corre na sua thread (client/ruin_ui.lua)

--- "Tens a certeza?" antes de sair, expulsar ou desfazer.
local function sure(text)
    return Ruin.Confirm(text)
end

--- Pede o ID (#pid) de um jogador.
local function askId(title)
    local input = lib.inputDialog(T(title), { { type = 'number', label = T('ID do jogador'), icon = 'hashtag', required = true, min = 1 } })
    return input and Ruin.active and input[1] or nil
end
Ruin.Menu = { ask = ask, send = send, run = run, sure = sure, askId = askId }

local function openInvites(invites)
    local options = {}
    for _, i in ipairs(invites) do
        options[#options + 1] = { title = T('Squad de %s'):format(i.from), arrow = true, onSelect = run(function()
            Ruin.RegisterMenu({ id = 'ruin_squad_invite', title = T('Squad de %s'):format(i.from), menu = 'ruin_squad', options = {
                { title = T('Aceitar'), onSelect = run(function()
                    if send('pvp:ruin:squad:respond', { partyId = i.partyId, accept = true }) then Ruin.OpenSquad() end
                end) },
                { title = T('Recusar'), onSelect = run(function()
                    if send('pvp:ruin:squad:respond', { partyId = i.partyId, accept = false }) then Ruin.OpenSquad() end
                end) },
            } })
            Ruin.ShowMenu('ruin_squad_invite')
        end) }
    end
    Ruin.RegisterMenu({ id = 'ruin_squad_invites', title = T('Convites'), menu = 'ruin_squad', options = options })
    Ruin.ShowMenu('ruin_squad_invites')
end

local function openInvite(info)
    local options = { { title = T('Convidar pelo ID'), onSelect = run(function()
        local pid = askId('Convidar jogador')
        if pid then send('pvp:ruin:squad:invite', { pid = pid }) end
    end) } }
    for _, c in ipairs(info.candidates) do
        options[#options + 1] = { title = ('%s #%s'):format(c.name, c.pid or '?'),
            onSelect = run(function() send('pvp:ruin:squad:invite', { target = c.id }) end) }
    end
    Ruin.RegisterMenu({ id = 'ruin_squad_add', title = T('Convidar jogador'), menu = 'ruin_squad', options = options })
    Ruin.ShowMenu('ruin_squad_add')
end

local function openMember(p)
    Ruin.RegisterMenu({ id = 'ruin_squad_member', title = p.name, menu = 'ruin_squad_members', options = {
        { title = T('Passar a líder'), onSelect = run(function()
            if send('pvp:ruin:squad:owner', { target = p.id }) then Ruin.OpenSquad() end
        end) },
        { title = T('Expulsar'), onSelect = run(function()
            if sure('Expulsar este jogador?') and send('pvp:ruin:squad:kick', { target = p.id }) then Ruin.OpenSquad() end
        end) },
    } })
    Ruin.ShowMenu('ruin_squad_member')
end

local function openMembers(info)
    local options = {}
    for _, p in ipairs(info.players) do
        local manage = info.leader and not p.me
        options[#options + 1] = { title = ('%s #%s'):format(p.name, p.pid or '?'),
            description = T(p.online and 'Na Ruína' or 'Lobby'), readOnly = not manage, arrow = manage,
            onSelect = manage and run(function() openMember(p) end) or nil }
    end
    Ruin.RegisterMenu({ id = 'ruin_squad_members', title = T('Membros da squad'), menu = 'ruin_squad', options = options })
    Ruin.ShowMenu('ruin_squad_members')
end

local function free() return Ruin.active and not Ruin.IsDead() and not Ruin.Screen() and not Ruin.carsBusy end

function Ruin.OpenSquad()
    if not free() then return end
    local res = ask('pvp:ruin:squad:info')
    local info = res and res.squad
    if not info or not free() then return end
    local together = info.members > 1
    local options = {}
    if together then
        options[#options + 1] = { title = T('Membros da squad'), description = ('%d/%d'):format(info.members, info.max), arrow = true,
            onSelect = run(function() openMembers(info) end) }
    end
    options[#options + 1] = { title = T('Convidar jogador'), arrow = true, onSelect = run(function() openInvite(info) end),
        description = not together and T('Ao aceitarem ficam na tua squad') or nil }
    options[#options + 1] = { title = T('Convites'), description = tostring(#info.invites), disabled = #info.invites == 0,
        arrow = #info.invites > 0, onSelect = run(function() openInvites(info.invites) end) }
    if together then
        options[#options + 1] = { title = T('Sair da squad'), onSelect = run(function()
            if sure('Sair da squad?') then send('pvp:ruin:squad:leave') end
        end) }
    end
    options[#options + 1] = { title = T('Crew'), arrow = true, onSelect = run(function() Ruin.OpenCrew('ruin_squad') end) }
    options[#options + 1] = { title = 'Marketplace', onSelect = run(Ruin.OpenMarket) }
    Ruin.RegisterMenu({ id = 'ruin_squad', title = together and T('Squad de %s'):format(info.owner) or T('Squad'), options = options })
    Ruin.ShowMenu('ruin_squad')
end

RegisterCommand('ruina_squad', function()
    if not Ruin.active or IsPauseMenuActive() then return end
    if Ruin.CurrentMenu() == 'ruin_squad' then return Ruin.HideMenu() end
    CreateThread(Ruin.OpenSquad)
end, false)
RegisterKeyMapping('ruina_squad', 'Ruína: menu da squad', 'keyboard', 'J')
