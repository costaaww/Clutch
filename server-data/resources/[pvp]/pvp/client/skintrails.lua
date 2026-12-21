-- Rastro das skins ao mexer: efeitos de partículas do próprio GTA presos à arma com skin, sempre a emitir.
-- As partículas ficam no mundo depois de saírem da arma, por isso ao mexer a arma deixam um rasto atrás dela
-- (é a mesma ideia das skins de outros servidores, que põem fumo e bolhas nos modelos das armas).
-- Cada tema tem a sua lista de efeitos, por ordem de preferência: se um não existir no jogo, tenta o seguinte.
-- O último de cada lista é o fumo de rasto dos aviões (scr_ar_planes), que aceita qualquer cor.
local WS = WeaponSkins

local SMOKE = { 'scr_ar_planes', 'scr_ar_trail_smoke' }

-- fx = { asset, efeito }, scale = tamanho, color = cor (só nos efeitos que a aceitam), alpha = opacidade.
-- Cada tema pode ter várias camadas (ex.: chama + fumo); cada camada tem alternativas por ordem.
local Trails = {
    field = { { { fx = SMOKE, scale = 0.10, color = { 160, 140, 110 }, alpha = 0.35 } } },
    heirloom = { { { fx = SMOKE, scale = 0.10, color = { 230, 190, 90 }, alpha = 0.45 } } },
    rally = { { { fx = SMOKE, scale = 0.14, color = { 140, 140, 150 }, alpha = 0.6 } } },
    crew = {
        { { fx = { 'core', 'exp_grd_flare' }, scale = 0.18 } },
        { { fx = SMOKE, scale = 0.10, color = { 255, 170, 0 }, alpha = 0.5 } },
    },
    sunken = {
        { { fx = { 'core', 'ent_amb_tnl_bubbles_sml' }, scale = 0.6 } },
        { { fx = SMOKE, scale = 0.12, color = { 60, 210, 200 }, alpha = 0.55 } },
    },
    coin = {
        { { fx = { 'scr_bike_adversary', 'scr_adversary_trail_lightning' }, scale = 0.35, color = { 150, 110, 255 } } },
        { { fx = SMOKE, scale = 0.12, color = { 150, 110, 255 }, alpha = 0.6 } },
    },
    boiler = { { { fx = SMOKE, scale = 0.16, color = { 240, 240, 240 }, alpha = 0.65 } } },
    cryo = { { { fx = SMOKE, scale = 0.15, color = { 140, 210, 255 }, alpha = 0.65 } } },
    ossuary = { { { fx = SMOKE, scale = 0.17, color = { 70, 255, 140 }, alpha = 0.75 } } },
    gala = { { { fx = SMOKE, scale = 0.15, color = { 255, 225, 160 }, alpha = 0.7 } } },
    sugar = { { { fx = SMOKE, scale = 0.16, color = { 255, 120, 200 }, alpha = 0.75 } } },
    ember = {
        { { fx = { 'core', 'ent_amb_torch_fire' }, scale = 0.22 } },
        { { fx = SMOKE, scale = 0.17, color = { 60, 40, 35 }, alpha = 0.8 } },
    },
}

local loaded = {}
local function loadAsset(asset)
    if loaded[asset] ~= nil then return loaded[asset] end
    RequestNamedPtfxAsset(asset)
    local untilT = GetGameTimer() + 3000
    while not HasNamedPtfxAssetLoaded(asset) and GetGameTimer() < untilT do Wait(0) end
    loaded[asset] = HasNamedPtfxAssetLoaded(asset)
    if not loaded[asset] then print(('^3[pvp] rastro: o pacote de efeitos %s não carregou^7'):format(asset)) end
    return loaded[asset]
end

local failed = {} -- efeitos que não existem no jogo: não se tenta outra vez

local function start(body, opt, at)
    local key = opt.fx[1] .. '/' .. opt.fx[2]
    if failed[key] or not opt.scale or opt.scale <= 0 then return end
    if not loadAsset(opt.fx[1]) then failed[key] = true return end
    UseParticleFxAsset(opt.fx[1])
    local h = StartParticleFxLoopedOnEntity(opt.fx[2], body, at.x, at.y, at.z, 0.0, 0.0, 0.0, opt.scale + 0.0, false, false, false)
    if not h or h == 0 or not DoesParticleFxLoopedExist(h) then
        failed[key] = true
        print(('^3[pvp] rastro: o efeito %s não existe neste jogo, uso o seguinte^7'):format(key))
        return
    end
    if opt.color then SetParticleFxLoopedColour(h, opt.color[1] / 255, opt.color[2] / 255, opt.color[3] / 255, false) end
    if opt.alpha then SetParticleFxLoopedAlpha(h, opt.alpha + 0.0) end
    return h
end

--- Põe o rastro do tema da skin s no corpo da skin. Devolve os efeitos criados (para os parar no fim).
--- Sai dos pontos fx da skin (escapes, chaminés, ventoinhas); sem eles, do meio do cano.
function WS.StartTrail(body, s)
    local layers = Trails[s.t]
    local out = {}
    if not layers or not DoesEntityExist(body) then return out end
    local points = {}
    for i = 1, math.min(2, #s.fx) do points[#points + 1] = s.fx[i] end
    if #points == 0 then points[1] = s.kind == 'p' and vec3(0.10, 0.0, 0.06) or vec3(0.22, 0.0, 0.07) end
    for _, layer in ipairs(layers) do
        for _, opt in ipairs(layer) do
            local made = false
            for _, at in ipairs(points) do
                local h = start(body, opt, at)
                if h then out[#out + 1] = h made = true end
            end
            if made then break end
        end
    end
    return out
end
