-- Loja (client): reencaminha compras para o servidor e atualiza o saldo na NUI.
PVP.Forward('shop:get', 'pvp:shop:get')
PVP.Forward('shop:buy', 'pvp:shop:buy')

RegisterNetEvent('pvp:coins', function(coins)
    if PVP.profile then PVP.profile.coins = coins end
    PVP.SendUI('profile:coins', coins)
end)
