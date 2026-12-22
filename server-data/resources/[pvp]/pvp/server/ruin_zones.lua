-- Ruína: zona vermelha e zona azul. Mudam de sítio a cada Zones.Minutes; com pouca gente só há uma. O servidor vê quem está
-- lá dentro (pela posição), conta as kills de cada um e paga: Zones.Kill por kill e o prémio a quem matou mais quando mudam.
-- Na azul só se usa a Zones.Blue.weapon, não se revista nem se carrega ninguém e fica-se pouco tempo no chão.
local R = Config.Ruin
local C = R.Zones
local S = Ruin.Server
local I = Ruin.Inv
local players = S.players

Ruin.Zones = {}
local Z = Ruin.Zones

local KINDS = { 'red', 'blue' }
local active = {}  -- [kind] = { x, y, z, name, index, kills = { [identifier] = { name, pid, kills, at } } }
local last = {}    -- sítios da volta anterior: { [índice] = true }
local endsAt = 0

--- 'red', 'blue' ou nil: a zona onde fica pos.
function Z.At(pos)
    for _, kind in ipairs(KINDS) do
        local z = active[kind]
        if z and #(pos - vector3(z.x, z.y, z.z)) <= C.Radius then return kind end
    end
    return nil
end

--- Segundos no chão de quem morre em pos.
function Z.DownSeconds(pos) return Z.At(pos) == 'blue' and C.Blue.downSeconds or R.DownSeconds end

--- Nesta zona só vale a arma dela? (weapon = hash sem sinal)
local BLUE_WEAPON = GetHashKey(C.Blue.weapon) & 0xFFFFFFFF
function Z.WeaponBlocked(posA, posB, weapon)
    return weapon ~= BLUE_WEAPON and (Z.At(posA) == 'blue' or Z.At(posB) == 'blue')
end

--- Quem matou mais nesta zona, do primeiro para o último (empate: quem lá chegou primeiro).
local function ranking(z)
    local list = {}
    for identifier, k in pairs(z.kills) do list[#list + 1] = { identifier = identifier, name = k.name, pid = k.pid, kills = k.kills, at = k.at } end
    table.sort(list, function(a, b)
        if a.kills ~= b.kills then return a.kills > b.kills end
        return a.at < b.at
    end)
    return list
end

local function payload()
    local out = { left = math.max(0, endsAt - S.now()) }
    for _, kind in ipairs(KINDS) do
        local z = active[kind]
        if z then out[kind] = { x = z.x, y = z.y, z = z.z, name = z.name } end
    end
    return out
end

--- O painel de quem está dentro de uma zona (ou false, ao sair dela).
local function push(src, st)
    local z = st.zone and active[st.zone]
    if not z then TriggerClientEvent('pvp:ruin:zone', src, false) return end
    local list, mine, place = ranking(z), 0, 0
    for i, k in ipairs(list) do
        if k.identifier == st.identifier then mine, place = k.kills, i break end
    end
    TriggerClientEvent('pvp:ruin:zone', src, {
        kind = st.zone, name = z.name, left = math.max(0, endsAt - S.now()), kills = mine, place = place,
        leader = list[1] and { name = list[1].name, pid = list[1].pid, kills = list[1].kills } or nil,
    })
end

--- Quem está em que zona (1x por segundo). Quem está no chão continua onde morreu.
function Z.Update()
    for src, st in pairs(players) do
        if not st.dead then
            local kind = not st.staffHidden and st.lastPos and Z.At(st.lastPos) or nil
            if kind ~= st.zone then
                st.zone = kind
                push(src, st)
            end
        end
    end
end

--- ks matou alguém que estava em pos.
function Z.Killed(killer, ks, pos)
    local kind = Z.At(pos)
    if not kind then return end
    local z = active[kind]
    local k = z.kills[ks.identifier] or { kills = 0 }
    z.kills[ks.identifier] = k
    k.name, k.pid, k.kills, k.at = ks.name, ks.pid, k.kills + 1, S.now()
    I.Reward(killer, ks.identifier, 'black_money', C.Kill)
    for src, st in pairs(players) do
        if st.zone == kind then push(src, st) end
    end
end

--- O prémio de cada zona vai para quem matou mais e ainda está na Ruína.
local function prizes()
    for _, kind in ipairs(KINDS) do
        local z = active[kind]
        for _, k in ipairs(z and ranking(z) or {}) do
            local src
            for s, st in pairs(players) do if st.identifier == k.identifier then src = s break end end
            if src then
                local item, n = table.unpack(kind == 'red' and C.Red.prize or C.Blue.prize)
                local where = I.Reward(src, k.identifier, item, n)
                if where then
                    local text = ('Ganhaste a %s com %d kills.'):format(kind == 'red' and 'zona vermelha' or 'zona azul', k.kills)
                    if where == 'stash' then text = text .. ' O prémio está no teu stash de recompensas.' end
                    S.notify(src, text, 'success')
                    print(('[pvp] ruína: %s ganhou a zona %s (%d kills, %dx %s)'):format(k.name, kind, k.kills, n, item))
                end
                break
            end
        end
    end
end

--- Paga os prémios e escolhe os sítios novos.
function Z.Swap()
    prizes()
    local count = 0
    for _ in pairs(players) do count = count + 1 end
    local free = {}
    for i in ipairs(C.Places) do if not last[i] then free[#free + 1] = i end end
    active, last = {}, {}
    local kinds = count >= C.BothFrom and KINDS or { KINDS[math.random(#KINDS)] }
    for _, kind in ipairs(kinds) do
        -- Com as duas ativas, a segunda fica num sítio que não toque na primeira.
        local fit = {}
        for _, i in ipairs(free) do
            local p, ok = C.Places[i], not last[i]
            for other in pairs(last) do
                local o = C.Places[other]
                if #(vector3(p.x, p.y, p.z) - vector3(o.x, o.y, o.z)) < C.Radius * 2 then ok = false end
            end
            if ok then fit[#fit + 1] = i end
        end
        local i = fit[math.random(math.max(1, #fit))]
        if i then
            local p = C.Places[i]
            active[kind] = { x = p.x, y = p.y, z = p.z, name = p.name, index = i, kills = {} }
            last[i] = true
        end
    end
    endsAt = S.now() + C.Minutes * 60000
    local data = payload()
    for src, st in pairs(players) do
        TriggerClientEvent('pvp:ruin:zones', src, data)
        S.notify(src, 'As zonas mudaram de sítio. Vê o mapa.')
        if st.zone then st.zone = nil push(src, st) end
    end
    Z.Update()
end

--- Para o mapa de quem entra.
lib.callback.register('pvp:ruin:zones:get', function(src)
    if not players[src] then return S.fail('Não estás na Ruína.') end
    return { ok = true, zones = payload() }
end)

CreateThread(function()
    Z.Swap()
    local warned = {}
    while true do
        Wait(1000)
        local left = endsAt - S.now()
        if left <= 0 then
            warned = {}
            Z.Swap()
        else
            for _, m in ipairs(C.Warn) do
                if left <= m * 60000 and not warned[m] then
                    warned[m] = true
                    for src in pairs(players) do
                        S.notify(src, m == 1 and 'As zonas mudam dentro de 1 minuto.' or ('As zonas mudam dentro de %d minutos.'):format(m))
                    end
                end
            end
            Z.Update()
        end
    end
end)
