-- Ranks: um rank por faixa de MMR, sem divisões (Bronze → Prata → ... → Mestre). O MMR guardado na BD não muda;
-- só a tabela de limites. Os limites novos são todos iguais ou mais baixos do que os antigos (com divisões), por isso
-- ninguém desce de rank com a mudança (assert em baixo).
Ranks = {
    StartMMR = 0, -- todos começam em Bronze
    WinPoints = 28,
    LossPoints = 20,
    AbandonPenalty = 50,
    -- Bónus de desempenho no fim da partida (só quem a acabou; usado em server/game.lua, Game.MmrBreakdown).
    -- Cada parte tem o seu limite e o total também: quem joga bem ganha mais (até +Max) e perde menos.
    Performance = {
        PerKill = 1, KillsMax = 8,             -- +1 por abate
        AssistsPer = 2, AssistsMax = 3,        -- +1 a cada 2 assistências
        HeadshotsPer = 3, HeadshotsMax = 3,    -- +1 a cada 3 abates à cabeça
        DamagePer = 600, DamageMax = 3,        -- +1 a cada 600 de dano
        Mvp = 4,                               -- MVP da partida
        AboveTeam = 3,                         -- melhor do que a média da própria equipa (abates + assistências / 2)
        Max = 12,                              -- limite total do bónus
    },

    -- Ordenados do mais baixo para o mais alto. max = nil no último rank.
    List = {
        { id = 'bronze',   name = 'Bronze',    color = '#c9824f', min = 0,    max = 149 },
        { id = 'silver',   name = 'Prata',     color = '#b9c6d3', min = 150,  max = 349 },
        { id = 'gold',     name = 'Ouro',      color = '#f2c14e', min = 350,  max = 599 },
        { id = 'platinum', name = 'Platina',   color = '#4fd1c5', min = 600,  max = 899 },
        { id = 'diamond',  name = 'Diamante',  color = '#7b8cff', min = 900,  max = 1249 },
        { id = 'emerald',  name = 'Esmeralda', color = '#3ddc84', min = 1250, max = 1649 },
        { id = 'master',   name = 'Mestre',    color = '#d56bff', min = 1650 },
    },
}

--- Converte MMR em rank + progresso até ao rank seguinte (0-1) e quanto falta (toNext; nil no último).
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
        return result
    end
    result.progress = (mmr - rank.min) / (rank.max + 1 - rank.min)
    result.toNext = rank.max + 1 - mmr
    return result
end

-- Self-check (corre ao iniciar o resource).
do
    local list = Ranks.List
    for i = 2, #list do
        assert(list[i].min == list[i - 1].max + 1, 'ranks sem buracos nem sobreposições')
    end
    assert(list[1].min == 0 and list[#list].max == nil)
    -- Ninguém desce de rank com a tabela nova: limites antigos (com divisões) de cada rank.
    local old = { bronze = 0, silver = 500, gold = 750, platinum = 1000, diamond = 1250, emerald = 1500, master = 1750 }
    for _, r in ipairs(list) do assert(r.min <= old[r.id], 'rank ' .. r.id .. ' ficou mais difícil') end
    assert(Ranks.FromMMR(0).id == 'bronze' and Ranks.FromMMR(0).progress == 0 and Ranks.FromMMR(0).toNext == 150)
    assert(Ranks.FromMMR(149).id == 'bronze' and Ranks.FromMMR(149).toNext == 1)
    assert(Ranks.FromMMR(150).id == 'silver' and Ranks.FromMMR(150).progress == 0)
    assert(Ranks.FromMMR(-50).id == 'bronze')
    assert(Ranks.FromMMR(9000).id == 'master' and Ranks.FromMMR(9000).toNext == nil and Ranks.FromMMR(9000).progress == 1.0)
    for mmr = 0, 2000, 7 do
        local r = Ranks.FromMMR(mmr)
        assert(r.progress >= 0 and r.progress <= 1)
    end
end
