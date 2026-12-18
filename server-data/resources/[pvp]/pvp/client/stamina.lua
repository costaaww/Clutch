-- Stamina infinita: repõe a stamina do jogador a cada 250 ms, no lobby e nas partidas.
-- Desliga-se com Config.Game.InfiniteStamina = false.
-- O item de sprint (Adrenalina, client/game.lua) continua a funcionar: só mexe no multiplicador de velocidade.

CreateThread(function()
    while true do
        if Config.Game.InfiniteStamina then
            RestorePlayerStamina(PlayerId(), 1.0)
        end
        Wait(250)
    end
end)
