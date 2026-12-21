-- Regras das partidas do torneio oficial (partidas lançadas por /torneio partida iniciar: match.tournament).
-- Usadas por server/game.lua em vez das regras normais; as partidas normais não mudam. Funções puras, testadas no fim.
--
-- Rondas: 5 de cada lado (10 em tempo regulamentar), troca de lados antes da ronda 6. Ganha quem chegar a 6.
-- Empate 5-5 → prolongamento: os lados trocam a cada ronda (a 11 mantém os da 2.ª metade, depois troca antes de cada
-- uma), por isso cada equipa defende uma e ataca a seguinte. Ganha quem vencer 2 rondas de prolongamento seguidas,
-- sejam elas quais forem (A, B, B → B ganha; A, B, A, B → continua). Sem limite. (Antonio, 20/12 23:50.)
-- Armas: sem fase de compra. Rondas 1 e 6 só Pistola .50. Nas outras (prolongamento incluído) cada jogador escolhe
-- uma das armas de Weapons num menu (abre sozinho; TAB/Esc abre e fecha); a escolha fica até ele trocar.
-- Equipamento no início de cada ronda: colete e medkit infinitos (usar não gasta), 2 adrenalinas (energéticos).
-- TournamentRules = regras do torneio (5 de cada lado). TournamentRules.New(n) = as mesmas regras com n rondas de cada
-- lado (partidas de teste: /torneio teste rondas:n; .50 nas rondas 1 e n+1, ganha a n+1, prolongamento igual).
local OTHER = { attackers = 'defenders', defenders = 'attackers' }

local function make(half)
local R = {}

R.Regulation = half * 2 -- rondas do tempo regulamentar (5 a atacar + 5 a defender)
R.Half = half           -- troca de lados antes da ronda Half + 1
R.ToWin = half + 1      -- em tempo regulamentar ganha a primeira equipa a 6
R.OvertimeStreak = 2   -- no prolongamento ganha quem vencer este número de rondas seguidas
R.Pistol = 'pistol50'  -- única arma (fora a faca) nas rondas de pistola e secundária nas outras
R.Weapons = { 'specialcarbine', 'bullpuprifle', 'specialcarbine_mk2', 'bullpuprifle_mk2', 'advancedrifle' }
R.DefaultWeapon = 'specialcarbine' -- quem ainda não escolheu
R.Items = { vest = 1, medkit = 1, adrenaline = 2 } -- repostos no início de cada ronda
R.Infinite = { vest = true, medkit = true }          -- usar não gasta
R.PrepTime = 12        -- segundos de preparação nas rondas com escolha de arma (nas de pistola: Config.Game.BuyTime)

local ALLOWED = {}
for _, id in ipairs(R.Weapons) do ALLOWED[id] = true end

function R.Allowed(id) return ALLOWED[id] == true end
function R.IsOvertime(round) return round > R.Regulation end

--- Ronda só com .50 (a primeira de cada metade; nunca no prolongamento).
function R.IsPistolRound(round) return round == 1 or round == R.Half + 1 end

--- As equipas trocam de lado no início desta ronda? Antes da 6 e, no prolongamento, antes de cada ronda a partir da 12
--- (a 11 continua com os lados da segunda metade): em cada bloco cada equipa joga um lado de cada vez.
function R.SwapsBefore(round) return round == R.Half + 1 or round > R.Regulation + 1 end

--- Número da ronda dentro do prolongamento (1, 2, ...); nil em tempo regulamentar.
function R.OvertimeRound(round)
    return R.IsOvertime(round) and round - R.Regulation or nil
end

--- Rondas de prolongamento seguidas ganhas por cada equipa ({ attackers, defenders }, como o score: trocam de lado
--- com as equipas em Game.SwapSides). Atualiza depois de jogada a ronda `round` com vencedor `winner`.
function R.NewStreak() return { attackers = 0, defenders = 0 } end
function R.UpdateStreak(streak, round, winner)
    if not R.IsOvertime(round) then return streak end
    streak[winner] = streak[winner] + 1
    streak[OTHER[winner]] = 0
    return streak
end

--- Vencedor da partida depois de jogada a ronda `round` (score e streak por lado, já com essa ronda), ou nil.
function R.Winner(score, round, streak)
    for _, side in ipairs({ 'attackers', 'defenders' }) do
        if round <= R.Regulation then
            if score[side] >= R.ToWin then return side end
        elseif streak and streak[side] >= R.OvertimeStreak then
            return side
        end
    end
end

--- Que lados ganham a partida se vencerem a ronda `round` (ainda por jogar)? { attackers = bool, defenders = bool }.
function R.MatchPoint(score, round, streak)
    local out = {}
    for _, side in ipairs({ 'attackers', 'defenders' }) do
        local s = { attackers = score.attackers, defenders = score.defenders }
        s[side] = s[side] + 1
        local k = streak and { attackers = streak.attackers, defenders = streak.defenders } or R.NewStreak()
        R.UpdateStreak(k, round, side)
        out[side] = R.Winner(s, round, k) == side
    end
    return out
end

--- Armas e equipamento de um jogador no início da ronda (pl.choice = arma escolhida no menu).
function R.Loadout(pl, round)
    pl.pistol = R.Pistol
    pl.primary = not R.IsPistolRound(round) and (R.Allowed(pl.choice) and pl.choice or R.DefaultWeapon) or nil
    pl.items = {}
    for id, n in pairs(R.Items) do pl.items[id] = n end
    pl.bought = {}
end

--- O que a NUI (HUD do jogador e do espectador) precisa de saber da ronda. phase = fase atual da partida.
function R.Info(round, score, phase, streak)
    local ot = R.OvertimeRound(round)
    local mp = (phase == 'buy' or phase == 'live') and R.MatchPoint(score, round, streak) or { attackers = false, defenders = false }
    return {
        regulation = R.Regulation, half = R.Half, toWin = R.ToWin,
        overtime = ot ~= nil, otRound = ot or false,
        pistol = R.IsPistolRound(round),
        matchpoint = mp,
    }
end

return R
end -- make

TournamentRules = make(5)

--- Regras com n rondas de cada lado (1 a 5; partidas de teste). Fora disso devolve as normais.
function TournamentRules.New(half)
    half = math.tointeger(tonumber(half))
    if not half or half < 1 or half >= 5 then return TournamentRules end
    local r = make(half)
    r.New = TournamentRules.New
    return r
end

-- ------------------------------------------------------------------ autoverificações
do
    local R = TournamentRules
    -- teste curto: 2 de cada lado → .50 nas rondas 1 e 3, troca antes da 3, ganha a 3, prolongamento depois da 4
    do
        local S = TournamentRules.New(2)
        assert(S.Regulation == 4 and S.ToWin == 3 and S.IsPistolRound(1) and S.IsPistolRound(3) and not S.IsPistolRound(2))
        assert(S.SwapsBefore(3) and not S.SwapsBefore(5) and S.SwapsBefore(6) and S.IsOvertime(5) and not R.IsOvertime(5))
        assert(S.Winner({ attackers = 3, defenders = 1 }, 4) == 'attackers' and S.Winner({ attackers = 2, defenders = 2 }, 4) == nil)
        assert(S.MatchPoint({ attackers = 2, defenders = 1 }, 4).attackers and S.Info(3, { attackers = 1, defenders = 1 }, 'buy').pistol)
        assert(TournamentRules.New(5) == R and TournamentRules.New('x') == R and TournamentRules.New(1).Regulation == 2)
        assert(R.Regulation == 10 and R.ToWin == 6, 'a regra normal não muda')
    end
    local function sc(a, d) return { attackers = a, defenders = d } end
    -- rondas de pistola e troca de lados
    assert(R.IsPistolRound(1) and R.IsPistolRound(6) and not R.IsPistolRound(2) and not R.IsPistolRound(5))
    assert(not R.IsPistolRound(11) and not R.IsPistolRound(12) and not R.IsPistolRound(10))
    for r = 1, 10 do assert(R.SwapsBefore(r) == (r == 6), 'troca só antes da 6 em tempo regulamentar') end
    assert(not R.SwapsBefore(11) and R.SwapsBefore(12) and R.SwapsBefore(13) and R.SwapsBefore(14))
    assert(R.OvertimeRound(10) == nil and R.OvertimeRound(11) == 1 and R.OvertimeRound(14) == 4)
    -- vencedor em tempo regulamentar
    assert(R.Winner(sc(6, 0), 6) == 'attackers' and R.Winner(sc(4, 6), 10) == 'defenders')
    assert(R.Winner(sc(5, 4), 9) == nil and R.Winner(sc(5, 5), 10) == nil, '5-5 vai a prolongamento')
    -- prolongamento: conta só a sequência (6-5 com 1 seguida não chega; 2 seguidas ganha)
    assert(R.Winner(sc(6, 5), 11, sc(1, 0)) == nil and R.Winner(sc(7, 5), 12, sc(2, 0)) == 'attackers')
    assert(R.Winner(sc(6, 6), 12, sc(0, 1)) == nil)
    -- matchpoint
    do local m = R.MatchPoint(sc(5, 4), 10); assert(m.attackers and not m.defenders) end
    do local m = R.MatchPoint(sc(4, 4), 9); assert(not m.attackers and not m.defenders) end
    do local m = R.MatchPoint(sc(5, 3), 9); assert(m.attackers and not m.defenders) end
    do local m = R.MatchPoint(sc(5, 5), 11, R.NewStreak()); assert(not m.attackers and not m.defenders, '1.ª ronda do prolongamento não fecha') end
    do local m = R.MatchPoint(sc(5, 6), 12, sc(0, 1)); assert(m.defenders and not m.attackers, 'quem ganhou a anterior fecha') end
    do local m = R.MatchPoint(sc(7, 7), 15, sc(1, 0)); assert(m.attackers and not m.defenders) end
    -- simulação de partidas inteiras: pontos e sequência seguem a equipa (como Game.SwapSides)
    local function play(wins)
        local score, streak, side = sc(0, 0), R.NewStreak(), { A = 'attackers', B = 'defenders' }
        local winner, last
        for r, who in ipairs(wins) do
            assert(winner == nil, 'a partida já tinha acabado na ronda ' .. tostring(last))
            if R.SwapsBefore(r) then
                score.attackers, score.defenders = score.defenders, score.attackers
                streak.attackers, streak.defenders = streak.defenders, streak.attackers
                side.A, side.B = side.B, side.A
            end
            score[side[who]] = score[side[who]] + 1
            R.UpdateStreak(streak, r, side[who])
            winner, last = R.Winner(score, r, streak), r
        end
        local team = winner == side.A and 'A' or winner == side.B and 'B' or nil
        return team, last, score[side.A], score[side.B]
    end
    local reg = { 'A', 'A', 'B', 'A', 'B', 'B', 'A', 'B', 'A', 'B' } -- 5-5
    local function with(...) local t = { table.unpack(reg) } for _, w in ipairs({ ... }) do t[#t + 1] = w end return t end
    do local t, r, a, b = play(with('A', 'B', 'B')); assert(t == 'B' and r == 13 and a == 6 and b == 7, 'A, B, B → B ganha') end
    do local t, r = play(with('A', 'B', 'A', 'B')); assert(t == nil and r == 14, 'A, B, A, B continua') end
    do local t, r = play(with('A', 'A')); assert(t == 'A' and r == 12) end
    do local t, r = play(with('B', 'A', 'B', 'A', 'A')); assert(t == 'A' and r == 15) end
    do local t, r = play({ 'A', 'A', 'A', 'A', 'A', 'A' }); assert(t == 'A' and r == 6, '6-0') end
    -- equipamento
    do
        local pl = { choice = 'advancedrifle' }
        R.Loadout(pl, 1); assert(pl.pistol == 'pistol50' and pl.primary == nil and pl.items.vest == 1 and pl.items.adrenaline == 2)
        R.Loadout(pl, 2); assert(pl.primary == 'advancedrifle')
        R.Loadout(pl, 6); assert(pl.primary == nil)
        R.Loadout(pl, 11); assert(pl.primary == 'advancedrifle', 'no prolongamento é à escolha')
        pl.choice = 'rpg'; R.Loadout(pl, 3); assert(pl.primary == R.DefaultWeapon)
        local fresh = {}; R.Loadout(fresh, 2); assert(fresh.primary == R.DefaultWeapon)
        assert(R.Allowed('bullpuprifle_mk2') and not R.Allowed('pistol50') and #R.Weapons == 5)
    end
    -- info para a NUI
    do
        local i = R.Info(10, sc(5, 4), 'buy'); assert(i.matchpoint.attackers and not i.overtime and not i.pistol)
        local e = R.Info(10, sc(6, 4), 'end'); assert(not e.matchpoint.attackers and not e.matchpoint.defenders)
        local o = R.Info(12, sc(6, 5), 'live', sc(1, 0)); assert(o.overtime and o.otRound == 2 and o.matchpoint.attackers and not o.matchpoint.defenders)
        assert(R.Info(6, sc(2, 3), 'buy').pistol)
    end
end
