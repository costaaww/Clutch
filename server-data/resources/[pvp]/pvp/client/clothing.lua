-- Roupa (client): pedidos da NUI do Vestuário e a ferramenta de fotos /pvpfotos (só admins).
PVP.Forward('clothing:get', 'pvp:clothing:get')
PVP.Forward('clothing:buy', 'pvp:clothing:buy')
PVP.Forward('inventory:get', 'pvp:inventory:get')
PVP.Forward('inventory:openBox', 'pvp:inventory:openBox')
PVP.Forward('code:redeem', 'pvp:code:redeem') -- códigos promocionais (campo Código no Inventário)
RegisterNUICallback('inventory:useSound', function(data, cb)
    local res = PVP.Localize(lib.callback.await('pvp:inventory:useSound', false, data))
    if res.ok then PVP.settings = res.settings end
    cb(res)
end)
PVP.Forward('clothing:buyPack', 'pvp:clothing:buyPack')
PVP.Forward('clothing:saveFit', 'pvp:clothing:saveFit')

-- Um admin gravou o ajuste de um casaco: vale já, sem restart.
RegisterNetEvent('pvp:clothing:fit', function(sex, torso, arms, tshirt)
    Clothing.Fit[sex] = Clothing.Fit[sex] or {}
    Clothing.Fit[sex][torso] = { arms = arms, tshirt = tshirt }
end)

-- Peça recebida fora do Vestuário (caixa de roupa): a grelha marca-a logo como tua.
RegisterNetEvent('pvp:clothing:owned', function(id) PVP.SendUI('clothing:owned', id) end)

-- Nome que o GTA dá à peça (o das lojas de roupa). Só as peças das lojas/DLC têm; as outras devolvem nil.
-- A struct ShopPedComponent/ShopPedProp tem 136 bytes e o texto (label) começa no byte 72.
local function gtaName(ped, slot, n)
    local ok, name = pcall(function()
        local hash = slot.prop and GetHashNameForProp(ped, slot.id, n, 0) or GetHashNameForComponent(ped, slot.id, n, 0)
        if not hash or hash == 0 then return end
        local blob = ('\0'):rep(136)
        Citizen.InvokeNative(slot.prop and 0x5D5CAFF661DDF6FC or 0x74C0E2A57EC66760, hash, blob) -- GetShopPedProp / GetShopPedComponent
        local label = blob:sub(73):match('^[^%z]+')
        local text = label and GetLabelText(label)
        if text and text ~= 'NULL' and text ~= '' then return text end
    end)
    return ok and name or nil
end

-- ---------------------------------------------------------------------------
-- /pvpfotos [campo | contar | parar]
--   sem argumento: mede quantas peças há (data/clothing.json) e fotografa as que ainda não têm foto;
--   campo (ex.: torso_1): só esse campo; campo + número [m|f] (ex.: torso_1 264 m): refaz só essa foto; contar: só mede; parar: termina.
-- Cada peça é vestida num boneco à frente de um fundo verde; a NUI recorta, tira o verde e devolve um webp,
-- que o servidor grava em clothes/. As fotos novas aparecem na grelha depois de "restart pvp".
-- ---------------------------------------------------------------------------
local MODELS = { m = `mp_m_freemode_01`, f = `mp_f_freemode_01` }

-- Enquadramento de cada campo: osso do GTA, deslocação em altura (m) e distância da câmara (m).
local FRAMING = {
    torso_1   = { bone = 24818, z = -0.12, dist = 1.15 }, -- SKEL_Spine3
    tshirt_1  = { bone = 24818, z = -0.12, dist = 1.15 },
    arms      = { bone = 24818, z = -0.15, dist = 1.70 },
    pants_1   = { bone = 11816, z = -0.40, dist = 1.75 }, -- SKEL_Pelvis
    shoes_1   = { bone = 11816, z = -0.88, dist = 0.95 },
    mask_1    = { bone = 31086, z = 0.03,  dist = 0.70 }, -- SKEL_Head
    helmet_1  = { bone = 31086, z = 0.10,  dist = 0.80 },
    glasses_1 = { bone = 31086, z = 0.03,  dist = 0.55 },
    chain_1   = { bone = 39317, z = -0.12, dist = 0.80 }, -- SKEL_Neck_1
    -- Luvas: só a mão direita, de perto (mãos no ar; a câmara roda 180º para os dedos ficarem para baixo, como nas lojas).
    -- Vista por trás e um pouco de fora (angle): vê-se as costas da mão, de lado, como nas lojas de roupa.
    gloves    = { bone = 57005, z = 0.07,  dist = 0.85, roll = 180.0, crop = 0.45, angle = -150.0 }, -- SKEL_R_Hand
}
-- Pose das fotos das luvas: mãos no ar (a mão fica longe do corpo, com o fundo verde atrás). A primeira que existir.
local HANDS_UP = { { 'missminuteman_1ah', 'handsup_base' }, { 'random@mugging3', 'handsup_standing_base' } }

local session -- { stop = bool } enquanto /pvpfotos corre
-- Fotos a ser recortadas pela NUI (em paralelo com a próxima peça): [token] = { sex, key, n, at }.
local pending, inflight, taken = {}, 0, 0

RegisterNUICallback('clothing:photoDone', function(data, cb)
    cb({})
    local job = type(data) == 'table' and pending[data.token]
    if not job then return end
    pending[data.token] = nil
    inflight = inflight - 1
    if type(data.image) == 'string' and data.image ~= '' then
        TriggerLatentServerEvent('pvp:clothing:photo', 200000, job.sex, job.key, job.n, data.image)
        taken = taken + 1
        if taken % 50 == 0 then PVP.SendUI('notify', { type = 'info', text = ('%d fotos tiradas.'):format(taken) }) end
    else
        print(('[pvpfotos] %s %s %d: recorte falhou, peça saltada'):format(job.sex, job.key, job.n))
    end
end)

local function loadModel(hash)
    RequestModel(hash)
    local timeout = GetGameTimer() + 10000
    while not HasModelLoaded(hash) and GetGameTimer() < timeout do Wait(0) end
    return HasModelLoaded(hash)
end

--- Põe o boneco só com a roupa de base (e sem acessórios).
local function dressBase(ped, sex)
    SetPedDefaultComponentVariation(ped)
    ClearAllPedProps(ped)
    for key, n in pairs(Config.Clothing.PhotoBase[sex]) do
        local slot = Clothing.SlotByKey[key]
        if slot and not slot.prop then SetPedComponentVariation(ped, slot.id, n, 0, 0) end
    end
end

--- Veste a peça e espera que o GTA a carregue.
local function wear(ped, slot, n)
    local timeout = GetGameTimer() + 3000
    if slot.prop then
        SetPedPreloadPropData(ped, slot.id, n, 0)
        while not HasPedPreloadPropDataFinished(ped) and GetGameTimer() < timeout do Wait(0) end
        SetPedPropIndex(ped, slot.id, n, 0, true)
        ReleasePedPreloadPropData(ped)
    else
        SetPedPreloadVariationData(ped, slot.id, n, 0)
        while not HasPedPreloadVariationDataFinished(ped) and GetGameTimer() < timeout do Wait(0) end
        SetPedComponentVariation(ped, slot.id, n, 0, 0)
        ReleasePedPreloadVariationData(ped)
    end
end

--- Câmara apontada à zona da peça; o fundo verde fica atrás do boneco, de frente para a câmara.
local function frame(cam, ped, key)
    local f = FRAMING[key] or FRAMING.torso_1
    local target = GetPedBoneCoords(ped, f.bone, 0.0, 0.0, 0.0) + vec3(0.0, 0.0, f.z)
    local fwd = GetEntityForwardVector(ped)
    local dir = fwd
    if f.side or f.angle then -- vista de lado (orelha/pulso): roda 70º para o lado da peça (ou f.angle graus)
        local a = math.rad(f.angle or (f.right and -70.0 or 70.0))
        dir = vec3(fwd.x * math.cos(a) - fwd.y * math.sin(a), fwd.x * math.sin(a) + fwd.y * math.cos(a), 0.0)
    end
    SetCamCoord(cam, target.x + dir.x * f.dist, target.y + dir.y * f.dist, target.z + 0.02)
    PointCamAtCoord(cam, target.x, target.y, target.z)
    if f.roll then -- rodar a imagem: fixa a rotação de "apontar" e acrescenta o roll
        Wait(0)
        local rot = GetCamRot(cam, 2)
        StopCamPointing(cam)
        SetCamRot(cam, rot.x, f.roll, rot.z, 2)
    end
    return target, dir
end

local function screenshot(encoding) -- 'jpg' (fotos das peças, a NUI recorta e passa a webp) ou 'webp' (mapas)
    local p = promise.new()
    local answered = false
    exports['screenshot-basic']:requestScreenshot({ encoding = encoding or 'jpg', quality = encoding == 'webp' and 0.85 or 0.95 }, function(data) if not answered then answered = true; p:resolve(data) end end)
    SetTimeout(5000, function() if not answered then answered = true; p:resolve(false) end end)
    return Citizen.Await(p)
end

--- Manda a captura para a NUI recortar (tira o verde, webp 256x256) sem esperar: a NUI responde em clothing:photoDone
--- e aí segue para o servidor. No máximo 3 ao mesmo tempo; uma que não responda em 5 s é dada como perdida.
local token = 0
local function process(sex, key, n, image, crop)
    while inflight >= 3 do Wait(0) end
    token = token + 1
    local id = token
    pending[id] = { sex = sex, key = key, n = n }
    inflight = inflight + 1
    PVP.SendUI('clothing:photo', { token = id, image = image, crop = crop })
    SetTimeout(5000, function()
        if pending[id] then
            pending[id] = nil
            inflight = inflight - 1
            print(('[pvpfotos] %s %s %d: sem resposta do recorte, peça saltada'):format(sex, key, n))
        end
    end)
end

local function notify(text) PVP.SendUI('notify', { type = 'info', text = text }) print('[pvpfotos] ' .. text) end

--- Casaco vestido como no Vestuário: roupa de base + o casaco, pelo mesmo Appearance.Apply (que faz o Clothing.Normalize:
--- braços e t-shirt do ajuste da staff). Devolve os braços que ficaram, para o fio dos frames não os trocar.
local function wearJacket(ped, sex, n)
    local skin = { sex = sex == 'f' and 1 or 0 }
    for key, v in pairs(Config.Clothing.PhotoBase[sex]) do skin[key] = v end
    skin.torso_1 = n
    wear(ped, Clothing.SlotByKey.torso_1, n) -- pré-carrega o casaco
    Appearance.Apply(ped, skin)
    return GetPedDrawableVariation(ped, 3)
end

local function run(only, redo, one, oneSex) -- one = só essa peça (refaz a foto), oneSex = só esse sexo
    local base = Config.Lobby.Origin
    if Lobby.open then PVP.CloseLobby() end
    DoScreenFadeOut(200)
    Wait(300)

    local me = PlayerPedId()
    SetEntityCoords(me, base.x, base.y, base.z - 3.0, false, false, false, false)
    FreezeEntityPosition(me, true)
    SetEntityVisible(me, false, false)

    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    session.cam = cam
    SetCamFov(cam, 40.0)
    RenderScriptCams(true, false, 0, true, true)

    -- Fundo verde (DrawPoly tem de ser desenhado em todos os frames, nos dois sentidos para não ser cortado).
    local wall
    CreateThread(function()
        while session do
            HideHudAndRadarThisFrame()
            -- Só os bonecos das fotos ficam visíveis: outros jogadores no lobby (ou peds perto) entravam no enquadramento.
            local mine = {}
            for _, ped in pairs(session.peds or {}) do mine[ped] = true end
            for _, ped in ipairs(GetGamePool('CPed')) do
                if not mine[ped] then SetEntityLocallyInvisible(ped) end
            end
            -- Braços SEMPRE os de base (Config.Clothing.PhotoBase) ou os do casaco a ser fotografado, em todos os frames.
            for sex, ped in pairs(not session.armsFree and session.peds or {}) do -- exceto ao fotografar os próprios braços
                local arms = session.arms and session.arms[sex] or Config.Clothing.PhotoBase[sex].arms
                if GetPedDrawableVariation(ped, 3) ~= arms then SetPedComponentVariation(ped, 3, arms, 0, 0) end
            end
            NetworkOverrideClockTime(12, 0, 0)
            if wall then
                local a, b, c, d = wall[1], wall[2], wall[3], wall[4]
                DrawPoly(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, 0, 255, 0, 255)
                DrawPoly(c.x, c.y, c.z, b.x, b.y, b.z, a.x, a.y, a.z, 0, 255, 0, 255)
                DrawPoly(a.x, a.y, a.z, c.x, c.y, c.z, d.x, d.y, d.z, 0, 255, 0, 255)
                DrawPoly(d.x, d.y, d.z, c.x, c.y, c.z, a.x, a.y, a.z, 0, 255, 0, 255)
            end
            Wait(0)
        end
    end)
    DoScreenFadeIn(200)

    local counts, peds = { m = {}, f = {} }, {}
    session.peds = peds
    for sex, model in pairs(MODELS) do
        if not loadModel(model) then notify('Falhou a carregar o modelo ' .. sex) else
            local ped = CreatePed(4, model, base.x, base.y, base.z, base.w, false, true)
            FreezeEntityPosition(ped, true)
            SetEntityInvincible(ped, true)
            SetBlockingOfNonTemporaryEvents(ped, true)
            SetEntityVisible(ped, false, false)
            dressBase(ped, sex)
            peds[sex] = ped
            for _, slot in ipairs(Clothing.Slots) do
                if not slot.gloves then counts[sex][slot.key] = slot.prop and GetNumberOfPedPropDrawableVariations(ped, slot.id) or GetNumberOfPedDrawableVariations(ped, slot.id) end
            end
        end
    end
    -- Peças de DLC (Config.Clothing.Collections): coleção + número local → número global neste game build.
    counts.extra = { m = {}, f = {} }
    for key, bySex in pairs(Config.Clothing.Collections or {}) do
        local slot = Clothing.SlotByKey[key]
        for _, sex in ipairs({ 'm', 'f' }) do
            if slot and peds[sex] and type(bySex[sex]) == 'table' then
                local out = {}
                for i, ref in ipairs(bySex[sex]) do
                    local ok, n = pcall(GetPedDrawableGlobalIndexFromCollection, peds[sex], slot.id, ref[1], ref[2])
                    out[i] = ok and math.tointeger(n) or -1
                    print(('[pvpfotos] %s %s %s^%03d → %s'):format(sex, key, ref[1], ref[2], tostring(out[i])))
                end
                counts.extra[sex][key] = out
            end
        end
    end
    if not lib.callback.await('pvp:clothing:saveCounts', false, counts) then notify('Não foi possível gravar data/clothing.json.') end
    for _, sex in ipairs({ 'm', 'f' }) do
        if peds[sex] then
            for _, slot in ipairs(Clothing.Slots) do
                local list = {}
                for n = 0, (counts[sex][slot.key] or 0) - 1 do list[tostring(n)] = gtaName(peds[sex], slot, n) end
                lib.callback.await('pvp:clothing:saveNames', false, sex, slot.key, list)
            end
        end
    end
    notify('Peças contadas e nomes gravados em data/clothing.json.')

    taken = 0
    if only ~= 'contar' then
        for _, sex in ipairs({ 'm', 'f' }) do -- masculino primeiro (pairs não tem ordem)
            local ped = (not oneSex or oneSex == sex) and peds[sex]
            if ped then
            SetEntityVisible(ped, true, false)
            for _, slot in ipairs(Clothing.Slots) do
                if session.stop then break end
                if not slot.gloves and (not only or only == slot.key) then
                    session.armsFree = slot.key == 'arms'
                    local done = {}
                    if not redo and not one then -- refazer: tira outra vez as que já têm foto (substitui o ficheiro)
                        for _, n in ipairs(lib.callback.await('pvp:clothing:photosDone', false, sex, slot.key) or {}) do done[n] = true end
                    end
                    for n = one or 0, one or (counts[sex][slot.key] or 0) - 1 do -- inclui a 0 (roupa por defeito): também tem foto
                        if session.stop then break end
                        if not done[n] and n < (counts[sex][slot.key] or 0) then
                            -- Cada passo fica no F8 (se travar, a última linha diz onde); um erro numa peça salta-a.
                            local tag = ('%s %s %d'):format(sex, slot.key, n)
                            local ok, err = pcall(function()
                                dressBase(ped, sex)
                                session.arms = nil
                                if slot.key == 'torso_1' then
                                    session.arms = { [sex] = wearJacket(ped, sex, n) }
                                else
                                    wear(ped, slot, n)
                                end
                                if not session.armsFree then SetPedComponentVariation(ped, 3, session.arms and session.arms[sex] or Config.Clothing.PhotoBase[sex].arms, 0, 0) end -- braços certos, por cima do que a peça tenha mudado
                                local target, dir = frame(cam, ped, slot.key)
                                local back = target - dir * 1.2 -- parede 1,2 m atrás da peça, perpendicular à câmara
                                local side = vec3(-dir.y, dir.x, 0.0) * 4.0
                                wall = { back + side + vec3(0, 0, 4.0), back - side + vec3(0, 0, 4.0), back - side - vec3(0, 0, 4.0), back + side - vec3(0, 0, 4.0) }
                                Wait(30) -- 2-3 frames para a câmara e a peça aparecerem
                                local shot = screenshot()
                                if not shot then
                                    notify('O screenshot-basic não respondeu. Confirma que existe screenshot-basic/dist/ui.html e faz restart screenshot-basic.')
                                    session.stop = true
                                    return
                                end
                                process(sex, slot.key, n, shot) -- recorta em paralelo com a próxima peça

                            end)
                            if not ok then print('[pvpfotos] ' .. tag .. ': ERRO ' .. tostring(err)) end
                        end
                    end
                end
            end
            -- Luvas (/pvpfotos ou /pvpfotos gloves): a luva g vive no "arms" (Clothing.GloveArms); foto só da mão.
            if not session.stop and (not only or only == 'gloves') and Clothing.SlotByKey.gloves then
                local f = FRAMING.gloves
                local pose
                for _, a in ipairs(HANDS_UP) do
                    if DoesAnimDictExist(a[1]) then
                        RequestAnimDict(a[1])
                        local limit = GetGameTimer() + 3000
                        while not HasAnimDictLoaded(a[1]) and GetGameTimer() < limit do Wait(0) end
                        if HasAnimDictLoaded(a[1]) then pose = a break end
                    end
                end
                session.armsFree = true
                local G = Config.Clothing.Gloves[sex]
                for g = one or 1, one or #G.Starts do
                    if session.stop or g < 1 or g > #G.Starts then break end
                    local ok, err = pcall(function()
                        dressBase(ped, sex)
                        session.arms = nil
                        wear(ped, Clothing.SlotByKey.arms, Clothing.GloveArms(sex, Config.Clothing.PhotoBase[sex].arms, g))
                        if pose then
                            TaskPlayAnim(ped, pose[1], pose[2], 8.0, 8.0, -1, 49, 0.0, false, false, false)
                            Wait(400) -- a pose tem de estar parada antes de medir a mão
                        end
                        local target, dir = frame(cam, ped, 'gloves')
                        local back = target - dir * 1.2
                        local side = vec3(-dir.y, dir.x, 0.0) * 4.0
                        wall = { back + side + vec3(0, 0, 4.0), back - side + vec3(0, 0, 4.0), back - side - vec3(0, 0, 4.0), back + side - vec3(0, 0, 4.0) }
                        Wait(30)
                        local shot = screenshot()
                        if not shot then session.stop = true return end
                        process(sex, 'gloves', g, shot, f.crop)
                    end)
                    if not ok then print(('[pvpfotos] %s gloves %d: ERRO %s'):format(sex, g, tostring(err))) end
                end
                ClearPedTasksImmediately(ped)
                session.armsFree = false
            end
            SetEntityVisible(ped, false, false)
            end
        end
    end

    local deadline = GetGameTimer() + 6000
    while inflight > 0 and GetGameTimer() < deadline do Wait(50) end
    notify(('Terminado: %d fotos novas. Faz "restart pvp" para aparecerem no Vestuário.'):format(taken))
end

--- Desfaz tudo o que o /pvpfotos montou (corre sempre: no fim, depois de um erro ou com /pvpfotos parar 2x).
local function finish()
    local s = session
    if not s then return end
    session = nil
    for _, ped in pairs(s.peds or {}) do if DoesEntityExist(ped) then DeleteEntity(ped) end end
    for _, model in pairs(MODELS) do SetModelAsNoLongerNeeded(model) end
    RenderScriptCams(false, false, 0, true, true)
    if s.cam then DestroyCam(s.cam, false) end
    NetworkClearClockTimeOverride()
    local me = PlayerPedId()
    FreezeEntityPosition(me, false)
    SetEntityVisible(me, true, false)
    DoScreenFadeIn(0)
    PVP.OpenLobby()
end

RegisterCommand('pvpfotos', function(_, args)
    local arg = args[1]
    if arg == 'parar' then
        if session and session.stop then finish(); notify('Parado à força.') -- 2.º parar: se ficou preso
        elseif session then session.stop = true; notify('A parar depois da foto atual… (repete para forçar)') end
        return
    end
    if session then return notify('Já está a correr. Usa /pvpfotos parar.') end
    if arg and arg ~= 'contar' and not Clothing.SlotByKey[arg] then
        local keys = {}
        for _, s in ipairs(Clothing.Slots) do keys[#keys + 1] = s.key end
        return notify('Campo desconhecido. Usa: contar, parar ou ' .. table.concat(keys, ', ') .. ' (+ refazer para tirar outra vez as que já existem, ou + número [m|f] para refazer só uma peça)')
    end
    if Game.active then return notify('Não podes usar isto durante uma partida.') end
    if not lib.callback.await('pvp:clothing:photoStart', false) then return notify(Config.Text.NoPermission) end
    if GetResourceState('screenshot-basic') ~= 'started' then return notify('O resource screenshot-basic não está a correr.') end
    session = { stop = false }
    CreateThread(function()
        local one = math.tointeger(tonumber(args[2])) -- /pvpfotos torso_1 264 m → refaz só essa foto
        local oneSex = (args[3] == 'm' or args[3] == 'f') and args[3] or nil
        local ok, err = pcall(run, arg, args[2] == 'refazer', one and one >= 0 and one or nil, oneSex)
        if not ok then notify('Erro: ' .. tostring(err)) end
        finish()
    end)
end, false)

-- ---------------------------------------------------------------------------
-- /pvpmapa <id> (só admins): câmara livre sobre o mapa para tirar a imagem do ecrã de escolha de mapa.
-- WASD + rato movem, Q/E descem/sobem, Shift mais rápido, roda do rato = zoom, Enter = foto, Backspace = cancelar.
-- A foto (sem HUD) é gravada pelo servidor em maps/<id>.webp; aparece depois de "restart pvp".
-- ---------------------------------------------------------------------------
local mapping = false

local function help(text)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayHelp(0, false, false, -1)
end

local function mapPhoto(map)
    if Lobby.open then PVP.CloseLobby() end
    local me = PlayerPedId()
    local c = map.center
    -- O próprio PED (escondido e parado) vai para cima do mapa para o jogo carregar a zona.
    SetEntityVisible(me, false, false)
    FreezeEntityPosition(me, true)
    SetEntityCollision(me, false, false)
    SetEntityCoordsNoOffset(me, c.x, c.y, c.z + 40.0, false, false, false)

    local pos = vec3(c.x, c.y - map.radius * 0.9, c.z + map.radius * 0.6)
    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(cam, pos.x, pos.y, pos.z)
    PointCamAtCoord(cam, c.x, c.y, c.z)
    local rot = GetCamRot(cam, 2)
    StopCamPointing(cam)
    local pitch, yaw, fov = rot.x, rot.z, 50.0
    SetCamFov(cam, fov)
    RenderScriptCams(true, false, 0, true, true)

    local result
    while not result do
        local dt = GetFrameTime() * 60.0
        SetFocusPosAndVel(pos.x, pos.y, pos.z, 0.0, 0.0, 0.0)
        NetworkOverrideClockTime(13, 0, 0)
        DisableAllControlActions(0)
        HideHudAndRadarThisFrame()
        help(('~b~%s~s~~n~WASD/rato mover · Q/E descer/subir · Shift rápido · roda zoom~n~~INPUT_FRONTEND_ACCEPT~ foto · ~INPUT_FRONTEND_CANCEL~ cancelar'):format(map.label))

        yaw = yaw - GetDisabledControlNormal(0, 1) * 6.0
        pitch = math.max(-89.0, math.min(89.0, pitch - GetDisabledControlNormal(0, 2) * 6.0))
        local ry, rp = math.rad(yaw), math.rad(pitch)
        local forward = vec3(-math.sin(ry) * math.cos(rp), math.cos(ry) * math.cos(rp), math.sin(rp))
        local right = vec3(math.cos(ry), math.sin(ry), 0.0)
        local speed = (IsDisabledControlPressed(0, 21) and 1.5 or 0.35) * dt
        if IsDisabledControlPressed(0, 32) then pos = pos + forward * speed end -- W
        if IsDisabledControlPressed(0, 33) then pos = pos - forward * speed end -- S
        if IsDisabledControlPressed(0, 34) then pos = pos - right * speed end   -- A
        if IsDisabledControlPressed(0, 35) then pos = pos + right * speed end   -- D
        if IsDisabledControlPressed(0, 38) then pos = pos + vec3(0, 0, speed) end -- E
        if IsDisabledControlPressed(0, 44) then pos = pos - vec3(0, 0, speed) end -- Q
        if IsDisabledControlJustPressed(0, 241) then fov = math.max(20.0, fov - 3.0) end -- roda para cima
        if IsDisabledControlJustPressed(0, 242) then fov = math.min(90.0, fov + 3.0) end -- roda para baixo
        SetCamCoord(cam, pos.x, pos.y, pos.z)
        SetCamRot(cam, pitch, 0.0, yaw, 2)
        SetCamFov(cam, fov)

        if IsDisabledControlJustPressed(0, 191) then result = 'shot' end   -- Enter
        if IsDisabledControlJustPressed(0, 177) then result = 'cancel' end -- Backspace
        Wait(0)
    end

    if result == 'shot' then
        -- Enquanto o screenshot-basic captura (vários frames), continua sem HUD nem texto de ajuda.
        local capturing = true
        CreateThread(function()
            while capturing do
                HideHudAndRadarThisFrame()
                DisableAllControlActions(0)
                SetFocusPosAndVel(pos.x, pos.y, pos.z, 0.0, 0.0, 0.0)
                Wait(0)
            end
        end)
        Wait(100) -- o texto de ajuda desaparece
        local shot = screenshot('webp')
        capturing = false
        if shot then
            TriggerLatentServerEvent('pvp:maps:photo', 500000, map.id, (shot:gsub('^data:image/[%w]+;base64,', '')))
            notify(('Foto de %s enviada. Faz "restart pvp" para aparecer na escolha de mapa.'):format(map.label))
        else
            notify('O screenshot-basic não respondeu.')
        end
    end

    RenderScriptCams(false, false, 0, true, true)
    DestroyCam(cam, false)
end

-- Mapas criados em jogo (/pvpmapa novo): o servidor manda a lista ao entrar e quando muda.
RegisterNetEvent('pvp:maps:custom', function(list, labels)
    if type(list) ~= 'table' then return end
    if type(labels) == 'table' then
        for id, label in pairs(labels) do
            if Maps.ById[id] and type(label) == 'string' then Maps.ById[id].label = label end
        end
    end
    local keep = {}
    for _, d in ipairs(list) do
        if type(d.id) == 'string' and type(d.center) == 'table' and tonumber(d.center.x) then
            keep[d.id] = true
            local map = Maps.ById[d.id]
            if not map then
                map = { id = d.id, custom = true, vehicles = {} }
                Maps.List[#Maps.List + 1] = map
                Maps.ById[d.id] = map
            end
            if map.custom then
                map.label, map.color, map.radius = d.label or d.id, '#4b5d73', 120.0
                map.center = vec3(d.center.x + 0.0, d.center.y + 0.0, d.center.z + 0.0)
                map.spawns = { attackers = map.center, defenders = map.center }
                map.storm = map.storm or { angle = 0 }
            end
        end
    end
    for i = #Maps.List, 1, -1 do
        local m = Maps.List[i]
        if m.custom and not keep[m.id] then table.remove(Maps.List, i); Maps.ById[m.id] = nil end
    end
end)
CreateThread(function() TriggerServerEvent('pvp:maps:customRequest') end)

RegisterCommand('pvpmapa', function(_, args)
    -- /pvpmapa novo <id> <nome> | apagar <id>: o servidor valida (só admins).
    if args[1] == 'novo' or args[1] == 'apagar' then
        return TriggerServerEvent('pvp:maps:admin', args[1], args[2], table.concat(args, ' ', 3))
    end
    local map = Maps.ById[args[1] or '']
    if not map then
        local ids = {}
        for _, m in ipairs(Maps.List) do ids[#ids + 1] = m.id end
        return notify('Usa /pvpmapa <id> (foto), /pvpmapa novo <id> <nome> ou /pvpmapa apagar <id>. Mapas: ' .. table.concat(ids, ', '))
    end
    if mapping or session then return notify('Já está a correr.') end
    if Game.active then return notify('Não podes usar isto durante uma partida.') end
    if not lib.callback.await('pvp:clothing:photoStart', false) then return notify(Config.Text.NoPermission) end
    if GetResourceState('screenshot-basic') ~= 'started' then return notify('O resource screenshot-basic não está a correr.') end
    mapping = true
    if MapAdmin then MapAdmin.photoStarted = true end
    CreateThread(function()
        local ok, err = pcall(mapPhoto, map)
        if not ok then
            notify('Erro: ' .. tostring(err))
            RenderScriptCams(false, false, 0, true, true)
        end
        ClearFocus()
        NetworkClearClockTimeOverride()
        local me = PlayerPedId()
        SetEntityCollision(me, true, true)
        FreezeEntityPosition(me, false)
        SetEntityVisible(me, true, false)
        mapping = false
        if MapAdmin and MapAdmin.photoPending then MapAdmin.AfterPhoto() else PVP.OpenLobby() end
    end)
end, false)