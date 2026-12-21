-- Bolhas das skins: efeitos de partículas do próprio GTA presos à arma com skin, sempre a emitir.
-- As partículas ficam no mundo depois de saírem da arma, por isso ao mexer a arma deixam um rasto atrás dela
-- (é a mesma ideia das skins de outros servidores, que põem fumo e bolhas nos modelos das armas).
-- Cada tema tem a sua lista de efeitos, por ordem de preferência: se um não existir no jogo, tenta o seguinte.
local WS = WeaponSkins

-- Sem fumos (pedido do Antonio, 21/12). Fica só a Sunken com bolhas; o resto do rastro é a linha fina do client/tracers.lua.
-- fx = { asset, efeito }, scale = tamanho, color = cor (só nos efeitos que a aceitam), alpha = opacidade.
-- Cada tema pode ter várias camadas; cada camada tem alternativas por ordem.
local Trails = {
    -- pulse = segundos ligado / desligado: o efeito só emite aos bocadinhos (o Antonio achou bolhas a mais)
    sunken = { { { fx = { 'core', 'ent_amb_tnl_bubbles_sml' }, scale = 0.3, pulse = { 0.25, 2.0 } } } },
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

local pulsing = {} -- efeitos que ligam e desligam (ver pulse)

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
                if h then
                    out[#out + 1] = h
                    made = true
                    if opt.pulse then pulsing[#pulsing + 1] = { list = out, i = #out, body = body, opt = opt, at = at, on = true, t = GetGameTimer() } end
                end
            end
            if made then break end
        end
    end
    return out
end

-- Liga e desliga os efeitos com pulse. Ao desligar, as bolhas que já saíram continuam até acabarem.
CreateThread(function()
    while true do
        local now = GetGameTimer()
        for i = #pulsing, 1, -1 do
            local e = pulsing[i]
            local h = e.list[e.i]
            if not DoesEntityExist(e.body) or (e.on and h and not DoesParticleFxLoopedExist(h)) then
                table.remove(pulsing, i) -- a skin foi apagada (o destroy já parou o efeito)
            elseif e.on and now - e.t >= e.opt.pulse[1] * 1000 then
                StopParticleFxLooped(h, false)
                e.list[e.i] = false
                e.on, e.t = false, now
            elseif not e.on and now - e.t >= e.opt.pulse[2] * 1000 then
                local nh = start(e.body, e.opt, e.at)
                if not nh then table.remove(pulsing, i) else e.list[e.i] = nh e.on, e.t = true, now end
            end
        end
        Wait(#pulsing > 0 and 50 or 500)
    end
end)
