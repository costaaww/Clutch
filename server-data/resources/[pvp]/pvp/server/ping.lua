-- Ping nas partidas (tecla "Marcar (ping)" das Definições, Z por defeito): o servidor reenvia o sítio marcado a quem
-- marcou e aos colegas de equipa da mesma partida, vivos ou a observar. Os adversários nunca o recebem.
-- O ping da Ruína (squad) é o pvp:ruin:marker, em server/ruin.lua.
RegisterNetEvent('pvp:game:ping', function(x, y, z, netId)
    local src = source
    local game, pl = Game.PlayerState(src)
    if not game or not pl or not pl.alive or pl.left or (game.phase ~= 'buy' and game.phase ~= 'live') then return end
    if not Utils.Throttle(src, 'game:ping', 700) then return end
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not x or not y or not z or x ~= x or y ~= y or z ~= z or math.abs(x) > 20000 or math.abs(y) > 20000 or math.abs(z) > 5000 then return end
    netId = math.tointeger(tonumber(netId)) or 0
    for id, other in pairs(game.players) do
        if not other.left and (id == src or Game.IsTeammate(pl, other)) then
            TriggerClientEvent('pvp:game:ping', id, x, y, z, netId, src, pl.name)
        end
    end
end)
