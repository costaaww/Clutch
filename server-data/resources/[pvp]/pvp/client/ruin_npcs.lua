-- Ruína (client): menus dos NPCs — GERAL, BANCO e stashes — e o que o mapa precisa para as safe zones: o
-- interior da MAIN e a ilha de Cayo Perico. O servidor confirma a distância ao NPC e faz as contas; aqui só se pede.
local R = Config.Ruin

local function T(text) return PVP.T(text) end

local function fmt(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    return (s:reverse():gsub('(%d%d%d)', '%1 '):reverse():gsub('^ ', ''))
end
Ruin.Fmt = fmt

-- ------------------------------------------------------------------ banco

--- O ecrã do banco é o do ox_inventory; o saldo é o da Ruína (server/ruin_bank.lua).
function Ruin.OpenBank()
    if not Ruin.active or Ruin.IsDead() then return end
    exports.ox_inventory:openNpcBank() -- o servidor confirma que estou ao pé do NPC
end

-- ------------------------------------------------------------------ stashes e GERAL

function Ruin.OpenStashes(menu)
    local options = {}
    for _, s in ipairs(R.Stashes) do
        options[#options + 1] = { title = T(s.label), onSelect = function()
            if Ruin.active and not Ruin.IsDead() then exports.ox_inventory:openInventory('stash', s.id) end
        end }
    end
    options[#options + 1] = { title = T('Crew'), description = T('Stashes e roupas da crew'),
        arrow = true, onSelect = function() Ruin.OpenCrew('ruin_stashes') end }
    Ruin.RegisterMenu({ id = 'ruin_stashes', title = T('Stashes'), menu = menu, options = options })
    Ruin.ShowMenu('ruin_stashes')
end

function Ruin.OpenGeneral(npc, openShop)
    Ruin.RegisterMenu({ id = 'ruin_geral', title = T('GERAL'), options = {
        { title = T('Banco'), onSelect = Ruin.OpenBank },
        { title = T('Loja'), onSelect = openShop },
        { title = T('Stashes'), arrow = true, onSelect = function() Ruin.OpenStashes('ruin_geral') end },
        { title = T('Garagem'), description = T('Os teus carros e os grátis'), arrow = true, onSelect = function() Ruin.OpenGarage(npc, 'ruin_geral') end },
    } })
    Ruin.ShowMenu('ruin_geral')
end

-- ------------------------------------------------------------------ interior da MAIN e ilha

local ipls = {} -- os que fui eu a pedir (os que o bob74_ipl já tinha carregado ficam)

--- Pede os interiores da Ruína, carrega o da MAIN e espera por ele (no máximo 5 s).
function Ruin.LoadInterior()
    for _, name in ipairs(R.Ipls) do
        if not IsIplActive(name) then
            RequestIpl(name)
            ipls[#ipls + 1] = name
        end
    end
    local It = R.Interior
    if not IsIplActive(It.ipl) then
        RequestIpl(It.ipl)
        ipls[#ipls + 1] = It.ipl
    end
    local id, timeout = 0, GetGameTimer() + 5000
    while id == 0 and GetGameTimer() < timeout do
        id = GetInteriorAtCoords(It.x, It.y, It.z)
        Wait(0)
    end
    if id == 0 then return print('[pvp] ruína: o interior da MAIN não carregou') end
    PinInteriorInMemory(id)
    for _, name in ipairs(It.off) do DeactivateInteriorEntitySet(id, name) end -- a decoração que o bob74_ipl lá põe
    for _, s in ipairs(It.sets) do
        ActivateInteriorEntitySet(id, s[1])
        if s[2] then SetInteriorEntitySetColor(id, s[1], s[2]) end
    end
    RefreshInterior(id)
    while not IsInteriorReady(id) and GetGameTimer() < timeout do Wait(0) end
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
    for _, name in ipairs(ipls) do RemoveIpl(name) end
    ipls = {}
end
