-- Ruína (client): menus dos NPCs (ox_lib) — GERAL, BANCO e stashes — e o que o mapa precisa para as safe zones: o
-- interior da MAIN e a ilha de Cayo Perico. O servidor confirma a distância ao NPC e faz as contas; aqui só se pede.
local R = Config.Ruin

local function T(text) return PVP.T(text) end

local function fmt(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    return (s:reverse():gsub('(%d%d%d)', '%1 '):reverse():gsub('^ ', ''))
end
Ruin.Fmt = fmt

local function ask(name, data)
    local res = PVP.Localize(lib.callback.await(name, false, data))
    if type(res) ~= 'table' or not res.ok then
        Ruin.Feed(type(res) == 'table' and res.error or Config.Text.ServerError, 'error')
        return nil
    end
    return res
end

-- ------------------------------------------------------------------ banco

function Ruin.OpenBank()
    local done = lib.progressCircle({
        label = T('A abrir o banco...'), duration = R.BankSeconds * 1000, position = 'bottom',
        useWhileDead = false, canCancel = true, disable = { car = true, move = true, combat = true },
        anim = { dict = 'amb@prop_human_atm@male@enter', clip = 'enter', flag = 16 },
    })
    if not done or not Ruin.active then return end
    local b = ask('pvp:ruin:bank')
    if not b then return end
    local input = lib.inputDialog(T('Banco: $%s · Na mão: $%s'):format(fmt(b.bank), fmt(b.cash)), {
        { type = 'select', label = T('O que queres fazer?'), required = true, default = b.cash > 0 and 'depositar' or 'levantar',
            options = { { value = 'levantar', label = T('Levantar') }, { value = 'depositar', label = T('Depositar') } } },
        { type = 'number', label = T('Quantia'), icon = 'hashtag', required = true, min = 1 },
    })
    if not input or not Ruin.active then return end
    local res = ask('pvp:ruin:bank:move', { action = input[1], amount = input[2] })
    if res then Ruin.Feed(res.message, 'success') end
end

-- ------------------------------------------------------------------ stashes e GERAL

function Ruin.OpenStashes(menu)
    local options = {}
    for _, s in ipairs(R.Stashes) do
        options[#options + 1] = { title = T(s.label), icon = 'box-open', onSelect = function()
            if Ruin.active and not Ruin.IsDead() then exports.ox_inventory:openInventory('stash', s.id) end
        end }
    end
    options[#options + 1] = { title = T('Crew'), description = T('Stashes e roupas da crew'), icon = 'users',
        onSelect = function() CreateThread(function() Ruin.OpenCrew('ruin_stashes') end) end }
    lib.registerContext({ id = 'ruin_stashes', title = T('Stashes'), menu = menu, options = options })
    lib.showContext('ruin_stashes')
end

function Ruin.OpenGeneral(npc, openShop)
    local function run(fn) return function() CreateThread(fn) end end
    lib.registerContext({ id = 'ruin_geral', title = T('GERAL'), options = {
        { title = T('Banco'), icon = 'money-bill-wave', onSelect = run(Ruin.OpenBank) },
        { title = T('Loja'), icon = 'basket-shopping', onSelect = run(openShop) },
        { title = T('Stashes'), icon = 'box-open', onSelect = run(function() Ruin.OpenStashes('ruin_geral') end) },
        { title = T('Garagem'), description = T('Os teus carros e os grátis'), icon = 'car-side', onSelect = run(function() Ruin.OpenGarage(npc) end) },
    } })
    lib.showContext('ruin_geral')
end

-- ------------------------------------------------------------------ interior da MAIN e ilha

--- Carrega o interior da MAIN e espera por ele (no máximo 5 s).
function Ruin.LoadInterior()
    local It = R.Interior
    RequestIpl(It.ipl)
    local id, timeout = 0, GetGameTimer() + 5000
    while id == 0 and GetGameTimer() < timeout do
        id = GetInteriorAtCoords(It.x, It.y, It.z)
        Wait(50)
    end
    if id == 0 then return print('[pvp] ruína: o interior da MAIN não carregou') end
    PinInteriorInMemory(id)
    for _, s in ipairs(It.sets) do
        ActivateInteriorEntitySet(id, s[1])
        if s[2] then SetInteriorEntitySetColor(id, s[1], s[2]) end
    end
    RefreshInterior(id)
    while not IsInteriorReady(id) and GetGameTimer() < timeout do Wait(50) end
end

local onIsland = false
local function setIsland(on)
    if onIsland == on then return end
    onIsland = on
    SetIslandEnabled('HeistIsland', on)
    SetToggleMinimapHeistIsland(on) -- o mapa da ilha no minimapa
    SetAiGlobalPathNodesType(on and 1 or 0)
end

--- Chamado 4x por segundo e antes de um teleporte (pos = destino): a ilha só existe com o jogador perto dela.
function Ruin.IslandTick(pos)
    local I = R.Island
    setIsland((pos.x - I.x) ^ 2 + (pos.y - I.y) ^ 2 < I.radius ^ 2)
end

function Ruin.UnloadMap()
    setIsland(false)
    local id = GetInteriorAtCoords(R.Interior.x, R.Interior.y, R.Interior.z)
    if id ~= 0 then UnpinInterior(id) end
    RemoveIpl(R.Interior.ipl)
end
