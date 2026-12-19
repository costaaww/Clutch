-- Party (client): recebe o estado do servidor e reencaminha as ações da NUI.
-- O client nunca altera o grupo diretamente; só pede ao servidor, que valida tudo.

RegisterNetEvent('pvp:party:update', function(party)
    PVP.party = party
    PVP.SendUI('party:update', party)
    if Lobby.open then Lobby.SetRoster(party.members) end
end)

RegisterNetEvent('pvp:party:invited', function(invite)
    PVP.SendUI('party:invited', invite)
    if Ruin.active then
        Ruin.Invited(invite) -- na Ruína o aviso é o do GTA; responde-se na Crew ou no menu da squad (J)
    elseif not Lobby.open then
        PVP.SendUI('notify', { type = 'info', text = PVP.T(Config.Text.InviteReceived:format(invite.from.name)) })
    end
end)

RegisterNetEvent('pvp:party:chat', function(message) PVP.SendUI('party:chat', message) end)

for _, action in ipairs({ 'invite', 'respond', 'kick', 'leave', 'promote', 'voice', 'chat' }) do
    PVP.Forward('party:' .. action, 'pvp:party:' .. action)
end

-- Amigos, passe de batalha/desafios e reports (o servidor valida tudo).
RegisterNetEvent('pvp:friends:changed', function() PVP.SendUI('friends:changed') end)
for _, action in ipairs({ 'get', 'add', 'respond', 'remove', 'block', 'unblock' }) do PVP.Forward('friends:' .. action, 'pvp:friends:' .. action) end
for _, action in ipairs({ 'get', 'claim', 'buy' }) do PVP.Forward('pass:' .. action, 'pvp:pass:' .. action) end
PVP.Forward('report', 'pvp:report')
PVP.Forward('challenges:get', 'pvp:challenges:get')
PVP.Forward('challenges:claim', 'pvp:challenges:claim')
