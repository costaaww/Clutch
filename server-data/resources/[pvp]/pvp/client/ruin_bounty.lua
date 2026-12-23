-- Ruína (client): cabeça a prémio (server/ruin_bounty.lua). Um ponto vermelho no mapa por cada jogador marcado, no sítio onde
-- o servidor o viu da última vez.
local blips = {} -- [id] = { blip, text }

local function clear()
    for _, b in pairs(blips) do if DoesBlipExist(b.blip) then RemoveBlip(b.blip) end end
    blips = {}
end
Ruin.BountyStop = clear

RegisterNetEvent('pvp:ruin:bounty', function(list)
    if not Ruin.active or type(list) ~= 'table' then return end
    local me, seen = GetPlayerServerId(PlayerId()), {}
    for _, p in ipairs(list) do
        if p.id ~= me then
            seen[p.id] = true
            local b = blips[p.id]
            if not b or not DoesBlipExist(b.blip) then
                b = { blip = AddBlipForCoord(p.x, p.y, p.z) }
                blips[p.id] = b
                SetBlipSprite(b.blip, 303)
                SetBlipColour(b.blip, 1)
                SetBlipScale(b.blip, 1.0)
                SetBlipAsShortRange(b.blip, false)
            end
            SetBlipCoords(b.blip, p.x, p.y, p.z)
            local text = PVP.T('A prémio: %s ($%s)'):format(p.name, p.prize)
            if text ~= b.text then
                b.text = text
                BeginTextCommandSetBlipName('STRING')
                AddTextComponentSubstringPlayerName(text)
                EndTextCommandSetBlipName(b.blip)
            end
        end
    end
    for id, b in pairs(blips) do
        if not seen[id] then
            if DoesBlipExist(b.blip) then RemoveBlip(b.blip) end
            blips[id] = nil
        end
    end
end)
