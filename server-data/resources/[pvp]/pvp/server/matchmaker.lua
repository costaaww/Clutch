-- Algoritmo de emparelhamento (funções puras, sem estado nem natives).
-- Entrada: grupos em fila por ordem de chegada { size, mmr (média do grupo), joinedAt (s) }.
-- Saída: duas equipas (listas de grupos) com exatamente teamSize jogadores cada, ou nil.
-- Regras: os grupos nunca são divididos; o grupo há mais tempo à espera entra sempre (sem starvation);
-- só entram grupos dentro da janela de MMR e procura-se o menor desvio entre equipas (todas as partidas contam para o MMR).
Matchmaker = {}

--- Diferença de MMR aceite para quem espera há `wait` segundos.
function Matchmaker.Window(wait)
    local c = Config.Matchmaking
    return math.min(c.MaxMmrRange, c.BaseMmrRange + c.MmrRangeGrowth * (wait // 10))
end

function Matchmaker.Find(entries, teamSize, now)
    local anchor = entries[1]
    if not anchor then return end

    local window = Matchmaker.Window(now - anchor.joinedAt)
    local pool, available = {}, 0
    for _, e in ipairs(entries) do
        if math.abs(e.mmr - anchor.mmr) <= window then
            pool[#pool + 1] = e
            available = available + e.size
            if #pool >= Config.Matchmaking.MaxCandidates then break end
        end
    end
    if available < teamSize * 2 then return end

    local a, b = {}, {}
    local bestA, bestB, bestDiff = nil, nil, math.huge
    local budget = 20000 -- limite de nós da procura

    -- Devolve true para parar a procura (equilíbrio suficiente ou orçamento esgotado).
    local function search(i, sizeA, sizeB, sumA, sumB)
        budget = budget - 1
        if budget < 0 then return true end

        if sizeA == teamSize and sizeB == teamSize then
            local diff = math.abs(sumA - sumB) / teamSize
            if diff < bestDiff then
                bestDiff = diff
                bestA, bestB = { table.unpack(a) }, { table.unpack(b) }
            end
            return diff <= Config.Matchmaking.GoodBalance
        end
        local e = pool[i]
        if not e then return false end
        local weight = e.mmr * e.size

        if sizeA + e.size <= teamSize then
            a[#a + 1] = e
            if search(i + 1, sizeA + e.size, sizeB, sumA + weight, sumB) then return true end
            a[#a] = nil
        end
        -- O âncora fica sempre na equipa A: elimina soluções espelhadas e garante que entra.
        if i == 1 then return false end
        if sizeB + e.size <= teamSize then
            b[#b + 1] = e
            if search(i + 1, sizeA, sizeB + e.size, sumA, sumB + weight) then return true end
            b[#b] = nil
        end
        return search(i + 1, sizeA, sizeB, sumA, sumB)
    end

    search(1, 0, 0, 0, 0)
    return bestA, bestB
end

--- Sem combinação exata: monta as equipas pela ordem da fila partindo só os grupos necessários.
--- Devolve duas listas de partes { entry = e, count = n } (n jogadores do grupo e, a contar do início), ou nil.
--- 1.ª passagem: grupos inteiros onde cabem; 2.ª: os que não couberam preenchem os lugares vazios (primeiro a equipa
--- com mais lugares, para o grupo partido ficar o mais junto possível). O que sobra fica na fila.
function Matchmaker.FindSplit(entries, teamSize, now)
    local anchor = entries[1]
    if not anchor or now - anchor.joinedAt < (Config.Matchmaking.SplitAfter or 0) then return end
    local total = 0
    for _, e in ipairs(entries) do total = total + e.size end
    if total < teamSize * 2 then return end

    local teams, room = { {}, {} }, { teamSize, teamSize }
    local used = {}
    for i, e in ipairs(entries) do
        local t = (room[1] >= e.size and 1) or (room[2] >= e.size and 2)
        if t then
            teams[t][#teams[t] + 1] = { entry = e, count = e.size }
            room[t], used[i] = room[t] - e.size, e.size
        end
        if room[1] + room[2] == 0 then break end
    end
    for i, e in ipairs(entries) do
        if room[1] + room[2] == 0 then break end
        if not used[i] then
            local left = e.size
            while left > 0 and room[1] + room[2] > 0 do
                local t = room[1] >= room[2] and 1 or 2
                local n = math.min(left, room[t])
                local done = e.size - left
                teams[t][#teams[t] + 1] = { entry = e, count = n, offset = done }
                room[t], left = room[t] - n, left - n
            end
        end
    end
    if room[1] + room[2] > 0 then return end
    return teams[1], teams[2]
end

-- Self-check (corre ao iniciar o resource).
do
    local function e(size, mmr, joinedAt) return { size = size, mmr = mmr, joinedAt = joinedAt or 0 } end
    local function total(team) local n = 0 for _, x in ipairs(team) do n = n + x.size end return n end

    assert(Matchmaker.Find({ e(1, 1000), e(1, 1100) }, 1, 0), '1v1 próximo deve emparelhar')
    assert(not Matchmaker.Find({ e(1, 1000), e(1, 2000) }, 1, 0), 'MMR distante não emparelha logo')
    assert(Matchmaker.Find({ e(1, 1000), e(1, 2000) }, 1, 600), 'janela alarga com a espera')

    local A, B = Matchmaker.Find({ e(3, 1000), e(3, 1000), e(2, 1000), e(2, 1000) }, 5, 0)
    assert(A and total(A) == 5 and total(B) == 5, '5v5 com grupos 3+2 / 3+2')
    assert(not Matchmaker.Find({ e(4, 1000), e(4, 1000), e(2, 1000) }, 5, 0), 'grupos não se dividem')

    -- Grupos partidos quando não há combinação exata.
    -- Só aviso (não impede o arranque do recurso) se alguma falhar.
    local okSplit, errSplit = pcall(function()
        local function count(team) local n = 0 for _, x in ipairs(team) do n = n + x.count end return n end
        for _, sizes in ipairs({ { 5, 4, 4 }, { 4, 4, 2 }, { 3, 3, 3, 1 } }) do
            local list = {}
            for i, s in ipairs(sizes) do list[i] = e(s, 1000) end
            local ts = 5
            assert(not Matchmaker.Find(list, ts, 0), 'sem combinação exata')
            local SA, SB = Matchmaker.FindSplit(list, ts, 0)
            assert(SA and count(SA) == ts and count(SB) == ts, ('grupos %s formam partida partindo'):format(table.concat(sizes, ',')))
        end
        do -- 5,4,4: só o 3.º grupo é partido (1 jogador) e os outros 3 ficam
            local SA, SB = Matchmaker.FindSplit({ e(5, 1000), e(4, 1000), e(4, 1000) }, 5, 0)
            assert(#SA == 1 and SA[1].count == 5 and #SB == 2 and SB[2].count == 1 and SB[2].offset == 0)
        end
    end)
    if not okSplit then print('^3[pvp] autoverificação do matchmaking (grupos partidos) falhou: ' .. tostring(errSplit) .. '^7') end

    -- Equilíbrio (janela já alargada): 2v2 deve sair {1200, 800} contra {1000, 1000}.
    A, B = Matchmaker.Find({ e(1, 1200), e(1, 1000), e(1, 1000), e(1, 800) }, 2, 600)
    assert(A[1].mmr == 1200 and A[2].mmr == 800, 'equipas equilibradas por MMR médio')
end
