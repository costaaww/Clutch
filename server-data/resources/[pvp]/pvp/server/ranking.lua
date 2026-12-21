-- Classificação geral (separador RANKING): todas as partidas competitivas contam para o mesmo MMR.
-- O top é guardado em cache para não consultar a base de dados a cada clique; uma partida gravada limpa a cache.
local TOP_SIZE = 100
local CACHE_MS = 30000
local PODIUM_SIZE = 3
local cached -- { rows, expires, podium = { skins } }

Ranking = {}

--- Chamado quando uma partida é gravada: o próximo pedido relê a classificação.
function Ranking.Invalidate()
    cached = nil
end

local function rows()
    if not cached or GetGameTimer() > cached.expires then
        cached = { rows = DB.GetLeaderboard(TOP_SIZE), expires = GetGameTimer() + CACHE_MS }
    end
    return cached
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

    -- A linha do próprio jogador é sempre enviada (fixa em baixo), esteja ou não no top.
    local top, me = {}, nil
    for i, row in ipairs(rows().rows) do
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

--- Aparência (users.skin do esx_skin) de quem está numa conta: a da memória se estiver ligado, senão a da BD.
local function skinOf(identifier)
    for _, pl in pairs(PVP.Players) do
        if pl.identifier == identifier then return pl.skin end
    end
    return DB.GetSkin(identifier)
end

-- Pódio 3D da aba Ranking (client/podium.lua): a aparência dos 3 primeiros, pela ordem do top.
-- Vai só para o Lua do client (não passa pela NUI) e fica na mesma cache do top.
lib.callback.register('pvp:ranking:podium', function(src)
    if not PVP.Players[src] then return { ok = false, error = Config.Text.NotLoaded } end
    if not Utils.Throttle(src, 'rankingPodium', 300) then return { ok = false, error = Config.Text.TooFast } end
    local c = rows()
    if not c.podium then
        local skins = {}
        for i = 1, math.min(PODIUM_SIZE, #c.rows) do
            skins[i] = PVP.WithDefaultClothes(skinOf(c.rows[i].identifier))
        end
        c.podium = skins
    end
    return { ok = true, skins = c.podium }
end)
