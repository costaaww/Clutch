-- Ruína: cabeça a prémio. Quem faz Bounty.Kills kills seguidas sem morrer fica marcado: todos são avisados e veem-no no
-- mapa, atualizado a cada BlipSeconds. Quem o deitar abaixo leva o prémio (menos os da squad dele); se aguentar
-- SurviveMinutes recebe parte. Numa safe zone o ponto esconde-se, e ao fim de SafeMinutes seguidos lá dentro perde a marca.
-- A marca vive em st.bounty: sair da Ruína ou do jogo acaba com ela sem pagar a ninguém.
local R = Config.Ruin
local C = R.Bounty
local S = Ruin.Server
local I = Ruin.Inv
local players, notify, fmt = S.players, S.notify, S.fmt

Ruin.Bounty = {}
local B = Ruin.Bounty

local function tag(st) return ('%s #%s'):format(st.name, st.pid) end
local function announce(text, except)
    for src in pairs(players) do if src ~= except then notify(src, text) end end
end

--- Dinheiro sujo na mão; se não couber vai para o stash de recompensas.
local function pay(src, st, n, text) -- text: já com a quantia
    local where = I.Reward(src, st.identifier, 'black_money', n)
    if not where then return notify(src, 'O teu stash de recompensas está cheio.', 'error') end
    notify(src, text, 'success')
    if where == 'stash' then notify(src, 'O dinheiro não coube na mão e foi para o teu stash de recompensas.') end
end

--- Põe st a prémio. prize: por omissão o inicial.
function B.Mark(src, st, prize)
    st.bounty = { prize = prize or C.Prize, at = S.now() }
    announce(('%s está a prémio: $%s'):format(tag(st), fmt(st.bounty.prize)), src)
    notify(src, ('Estás a prémio por $%s. Aguenta %d minutos vivo para receberes metade.'):format(fmt(st.bounty.prize), C.SurviveMinutes))
    print(('[pvp] ruína: %s está a prémio'):format(tag(st)))
end

--- Tira a marca sem pagar.
function B.Clear(st) st.bounty, st.bountyKills = nil, 0 end

--- ks matou st. Entre membros da mesma crew não conta, nem depois de ter morrido também.
function B.Kill(killer, ks, st)
    local crew = S.crewMember(ks.identifier)
    if ks.dead or (crew and crew == S.crewMember(st.identifier)) then return end
    local b = ks.bounty
    if b then
        if b.prize >= C.Max then return end
        b.prize = math.min(C.Max, b.prize + C.PerKill)
        return notify(killer, ('A tua cabeça vale agora $%s.'):format(fmt(b.prize)))
    end
    ks.bountyKills = (ks.bountyKills or 0) + 1
    if ks.bountyKills >= C.Kills then B.Mark(killer, ks) end
end

--- src foi abaixo ou morreu. killer e ks: quem o matou, como no killfeed (nil se não foi ninguém).
function B.Died(src, st, killer, ks)
    local b = st.bounty
    B.Clear(st)
    if not b then return end
    if not ks or S.sameSquad(killer, src) then
        return announce(('%s morreu e já não está a prémio.'):format(tag(st)))
    end
    announce(('%s apanhou %s e ganhou $%s.'):format(tag(ks), tag(st), fmt(b.prize)), killer)
    pay(killer, ks, b.prize, ('Apanhaste %s e ganhaste $%s.'):format(tag(st), fmt(b.prize)))
    print(('[pvp] ruína: %s apanhou %s ($%d)'):format(tag(ks), tag(st), b.prize))
end

--- Escondido no mapa: numa safe zone, ou staff em noclip ou a espectar.
local function hidden(st) return st.safe ~= nil or st.staffHidden == true end

--- 1x por segundo: tempo na safe zone e tempo a aguentar.
function B.Update()
    local t = S.now()
    for src, st in pairs(players) do
        local b = st.bounty
        if b then
            b.safeAt = hidden(st) and (b.safeAt or t) or nil
            if b.safeAt and t - b.safeAt > C.SafeMinutes * 60000 then
                B.Clear(st)
                notify(src, ('Estiveste mais de %d minutos numa safe zone e perdeste o prémio.'):format(C.SafeMinutes), 'error')
                announce(('%s já não está a prémio.'):format(tag(st)), src)
            elseif t - b.at >= C.SurviveMinutes * 60000 then
                B.Clear(st)
                local n = math.floor(b.prize * C.SurviveShare)
                pay(src, st, n, ('Aguentaste com a cabeça a prémio e recebeste $%s.'):format(fmt(n)))
                announce(('%s aguentou com a cabeça a prémio.'):format(tag(st)), src)
            end
        end
    end
end

local lastSig, lastAt = '', 0

--- Os pontos no mapa de todos: logo que a lista muda e, enquanto houver alguém, a cada BlipSeconds.
function B.Push()
    local list, sig = {}, {}
    for src, st in pairs(players) do
        local p = st.bounty and not hidden(st) and st.lastPos
        if p then
            list[#list + 1] = { id = src, name = tag(st), prize = fmt(st.bounty.prize), x = p.x, y = p.y, z = p.z }
            sig[#sig + 1] = src .. ':' .. st.bounty.prize
        end
    end
    table.sort(sig)
    sig = table.concat(sig, ',')
    local t = S.now()
    if sig == lastSig and (sig == '' or t - lastAt < C.BlipSeconds * 1000) then return end
    lastSig, lastAt = sig, t
    for src in pairs(players) do TriggerClientEvent('pvp:ruin:bounty', src, list) end
end

--- /ruina premio <id> [parar]: para testar sem fazer as kills.
function B.Staff(pid, stop)
    local src, st, why = Ruin.Target(pid)
    if not src then return false, why end
    if stop then
        if not st.bounty then return false, 'Esse jogador não está a prémio.' end
        B.Clear(st)
        notify(src, 'Já não estás a prémio.')
        return true, ('%s já não está a prémio.'):format(tag(st))
    end
    if st.bounty then return false, 'Esse jogador já está a prémio.' end
    if st.dead then return false, 'Esse jogador está morto.' end
    B.Mark(src, st)
    return true, ('%s ficou a prémio.'):format(tag(st))
end

CreateThread(function()
    while true do
        Wait(1000)
        B.Update()
        B.Push()
    end
end)
