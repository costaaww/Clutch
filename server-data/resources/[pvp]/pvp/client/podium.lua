-- Pódio 3D da aba Ranking: os 3 primeiros da classificação com a aparência real (users.skin), em plataformas
-- 1.º / 2.º / 3.º, e o 1.º a segurar um troféu. Fica bem acima do lobby (como o clone das armas), com fundo e chão
-- desenhados na cor dos menus e luzes próprias, numa câmara só dele. A NUI desenha por cima os nomes, o rank e o MMR
-- de cada lugar (posições no ecrã enviadas em 'ranking:podiumPlates') e a tabela por baixo.
-- Ao sair da aba (ou do lobby) apaga os PEDs e o troféu e volta à câmara do lobby.
Podium = {}

local cfg = Config.Lobby
local HEIGHT = 150.0 -- metros acima do lobby: acima de todos os prédios, nada do mapa no enquadramento
local BACKDROP = { 21, 24, 32 }       -- fundo e chão: o mesmo #151820 do centro do fundo das abas (a NUI só tem um recorte)
local STEP_BODY = { 26, 31, 41 }      -- frente e lados das plataformas
local STEP_TOP = { 40, 46, 58 }       -- tampo das plataformas
local FADE = 220                      -- ms do fade do ecrã ao entrar/sair

-- Lugares (x = direita do PED; a câmara está à frente, por isso o 2.º, à direita dele, aparece à esquerda no ecrã).
-- h = altura da plataforma; color = faixa da medalha na frente da plataforma.
local PLACES = {
    { x = 0.0,  h = 0.90, color = { 245, 185, 66 } },
    { x = 1.6,  h = 0.60, color = { 196, 206, 216 } },
    { x = -1.6, h = 0.35, color = { 205, 127, 74 } },
}
local HALF_W, HALF_D = 0.75, 0.75 -- metade da largura e da profundidade de cada plataforma
-- Câmara: à frente, horizontal, longe o suficiente para o pódio ficar na metade de cima do ecrã (a tabela fica em baixo).
local CAMERA = { y = 11.0, z = 0.72, fov = 40.0 }

-- 1.º lugar: segura o troféu com as duas mãos à frente do peito (animação de levar uma caixa do GTA, a mesma que
-- o rpemotes usa no emote "box", com a mesma posição do objeto na mão esquerda). Troféus da Arena War / Casino,
-- o primeiro que existir no jogo (todos fazem parte da build 3258 do servidor).
local TROPHY_ANIM = { dict = 'anim@heists@box_carry@', clip = 'idle' }
local TROPHY_MODELS = { 'xs_prop_trophy_champ_01a', 'xs_prop_trophy_cup_01a', 'ba_prop_battle_trophy_no1' }
local TROPHY_BONE = 60309 -- SKEL_L_Hand
local TROPHY_OFFSET = { 0.025, 0.08, 0.255, -145.0, 290.0, 0.0 }
-- 2.º e 3.º: a bater palmas (cenário de festejar do GTA).
local CLAP_ANIM = { dict = 'amb@world_human_cheering@male_a', clip = 'base' }

local active = false
local token = 0
local cam, peds, trophy = nil, {}, nil
local base -- vec3: chão do pódio (centro)

local function at(x, y, z)
    local o = cfg.Origin
    return GetOffsetFromCoordAndHeadingInWorldCoords(base.x, base.y, base.z, o.w, x, y, z)
end

local function drawQuad(a, b, c, d, col, alpha)
    DrawPoly(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, col[1], col[2], col[3], alpha)
    DrawPoly(c.x, c.y, c.z, b.x, b.y, b.z, a.x, a.y, a.z, col[1], col[2], col[3], alpha)
    DrawPoly(a.x, a.y, a.z, c.x, c.y, c.z, d.x, d.y, d.z, col[1], col[2], col[3], alpha)
    DrawPoly(d.x, d.y, d.z, c.x, c.y, c.z, a.x, a.y, a.z, col[1], col[2], col[3], alpha)
end

--- Quads (cantos em coordenadas do mundo) do cenário: fundo, chão e as 3 plataformas. Calculado uma vez.
local function buildScene()
    local quads = {}
    local function add(col, a, b, c, d) quads[#quads + 1] = { a, b, c, d, col } end
    add(BACKDROP, at(-14, -3.5, -0.5), at(14, -3.5, -0.5), at(14, -3.5, 7.5), at(-14, -3.5, 7.5)) -- fundo
    add(BACKDROP, at(-14, -3.5, 0.0), at(14, -3.5, 0.0), at(14, CAMERA.y + 1.0, 0.0), at(-14, CAMERA.y + 1.0, 0.0)) -- chão
    for _, p in ipairs(PLACES) do
        local x0, x1, y0, y1, h = p.x - HALF_W, p.x + HALF_W, -HALF_D, HALF_D, p.h
        add(STEP_TOP, at(x0, y0, h), at(x1, y0, h), at(x1, y1, h), at(x0, y1, h))           -- tampo
        add(STEP_BODY, at(x0, y1, 0), at(x1, y1, 0), at(x1, y1, h), at(x0, y1, h))          -- frente
        add(STEP_BODY, at(x0, y0, 0), at(x0, y1, 0), at(x0, y1, h), at(x0, y0, h))          -- lado esquerdo
        add(STEP_BODY, at(x1, y0, 0), at(x1, y1, 0), at(x1, y1, h), at(x1, y0, h))          -- lado direito
        local s = math.min(0.06, h * 0.12)                                                  -- faixa da medalha
        add(p.color, at(x0, y1 + 0.003, h - s), at(x1, y1 + 0.003, h - s), at(x1, y1 + 0.003, h), at(x0, y1 + 0.003, h))
    end
    return quads
end

local function loadModel(hash)
    if not IsModelInCdimage(hash) then return end
    RequestModel(hash)
    local limit = GetGameTimer() + 5000
    while not HasModelLoaded(hash) do
        if GetGameTimer() > limit then return end
        Wait(0)
    end
    return hash
end

local function loadDict(dict)
    if not DoesAnimDictExist(dict) then return false end
    RequestAnimDict(dict)
    local limit = GetGameTimer() + 3000
    while not HasAnimDictLoaded(dict) do
        if GetGameTimer() > limit then return false end
        Wait(0)
    end
    return true
end

local function clear()
    for _, ped in pairs(peds) do
        if DoesEntityExist(ped) then DeleteEntity(ped) end
    end
    peds = {}
    if trophy and DoesEntityExist(trophy) then DeleteEntity(trophy) end
    trophy = nil
end

local function spawnPed(place, skin)
    local model = loadModel(Appearance.ModelFor(skin))
    if not model then return end
    local p = PLACES[place]
    local pos = at(p.x, 0.0, p.h)
    local heading = cfg.Origin.w
    local ped = CreatePed(4, model, pos.x, pos.y, pos.z + 1.0, heading, false, true)
    SetModelAsNoLongerNeeded(model)
    if not ped or ped == 0 then return end
    -- Igual aos PEDs do lobby: preso no lugar (a posição de um PED é a da anca, ~1 m acima dos pés).
    SetEntityCoordsNoOffset(ped, pos.x, pos.y, pos.z + 1.0, false, false, false)
    SetEntityHeading(ped, heading)
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanRagdoll(ped, false)
    Appearance.Apply(ped, skin)

    local anim = place == 1 and TROPHY_ANIM or CLAP_ANIM
    if loadDict(anim.dict) then
        TaskPlayAnim(ped, anim.dict, anim.clip, 8.0, -8.0, -1, 1, 0.0, false, false, false)
    end
    return ped
end

local function giveTrophy(ped)
    for _, name in ipairs(TROPHY_MODELS) do
        local hash = loadModel(joaat(name))
        if hash then
            local c = GetEntityCoords(ped)
            local obj = CreateObject(hash, c.x, c.y, c.z, false, false, false)
            SetModelAsNoLongerNeeded(hash)
            if obj and obj ~= 0 then
                SetEntityCollision(obj, false, false)
                local o = TROPHY_OFFSET
                AttachEntityToEntity(obj, ped, GetPedBoneIndex(ped, TROPHY_BONE), o[1], o[2], o[3], o[4], o[5], o[6],
                    true, true, false, true, 1, true)
                return obj
            end
        end
    end
end

--- Posições no ecrã (0-1) por cima da cabeça de cada lugar e no meio da frente de cada plataforma.
local function sendPlates()
    local list = {}
    for i, p in ipairs(PLACES) do
        local head = at(p.x, 0.0, p.h + 2.2)
        local ped = peds[i]
        if ped and DoesEntityExist(ped) then
            local b = GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.0)
            head = vec3(b.x, b.y, b.z + 0.45)
        end
        local front = at(p.x, HALF_D, p.h / 2)
        local okH, hx, hy = GetScreenCoordFromWorldCoord(head.x, head.y, head.z)
        local okF, fx, fy = GetScreenCoordFromWorldCoord(front.x, front.y, front.z)
        if okH and okF then list[#list + 1] = { place = i, x = hx, y = hy, bx = fx, by = fy } end
    end
    PVP.SendUI('ranking:podiumPlates', list)
end

local function fadeOut()
    if not IsScreenFadedOut() then
        DoScreenFadeOut(FADE)
        local limit = GetGameTimer() + FADE + 500
        while not IsScreenFadedOut() and GetGameTimer() < limit do Wait(0) end
    end
end

--- Abre o pódio (aba Ranking aberta). Pede ao servidor a aparência do top 3.
function Podium.Show()
    if not Lobby.open then return end
    token = token + 1
    local my = token
    active = true
    fadeOut()
    if my ~= token or not Lobby.open then return end

    local o = cfg.Origin
    base = vec3(o.x, o.y, o.z + HEIGHT)
    if not cam then
        local cp, look = at(0.0, CAMERA.y, CAMERA.z), at(0.0, 0.0, CAMERA.z)
        cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', cp.x, cp.y, cp.z, 0.0, 0.0, 0.0, CAMERA.fov, false, 2)
        PointCamAtCoord(cam, look.x, look.y, look.z)
    end
    SetCamActive(cam, true)
    RenderScriptCams(true, false, 0, true, true)

    local quads = buildScene()
    local thisCam = cam
    CreateThread(function()
        local nextPlates = 0
        while active and my == token and cam == thisCam do
            for _, q in ipairs(quads) do drawQuad(q[1], q[2], q[3], q[4], q[5], 255) end
            -- Luzes: uma geral à frente e um foco quente no 1.º lugar (a cena do lobby é de noite).
            local key = at(0.0, 4.0, 3.2)
            DrawLightWithRange(key.x, key.y, key.z, 255, 244, 230, 9.0, 2.2)
            for _, p in ipairs(PLACES) do
                local l = at(p.x, 1.6, p.h + 1.6)
                DrawLightWithRange(l.x, l.y, l.z, p.color[1], p.color[2], p.color[3], 3.2, 0.9)
            end
            local spot = at(0.0, 1.2, 5.5)
            local target = at(0.0, 0.0, 1.5)
            local dir = target - spot
            dir = dir / #dir
            DrawSpotLight(spot.x, spot.y, spot.z, dir.x, dir.y, dir.z, 255, 220, 160, 9.0, 6.0, 0.0, 22.0, 1.0)
            -- Outra câmara (ex.: o clone da arma de outra aba a fechar) não pode ficar por cima do pódio.
            if GetRenderingCam() ~= thisCam and DoesCamExist(thisCam) then
                SetCamActive(thisCam, true)
                RenderScriptCams(true, false, 0, true, true)
            end
            if GetGameTimer() >= nextPlates then
                nextPlates = GetGameTimer() + 200
                sendPlates()
            end
            Wait(0)
        end
    end)

    local okCb, res = pcall(lib.callback.await, 'pvp:ranking:podium', false)
    if not okCb then res = nil end
    if my ~= token or not Lobby.open then return end
    clear()
    local skins = res and res.ok and type(res.skins) == 'table' and res.skins or {}
    for i = 1, #PLACES do
        local skin = skins[i]
        if type(skin) == 'table' then
            local ped = spawnPed(i, skin)
            if my ~= token or not Lobby.open then
                if ped then DeleteEntity(ped) end
                clear()
                return
            end
            peds[i] = ped
        end
    end
    if peds[1] then trophy = giveTrophy(peds[1]) end
    if my ~= token then clear() return end
    Wait(100) -- a roupa e a animação ficam aplicadas antes de se ver
    if my == token then DoScreenFadeIn(FADE + 100) end
end

--- Fecha o pódio (saiu da aba Ranking ou do lobby): apaga tudo e volta à câmara do lobby.
function Podium.Hide()
    if not active and not cam then return end
    token = token + 1
    active = false
    clear()
    if cam then
        SetCamActive(cam, false)
        DestroyCam(cam, false)
        cam = nil
    end
    Lobby.RestoreCamera()
    PVP.SendUI('ranking:podiumPlates', {})
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(FADE) end
end

RegisterNUICallback('ranking:podium', function(data, cb)
    cb({})
    if type(data) == 'table' and data.show == true then Podium.Show() else Podium.Hide() end
end)
