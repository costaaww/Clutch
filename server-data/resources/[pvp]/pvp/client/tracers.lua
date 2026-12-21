-- Rastros das skins: a arma deixa um rastro ao mexer (e as balas um traço), a condizer com o tema da skin.
-- Só aparecem com uma arma com skin na mão (as que o client/weaponskins.lua está a desenhar, WeaponSkins.rigs)
-- e são só desenho neste client: não mexem no dano, na bala nem no que o servidor valida.
-- Desenhados com DrawPoly (o feixe) e DrawMarker (as partículas): não dependem de efeitos do jogo que podem faltar.
local WS = WeaponSkins

local MAX_TRACERS = 40  -- rastros ao mesmo tempo (os mais antigos saem primeiro)
local MAX_BITS = 260    -- partículas ao mesmo tempo
local RANGE = 150.0     -- metros: alcance do rastro quando a bala não bate em nada
local TRAVEL = 600.0    -- m/s: velocidade a que a ponta do rastro avança (a bala real é instantânea)

--[[ Estilo de cada tema:
    core/glow = cor do centro e do halo, w = largura do centro (m), gw = halo × largura, a = opacidade,
    life = segundos até desaparecer, hold = parte da vida em que o rasto fica inteiro antes de encolher,
    seg = rasto aos bocados (m) com cols = cores alternadas (e gap = falhas entre bocados),
    wave = { amplitude, frequência, velocidade } para um rasto ondulado,
    flicker = pisca, light = luz na ponta da bala,
    bits = partículas ao longo do rasto: every = metros entre elas, size, life, vel = deriva (m/s),
           jitter = desvio ao sair, grow = quanto crescem, cols = cores,
    burst = partículas no sítio do impacto ]]
local Styles = {
    -- Field Worn: latão gasto, simples e curto.
    field = { core = { 255, 222, 160 }, glow = { 230, 160, 70 }, w = 0.008, gw = 3.0, a = 200, life = 0.12 },
    -- Heirloom: ouro antigo, com um ou outro brilho dourado.
    heirloom = { core = { 255, 236, 170 }, glow = { 210, 160, 50 }, w = 0.009, gw = 3.0, a = 210, life = 0.16,
        bits = { every = 2.5, size = 0.025, life = 0.35, vel = vec3(0.0, 0.0, -0.2), cols = { { 255, 215, 110 } } },
        burst = 4 },
    -- Rally Sport: vermelho de corrida com fumo de escape a ficar para trás.
    rally = { core = { 255, 235, 220 }, glow = { 255, 50, 30 }, w = 0.012, gw = 3.2, a = 230, life = 0.22, hold = 0.25,
        bits = { every = 1.1, size = 0.05, life = 0.7, vel = vec3(0.0, 0.0, 0.25), jitter = 0.04, grow = 2.5,
            cols = { { 150, 150, 155 }, { 110, 110, 115 } }, a = 120 },
        burst = 5 },
    -- Site Crew: faixas de obra amarelo/preto que piscam como o pirilampo.
    crew = { core = { 255, 196, 0 }, glow = { 255, 140, 0 }, w = 0.013, gw = 2.6, a = 230, life = 0.24,
        seg = 0.35, cols = { { 255, 196, 0 }, { 30, 30, 30 } }, flicker = true, burst = 4 },
    -- Sunken: água-marinha, com bolhas que sobem e balançam.
    sunken = { core = { 200, 255, 250 }, glow = { 40, 200, 190 }, w = 0.011, gw = 3.2, a = 210, life = 0.28,
        bits = { every = 0.8, size = 0.03, life = 1.1, vel = vec3(0.0, 0.0, 0.55), jitter = 0.08, wobble = 0.25,
            cols = { { 170, 245, 255 }, { 90, 220, 210 } }, a = 170 },
        burst = 8, light = true },
    -- Insert Coin: arcada, pixéis de cores que trocam ao longo do rasto.
    coin = { core = { 255, 255, 255 }, glow = { 140, 120, 255 }, w = 0.014, gw = 2.4, a = 240, life = 0.26,
        seg = 0.25, cols = { { 255, 60, 200 }, { 60, 230, 255 }, { 255, 230, 60 }, { 140, 120, 255 } },
        bits = { every = 1.6, size = 0.035, life = 0.45, vel = vec3(0.0, 0.0, 0.0), square = true,
            cols = { { 255, 60, 200 }, { 60, 230, 255 }, { 255, 230, 60 } } },
        burst = 6, light = true },
    -- Boiler Works: cobre quente com baforadas de vapor.
    boiler = { core = { 255, 220, 160 }, glow = { 255, 140, 50 }, w = 0.013, gw = 3.0, a = 230, life = 0.26, hold = 0.2,
        bits = { every = 1.0, size = 0.045, life = 0.9, vel = vec3(0.0, 0.0, 0.45), jitter = 0.05, grow = 3.0,
            cols = { { 235, 235, 235 }, { 205, 205, 210 } }, a = 110 },
        burst = 6, light = true },
    -- Cryo Lab: azul gelo com cristais de geada a cair devagar.
    cryo = { core = { 235, 250, 255 }, glow = { 90, 190, 255 }, w = 0.012, gw = 3.4, a = 230, life = 0.32,
        bits = { every = 0.7, size = 0.022, life = 1.2, vel = vec3(0.0, 0.0, -0.18), jitter = 0.06,
            cols = { { 255, 255, 255 }, { 170, 225, 255 } }, a = 200 },
        burst = 10, light = true },
    -- Ossuary: espírito verde, ondulado e meio transparente, com fiapos que sobem.
    ossuary = { core = { 200, 255, 220 }, glow = { 60, 255, 150 }, w = 0.012, gw = 3.6, a = 170, life = 0.4, hold = 0.3,
        wave = { 0.05, 2.2, 9.0 },
        bits = { every = 1.0, size = 0.035, life = 1.0, vel = vec3(0.0, 0.0, 0.35), jitter = 0.07, wobble = 0.15, grow = 1.5,
            cols = { { 120, 255, 180 }, { 60, 200, 140 } }, a = 130 },
        burst = 8, light = true },
    -- Winter Gala: dourado de festa com flocos de neve a cair.
    gala = { core = { 255, 250, 235 }, glow = { 255, 205, 120 }, w = 0.013, gw = 3.4, a = 240, life = 0.4, hold = 0.25,
        bits = { every = 0.6, size = 0.028, life = 1.5, vel = vec3(0.0, 0.0, -0.3), jitter = 0.06, wobble = 0.2,
            cols = { { 255, 255, 255 }, { 255, 255, 255 }, { 255, 220, 140 } }, a = 220 },
        burst = 12, light = true },
    -- Sugar Rush: bengala de doce (rosa e branco às riscas) com brilhos em tons pastel.
    sugar = { core = { 255, 140, 200 }, glow = { 255, 120, 190 }, w = 0.014, gw = 2.8, a = 240, life = 0.4, hold = 0.25,
        seg = 0.22, cols = { { 255, 90, 170 }, { 255, 255, 255 } },
        bits = { every = 0.7, size = 0.026, life = 0.8, vel = vec3(0.0, 0.0, -0.1), jitter = 0.1,
            cols = { { 255, 170, 220 }, { 170, 230, 255 }, { 255, 245, 160 }, { 200, 170, 255 } }, a = 230 },
        burst = 12, light = true },
    -- Emberforge: fogo da forja, grosso e laranja, a largar brasas que caem e se apagam.
    ember = { core = { 255, 240, 170 }, glow = { 255, 90, 20 }, w = 0.016, gw = 3.6, a = 245, life = 0.42, hold = 0.25,
        bits = { every = 0.45, size = 0.024, life = 0.9, vel = vec3(0.0, 0.0, -0.6), jitter = 0.12, flick = true,
            cols = { { 255, 200, 60 }, { 255, 120, 20 }, { 255, 60, 10 } }, a = 240 },
        burst = 16, light = true },
}

local tracers, bits = {}, {}

local function cross(a, b)
    return vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
end

local function unit(v)
    local l = #v
    if l < 0.0001 then return vec3(0.0, 0.0, 1.0) end
    return v / l
end

local function rnd(s) return (math.random() * 2.0 - 1.0) * s end

-- Um bocado do feixe virado para a câmara (os dois lados, porque o DrawPoly só desenha uma face).
local function quad(a, b, w, c, al, cam)
    if al < 1 then return end
    local side = cross(b - a, cam - (a + b) * 0.5)
    side = unit(side) * (w * 0.5)
    local p1, p2, p3, p4 = a + side, a - side, b - side, b + side
    al = math.floor(al)
    DrawPoly(p1.x, p1.y, p1.z, p2.x, p2.y, p2.z, p3.x, p3.y, p3.z, c[1], c[2], c[3], al)
    DrawPoly(p3.x, p3.y, p3.z, p4.x, p4.y, p4.z, p1.x, p1.y, p1.z, c[1], c[2], c[3], al)
    DrawPoly(p3.x, p3.y, p3.z, p2.x, p2.y, p2.z, p1.x, p1.y, p1.z, c[1], c[2], c[3], al)
    DrawPoly(p1.x, p1.y, p1.z, p4.x, p4.y, p4.z, p3.x, p3.y, p3.z, c[1], c[2], c[3], al)
end

local function addBit(b)
    if #bits >= MAX_BITS then table.remove(bits, 1) end
    bits[#bits + 1] = b
end

--- Lança um rastro do tema theme de from até to (e as partículas e a faísca do impacto).
local function emit(theme, from, to)
    local st = Styles[theme]
    if not st then return end
    local dist = #(to - from)
    if dist < 0.3 then return end
    local now = GetGameTimer() / 1000.0
    local dir = (to - from) / dist
    local travel = dist / TRAVEL
    if #tracers >= MAX_TRACERS then table.remove(tracers, 1) end
    tracers[#tracers + 1] = { st = st, from = from, to = to, dir = dir, dist = dist, t0 = now, travel = travel }

    local b = st.bits
    if b then
        local step = math.max(b.every, dist / 24) -- no máximo ~24 partículas por tiro
        local d = step * math.random()
        while d < dist do
            local j = b.jitter or 0.02
            addBit({
                pos = from + dir * d + vec3(rnd(j), rnd(j), rnd(j)),
                vel = b.vel + vec3(rnd(0.05), rnd(0.05), rnd(0.05)),
                t0 = now + (d / dist) * travel, life = b.life * (0.7 + 0.6 * math.random()),
                size = b.size * (0.7 + 0.6 * math.random()), grow = b.grow or 0.0, wobble = b.wobble,
                col = b.cols[math.random(#b.cols)], a = b.a or 220, flick = b.flick, seed = math.random() * 6.28,
            })
            d = d + step
        end
    end

    -- Faísca no impacto, nas cores do tema.
    local n = st.burst or 0
    if n > 0 and dist < RANGE - 1.0 then
        local cols = (b and b.cols) or { st.glow }
        for _ = 1, n do
            addBit({
                pos = to - dir * 0.05, vel = vec3(rnd(1.6), rnd(1.6), rnd(1.0) + 0.6) - dir * 0.8,
                t0 = now + travel, life = 0.25 + 0.3 * math.random(), size = 0.02 + 0.015 * math.random(), grow = -0.5,
                col = math.random() < 0.5 and st.glow or cols[math.random(#cols)], a = 240, gravity = true,
                seed = math.random() * 6.28,
            })
        end
    end
end

local function drawTracer(t, now, cam)
    local st = t.st
    local age = now - t.t0
    if age > st.life + t.travel then return false end
    local headT = math.min(1.0, age / math.max(t.travel, 0.001))
    local hold = st.life * (st.hold or 0.15)
    local tailT = math.min(1.0, math.max(0.0, (age - t.travel - hold) / math.max(st.life - hold, 0.001)))
    if headT <= tailT then return true end
    local fade = 1.0 - math.max(0.0, age - t.travel) / st.life
    if st.flicker then fade = fade * (0.55 + 0.45 * math.abs(math.sin(now * 40.0))) end
    local a = st.a * fade
    local d0, d1 = tailT * t.dist, headT * t.dist

    if st.seg or st.wave then
        -- Rasto aos bocados: riscas de cores (crew, coin, sugar) ou ondulado (ossuary).
        local seg = math.max(st.seg or 0.3, t.dist / 70) -- no máximo ~70 bocados
        local side = unit(cross(t.dir, vec3(0.0, 0.0, 1.0)))
        if #cross(t.dir, vec3(0.0, 0.0, 1.0)) < 0.01 then side = vec3(1.0, 0.0, 0.0) end
        local w = st.wave
        local function at(d)
            local p = t.from + t.dir * d
            if w then p = p + side * (w[1] * math.sin(d * w[2] * 6.28 + now * w[3])) end
            return p
        end
        local k = math.floor(d0 / seg)
        while k * seg < d1 do
            local s0, s1 = math.max(d0, k * seg), math.min(d1, (k + 1) * seg)
            if s1 > s0 then
                local p0, p1 = at(s0), at(s1)
                local c = st.cols and st.cols[(k % #st.cols) + 1] or st.core
                quad(p0, p1, st.w * st.gw, st.glow, a * 0.25, cam)
                quad(p0, p1, st.w, c, a, cam)
            end
            k = k + 1
        end
    else
        local p0, p1 = t.from + t.dir * d0, t.from + t.dir * d1
        quad(p0, p1, st.w * st.gw, st.glow, a * 0.3, cam)
        quad(p0, p1, st.w, st.core, a, cam)
    end

    -- Luz na ponta da bala enquanto viaja (temas raros para cima).
    if st.light and headT < 1.0 then
        local h = t.from + t.dir * d1
        DrawLightWithRange(h.x, h.y, h.z, st.glow[1], st.glow[2], st.glow[3], 2.5, 1.2)
    end
    return true
end

local function drawBit(b, now)
    local age = now - b.t0
    if age < 0 then return true end
    if age > b.life then return false end
    local k = age / b.life
    local p = b.pos + b.vel * age
    if b.gravity then p = p - vec3(0.0, 0.0, 2.5 * age * age) end
    if b.wobble then p = p + vec3(math.sin(age * 7.0 + b.seed) * b.wobble * k, math.cos(age * 6.0 + b.seed) * b.wobble * k, 0.0) end
    local s = math.max(0.004, b.size * (1.0 + b.grow * k))
    local a = b.a * (1.0 - k)
    if b.flick then a = a * (0.5 + 0.5 * math.abs(math.sin(age * 25.0 + b.seed))) end
    if a < 1 then return true end
    DrawMarker(28, p.x, p.y, p.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, s, s, s,
        b.col[1], b.col[2], b.col[3], math.floor(a), false, false, 2, false, nil, nil, false)
    return true
end

-- Ponta do cano (osso Gun_Muzzle da arma; sem ele, um pouco à frente da pega).
local function muzzle(gun)
    local bone = GetEntityBoneIndexByName(gun, 'Gun_Muzzle')
    if bone ~= -1 then return GetWorldPositionOfEntityBone(gun, bone) end
    return GetOffsetFromEntityInWorldCoords(gun, 0.35, 0.0, 0.05)
end

-- Para onde aponta o cano: o eixo X do objeto da arma (o lado do cano, confirmado pelo osso Gun_Muzzle).
local function barrel(gun, from)
    local pos = GetEntityCoords(gun)
    local dir = unit(GetOffsetFromEntityInWorldCoords(gun, 1.0, 0.0, 0.0) - pos)
    local m = from - pos
    if m.x * dir.x + m.y * dir.y + m.z * dir.z < 0.0 then dir = dir * -1.0 end
    return dir
end

local function ray(from, to, ignore)
    local h = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, -1, ignore, 7)
    local _, hit, pos = GetShapeTestResult(h)
    if (hit == 1 or hit == true) and pos then return pos end
    return to
end

-- Para onde foi a bala do próprio jogador: o GTA dispara pela mira da câmara.
local function myTarget(ped)
    local cam = GetGameplayCamCoord()
    local r = GetGameplayCamRot(2)
    local x, z = math.rad(r.x), math.rad(r.z)
    local dir = vec3(-math.sin(z) * math.cos(x), math.cos(z) * math.cos(x), math.sin(x))
    return ray(cam, cam + dir * RANGE, ped)
end

-- ===== Rastro da arma ao mexer =====
-- A arma deixa atrás de si uma "fita" nas cores do tema (como o rasto de uma espada): guarda-se a posição da
-- frente do cano e da pega em cada frame e desenha-se a superfície entre as posições recentes, a desvanecer.
local BULLET_TRACERS = false -- rastros dos tiros: desligados a pedido do Antonio (21/12); true volta a ligá-los
local WEAPON_RIBBON = false  -- fita desenhada atrás da arma: substituída pelo rastro de partículas (client/skintrails.lua)
local TRAIL_MIN_SPEED = 0.8  -- m/s: parada (ou quase) a arma não deixa rastro
local TRAIL_MAX_PTS = 40
local trails = {} -- [entidade da arma] = { pts = { { f, b, t, k } }, theme, moved, k, seen }

local function tri(p1, p2, p3, c, al)
    if al < 1 then return end
    DrawPoly(p1.x, p1.y, p1.z, p2.x, p2.y, p2.z, p3.x, p3.y, p3.z, c[1], c[2], c[3], al)
    DrawPoly(p3.x, p3.y, p3.z, p2.x, p2.y, p2.z, p1.x, p1.y, p1.z, c[1], c[2], c[3], al)
end

local function trailLife(st) return 0.14 + st.life * 0.45 end

-- Junta a posição deste frame ao rastro da arma gun (e larga partículas quando se mexe depressa).
local function trailSample(gun, theme, now, dt)
    local st = Styles[theme]
    if not st or not WEAPON_RIBBON then return end
    local tr = trails[gun]
    if not tr or tr.theme ~= theme then
        tr = { pts = {}, theme = theme, moved = 0.0, k = 0 }
        trails[gun] = tr
    end
    tr.seen = now
    local f = muzzle(gun)
    local b = GetOffsetFromEntityInWorldCoords(gun, 0.0, 0.0, 0.02)
    local last = tr.pts[#tr.pts]
    if last then
        local step = #(f - last.f)
        if dt <= 0 or step / dt < TRAIL_MIN_SPEED then return end
        if step > 1.5 then tr.pts = {} last = nil end -- teleporte/respawn: não liga os dois sítios
        tr.moved = tr.moved + step
        local bb = st.bits
        if bb and tr.moved >= math.max(0.06, bb.every * 0.18) then
            tr.moved = 0.0
            addBit({
                pos = f + vec3(rnd(0.02), rnd(0.02), rnd(0.02)), vel = bb.vel * 0.6 + vec3(rnd(0.05), rnd(0.05), rnd(0.05)),
                t0 = now, life = bb.life * (0.5 + 0.4 * math.random()), size = bb.size * (0.6 + 0.5 * math.random()),
                grow = bb.grow or 0.0, wobble = bb.wobble, col = bb.cols[math.random(#bb.cols)], a = bb.a or 220,
                flick = bb.flick, seed = math.random() * 6.28,
            })
        end
    end
    tr.k = tr.k + 1
    if #tr.pts >= TRAIL_MAX_PTS then table.remove(tr.pts, 1) end
    tr.pts[#tr.pts + 1] = { f = f, b = b, t = now, k = tr.k }
end

local function drawTrail(tr, now, cam)
    local st = Styles[tr.theme]
    local life = trailLife(st)
    while tr.pts[1] and now - tr.pts[1].t > life do table.remove(tr.pts, 1) end
    local pts = tr.pts
    if #pts < 2 then return end
    local flick = st.flicker and (0.55 + 0.45 * math.abs(math.sin(now * 40.0))) or 1.0
    local zero = vec3(0.0, 0.0, 0.0)
    for i = 1, #pts - 1 do
        local p, q = pts[i], pts[i + 1]
        local k = 1.0 - (now - p.t) / life
        if k > 0 then
            local a = st.a * k * flick
            local c = st.cols and st.cols[(math.floor(q.k / 2) % #st.cols) + 1] or st.glow
            local wave = st.wave and vec3(0.0, 0.0, st.wave[1] * math.sin(q.k * 0.8 + now * st.wave[3])) or zero
            -- a superfície (o "leque" entre a ponta do cano e a pega), mais transparente
            tri(p.f, p.b, q.b + wave, c, math.floor(a * 0.22 * k))
            tri(p.f, q.b + wave, q.f + wave, c, math.floor(a * 0.22 * k))
            -- a orla brilhante, pela ponta do cano
            quad(p.f, q.f + wave, st.w * st.gw, st.glow, a * 0.35, cam)
            quad(p.f, q.f + wave, st.w, st.cols and c or st.core, a, cam)
        end
    end
    -- luz a acompanhar a arma enquanto se mexe (temas raros para cima)
    local h = pts[#pts]
    if st.light and now - h.t < 0.08 then
        DrawLightWithRange(h.f.x, h.f.y, h.f.z, st.glow[1], st.glow[2], st.glow[3], 1.6, 0.8)
    end
end

local lastShot = {}
local nextDemo = 0
local lastFrame = 0.0

CreateThread(function()
    if not BULLET_TRACERS and not WEAPON_RIBBON then return end -- tudo desligado: nem corre
    while true do
        local active = next(WS.rigs) ~= nil or WS.preview ~= nil or #tracers > 0 or #bits > 0 or next(trails) ~= nil
        if not active then
            Wait(250)
        else
            Wait(0)
            local ok, err = pcall(function()
                local nowMs = GetGameTimer()
                local myPed = PlayerPedId()
                local now = nowMs / 1000.0
                local dt = lastFrame > 0 and math.min(0.1, now - lastFrame) or 0.0
                lastFrame = now
                for _, r in pairs(WS.rigs) do
                    if DoesEntityExist(r.gun) then trailSample(r.gun, r.obj.theme, now, dt) end
                end
                if WS.preview and DoesEntityExist(WS.preview.gun) then trailSample(WS.preview.gun, WS.preview.theme, now, dt) end
                for ped, r in pairs(WS.rigs) do
                    if BULLET_TRACERS and DoesEntityExist(ped) and DoesEntityExist(r.gun) and IsPedShooting(ped)
                        and nowMs - (lastShot[ped] or 0) > 30 then
                        lastShot[ped] = nowMs
                        local from = muzzle(r.gun)
                        local to
                        if ped == myPed then
                            to = myTarget(ped)
                        else
                            to = ray(from, from + barrel(r.gun, from) * RANGE, ped)
                        end
                        emit(r.obj.theme, from, to)
                    end
                end
                for ped in pairs(lastShot) do if not WS.rigs[ped] then lastShot[ped] = nil end end

                -- Loja e Vestuário: a arma em pré-visualização vai mostrando o rastro da skin.
                local p = WS.preview
                if BULLET_TRACERS and p and DoesEntityExist(p.gun) and nowMs >= nextDemo then
                    nextDemo = nowMs + 1600
                    local from = muzzle(p.gun)
                    emit(p.theme, from, from + barrel(p.gun, from) * 2.2)
                elseif not p then
                    nextDemo = 0
                end

                local cam = GetFinalRenderedCamCoord()
                for gun, tr in pairs(trails) do
                    if now - (tr.seen or 0) > 1.0 or not DoesEntityExist(gun) then trails[gun] = nil
                    else drawTrail(tr, now, cam) end
                end
                local i = 1
                while i <= #tracers do
                    if drawTracer(tracers[i], now, cam) then i = i + 1 else table.remove(tracers, i) end
                end
                i = 1
                while i <= #bits do
                    if drawBit(bits[i], now) then i = i + 1 else table.remove(bits, i) end
                end
            end)
            if not ok then
                print('^1[pvp] rastros: ' .. tostring(err) .. '^7')
                tracers, bits, trails = {}, {}, {}
                Wait(500)
            end
        end
    end
end)
