-- Matchmaking (client): o estado da procura chega no payload do grupo (party.queue).
PVP.Forward('mm:start', 'pvp:mm:start')
PVP.Forward('mm:cancel', 'pvp:mm:cancel')
PVP.Forward('ranking:get', 'pvp:ranking:get')

RegisterNetEvent('pvp:mm:counts', function(counts)
    PVP.SendUI('mm:counts', counts)
end)
