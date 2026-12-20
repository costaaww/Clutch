-- Regras das partidas do torneio oficial (partidas lançadas por /torneio partida iniciar: match.tournament).
-- Usadas por server/game.lua em vez das regras normais; as partidas normais não mudam. Funções puras, testadas no fim.
--
-- Rondas: 5 de cada lado (10 em tempo regulamentar), troca de lados antes da ronda 6. Ganha quem chegar a 6.
-- Empate 5-5 → prolongamento em blocos de 2 rondas (cada equipa defende uma e ataca outra; troca de lados a cada
-- ronda do prolongamento, a partir da 12). Ganha quem vencer as 2 rondas de um bloco (= 2 rondas de vantagem);
-- 1-1 no bloco → novo bloco. Não há limite de blocos.
-- Armas: sem fase de compra. Rondas 1 e 6 só Pistola .50. Nas outras (prolongamento incluído) cada jogador escolhe
-- uma das armas de Weapons num menu (abre sozinho; TAB/Esc abre e fecha); a escolha fica até ele trocar.
-- Equipamento no início de cada ronda: colete e medkit infinitos (usar não gasta), 2 adrenalinas (energéticos).
TournamentRules = {}
local R = TournamentRules

R.Regulation = 10      -- rondas do tempo regulamentar (5 a atacar + 5 a defender)
R.Half = 5             -- troca de lados antes da ronda Half + 1
R.ToWin = 6            -- em tempo regulamentar ganha a primeira equipa a 6
R.OvertimeLead = 2     -- no prolongamento ganha quem tiver esta vantagem (só acontece no fim de um bloco de 2)
R.Pistol = 'pistol50'  -- única arma (fora a faca) nas rondas de pistola e secundária nas outras
R.Weapons = { 'specialcarbine', 'bullpuprifle', 'specialcarbine_mk2', 'bullpuprifle_mk2', 'advancedrifle' }
R.DefaultWeapon = 'specialcarbine' -- quem ainda não escolheu
R.Items = { vest = 1, medkit = 1, adrenaline = 2 } -- repostos no início de cada ronda
R.Infinite = { vest = true, medkit = true }          -- usar não gasta
R.PrepTime = 12        -- segundos de preparação nas rondas com escolha de arma (nas de pistola: Config.Game.BuyTime)

local ALLOWED = {}
for _, id in ipairs(R.Weapons) do ALLOWED[id] = true end
local OTHER = { attackers = 'defenders', defenders = 'attackers' }

function R.Allowed(id) return ALLOWED[id] == true end
function R.IsOvertime(round) return round > R.Regulation end

--- Ronda só com .50 (a primeira de cada metade; nunca no prolongamento).
function R.IsPistolRound(round) return round == 1 or round == R.Half + 1 end

--- As equipas trocam de lado no início desta ronda? Antes da 6 e, no prolongamento, antes de cada ronda a partir da 12
--- (a 11 continua com os lados da segunda metade): em cada bloco cada equipa joga um lado de cada vez.
function R.SwapsBefore(round) return round == R.Half + 1 or round > R.Regulation + 1 end

--- Bloco do prolongamento (1, 2, ...) e se é a 1.ª ou 2.ª ronda dele; nil em tempo regulamentar.
function R.Block(round)
    if not R.IsOvertime(round) then return nil end
    local k = round - R.Regulation
    return (k + 1) // 2, (k - 1) % 2 + 1
end

--- Vencedor da partida depois de jogada a ronda `round` (score por lado, já com essa ronda), ou nil.
function R.Winner(score, round)
    for _, side in ipairs({ 'attackers', 'defenders' }) do
        if round <= R.Regulation then
            if score[side] >= R.ToWin then return side end
        elseif score[side] - score[OTHER[side]] >= R.OvertimeLead then
            return side
        end
    end
end

--- Que lados ganham a partida se vencerem a ronda `round` (ainda por jogar)? { attackers = bool, defenders = bool }.
function R.MatchPoint(score, round)
    local out = {}
    for _, side in ipairs({ 'attackers', 'defenders' }) do
        local s = { attackers = score.attackers, defenders = score.defenders }
        s[side] = s[side] + 1
        out[side] = R.Winner(s, round) == side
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
function R.Info(round, score, phase)
    local block, inBlock = R.Block(round)
    local mp = (phase == 'buy' or phase == 'live') and R.MatchPoint(score, round) or { attackers = false, defenders = false }
    return {
        regulation = R.Regulation, half = R.Half, toWin = R.ToWin,
        overtime = block ~= nil, block = block or false, blockRound = inBlock or false,
        pistol = R.IsPistolRound(round),
        matchpoint = mp,
    }
end

-- ------------------------------------------------------------------ autoverificações
do
    local function sc(a, d) return { attackers = a, defenders = d } end
    -- rondas de pistola e troca de lados
    assert(R.IsPistolRound(1) and R.IsPistolRound(6) and not R.IsPistolRound(2) and not R.IsPistolRound(5))
    assert(not R.IsPistolRound(11) and not R.IsPistolRound(12) and not R.IsPistolRound(10))
    for r = 1, 10 do assert(R.SwapsBefore(r) == (r == 6), 'troca só antes da 6 em tempo regulamentar') end
    assert(not R.SwapsBefore(11) and R.SwapsBefore(12) and R.SwapsBefore(13) and R.SwapsBefore(14))
    -- blocos do prolongamento
    assert(R.Block(10) == nil)
    do local b, i = R.Block(11); assert(b == 1 and i == 1) end
    do local b, i = R.Block(12); assert(b == 1 and i == 2) end
    do local b, i = R.Block(13); assert(b == 2 and i == 1) end
    do local b, i = R.Block(16); assert(b == 3 and i == 2) end
    -- vencedor em tempo regulamentar
    assert(R.Winner(sc(6, 0), 6) == 'attackers' and R.Winner(sc(4, 6), 10) == 'defenders')
    assert(R.Winner(sc(5, 4), 9) == nil and R.Winner(sc(5, 5), 10) == nil, '5-5 vai a prolongamento')
    -- prolongamento: 6-5 não chega; 7-5 ganha; 6-6 continua; 8-6 ganha
    assert(R.Winner(sc(6, 5), 11) == nil and R.Winner(sc(7, 5), 12) == 'attackers' and R.Winner(sc(6, 6), 12) == nil)
    assert(R.Winner(sc(7, 6), 13) == nil and R.Winner(sc(6, 8), 14) == 'defenders')
    -- matchpoint
    do local m = R.MatchPoint(sc(5, 4), 10); assert(m.attackers and not m.defenders) end
    do local m = R.MatchPoint(sc(4, 4), 9); assert(not m.attackers and not m.defenders) end
    do local m = R.MatchPoint(sc(5, 3), 9); assert(m.attackers and not m.defenders) end
    do local m = R.MatchPoint(sc(5, 5), 11); assert(not m.attackers and not m.defenders, '1.ª ronda do bloco não fecha') end
    do local m = R.MatchPoint(sc(5, 6), 12); assert(m.defenders and not m.attackers, 'quem ganhou a 1.ª do bloco fecha na 2.ª') end
    do local m = R.MatchPoint(sc(6, 6), 13); assert(not m.attackers and not m.defenders) end
    -- simulação de uma partida inteira com prolongamento: os pontos seguem a equipa (como Game.SwapSides)
    do
        local score, side = sc(0, 0), { A = 'attackers', B = 'defenders' }
        local wins = { 'A', 'A', 'B', 'A', 'B', 'B', 'A', 'B', 'A', 'B', -- 5-5
                       'A', 'B', -- bloco 1: 1-1
                       'B', 'B' } -- bloco 2: B ganha 8-6
        local winner, last
        for r, who in ipairs(wins) do
            if R.SwapsBefore(r) then
                score.attackers, score.defenders = score.defenders, score.attackers
                side.A, side.B = side.B, side.A
            end
            assert(winner == nil, 'a partida já tinha acabado')
            score[side[who]] = score[side[who]] + 1
            winner, last = R.Winner(score, r), r
        end
        assert(last == 14 and winner == side.B and score[side.B] == 8 and score[side.A] == 6)
        -- cada equipa defendeu e atacou uma vez em cada bloco
        assert(side.A == 'attackers' or side.A == 'defenders')
    end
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
        local o = R.Info(12, sc(6, 5), 'live'); assert(o.overtime and o.block == 1 and o.blockRound == 2 and o.matchpoint.attackers)
        assert(R.Info(6, sc(2, 3), 'buy').pistol)
    end
end
