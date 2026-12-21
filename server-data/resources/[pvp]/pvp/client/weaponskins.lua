-- Skins de armas: desenha o modelo da skin por cima da arma normal (adaptado do pack Skinforge).
-- Dano, munições e recuo não mudam: só o aspeto. Cada jogador escolhe no Vestuário; o servidor partilha
-- a escolha no state bag 'pvpSkins' ({ [id da arma] = modelo }) e todos os clients desenham as skins próximas.
WeaponSkins = { rigs = {}, duis = {} }
local WS = WeaponSkins
local resource = GetCurrentResourceName()

local RANGE = 35.0        -- metros: skins de outros jogadores só aparecem até aqui
local MAX_ANIMATED = 4    -- temas com textura animada ao mesmo tempo

local weaponByHash = {}
for _, w in ipairs(Weapons.List) do weaponByHash[w.hashKey] = w.id end

local function loadModel(hash)
    if not IsModelInCdimage(hash) then return false end
    RequestModel(hash)
    local untilT = GetGameTimer() + 15000 -- a 1.ª vez o modelo ainda vem do servidor (stream): pode demorar
    while not HasModelLoaded(hash) do
        if GetGameTimer() > untilT then return false end
        Wait(0)
    end
    return true
end

-- Texturas animadas: um vídeo por tema (web/public/skins/fx), partilhado por todas as armas desse tema.
local function startGlow(theme)
    local set = WS.duis[theme]
    if set then set.seen = GetGameTimer() return end
    set = { seen = GetGameTimer(), list = {} }
    WS.duis[theme] = set
    for _, part in ipairs(SkinThemes[theme].anim) do
        local dui = CreateDui(('nui://%s/web/dist/skins/fx.html?f=%s_%s'):format(resource, theme, part), 256, 256)
        local tries = 0
        while not IsDuiAvailable(dui) and tries < 100 do Wait(50) tries = tries + 1 end
        local txd = ('pvp_%s_%s_%d'):format(theme, part, GetGameTimer())
        CreateRuntimeTextureFromDuiHandle(CreateRuntimeTxd(txd), 'fx', GetDuiHandle(dui))
        Wait(350) -- espera pelo primeiro frame do vídeo para a arma não piscar a preto
        AddReplaceTexture('vgt_' .. theme, ('vgt_%s_%s'):format(theme, part), txd, 'fx')
        set.list[#set.list + 1] = { dui = dui, tex = ('vgt_%s_%s'):format(theme, part) }
    end
    set.ready = true
end

local function stopGlow(theme)
    local set = WS.duis[theme]
    if not set or not set.ready then return end
    for _, d in ipairs(set.list) do
        RemoveReplaceTexture('vgt_' .. theme, d.tex)
        DestroyDui(d.dui)
    end
    WS.duis[theme] = nil
end

--- Cria a skin (corpo, peças que rodam e fumo) junto a coords. Devolve nil se o modelo não carregar.
--- far = true no clone da Loja/Vestuário, que fica longe do jogador: sem isso o jogo não desenha a skin
--- (a distância de visualização dos modelos do pack é curta).
-- Modelos das skins pré-carregados ao entrar (ver o fim do ficheiro): ficam na memória, para a skin aparecer logo
-- em vez de se ver primeiro a arma normal.
WS.pinned = {}
local function release(hash)
    if not WS.pinned[hash] then SetModelAsNoLongerNeeded(hash) end
end

local function build(model, coords, far)
    local s = Shop.SkinData[model]
    if not s then return end
    -- o corpo da skin (sem carregador nem ponta do cano: essas peças vêm em setParts)
    local core = SkinAttach.Anchors[model] and SkinAttach.Anchors[model].core or model
    if not loadModel(joaat(core)) then
        print(('^3[pvp] skin %s não carregou (o modelo não está no jogo: faz refresh, restart pvp e volta a entrar)^7'):format(model))
        return
    end
    local o = { skin = s, theme = s.t, model = model, spins = {}, parts = {}, mags = {} }
    local function spawn(name)
        local e = CreateObjectNoOffset(joaat(name), coords.x, coords.y, coords.z, false, false, false)
        SetEntityCollision(e, false, false)
        SetEntityAsMissionEntity(e, true, true)
        release(joaat(name))
        if far then SetEntityLodDist(e, 10000) end
        return e
    end
    o.body = spawn(core)
    for _, p in ipairs(s.sp) do
        if loadModel(joaat('w_vg_p_' .. p.p)) then
            o.spins[#o.spins + 1] = { ent = spawn('w_vg_p_' .. p.p), at = p.at, ax = p.ax, w = p.w }
        end
    end
    o.fx = WS.StartTrail and WS.StartTrail(o.body, s) or {}
    return o
end

-- Acessórios com o tema da skin (shared/weaponattach.lua). Os acessórios normais ficam escondidos debaixo da skin,
-- por isso cada acessório equipado ganha uma peça do tema, presa à skin no ponto certo.
-- As skins estão partidas em peças: o corpo (o modelo da skin), a ponta do cano (mzp) e o carregador (magp).
-- O silenciador, os freios e o cano pesado substituem a ponta do cano; o carregador alargado troca o carregador
-- da skin por uma versão mais comprida dele (magx); o tambor encaixa no sítio do carregador (magwell).
local ZERO = vec3(0.0, 0.0, 0.0)

--- Posição e rotação (graus) da peça no referencial da skin.
local function placePart(part, a, barrel)
    local kind = part:sub(1, 3)
    if kind == 'sup' or kind == 'mz_' then
        local m = a.muzzle
        if barrel then return vec3(m.x + SkinAttach.BarrelLen, m.y, m.z), ZERO end
        return m, ZERO
    elseif part == 'barrel' then
        return a.muzzle, ZERO
    elseif kind == 'sc_' then
        return a.sight, ZERO
    elseif kind == 'fl_' then
        -- a lanterna grande já está virada para a direita da arma; do lado esquerdo vira-se 180° (sem depender do sentido das rotações)
        return a.flash, (a.side == 1) and vec3(180.0, 0.0, 0.0) or ZERO
    elseif part:sub(1, 4) == 'grip' then
        return a.grip, ZERO
    elseif part:sub(1, 4) == 'drum' and a.magwell then
        return a.magwell, ZERO
    end
    return vec3(a.mag.x, a.mag.y, a.mag.z + 0.004), ZERO -- a inclinação do carregador já vem no modelo
end

--- Tipos de peça a mostrar numa skin: has(hash do componente) diz se a arma tem esse acessório.
local function partsFor(model, has)
    local a = SkinAttach.Anchors[model]
    local map = a and SkinAttach.Parts[a.weapon]
    local list = {}
    if not map then return list end
    for _, att in ipairs(Loadout.Weapons[a.weapon] or {}) do
        local part = map[att.id]
        if part and has(att.hash) then list[#list + 1] = part end
    end
    table.sort(list)
    return list
end

--- Modelos a criar presos à skin: { nome, posição, rotação }, com as peças da própria skin que ficam.
local function layout(o, list)
    local a = SkinAttach.Anchors[o.model]
    local out = {}
    if not a then return out end
    local muzzle, mag, barrel = false, false, false
    for _, p in ipairs(list) do
        local kind = p:sub(1, 3)
        if kind == 'sup' or kind == 'mz_' or p == 'barrel' then muzzle = true end
        if p == 'barrel' then barrel = true end
        if p:sub(1, 4) == 'drum' or p:sub(1, 4) == 'mag_' then mag = true end
    end
    if a.mzp and not muzzle then out[#out + 1] = { a.mzp, ZERO, ZERO } end
    if a.magp and not mag then out[#out + 1] = { a.magp, ZERO, ZERO, true } end
    if a.gripp then
        local grip = false
        for _, p in ipairs(list) do if p:sub(1, 4) == 'grip' then grip = true end end
        if not grip then out[#out + 1] = { a.gripp, ZERO, ZERO } end
    end
    for _, p in ipairs(list) do
        if p:sub(1, 4) == 'mag_' and a.magx then
            out[#out + 1] = { a.magx, ZERO, ZERO, true }
        else
            local pos, rot = placePart(p, a, barrel)
            if pos then
                local isMag = p:sub(1, 4) == 'drum' or p:sub(1, 4) == 'mag_'
                out[#out + 1] = { ('w_vg_at_%s_%s'):format(p, o.theme), pos, rot, isMag }
            else
                print(('^3[pvp] acessório %s sem ponto de encaixe na skin %s^7'):format(p, o.model))
            end
        end
    end
    return out
end

--- Cria (ou troca) as peças de uma skin já criada. far: ver build().
local function setParts(o, list, far)
    local want = layout(o, list)
    local names = {}
    for i, w in ipairs(want) do names[i] = w[1] end
    local key = table.concat(names, ',')
    if o.partsKey == key then return end
    for _, e in ipairs(o.parts) do if DoesEntityExist(e) then DeleteEntity(e) end end
    o.parts, o.partsKey, o.mags, o.clipOn, o.clipRel = {}, key, {}, nil, nil
    if not DoesEntityExist(o.body) then return end
    local at = GetEntityCoords(o.body)
    local missing = false
    for _, w in ipairs(want) do
        local name, pos, rot, isMag = w[1], w[2], w[3], w[4]
        if not (loadModel(joaat(name)) and DoesEntityExist(o.body)) then
            missing = true
        else
            local e = CreateObjectNoOffset(joaat(name), at.x, at.y, at.z, false, false, false)
            SetEntityCollision(e, false, false)
            SetEntityAsMissionEntity(e, true, true)
            release(joaat(name))
            if far then SetEntityLodDist(e, 10000) end
            AttachEntityToEntity(e, o.body, -1, pos.x, pos.y, pos.z, rot.x, rot.y, rot.z, false, false, false, false, 2, true)
            o.parts[#o.parts + 1] = e
            -- carregadores: seguem o carregador do GTA (que sai da arma e vai para a mão ao recarregar), ver followClip
            if isMag then o.mags[#o.mags + 1] = { ent = e, pos = pos, rot = rot, name = name } end
        end
    end
    if missing then o.partsKey = nil end -- alguma peça não carregou: tenta outra vez no próximo ciclo
end

local function destroy(o)
    if not o then return end
    for _, e in ipairs(o.parts or {}) do if DoesEntityExist(e) then DeleteEntity(e) end end
    for _, h in ipairs(o.fx or {}) do if h then StopParticleFxLooped(h, false) end end -- false = efeito em pausa (pulse)
    for _, p in ipairs(o.spins) do if DoesEntityExist(p.ent) then DeleteEntity(p.ent) end end
    if DoesEntityExist(o.body) then DeleteEntity(o.body) end
end

local function animate(o)
    local t = GetGameTimer() / 1000.0
    for _, p in ipairs(o.spins) do
        local a = (t * p.w) % 360.0
        AttachEntityToEntity(p.ent, o.body, -1, p.at.x, p.at.y, p.at.z,
            p.ax == 'x' and a or 0.0, p.ax == 'y' and a or 0.0, p.ax == 'z' and a or 0.0, false, false, false, false, 2, true)
    end
    local l = SkinThemes[o.theme].light
    if l then
        local c = GetOffsetFromEntityInWorldCoords(o.body, 0.10, 0.0, 0.09)
        DrawLightWithRange(c.x, c.y, c.z, l[1], l[2], l[3], 1.0, 1.4 + 0.5 * math.sin(t * 3.0))
    end
end

-- A arma fica transparente (alpha 0) em vez de invisível: SetEntityVisible escondia também a skin presa a ela
-- (a arma ficava invisível sem skin, na mão e no clone da Loja). É o HideMode 'alpha' do pack Skinforge.
local function hide(gun, on)
    if not DoesEntityExist(gun) then return end
    if on then SetEntityAlpha(gun, 0, false) else ResetEntityAlpha(gun) end
end

-- Todas as armas do GTA têm a pega no osso Gun_GripR: a skin alinha-se por aí (valores do pack).
local function attach(o, gun)
    local bone = GetEntityBoneIndexByName(gun, 'Gun_GripR')
    local g = vec3(0.0, 0.0, 0.0)
    if bone ~= -1 then
        local w = GetWorldPositionOfEntityBone(gun, bone)
        g = GetOffsetFromEntityGivenWorldCoords(gun, w.x, w.y, w.z)
    end
    o.gun = gun
    o.goff = vec3(g.x + 0.100, g.y + (o.skin.kind == 'p' and 0.016 or 0.023), g.z + 0.057) -- onde fica a skin, no referencial da arma
    AttachEntityToEntity(o.body, gun, -1, o.goff.x, o.goff.y, o.goff.z, 0.0, 0.0, 0.0, false, false, false, false, 2, true)
end

local function drop(ped)
    local r = WS.rigs[ped]
    if not r then return end
    WS.rigs[ped] = nil
    hide(r.gun, false)
    if DoesEntityExist(r.gun) then -- os acessórios normais voltam a ver-se
        for _, obj in ipairs(GetGamePool('CObject')) do
            if GetEntityAttachedTo(obj) == r.gun then ResetEntityAlpha(obj) end
        end
    end
    destroy(r.obj)
end

--- Pré-visualização na Loja e no Vestuário: põe a skin (modelo) no objeto da arma, ou tira-a (model = nil).
function WS.Preview(obj, model)
    local p = WS.preview
    if p and p.gun == obj and p.model == model then return end
    WS.preview = nil
    if p then
        hide(p.gun, false)
        destroy(p.obj)
        if DoesEntityExist(p.gun) then -- os acessórios normais do clone voltam a ver-se
            for _, obj in ipairs(GetGamePool('CObject')) do
                if GetEntityAttachedTo(obj) == p.gun then ResetEntityAlpha(obj) end
            end
        end
    end
    if not model or not obj or not DoesEntityExist(obj) then WS.previewToken = nil return end
    local token = {}
    WS.previewToken = token
    hide(obj, true) -- escondida já: sem isto via-se a arma normal enquanto a skin carregava
    local o = build(model, GetEntityCoords(obj), true)
    if WS.previewToken ~= token or not DoesEntityExist(obj) then return destroy(o) end -- entretanto mudou
    if not o then return hide(obj, false) end
    attach(o, obj)
    hide(obj, true)
    setParts(o, partsFor(model, function(h) return HasWeaponGotWeaponComponent(obj, h) end), true)
    if WS.previewToken ~= token or not DoesEntityExist(obj) then -- trocaram de skin enquanto as peças carregavam
        -- (sem isto ficavam duas skins sobrepostas na Loja/Loadout; a arma só volta a aparecer se mais nenhuma skin a usa)
        if not (WS.preview and WS.preview.gun == obj) and WS.previewToken == nil then hide(obj, false) end
        return destroy(o)
    end
    WS.preview = { gun = obj, model = model, obj = o, theme = o.theme }
end

WS.why = {} -- [ped] = último motivo do ciclo (para o /pvp_skin)

local function tick()
    do
        local me, live, themes, count, near = GetEntityCoords(PlayerPedId()), {}, {}, 0, {}
        if WS.preview then themes[WS.preview.theme] = true count = 1 end
        for _, ply in ipairs(GetActivePlayers()) do
            local ped = GetPlayerPed(ply)
            if DoesEntityExist(ped) then
                local d = #(GetEntityCoords(ped) - me)
                if d < RANGE then near[#near + 1] = { ply = ply, ped = ped, d = d } end
            end
        end
        table.sort(near, function(a, b) return a.d < b.d end)
        for _, n in ipairs(near) do
            local weaponId = weaponByHash[GetSelectedPedWeapon(n.ped) & 0xFFFFFFFF]
            local skins = weaponId and Player(GetPlayerServerId(n.ply)).state.pvpSkins
            local model = type(skins) == 'table' and skins[weaponId]
            local gun = model and Shop.SkinData[model] and GetCurrentPedWeaponEntityIndex(n.ped) or 0
            WS.why[n.ped] = not model and 'sem skin para a arma na mão' or gun == 0 and 'sem objeto da arma na mão'
                or not IsEntityVisible(n.ped) and 'jogador invisível' or 'ok'
            if gun ~= 0 and DoesEntityExist(gun) and IsEntityVisible(n.ped) then
                live[n.ped] = true
                local theme = Shop.SkinData[model].t
                if not themes[theme] and count < MAX_ANIMATED then themes[theme] = true count = count + 1 end
                local r = WS.rigs[n.ped]
                if r and (r.gun ~= gun or r.model ~= model) then drop(n.ped) r = nil end
                if not r then
                    hide(gun, true) -- escondida já: sem isto via-se a arma normal enquanto a skin carregava
                    local obj = build(model, GetEntityCoords(n.ped))
                    -- carregar pode demorar: confirma que a mesma arma continua na mão
                    if obj and DoesEntityExist(gun) and GetCurrentPedWeaponEntityIndex(n.ped) == gun then
                        WS.rigs[n.ped] = { gun = gun, model = model, obj = obj }
                        attach(obj, gun)
                        hide(gun, true)
                        WS.why[n.ped] = 'criada'
                        r = WS.rigs[n.ped]
                    else
                        if DoesEntityExist(gun) then hide(gun, false) end
                        WS.why[n.ped] = not obj and 'o modelo não criou' or ('a arma mudou durante o carregamento (%s → %s)'):format(gun, GetCurrentPedWeaponEntityIndex(n.ped))
                        destroy(obj)
                    end
                end
            end
        end
        for ped, r in pairs(WS.rigs) do
            if live[ped] then -- acessórios: os do jogador podem mudar com a arma na mão
                local weapon = GetSelectedPedWeapon(ped)
                setParts(r.obj, partsFor(r.model, function(h) return HasPedGotWeaponComponent(ped, weapon, h) end), false)
            end
        end
        for ped in pairs(WS.rigs) do if not live[ped] then drop(ped) end end
        for theme in pairs(themes) do
            if #SkinThemes[theme].anim > 0 then CreateThread(function() startGlow(theme) end) end
        end
        for theme, set in pairs(WS.duis) do
            if not themes[theme] and GetGameTimer() - set.seen > 8000 then stopGlow(theme) end
        end
    end
end

CreateThread(function()
    while true do
        local ok, err = pcall(tick) -- um erro não pode parar o ciclo (a arma ficava escondida sem skin)
        if not ok then print('^1[pvp] skins: ' .. tostring(err) .. '^7') end
        Wait(250)
    end
end)

-- Os carregadores e acessórios normais do GTA são objetos à parte, presos à arma (e à mão ao recarregar):
-- escondem-se para não aparecerem ao lado das peças da skin (ex.: dois carregadores na mão ao recarregar).
local lastScan = 0

-- Modelos dos carregadores do GTA de cada arma (normal, alargado e tambor).
local clipModels = {}
local function clipsOf(weaponId)
    local set = clipModels[weaponId]
    if set then return set end
    set = {}
    local w = Weapons.ById[weaponId]
    local comps = { ('COMPONENT_%s_CLIP_01'):format(w.hash:sub(8)) }
    for _, a in ipairs(Loadout.Weapons[weaponId] or {}) do
        if a.slot == 'mag' then comps[#comps + 1] = a.component end
    end
    for _, c in ipairs(comps) do
        local m = GetWeaponComponentTypeModel(joaat(c))
        if m and m ~= 0 then set[m] = true end
    end
    clipModels[weaponId] = set
    return set
end

--- Carregador da skin ao recarregar. Fica preso à skin; enquanto a mão tem o carregador novo do GTA, solta-se e é
--- posto, frame a frame, no sítio desse carregador. Nunca fica preso a objetos do GTA (o jogo esconde-os e apaga-os,
--- e isso levava o carregador da skin com eles). Se desaparecer ou ficar escondido, é criado de novo na hora.
local function remakeMag(o, m)
    local h = joaat(m.name)
    if not HasModelLoaded(h) then RequestModel(h) return false end
    if DoesEntityExist(m.ent) then DeleteEntity(m.ent) end
    local at = GetEntityCoords(o.body)
    local e = CreateObjectNoOffset(h, at.x, at.y, at.z, false, false, false)
    SetEntityCollision(e, false, false)
    SetEntityAsMissionEntity(e, true, true)
    AttachEntityToEntity(e, o.body, -1, m.pos.x, m.pos.y, m.pos.z, m.rot.x, m.rot.y, m.rot.z, false, false, false, false, 2, true)
    for i, p in ipairs(o.parts) do if p == m.ent then o.parts[i] = e end end
    m.ent = e
    return true
end

local function followClip(ped, r)
    local o = r.obj
    if not o.mags or #o.mags == 0 then return end
    local a = SkinAttach.Anchors[r.model]
    if not a or not o.goff or not DoesEntityExist(o.body) then return end
    local set = clipsOf(a.weapon)
    local reloading = IsPedReloading(ped)
    local ours = { [o.body] = true, [r.gun] = true }
    for _, e in ipairs(o.parts) do ours[e] = true end
    local gunClip, handClip, dropClip
    local pc = GetEntityCoords(ped)
    for _, obj in ipairs(GetGamePool('CObject')) do
        if not ours[obj] and set[GetEntityModel(obj)] then
            local att = GetEntityAttachedTo(obj)
            if att == r.gun then
                gunClip = obj
            elseif att == ped and reloading then
                handClip = obj -- o carregador novo na mão
            elseif att == 0 and #(GetEntityCoords(obj) - pc) < 3.0 then
                SetEntityAlpha(obj, 0, false) -- o carregador do GTA que cai ao chão
                if reloading then dropClip = obj end
            end
        end
    end
    -- referência: posição/rotação de cada peça em relação ao carregador do GTA quando está na arma
    if gunClip and not reloading and not o.clipRel then
        local tr = GetEntityRotation(gunClip, 2)
        for _, m in ipairs(o.mags) do
            local w = GetOffsetFromEntityInWorldCoords(o.body, m.pos.x, m.pos.y, m.pos.z)
            m.lp = GetOffsetFromEntityGivenWorldCoords(gunClip, w.x, w.y, w.z)
            m.lr = GetEntityRotation(o.body, 2) + m.rot - tr
        end
        o.clipRel = true
    end
    -- ao recarregar, segue o carregador do GTA onde quer que ele esteja: a sair da arma (o osso mexe-se), na mão,
    -- a cair; sem nenhum à vista, fica na skin
    local follow = reloading and o.clipRel and (handClip or gunClip or dropClip) or nil
    local inHand = follow and DoesEntityExist(follow) and follow or nil
    for _, m in ipairs(o.mags) do
        if not DoesEntityExist(m.ent) then
            remakeMag(o, m)
            m.free = false
        elseif inHand and m.lp then
            if not m.free then DetachEntity(m.ent, false, false) m.free = true end
            local w = GetOffsetFromEntityInWorldCoords(inHand, m.lp.x, m.lp.y, m.lp.z)
            SetEntityCoordsNoOffset(m.ent, w.x, w.y, w.z, false, false, false)
            local cr = GetEntityRotation(inHand, 2)
            SetEntityRotation(m.ent, cr.x + m.lr.x, cr.y + m.lr.y, cr.z + m.lr.z, 2, false)
        elseif m.free or not IsEntityAttachedToEntity(m.ent, o.body) then
            DetachEntity(m.ent, false, false)
            AttachEntityToEntity(m.ent, o.body, -1, m.pos.x, m.pos.y, m.pos.z, m.rot.x, m.rot.y, m.rot.z, false, false, false, false, 2, true)
            m.free = false
        end
        if DoesEntityExist(m.ent) then
            if GetEntityAlpha(m.ent) < 255 then ResetEntityAlpha(m.ent) end
            if not IsEntityVisible(m.ent) then
                SetEntityVisible(m.ent, true, false)
                if not IsEntityVisible(m.ent) and not reloading then remakeMag(o, m) m.free = false end -- escondido pelo jogo
            end
        end
    end
end

local function hideExtras(ped, r)
    local ours = { [r.obj.body] = true }
    for _, e in ipairs(r.obj.parts) do ours[e] = true end
    for _, e in ipairs(r.obj.spins) do ours[e.ent] = true end
    for _, obj in ipairs(GetGamePool('CObject')) do
        if not ours[obj] then
            local att = GetEntityAttachedTo(obj)
            if att == r.gun or (att == ped and IsPedReloading(ped)) then SetEntityAlpha(obj, 0, false) end
        end
    end
end

CreateThread(function()
    while true do
        local busy = false
        local scan = GetGameTimer() - lastScan > 500
        if scan then lastScan = GetGameTimer() end
        for ped, r in pairs(WS.rigs) do
            if DoesEntityExist(r.gun) and DoesEntityExist(r.obj.body) then
                busy = true
                hide(r.gun, true) -- o jogo volta a mostrar a arma em algumas ações
                if IsPedReloading(ped) then r.reloadUntil = GetGameTimer() + 1500 end
                if scan or (r.reloadUntil or 0) > GetGameTimer() then hideExtras(ped, r) followClip(ped, r) end
                animate(r.obj)
            end
        end
        local p = WS.preview
        if p and DoesEntityExist(p.obj.body) then
            busy = true
            animate(p.obj)
            if scan and DoesEntityExist(p.gun) then -- acessórios normais do clone da Loja/Loadout (ex.: tambor do GTA)
                local ours = { [p.obj.body] = true }
                for _, e in ipairs(p.obj.parts) do ours[e] = true end
                for _, obj in ipairs(GetGamePool('CObject')) do
                    if not ours[obj] and GetEntityAttachedTo(obj) == p.gun then SetEntityAlpha(obj, 0, false) end
                end
            end
        end
        Wait(busy and 0 or 200)
    end
end)

-- -- Diagnóstico (F8): /pvp_skin com a arma na mão mostra se a skin carregou e onde está.
-- RegisterCommand('pvp_skin', function()
--     local ped = PlayerPedId()
--     local weaponId = weaponByHash[GetSelectedPedWeapon(ped) & 0xFFFFFFFF]
--     local skins = Player(GetPlayerServerId(PlayerId())).state.pvpSkins
--     local model = weaponId and type(skins) == 'table' and skins[weaponId]
--     print(('[pvp_skin] arma=%s skins=%s'):format(tostring(weaponId), json.encode(skins or {})))
--     if not model then return print('[pvp_skin] sem skin equipada para esta arma') end
--     local s = Shop.SkinData[model]
--     print(('[pvp_skin] modelo=%s noJogo=%s carregado=%s texturas(vgt_%s)=%s'):format(model,
--         tostring(IsModelInCdimage(joaat(model))), tostring(HasModelLoaded(joaat(model))), s and s.t, tostring(s and HasStreamedTextureDictLoaded('vgt_' .. s.t))))
--     local r = WS.rigs[ped]
--     print(('[pvp_skin] ciclo: %s | arma na mão=%s visível=%s'):format(tostring(WS.why[ped]), GetCurrentPedWeaponEntityIndex(ped), tostring(IsEntityVisible(GetCurrentPedWeaponEntityIndex(ped)))))
--     if not r then return print('[pvp_skin] a skin não foi criada') end
--     local body = r.obj.body
--     print(('[pvp_skin] skin existe=%s visível=%s alpha=%s distância à arma=%.2f m'):format(tostring(DoesEntityExist(body)),
--         tostring(IsEntityVisible(body)), tostring(GetEntityAlpha(body)), #(GetEntityCoords(body) - GetEntityCoords(r.gun))))
-- end, false)

-- Pré-carregamento: corpos e peças das skins, peças que rodam e acessórios do tema, uns de cada vez para não pesar.
CreateThread(function()
    Wait(3000)
    local names, seen = {}, {}
    local function add(n) if n and not seen[n] then seen[n] = true names[#names + 1] = n end end
    for model, a in pairs(SkinAttach.Anchors) do add(a.core) add(a.mzp) add(a.magp) add(a.gripp) end
    for _, s in pairs(Shop.SkinData) do for _, p in ipairs(s.sp or {}) do add('w_vg_p_' .. p.p) end end
    for model, a in pairs(SkinAttach.Anchors) do
        add(a.magx)
        for _, part in pairs(SkinAttach.Parts[a.weapon] or {}) do
            if part:sub(1, 4) ~= 'mag_' or not a.magx then add(('w_vg_at_%s_%s'):format(part, Shop.SkinData[model].t)) end
        end
    end
    for _, n in ipairs(names) do
        local h = joaat(n)
        if IsModelInCdimage(h) then
            WS.pinned[h] = true
            RequestModel(h)
            local untilT = GetGameTimer() + 5000
            while not HasModelLoaded(h) and GetGameTimer() < untilT do Wait(0) end
        end
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= resource then return end
    for ped in pairs(WS.rigs) do drop(ped) end
    WS.Preview(nil, nil)
    for theme in pairs(WS.duis) do stopGlow(theme) end
    for h in pairs(WS.pinned) do SetModelAsNoLongerNeeded(h) end
end)
