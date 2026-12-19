-- Algoritmo de emparelhamento (funções puras, sem estado nem natives).
-- Entrada: grupos em fila por ordem de chegada { size, mmr (média do grupo), joinedAt (s) }.
-- Saída: duas equipas (listas de grupos) com exatamente teamSize jogadores cada (ou teamSize e sizeB), ou nil.
-- Regras: os grupos nunca são divididos; o grupo há mais tempo à espera entra sempre (sem starvation);
-- só entram grupos dentro da janela de MMR e procura-se o menor desvio entre equipas (todas as partidas contam para o MMR).
Matchmaker = {}

--- Diferença de MMR aceite para quem espera há `wait` segundos.
function Matchmaker.Window(wait)
    local c = Config.Matchmaking
    return math.min(c.MaxMmrRange, c.BaseMmrRange + c.MmrRangeGrowth * (wait // 10))
end

--- sizeB (opcional): tamanho da 2.ª equipa nas partidas alternativas (ex.: 5v4). Sem ele as equipas são iguais.
--- Com tamanhos diferentes, a equipa mais pequena deve ficar SmallTeamEdge de MMR médio acima da maior.
function Matchmaker.Find(entries, teamSize, now, sizeB)
    sizeB = sizeB or teamSize
    local equal = sizeB == teamSize
    local edge = Config.Matchmaking.SmallTeamEdge or 0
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
    if available < teamSize + sizeB then return end

    local a, b = {}, {}
    local targetB = sizeB
    local bestA, bestB, bestDiff = nil, nil, math.huge
    local budget = 20000 -- limite de nós da procura

    -- Devolve true para parar a procura (equilíbrio suficiente ou orçamento esgotado).
    local function search(i, sizeA, sizeB, sumA, sumB)
        budget = budget - 1
        if budget < 0 then return true end

        if sizeA == teamSize and sizeB == targetB then
            local diff
            if equal then
                diff = math.abs(sumA - sumB) / teamSize
            else
                local avgA, avgB = sumA / teamSize, sumB / targetB
                local small, big = avgA, avgB
                if teamSize > targetB then small, big = avgB, avgA end
                diff = math.abs(small - big - edge)
            end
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
        -- Equipas iguais: o âncora fica sempre na equipa A (elimina soluções espelhadas). Desiguais: pode ir para
        -- qualquer uma, mas entra sempre.
        if i == 1 and equal then return false end
        if sizeB + e.size <= targetB then
            b[#b + 1] = e
            if search(i + 1, sizeA, sizeB + e.size, sumA, sumB + weight) then return true end
            b[#b] = nil
        end
        if i == 1 then return false end
        return search(i + 1, sizeA, sizeB, sumA, sumB)
    end

    search(1, 0, 0, 0, 0)
    return bestA, bestB
end

--- Sem combinação exata: monta as equipas pela ordem da fila partindo só os grupos necessários.
--- Devolve duas listas de partes { entry = e, count = n } (n jogadores do grupo e, a contar do início), ou nil.
--- 1.ª passagem: grupos inteiros onde cabem; 2.ª: os que não couberam preenchem os lugares vazios (primeiro a equipa
--- com mais lugares, para o grupo partido ficar o mais junto possível). O que sobra fica na fila.
--- sizeB (opcional): tamanho da 2.ª equipa (partidas alternativas); force: ignora SplitAfter.
function Matchmaker.FindSplit(entries, teamSize, now, sizeB, force)
    sizeB = sizeB or teamSize
    local anchor = entries[1]
    if not anchor or (not force and now - anchor.joinedAt < (Config.Matchmaking.SplitAfter or 0)) then return end
    local total = 0
    for _, e in ipairs(entries) do total = total + e.size end
    if total < teamSize + sizeB then return end

    local teams, room = { {}, {} }, { teamSize, sizeB }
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

--- Combinações possíveis, da maior para a mais pequena; para o mesmo total, equipas iguais primeiro.
--- Formats(5, 1) = { {5,5}, {5,4}, {4,4}, {4,3}, {3,3}, {3,2}, {2,2}, {2,1}, {1,1} }
function Matchmaker.Formats(maxTeam, maxDiff)
    local list = {}
    for a = maxTeam, 1, -1 do
        for b = a, math.max(1, a - (maxDiff or 1)), -1 do list[#list + 1] = { a, b } end
    end
    table.sort(list, function(x, y)
        if x[1] + x[2] ~= y[1] + y[2] then return x[1] + x[2] > y[1] + y[2] end
        return x[1] - x[2] < y[1] - y[2]
    end)
    return list
end

--- Partida alternativa (não há jogadores para a normal): o primeiro formato da lista que cabe nos jogadores disponíveis.
--- formats = { {5,4}, {4,4}, ... }. Em cada formato tenta primeiro sem partir grupos (Find, com MMR) e só depois partindo
--- o mínimo (FindSplit). Devolve { a, b, format = '5v4', teamA, teamB, split } com as equipas em partes
--- { entry, count, offset } (a mesma forma do FindSplit), ou nil.
function Matchmaker.FindAlternative(entries, formats, now)
    local total = 0
    for _, e in ipairs(entries) do total = total + e.size end
    local function parts(list)
        local out = {}
        for i, e in ipairs(list) do out[i] = { entry = e, count = e.size, offset = 0 } end
        return out
    end
    -- 1.ª passagem: grupos inteiros (amigos juntos têm prioridade sobre uma partida maior).
    -- 2.ª passagem: só se nenhum formato der sem partir, parte um grupo, e nunca para os dois lados.
    for pass = 1, 2 do
        for _, f in ipairs(formats or {}) do
            local a, b = f[1], f[2]
            if a and b and a >= 1 and b >= 1 and a + b <= total then
                local res = { a = a, b = b, format = ('%dv%d'):format(a, b) }
                if pass == 1 then
                    local A, B = Matchmaker.Find(entries, a, now, b)
                    if A then
                        res.teamA, res.teamB = parts(A), parts(B)
                        return res
                    end
                else
                    local A, B = Matchmaker.FindSplit(entries, a, now, b, true)
                    local inA = {}
                    for _, part in ipairs(A or {}) do inA[part.entry] = true end
                    for _, part in ipairs(B or {}) do if inA[part.entry] then A = nil end end
                    if A then
                        res.teamA, res.teamB, res.split = A, B, true
                        return res
                    end
                end
            end
        end
    end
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

    -- Partidas alternativas (só aviso se falhar, como os grupos partidos).
    local okAlt, errAlt = pcall(function()
        local formats = Matchmaker.Formats(5, 1)
        assert(#formats == 9 and formats[1][1] == 5 and formats[1][2] == 5 and formats[2][2] == 4 and formats[9][1] == 1)
        local function count(team) local n = 0 for _, x in ipairs(team) do n = n + x.count end return n end
        for _, c in ipairs({
            { sizes = { 5, 4 }, format = '5v4', split = false },
            { sizes = { 4, 4, 1 }, format = '5v4', split = false },
            { sizes = { 3, 3, 3 }, format = '3v3', split = false }, -- grupos inteiros antes de 4v3 partido
            { sizes = { 4, 3, 2 }, format = '5v4', split = false },
            { sizes = { 5, 2, 1, 1 }, format = '5v4', split = false },
            { sizes = { 3 } },
            { sizes = { 4, 2, 2 }, format = '4v4', split = false },
            { sizes = { 4, 2, 1 }, format = '4v3', split = false },
            { sizes = { 2, 2, 1, 1 }, format = '3v3', split = false },
            { sizes = { 2, 2, 1 }, format = '3v2', split = false },
            { sizes = { 3, 2 }, format = '3v2', split = false },
            { sizes = { 3, 3 }, format = '3v3', split = false },
            { sizes = { 2, 2 }, format = '2v2', split = false },
            { sizes = { 2, 1 }, format = '2v1', split = false },
            { sizes = { 1, 1 }, format = '1v1', split = false },
            { sizes = { 5, 4, 1 }, format = '5v5', split = false },
            { sizes = { 1 } },
        }) do
            local list = {}
            for i, s in ipairs(c.sizes) do list[i] = e(s, 1000) end
            local r = Matchmaker.FindAlternative(list, formats, 0)
            local name = table.concat(c.sizes, ',')
            if not c.format then
                assert(not r, name .. ': sem jogadores para nenhum formato')
            else
                assert(r and r.format == c.format, name .. ': formato ' .. c.format .. ' (veio ' .. tostring(r and r.format) .. ')')
                assert(count(r.teamA) == r.a and count(r.teamB) == r.b, name .. ': tamanhos das equipas')
                assert((r.split == true) == c.split, name .. ': grupos partidos?')
            end
        end
        -- 2v1: a equipa de 1 fica com o jogador mais forte (SmallTeamEdge).
        local A, B = Matchmaker.Find({ e(1, 1000), e(1, 1000), e(1, 1300) }, 2, 600, 1)
        assert(A and B and #B == 1 and B[1].mmr == 1300, 'equipa mais pequena fica com o MMR mais alto')
    end)
    if not okAlt then print('^3[pvp] autoverificação do matchmaking (partidas alternativas) falhou: ' .. tostring(errAlt) .. '^7') end

    -- Equilíbrio (janela já alargada): 2v2 deve sair {1200, 800} contra {1000, 1000}.
    A, B = Matchmaker.Find({ e(1, 1200), e(1, 1000), e(1, 1000), e(1, 800) }, 2, 600)
    assert(A[1].mmr == 1200 and A[2].mmr == 800, 'equipas equilibradas por MMR médio')
end
