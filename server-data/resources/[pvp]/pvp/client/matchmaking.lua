-- Matchmaking (client): o estado da procura chega no payload do grupo (party.queue).
PVP.Forward('mm:start', 'pvp:mm:start')
PVP.Forward('mm:cancel', 'pvp:mm:cancel')
PVP.Forward('ranking:get', 'pvp:ranking:get')
PVP.Forward('tournament:get', 'pvp:tournament:get') -- aba Torneio (server/tournament.lua)
PVP.Forward('tournament:rename', 'pvp:tournament:rename') -- os membros mudam o nome da equipa
PVP.Forward('tournament:stats', 'pvp:tournament:stats') -- sub-aba Estatísticas (só staff; o servidor confirma)

-- Placar da partida do torneio ao vivo (a cada ronda): só o cartão ao vivo, sem recarregar o bracket.
RegisterNetEvent('pvp:tournament:live', function(view)
    PVP.SendUI('tournament:live', view or false)
end)

-- O bracket mudou (equipa inscrita, resultado, ...): a aba Torneio volta a pedir os dados se estiver aberta.
RegisterNetEvent('pvp:tournament:changed', function()
    PVP.SendUI('tournament:changed', {})
end)

RegisterNetEvent('pvp:mm:counts', function(counts)
    PVP.SendUI('mm:counts', counts)
end)

-- Pedido para completar uma partida de outra fila (ex.: falta 1 jogador num 5v5). Só o líder do grupo recebe.
PVP.Forward('mm:fillRespond', 'pvp:mm:fillRespond')
RegisterNetEvent('pvp:mm:fill', function(data)
    PVP.SendUI('mm:fill', data)
    if Ffa and Ffa.active then
        Ffa.fill = { untilT = GetGameTimer() + (tonumber(data.expiresIn) or 10) * 1000 } -- F1 entrar / F2 continuar
    elseif not Lobby.open then
        PVP.SendUI('notify', { type = 'info', text = PVP.T(('Falta %d jogador(es) num %s. Abre o lobby para entrar.'):format(data.missing or 1, data.label or '')) })
    end
end)
