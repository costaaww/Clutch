-- Ruína (client): territórios de crew (server/ruin_territory.lua): a área e o nome da crew no mapa e o menu, que se abre no
-- menu da crew e onde se declara guerra.
local PLACES = Config.Ruin.Domination.Crew.Places
local blips = {}

local function T(text) return PVP.T(text) end

local function show(list)
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    blips = {}
    for _, t in ipairs(type(list) == 'table' and list or {}) do
        local p = PLACES[t.index]
        local area = AddBlipForRadius(p.x, p.y, p.z, p.radius)
        SetBlipColour(area, t.colour)
        SetBlipAlpha(area, 90)
        local blip = AddBlipForCoord(p.x, p.y, p.z)
        SetBlipSprite(blip, 40)
        SetBlipScale(blip, 0.8)
        SetBlipColour(blip, t.colour)
        SetBlipAsShortRange(blip, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(T('Território de %s'):format(t.crew))
        EndTextCommandSetBlipName(blip)
        blips[#blips + 1] = area
        blips[#blips + 1] = blip
    end
end

function Ruin.TerritoryStart()
    CreateThread(function()
        local res = lib.callback.await('pvp:ruin:territories:get', false)
        if Ruin.active and type(res) == 'table' and res.ok then show(res.list) end
    end)
end

function Ruin.TerritoryStop() show(nil) end

RegisterNetEvent('pvp:ruin:territories', function(list)
    if Ruin.active then show(list) end
end)

--- Todos os sítios: de quem são, a guerra marcada e, para quem manda na crew, declarar guerra.
function Ruin.OpenTerritories()
    local M = Ruin.Menu
    local res = M.ask('pvp:ruin:territory:menu')
    if not res or not Ruin.active or Ruin.IsDead() then return end
    local options = {}
    for _, r in ipairs(res.rows) do
        local text = r.owner and ('%s · %s'):format(r.owner, T('desde %s'):format(r.since)) or T('Sem dono')
        if r.war then
            text = ('%s · %s'):format(text, r.war.live and T('guerra a decorrer com %s'):format(r.war.by)
                or T('guerra com %s a %s'):format(r.war.by, r.war.at))
        end
        options[#options + 1] = { title = r.name, description = text, readOnly = not r.attack, arrow = r.attack, onSelect = r.attack and function()
            if M.sure(T('Declarar guerra a %s por $%s? Começa a %s.'):format(r.owner, res.cost, res.next)) then
                M.send('pvp:ruin:territory:war', { index = r.index })
            end
        end or nil }
    end
    Ruin.RegisterMenu({ id = 'ruin_territories', title = T('Territórios'), menu = 'ruin_crew', options = options })
    Ruin.ShowMenu('ruin_territories')
end
