-- Loja (client): reencaminha compras para o servidor e atualiza o saldo na NUI.
PVP.Forward('shop:get', 'pvp:shop:get')
PVP.Forward('shop:buy', 'pvp:shop:buy')
PVP.Forward('vip:get', 'pvp:vip:get') -- aba VIPs da Loja (server/vip.lua)
PVP.Forward('vip:buy', 'pvp:vip:buy')
PVP.Forward('vip:offer', 'pvp:vip:offer') -- oferta do Acesso All ao abrir o Inventário
PVP.Forward('tebex:redeem', 'pvp:tebex:redeem') -- resgatar código Tebex (janela Comprar Coins)

RegisterNetEvent('pvp:coins', function(coins)
    if PVP.profile then PVP.profile.coins = coins end
    PVP.SendUI('profile:coins', coins)
end)
