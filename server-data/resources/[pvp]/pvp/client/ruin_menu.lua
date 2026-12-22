-- Ruína (client): menu rápido (F1), menu radial (Z) e os comandos /daily, /stats, /top, /fps e /copiarpreset. O servidor está em
-- server/ruin_rewards.lua e server/ruin_social.lua.
local function T(text) return PVP.T(text) end

local function ask(name, data)
    local res = PVP.Localize(lib.callback.await(name, false, data))
    if type(res) == 'table' and res.ok then return res end
    Ruin.Feed(type(res) == 'table' and res.error or Config.Text.ServerError, 'error')
    return nil
end

--- Só na Ruína, vivo e sem outro ecrã aberto.
local function free() return Ruin.active and not Ruin.IsDead() and not Ruin.Screen() and not Ruin.carsBusy end

local function kd(s) return ('%.2f'):format(s.deaths > 0 and s.kills / s.deaths or s.kills) end

-- ------------------------------------------------------------------ prémio diário

local function openDaily()
    if not free() then return end
    local res = ask('pvp:ruin:daily')
    if not res then return end
    local options = {}
    local function row(i)
        local d = res.days[i]
        local open = i == res.day and not res.claimed
        local state = i < res.day and 'Já passou' or i > res.day and 'Ainda não chegou' or res.claimed and 'Recebido' or 'Carrega para receber'
        options[#options + 1] = {
            title = ('%s %d: %s'):format(T('Dia'), i, d.money and ('$' .. Ruin.Fmt(d.count)) or ('%dx %s'):format(d.count, d.label)),
            description = T(state), disabled = not open,
            onSelect = open and function()
                CreateThread(function()
                    local got = ask('pvp:ruin:daily:claim')
                    if got then Ruin.Feed(got.message, 'success') end
                end)
            end or nil,
        }
    end
    row(res.day) -- o de hoje em cima, depois o mês todo
    for i = 1, #res.days do if i ~= res.day then row(i) end end
    Ruin.RegisterMenu({ id = 'ruin_daily', title = T(res.vip and 'Prémio diário (VIP)' or 'Prémio diário'), options = options })
    Ruin.ShowMenu('ruin_daily')
end

-- ------------------------------------------------------------------ estatísticas e tops

local function openStats()
    if not free() then return end
    local res = ask('pvp:ruin:mystats')
    if not res then return end
    local function line(title, s)
        return { title = T(title), readOnly = true, description = ('%d kills · %d %s · K/D %s'):format(s.kills, s.deaths, T('mortes'), kd(s)) }
    end
    Ruin.RegisterMenu({ id = 'ruin_mystats', title = T('Estatísticas'), options = {
        line('Este mês', res.month), line('Total', res.total),
        { title = T('Banco'), readOnly = true, description = '$' .. Ruin.Fmt(res.bank) },
        { title = 'Coins', readOnly = true, description = Ruin.Fmt(res.coins) },
    } })
    Ruin.ShowMenu('ruin_mystats')
end

local TOPS = { { 'soloMonth', 'Jogadores: este mês' }, { 'solo', 'Jogadores: total' }, { 'crewMonth', 'Crews: este mês' }, { 'crew', 'Crews: total' } }

local function openTop(kind, title)
    local res = ask('pvp:ruin:top', { kind = kind })
    if not res then return end
    local options = {}
    for i, r in ipairs(res.rows) do
        options[i] = { title = ('%d. %s'):format(i, r.name), readOnly = true,
            description = ('%d kills · %d %s · K/D %s'):format(r.kills, r.deaths, T('mortes'), kd(r)) }
    end
    if #options == 0 then options[1] = { title = T('Ainda não há ninguém neste top.'), readOnly = true } end
    Ruin.RegisterMenu({ id = 'ruin_top_list', title = T(title), menu = 'ruin_top', options = options })
    Ruin.ShowMenu('ruin_top_list')
end

local function openTops()
    if not free() then return end
    local options = {}
    for i, t in ipairs(TOPS) do
        options[i] = { title = T(t[2]), arrow = true, onSelect = function() openTop(t[1], t[2]) end }
    end
    Ruin.RegisterMenu({ id = 'ruin_top', title = 'TOP', options = options })
    Ruin.ShowMenu('ruin_top')
end

-- ------------------------------------------------------------------ comandos

RegisterCommand('daily', openDaily, false)
RegisterCommand('stats', openStats, false)
RegisterCommand('top', openTops, false)

--- /fps on|off: o Boost FPS das Definições.
RegisterCommand('fps', function(_, args)
    local want = (args[1] or ''):lower()
    if not Ruin.active or (want ~= 'on' and want ~= 'off') then return end
    local s = {}
    for k, v in pairs(PVP.settings or Config.Settings.Defaults) do s[k] = v end
    s.boostFps = want == 'on'
    local res = ask('pvp:settings:save', s)
    if not res then return end
    PVP.settings = res.settings
    PVP.ApplyBoostFps(res.settings.boostFps)
    Ruin.Feed(res.settings.boostFps and 'Boost FPS ligado.' or 'Boost FPS desligado.', 'success')
end, false)

--- /copiarpreset <id>: a roupa de um colega da squad ou da crew, até sair da Ruína.
RegisterCommand('copiarpreset', function(_, args)
    if not Ruin.active or Ruin.IsDead() then return end
    local pid = tonumber(((args[1] or ''):gsub('^#', '')))
    if not pid then return Ruin.Feed('Uso: /copiarpreset <id>') end
    local res = ask('pvp:ruin:copy', { pid = pid })
    if res then Ruin.WearSkin(res.skin) end
end, false)

RegisterCommand('ruina_menu', function()
    if not free() or IsPauseMenuActive() then return end
    local function item(title, fn) return { title = T(title), onSelect = function() CreateThread(fn) end } end
    Ruin.RegisterMenu({ id = 'ruin_menu', title = T('Menu da Ruína'), options = {
        item('Squad, crew e marketplace', function() ExecuteCommand('ruina_squad') end),
        item('Prémio diário', openDaily),
        item('Estatísticas', openStats),
        item('Top', openTops),
        item('Pedir ajuda à staff', function()
            local input = lib.inputDialog(T('Pedir ajuda à staff'), { { type = 'input', label = T('Motivo'), required = true, max = 200 } })
            if input and input[1] and Ruin.active then ExecuteCommand('report ' .. input[1]:gsub('[;"]', ',')) end
        end),
    } })
    Ruin.ShowMenu('ruin_menu')
end, false)
RegisterKeyMapping('ruina_menu', 'Ruína: menu rápido', 'keyboard', 'F1')

-- ------------------------------------------------------------------ menu radial (Z)

--- Coins ou dinheiro no banco, numa notificação.
local function balance(key, text)
    local res = ask('pvp:ruin:mystats')
    if res then Ruin.Feed(T(text):format(Ruin.Fmt(res[key]))) end
end

--- Rádio: quem estiver na mesma frequência ouve-se (tecla da rádio do jogo). 0 desliga.
local function openRadio()
    local input = lib.inputDialog(T('Rádio'), { { type = 'number', label = T('Frequência (0 desliga)'), required = true, min = 0, max = Config.Ruin.Radio.Max } })
    if not input or not Ruin.active then return end
    local res = ask('pvp:ruin:radio', { channel = input[1] })
    if res then Ruin.Feed(res.message, 'success') end
end

local RADIAL = {
    { 'radio', 'Rádio', 'walkie-talkie', openRadio },
    { 'squad', 'Squad', 'users', function() Ruin.OpenSquad() end },
    { 'coins', 'Coins', 'coins', function() balance('coins', 'Tens %s Coins.') end },
    { 'banco', 'Saldo bancário', 'money-bill-1-wave', function() balance('bank', 'Tens $%s no banco.') end },
    { 'daily', 'Prémio diário', 'gift', openDaily },
    { 'stats', 'Estatísticas', 'trophy', openStats },
    { 'ping', 'Marcar', 'location-dot', function() Wait(150) Ruin.Ping() end }, -- depois de o menu fechar
    { 'crew', 'Crew', 'people-group', function() Ruin.OpenCrew() end },
    { 'market', 'Marketplace', 'shop', function() Ruin.OpenMarket() end },
}

--- Ao entrar na Ruína. O menu é o do ox_lib: sem opções (fora da Ruína) o Z não abre nada.
function Ruin.RadialStart()
    local items = {}
    for i, r in ipairs(RADIAL) do
        items[i] = { id = 'ruina_' .. r[1], label = T(r[2]), icon = r[3], onSelect = function()
            if free() then CreateThread(r[4]) end
        end }
    end
    lib.disableRadial(false)
    lib.addRadialItem(items)
end

function Ruin.RadialStop()
    lib.hideRadial()
    lib.disableRadial(false)
    for _, r in ipairs(RADIAL) do lib.removeRadialItem('ruina_' .. r[1]) end
end
