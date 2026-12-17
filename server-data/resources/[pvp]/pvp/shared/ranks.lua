Ranks = {
    StartMMR = 0, -- todos começam em Bronze I
    Divisions = 3,
    -- Usados pelo sistema de partidas (etapas seguintes).
    WinPoints = 25,
    LossPoints = 20,
    AbandonPenalty = 50,
    -- Bónus de desempenho no fim da partida (só quem a acabou): pontos por abate e pelo MVP, com um limite total.
    Performance = { PerKill = 1, Mvp = 3, Max = 8 },

    -- Ordenados do mais baixo para o mais alto. max = nil no último rank.
    List = {
        { id = 'bronze',   name = 'Bronze',    color = '#b8784a', min = 0,    max = 799 },
        { id = 'silver',   name = 'Prata',     color = '#b4bec8', min = 800,  max = 1199 },
        { id = 'gold',     name = 'Ouro',      color = '#e6b84a', min = 1200, max = 1599 },
        { id = 'platinum', name = 'Platina',   color = '#46c1c4', min = 1600, max = 1999 },
        { id = 'diamond',  name = 'Diamante',  color = '#7d8cff', min = 2000, max = 2399 },
        { id = 'emerald',  name = 'Esmeralda', color = '#34d17d', min = 2400, max = 2799 },
        { id = 'master',   name = 'Mestre',    color = '#d05cff', min = 2800 },
    },
}

local ROMAN = { 'I', 'II', 'III', 'IV', 'V' }

--- Converte MMR em rank + divisão + progresso até à próxima divisão.
function Ranks.FromMMR(mmr)
    mmr = math.max(0, math.floor(tonumber(mmr) or 0))
    local list = Ranks.List
    local rank = list[1]
    for i = #list, 1, -1 do
        if mmr >= list[i].min then
            rank = list[i]
            break
        end
    end

    local result = { id = rank.id, name = rank.name, color = rank.color, mmr = mmr, min = rank.min, max = rank.max }

    if not rank.max then
        result.progress = 1.0
        result.divisionLabel = ''
        return result
    end

    -- Aritmética inteira para os limites das divisões não sofrerem erros de vírgula flutuante.
    local n, span = Ranks.Divisions, rank.max - rank.min + 1
    local division = math.min(n, (mmr - rank.min) * n // span + 1)
    local divStart = rank.min + ((division - 1) * span + n - 1) // n -- ceil
    local divEnd = rank.min + (division * span + n - 1) // n

    result.division = division
    result.divisionLabel = ROMAN[division]
    result.progress = (mmr - divStart) / (divEnd - divStart)
    result.toNext = divEnd - mmr
    return result
end

-- Self-check (corre ao iniciar o resource).
assert(Ranks.FromMMR(0).id == 'bronze' and Ranks.FromMMR(0).division == 1)
assert(Ranks.FromMMR(799).id == 'bronze' and Ranks.FromMMR(799).division == 3 and Ranks.FromMMR(799).toNext == 1)
assert(Ranks.FromMMR(266).division == 1 and Ranks.FromMMR(266).toNext == 1 and Ranks.FromMMR(267).division == 2)
assert(Ranks.FromMMR(800).id == 'silver' and Ranks.FromMMR(800).division == 1)
assert(Ranks.FromMMR(-50).id == 'bronze')
assert(Ranks.FromMMR(9000).id == 'master' and Ranks.FromMMR(9000).toNext == nil)
