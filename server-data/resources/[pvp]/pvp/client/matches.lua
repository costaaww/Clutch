-- Partidas (client): fase de banimento de mapas. A gameplay entra na etapa 3.
PVP.Forward('match:ban', 'pvp:match:ban')
PVP.Forward('match:accept', 'pvp:match:accept')
PVP.Forward('match:decline', 'pvp:match:decline')

RegisterNetEvent('pvp:match:update', function(match)
    local found = not PVP.match or PVP.match.id ~= match.id
    PVP.match = match
    PVP.SendUI('match:update', match)

    if found then
        PlaySoundFrontend(-1, 'CHARACTER_SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
        if not Lobby.open then PVP.OpenLobby() end
    end
end)

RegisterNetEvent('pvp:match:ended', function()
    PVP.match = nil
    PVP.SendUI('match:ended')
end)
