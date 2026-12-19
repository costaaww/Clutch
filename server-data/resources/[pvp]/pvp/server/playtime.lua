-- Tempo de jogo (playtime): segundos com a conta carregada no servidor, em pvp_players.playtime.
--   Conta desde que o jogador fica carregado (loadPlayer) até sair (playerDropped). Para não perder tempo se o
--   servidor cair, grava o que acumulou a cada FlushEvery segundos; no stop do resource grava o resto.
--   O comando /playtime do bot do Discord (server/discord_bot.js) lê a coluna e soma o que ainda não foi gravado
--   (export playtimeLive).
Playtime = {}

local FlushEvery = 300 -- 5 min
local since = {} -- [src] = { identifier, at = os.time() do último ponto gravado }

local function flush(src, final)
    local s = since[src]
    if not s then return end
    local now = os.time()
    local secs = now - s.at
    s.at = now
    if final then since[src] = nil end
    if secs <= 0 then return end
    MySQL.prepare('UPDATE pvp_players SET playtime = playtime + ? WHERE identifier = ?', { secs, s.identifier })
end

function Playtime.Start(src, identifier)
    if since[src] and since[src].identifier == identifier then return end -- já a contar (restart / recarregado)
    flush(src, true)
    since[src] = { identifier = identifier, at = os.time() }
end

function Playtime.Stop(src) flush(src, true) end

CreateThread(function()
    while true do
        Wait(FlushEvery * 1000)
        for src in pairs(since) do flush(src) end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for src in pairs(since) do flush(src, true) end
end)

--- Para o /jogadores do bot: lista dos jogadores carregados { pid, name, status, ruin } (status de PVP.Status).
exports('playersLive', function()
    local out = {}
    for src, p in pairs(PVP.Players) do
        out[#out + 1] = { pid = p.pid, name = p.name, status = p.status,
            ruin = (Ruin and Ruin.Has and Ruin.Has(src)) and true or false }
    end
    return out
end)

--- Para o bot (JS no mesmo resource): { [identifier] = segundos ainda não gravados } de quem está ligado.
exports('playtimeLive', function()
    local out, now = {}, os.time()
    for _, s in pairs(since) do out[s.identifier] = (out[s.identifier] or 0) + math.max(0, now - s.at) end
    return out
end)
