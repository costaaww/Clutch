-- Classificação geral (separador RANKING): todas as partidas competitivas contam para o mesmo MMR.
-- O top é guardado em cache para não consultar a base de dados a cada clique; uma partida gravada limpa a cache.
local TOP_SIZE = 100
local CACHE_MS = 30000
local cached -- { rows, expires }

Ranking = {}

--- Chamado quando uma partida é gravada: o próximo pedido relê a classificação.
function Ranking.Invalidate()
    cached = nil
end

local function entry(position, row, selfIdentifier)
    return {
        position = position,
        name = row.name,
        avatar = row.avatar,
        mmr = row.mmr,
        wins = row.wins,
        losses = row.losses,
        rank = Ranks.FromMMR(row.mmr),
        self = row.identifier == selfIdentifier or nil, -- o identifier nunca é enviado ao client
    }
end

lib.callback.register('pvp:ranking:get', function(src)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = Config.Text.NotLoaded } end
    if not Utils.Throttle(src, 'ranking', 100) then return { ok = false, error = Config.Text.TooFast } end

    if not cached or GetGameTimer() > cached.expires then
        cached = { rows = DB.GetLeaderboard(TOP_SIZE), expires = GetGameTimer() + CACHE_MS }
    end

    -- A linha do próprio jogador é sempre enviada (fixa em baixo), esteja ou não no top.
    local top, me = {}, nil
    for i, row in ipairs(cached.rows) do
        top[i] = entry(i, row, p.identifier)
        if top[i].self then me = top[i] end
    end

    if not me then
        local row = DB.GetLeaderboardEntry(p.identifier)
        if row then
            row.name, row.identifier, row.avatar = p.name, p.identifier, p.avatar
            me = entry(row.position, row, p.identifier)
        end
    end

    return { ok = true, top = top, me = me, profile = PVP.Profile(p), season = Seasons.Info() }
end)