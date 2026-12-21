-- Temporadas: a ativa vem de pvp_seasons (active = 1). Quando ends_at passa (ou com /pvp_newseason), numa só transação:
-- grava o resultado final em pvp_season_history, paga as Coins por rank, fecha a temporada, abre a seguinte e
-- começa o MMR novo com um reset parcial (todos ficam mais perto do início).
Seasons = {}

local C = Config.Seasons
local endsAt, name -- da temporada ativa (unix)
local rolling = false

--- MMR da temporada nova: mantém C.Keep da distância ao início.
function Seasons.SoftReset(mmr)
    return math.max(Ranks.StartMMR, math.floor(Ranks.StartMMR + (mmr - Ranks.StartMMR) * C.Keep))
end

--- CASE SQL que converte mmr no id do rank (só números de shared/ranks.lua entram no texto).
local function rankCase()
    local parts = {}
    for i = #Ranks.List, 1, -1 do
        parts[#parts + 1] = ("WHEN mmr >= %d THEN '%s'"):format(Ranks.List[i].min, Ranks.List[i].id)
    end
    return 'CASE ' .. table.concat(parts, ' ') .. " ELSE '" .. Ranks.List[1].id .. "' END"
end

--- Lê a temporada ativa (cria a primeira se não houver). Corre no arranque, antes de carregar jogadores.
function Seasons.Load()
    local row = MySQL.single.await('SELECT id, name, UNIX_TIMESTAMP(ends_at) AS ends FROM pvp_seasons WHERE active = 1 ORDER BY id DESC LIMIT 1')
    if not row then
        local id = MySQL.insert.await('INSERT INTO pvp_seasons (name, starts_at, ends_at, active) VALUES (?, NOW(), DATE_ADD(NOW(), INTERVAL ? DAY), 1)',
            { 'Temporada 1', C.Days })
        row = { id = id, name = 'Temporada 1' }
    end
    if not row.ends then
        MySQL.update.await('UPDATE pvp_seasons SET ends_at = DATE_ADD(starts_at, INTERVAL ? DAY) WHERE id = ?', { C.Days, row.id })
        row.ends = MySQL.scalar.await('SELECT UNIX_TIMESTAMP(ends_at) FROM pvp_seasons WHERE id = ?', { row.id })
    end
    Config.Season, name, endsAt = row.id, row.name, math.floor(row.ends)
    print(('^2[pvp] %s ativa (id %d), termina em %s^7'):format(name, row.id, os.date('%Y-%m-%d %H:%M', endsAt)))
end

--- Temporada para a NUI.
function Seasons.Info()
    return { id = Config.Season, name = name, endsIn = endsAt and math.max(0, endsAt - os.time()) or 0 }
end

--- Fecha a temporada ativa e abre a seguinte. Devolve true se mudou.
function Seasons.Rollover()
    if rolling then return false end
    rolling = true
    local old = Config.Season
    local new = (MySQL.scalar.await('SELECT MAX(id) FROM pvp_seasons') or old) + 1
    local newName = ('Temporada %d'):format(new)
    local key = Config.RankingKey

    local queries = {
        { query = ([[INSERT IGNORE INTO pvp_season_history (identifier, season_id, mode, final_mmr, peak_mmr, final_rank, wins, losses)
            SELECT identifier, season_id, mode, mmr, peak_mmr, %s, wins, losses
            FROM pvp_ranking WHERE season_id = ? AND mode = ? AND wins + losses > 0]]):format(rankCase()), values = { old, key } },
    }
    for _, rank in ipairs(Ranks.List) do
        local coins = C.Rewards[rank.id] or 0
        if coins > 0 then
            local where = 'JOIN pvp_season_history h ON h.identifier = p.identifier AND h.season_id = ? AND h.mode = ? AND h.final_rank = ? AND h.rewarded = 0'
            queries[#queries + 1] = { query = 'UPDATE pvp_players p ' .. where .. ' SET p.coins = p.coins + ?', values = { old, key, rank.id, coins } }
            queries[#queries + 1] = { query = "INSERT INTO pvp_coin_log (identifier, delta, balance_after, reason, reference) SELECT p.identifier, ?, p.coins, 'reward', ? FROM pvp_players p " .. where,
                values = { coins, 'season:' .. old, old, key, rank.id } }
        end
    end
    queries[#queries + 1] = { query = 'UPDATE pvp_season_history SET rewarded = 1 WHERE season_id = ?', values = { old } }
    queries[#queries + 1] = { query = 'UPDATE pvp_seasons SET active = 0, ends_at = LEAST(COALESCE(ends_at, NOW()), NOW()) WHERE id = ?', values = { old } }
    queries[#queries + 1] = { query = 'INSERT INTO pvp_seasons (id, name, starts_at, ends_at, active) VALUES (?, ?, NOW(), DATE_ADD(NOW(), INTERVAL ? DAY), 1)',
        values = { new, newName, C.Days } }
    queries[#queries + 1] = { query = [[INSERT IGNORE INTO pvp_ranking (identifier, season_id, mode, mmr, peak_mmr)
        SELECT identifier, ?, mode, GREATEST(?, FLOOR(? + (mmr - ?) * ?)), GREATEST(?, FLOOR(? + (mmr - ?) * ?))
        FROM pvp_ranking WHERE season_id = ? AND mode = ?]],
        values = { new, Ranks.StartMMR, Ranks.StartMMR, Ranks.StartMMR, C.Keep, Ranks.StartMMR, Ranks.StartMMR, Ranks.StartMMR, C.Keep, old, key } }

    local ok = MySQL.transaction.await(queries)
    if not ok then
        rolling = false
        print('^1[pvp] falha ao mudar de temporada; nada foi alterado^7')
        return false
    end

    -- shortcut: uma partida a decorrer na mudança grava o MMR calculado da temporada antiga na nova; raro, aceitável.
    Seasons.Load()
    Ranking.Invalidate()
    for src, p in pairs(PVP.Players) do
        PVP.Refresh(src)
        TriggerClientEvent('pvp:coins', src, p.coins)
        PVP.Notify(src, 'success', Config.Text.SeasonStarted:format(name))
    end
    rolling = false
    return true
end

-- Mudança automática quando a temporada acaba.
CreateThread(function()
    while true do
        Wait(60000)
        if endsAt and os.time() >= endsAt then Seasons.Rollover() end
    end
end)

-- Só consola ou admins (ace "command.pvp_newseason"): fecha já a temporada atual e abre a seguinte.
RegisterCommand('pvp_newseason', function(source)
    local ok = Seasons.Rollover()
    local text = ok and ('Nova temporada: %s'):format(name) or 'Não foi possível mudar de temporada (ver consola).'
    if source == 0 then print(text) else PVP.Notify(source, ok and 'success' or 'error', text) end
end, true)

assert(Seasons.SoftReset(Ranks.StartMMR) == Ranks.StartMMR and Seasons.SoftReset(Ranks.StartMMR + 1000) == math.floor(Ranks.StartMMR + 1000 * C.Keep))
local top = Ranks.List[#Ranks.List] -- o rank mais alto vem primeiro no CASE (segue a tabela de shared/ranks.lua)
assert(rankCase():find(("CASE WHEN mmr >= %d THEN '%s'"):format(top.min, top.id), 1, true))
