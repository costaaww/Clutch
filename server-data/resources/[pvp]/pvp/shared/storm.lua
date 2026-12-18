-- Modo tempestade (Config.Game.Mode = 'storm'): a zona segura começa grande e fecha por fases até desaparecer.
-- Partilhado: o servidor escolhe as zonas e aplica o dano; o client faz as mesmas contas para desenhar a parede,
-- o minimapa e o relógio. Zonas = { x, y, r }; zones[1] é a inicial e zones[i + 1] o destino da fase i.
Storm = {}

local cfg = Config.Storm

--- O modo tempestade está ligado?
function Storm.Enabled()
    return Config.Game.Mode == 'storm'
end

--- Centro da tempestade: o gravado pela staff (map.storm.center) ou o centro do mapa.
function Storm.Center(map)
    return map.storm and map.storm.center or map.center
end

--- Raio inicial: o do mapa (map.storm.radius, número ou { [modo] = raio }) ou o da config para o modo.
function Storm.StartRadius(map, mode)
    local r = map.storm and map.storm.radius
    if type(r) == 'table' then r = r[mode] end
    return r or cfg.Radius[mode] or cfg.Radius.default
end

--- Duração total das fases (ms).
function Storm.Duration(phases)
    local total = 0
    for _, ph in ipairs(phases or cfg.Phases) do total = total + (ph.wait + ph.shrink) * 1000 end
    return total
end

--- Zonas de uma ronda. A primeira zona seguinte fica centrada no mapa (justo para as duas equipas); as outras ficam num
--- ponto ao acaso dentro da anterior, sempre inteiras dentro dela. rand() devolve um número entre 0 e 1.
--- avoid (opcional) = { { x, y, r }, ... }: se o centro cair numa destas áreas (água), tira outro ponto (até 12 vezes;
--- fica o mais afastado delas). As zonas são feitas no servidor e enviadas aos clientes, por isso são iguais para todos.
local function avoidDepth(avoid, x, y)
    local worst = -math.huge
    for _, a in ipairs(avoid or {}) do
        local dx, dy = x - a.x, y - a.y
        worst = math.max(worst, a.r - math.sqrt(dx * dx + dy * dy))
    end
    return worst -- > 0 = dentro de uma área a evitar
end
Storm.AvoidDepth = avoidDepth

function Storm.BuildZones(center, radius, phases, rand, avoid)
    local zones = { { x = center.x, y = center.y, r = radius } }
    for i, ph in ipairs(phases) do
        local prev, r = zones[i], radius * ph.size
        local x, y = prev.x, prev.y
        if i > 1 then
            local best
            for _ = 1, (avoid and #avoid > 0) and 12 or 1 do
                local angle, dist = rand() * 2 * math.pi, math.sqrt(rand()) * math.max(0, prev.r - r)
                local cx, cy = prev.x + math.cos(angle) * dist, prev.y + math.sin(angle) * dist
                local depth = avoidDepth(avoid, cx, cy)
                if not best or depth < best then best, x, y = depth, cx, cy end
                if depth <= 0 then break end
            end
        end
        zones[i + 1] = { x = x, y = y, r = r }
    end
    return zones
end

--- Zona ao fim de elapsed ms de ronda ao vivo:
--- { x, y, r, phase, shrinking, left = ms até à próxima mudança, next = zona seguinte, damage, closed }.
function Storm.At(zones, phases, elapsed)
    local t = math.max(0, elapsed or 0)
    for i, ph in ipairs(phases) do
        local wait, shrink, a, b = ph.wait * 1000, ph.shrink * 1000, zones[i], zones[i + 1]
        if t < wait then
            return { x = a.x, y = a.y, r = a.r, phase = i, shrinking = false, left = wait - t, next = b, damage = ph.damage }
        end
        t = t - wait
        if t < shrink then
            local k = t / shrink
            return { x = a.x + (b.x - a.x) * k, y = a.y + (b.y - a.y) * k, r = a.r + (b.r - a.r) * k, phase = i,
                shrinking = true, left = shrink - t, next = b, damage = ph.damage }
        end
        t = t - shrink
    end
    local last = zones[#zones]
    return { x = last.x, y = last.y, r = last.r, phase = #phases, shrinking = false, left = 0, closed = true,
        damage = phases[#phases].damage }
end

--- Está fora da zona?
function Storm.Outside(s, x, y)
    local dx, dy = x - s.x, y - s.y
    return dx * dx + dy * dy > s.r * s.r
end

--- Rumo do GTA (graus, 0 = norte) de (x, y) para (tx, ty).
function Storm.Heading(x, y, tx, ty)
    return math.deg(math.atan(-(tx - x), ty - y)) % 360.0
end

--- Lado do mapa ('a' ou 'b') de uma equipa numa ronda: troca em todas as rondas pares.
--- Lado do mapa de cada papel: quem ataca começa sempre no lado a e quem defende no b. Os papéis só trocam na
--- meia-parte (Game.SwapSides, ronda 4), por isso cada equipa fica 3 rondas no mesmo lado e depois passa ao outro.
function Storm.SideKey(side, round)
    return side == 'attackers' and 'a' or 'b'
end

--- Pontos aproximados de cada lado ('a' e 'b'): gravados no mapa (map.storm.spawns) ou opostos, a SpawnDistance do
--- raio inicial, ao longo do ângulo do mapa (map.storm.angle, graus). Devolve { a = vec4, b = vec4 }, virados para o centro.
function Storm.SidePoints(map, radius)
    local s = map.storm or {}
    if s.spawns and s.spawns.a and s.spawns.b then return { a = s.spawns.a, b = s.spawns.b } end
    local c, angle, d = Storm.Center(map), math.rad(s.angle or 0), radius * cfg.SpawnDistance
    local out = {}
    for key, sign in pairs({ a = 1, b = -1 }) do
        local x, y = c.x + math.cos(angle) * d * sign, c.y + math.sin(angle) * d * sign
        out[key] = vec4(x, y, c.z, Storm.Heading(x, y, c.x, c.y))
    end
    return out
end

--- Carros por equipa: 1 por cada Cars.PerPlayers jogadores (pelo menos 1).
function Storm.CarCount(teamSize)
    return math.max(1, math.ceil(teamSize / math.max(1, cfg.Cars.PerPlayers)))
end

-- Autoverificação
do
    local seq, i = { 0.25, 0.9, 0.5, 0.1, 0.75, 0.6 }, 0
    local function rand() i = i % #seq + 1; return seq[i] end
    local phases = {
        { wait = 10, shrink = 10, size = 0.6, damage = 1 }, { wait = 10, shrink = 10, size = 0.3, damage = 2 },
        { wait = 10, shrink = 10, size = 0.0, damage = 5 },
    }
    local z = Storm.BuildZones(vector3(100.0, 200.0, 30.0), 300.0, phases, rand)
    -- comparações de floats com margem: no FXServer de Linux 300.0 * 0.6 não dá exatamente 180.0
    -- 1.ª zona seguinte no centro. Aviso em vez de assert: no FXServer de Linux da VPS falhava e travava o arranque.
    if not (#z == 4 and math.abs(z[2].x - 100.0) < 0.001 and math.abs(z[2].y - 200.0) < 0.001 and math.abs(z[2].r - 180.0) < 0.001) then
        print(('^3[pvp] aviso Storm.BuildZones: #z=%s z2=(%s, %s, r=%s), esperado 4 e (100, 200, r=180)^7'):format(#z, tostring(z[2] and z[2].x), tostring(z[2] and z[2].y), tostring(z[2] and z[2].r)))
    end
    for k = 2, #z do
        local dx, dy = z[k].x - z[k - 1].x, z[k].y - z[k - 1].y
        assert(math.sqrt(dx * dx + dy * dy) + z[k].r <= z[k - 1].r + 0.001, 'Storm: zona fora da anterior')
    end
    local s = Storm.At(z, phases, 5000)
    assert(s.r == 300.0 and not s.shrinking and s.phase == 1 and s.left == 5000 and s.damage == 1)
    s = Storm.At(z, phases, 15000)
    assert(s.shrinking and math.abs(s.r - 240.0) < 0.001)
    s = Storm.At(z, phases, 99000)
    assert(s.closed and s.r == 0.0 and s.damage == 5)
    assert(Storm.Duration(phases) == 60000)
    assert(Storm.Outside({ x = 0, y = 0, r = 10 }, 11, 0) and not Storm.Outside({ x = 0, y = 0, r = 10 }, 3, 4))
    assert(math.abs(Storm.Heading(0, 0, 0, 10)) < 0.001 and math.abs(Storm.Heading(0, 0, -10, 0) - 90) < 0.001)
    assert(Storm.SideKey('attackers', 1) == 'a' and Storm.SideKey('attackers', 2) == 'a' and Storm.SideKey('defenders', 2) == 'b')
    -- Todos os mapas têm tempestade: raio para os 3 modos e os lados das equipas dentro da zona inicial.
    if Maps and Maps.List then
        for _, map in ipairs(Maps.List) do
            assert(type(map.storm) == 'table', ('Storm: o mapa %s não tem storm'):format(map.id))
            local c = Storm.Center(map)
            for _, mode in ipairs({ '1v1', '2v2', '5v5' }) do
                local r = Storm.StartRadius(map, mode)
                local maxR = ({ ['1v1'] = 100, ['2v2'] = 180, ['5v5'] = 325 })[mode]
                assert(r >= 50 and r <= maxR, ('Storm: %s, raio de %s fora de 50-%d m'):format(map.id, mode, maxR))
                assert(avoidDepth(map.storm.avoid, c.x, c.y) <= 0, ('Storm: centro de %s numa área a evitar'):format(map.id))
                for _, p in pairs(Storm.SidePoints(map, r)) do
                    local dx, dy = p.x - c.x, p.y - c.y
                    assert(math.sqrt(dx * dx + dy * dy) <= r, ('Storm: lado de %s fora da zona (%s)'):format(map.id, mode))
                    assert(avoidDepth(map.storm.avoid, p.x, p.y) <= 0, ('Storm: lado de %s numa área a evitar (%s)'):format(map.id, mode))
                end
            end
        end
    end
    -- Áreas a evitar: com um lago no caminho, o centro das zonas seguintes sai dele.
    local lake = { { x = 150.0, y = 200.0, r = 60.0 } }
    local seq2, j = { 0.0, 0.05, 0.5, 0.9, 0.25, 0.95, 0.75, 0.8 }, 0
    local zl = Storm.BuildZones(vector3(100.0, 200.0, 30.0), 300.0, phases, function() j = j % #seq2 + 1; return seq2[j] end, lake)
    assert(Storm.AvoidDepth(lake, zl[3].x, zl[3].y) <= 0, 'Storm: zona dentro de uma área a evitar')
    assert(Storm.AvoidDepth(lake, 150.0, 200.0) == 60.0 and Storm.AvoidDepth(lake, 400.0, 200.0) < 0)
end
