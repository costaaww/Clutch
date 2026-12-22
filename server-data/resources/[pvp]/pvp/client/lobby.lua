-- Cena 3D do lobby: câmara scriptada + PEDs locais (não networked) de cada membro do grupo.
Lobby = { open = false }

local cfg = Config.Lobby
local peds = {}          -- [serverId] = { ped, key, pos }
local mainCam, focusCam, focusedId
local returnCoords
local pendingRoster, building

local function loadModel(hash)
    if not IsModelInCdimage(hash) or not IsModelAPed(hash) then return end
    RequestModel(hash)
    local timeout = GetGameTimer() + 5000
    while not HasModelLoaded(hash) do
        if GetGameTimer() > timeout then return end
        Wait(0)
    end
    return hash
end

local function loadAnimDict(dict)
    if not DoesAnimDictExist(dict) then return false end
    RequestAnimDict(dict)
    local timeout = GetGameTimer() + 3000
    while not HasAnimDictLoaded(dict) do
        if GetGameTimer() > timeout then return false end
        Wait(0)
    end
    return true
end

--- Ponto do chão de um lugar. A altura é sempre a da Origin (o chão da cena): procurar o chão dava alturas
--- diferentes conforme a colisão já estava carregada ou não.
local function slotPosition(slot)
    local o, off = cfg.Origin, cfg.Slots[slot]
    local pos = GetOffsetFromCoordAndHeadingInWorldCoords(o.x, o.y, o.z, o.w, off.x, off.y, 0.0)
    return vec3(pos.x, pos.y, o.z)
end

local function createCam(def, pos)
    local camPos = GetOffsetFromCoordAndHeadingInWorldCoords(pos.x, pos.y, pos.z, cfg.Origin.w, def.offset.x, def.offset.y, def.offset.z)
    local cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', camPos.x, camPos.y, camPos.z, 0.0, 0.0, 0.0, def.fov, false, 2)
    local look = GetOffsetFromCoordAndHeadingInWorldCoords(pos.x, pos.y, pos.z, cfg.Origin.w, def.lookX or 0.0, 0.0, def.lookAt)
    PointCamAtCoord(cam, look.x, look.y, look.z)
    return cam
end

local function destroyCam(cam)
    if cam and DoesCamExist(cam) then DestroyCam(cam, false) end
end

local function spawnPed(member, slot)
    local model = loadModel(Appearance.ModelFor(member.skin))
    if not model or not Lobby.open then return end

    local pos = slotPosition(slot)
    local ped = CreatePed(4, model, pos.x, pos.y, pos.z + 1.0, cfg.Origin.w, false, true)
    SetModelAsNoLongerNeeded(model)
    SetEntityInvincible(ped, true)
    -- Preso no lugar: sem física, os PEDs empurravam-se uns aos outros e saíam da posição.
    -- A posição de um ped é a da anca (~1 m acima dos pés), como no spawn da partida.
    SetEntityCoordsNoOffset(ped, pos.x, pos.y, pos.z + 1.0, false, false, false)
    SetEntityHeading(ped, cfg.Origin.w)
    FreezeEntityPosition(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanRagdoll(ped, false)
    Appearance.Apply(ped, member.skin)
    Lobby.PlayIdle(ped, slot)
    return ped, pos
end

-- Editor de personagem: próprio PED sem animação, câmaras por zona do corpo e rodar com A / D.
local editing = false
local turnDir, turning = 0, false

local function playAnim(ped, anim)
    if anim and loadAnimDict(anim.dict) then
        TaskPlayAnim(ped, anim.dict, anim.clip, 8.0, -8.0, -1, 1, 0.0, false, false, false)
        return true
    end
end

--- Animação normal do lugar, ou a pose do editor se for o próprio PED durante a edição.
function Lobby.PlayIdle(ped, slot)
    ClearPedTasksImmediately(ped)
    if not (editing and slot == 1) then -- no editor o próprio PED fica só de pé, sem animação
        playAnim(ped, cfg.Animations[(slot - 1) % #cfg.Animations + 1])
    end
end

-- O jogador local fica sempre no slot central.
local function orderMembers(members)
    local selfId = GetPlayerServerId(PlayerId())
    local ordered = {}
    for _, m in ipairs(members) do
        if m.id == selfId then table.insert(ordered, 1, m) else ordered[#ordered + 1] = m end
    end
    return ordered
end

local function buildRoster(members)
    local ordered = { table.unpack(orderMembers(members), 1, #cfg.Slots) }

    -- Primeiro apaga quem saiu: ao mudar de grupo, os PEDs novos nasciam no lugar de PEDs antigos ainda por apagar.
    local wanted = {}
    for _, m in ipairs(ordered) do wanted[m.id] = true end
    for id, entry in pairs(peds) do
        if not wanted[id] then
            if entry.ped and DoesEntityExist(entry.ped) then DeleteEntity(entry.ped) end
            peds[id] = nil
        end
    end

    for slot, m in ipairs(ordered) do
        local key = ('%d:%s'):format(slot, m.skinRev or 0)
        local current = peds[m.id]
        local sameModel = current and current.ped and DoesEntityExist(current.ped) and current.slot == slot
            and (GetEntityModel(current.ped) & 0xFFFFFFFF) == (Appearance.ModelFor(m.skin) & 0xFFFFFFFF)
        if current and current.key ~= key and sameModel then
            -- Mesmo modelo no mesmo lugar: só muda a roupa, a animação continua (recriar reiniciava-a).
            Appearance.Apply(current.ped, m.skin)
            current.key = key
        elseif not current or current.key ~= key then
            if current and current.ped then DeleteEntity(current.ped) end
            local ped, pos = spawnPed(m, slot)
            if not Lobby.open then
                if ped then DeleteEntity(ped) end
                return
            end
            peds[m.id] = { ped = ped, pos = pos, key = key, slot = slot }
            if editing and slot ~= 1 and ped then SetEntityVisible(ped, false, false) end
        end
    end
end

--- Atualiza os PEDs para os membros atuais. Pedidos simultâneos são agregados (fica o mais recente).
function Lobby.SetRoster(members)
    if not Lobby.open then return end
    pendingRoster = members
    if building then return end
    building = true
    while pendingRoster and Lobby.open do
        local next = pendingRoster
        pendingRoster = nil
        buildRoster(next)
    end
    building = false
    if focusedId and not peds[focusedId] then Lobby.Focus(nil) end
end

--- Pré-visualiza uma skin no PED do jogador local (slot 1). Troca o modelo se o sexo mudou. Devolve o PED.
--- A key 'preview' obriga o próximo SetRoster a recriar o PED com a skin guardada (repor ao sair do editor).
function Lobby.PreviewSelf(skin)
    local entry = peds[GetPlayerServerId(PlayerId())]
    if not Lobby.open or not entry or not entry.ped then return end

    if (GetEntityModel(entry.ped) & 0xFFFFFFFF) ~= (Appearance.ModelFor(skin) & 0xFFFFFFFF) then
        local heading = GetEntityHeading(entry.ped)
        DeleteEntity(entry.ped)
        entry.ped = spawnPed({ skin = skin }, 1)
        if entry.ped then SetEntityHeading(entry.ped, heading) end -- mantém a orientação escolhida com A / D
    else
        Appearance.Apply(entry.ped, skin)
    end
    entry.key = 'preview'
    return entry.ped
end

-- Clone da arma (Vestuário e Loja): câmara própria bem acima do lobby, com um painel da cor do centro
-- do fundo da Loja atrás da arma; a NUI escurece os cantos por cima, como no resto da Loja.
-- A NUI roda a arma quando o jogador arrasta com o botão esquerdo.
local WEAPON_HEIGHT = 1200.0           -- metros acima do lobby: nada do mapa no enquadramento
local WEAPON_PITCH, WEAPON_FOV = 0.0, 40.0 -- 0 = câmara à altura da arma, a olhar a direito
local BACKDROP = { 22, 27, 36 }        -- #161b24, o centro do gradiente da Loja na NUI
-- side: à direita do painel do Vestuário; center: grande ao centro (Loja).
-- distância = base + comprimento da arma × fit: todas ficam de tamanho parecido no ecrã, mas uma pistola
-- continua um pouco mais pequena do que uma espingarda (só com fit as pistolas ficavam gigantes).
-- Na Loja: pistola ~28% da largura do ecrã, espingarda ~42%. Maior base/fit = arma mais pequena.
-- right: desvio lateral por metro de distância (mantém a arma no mesmo ponto do ecrã).
local LAYOUTS = {
    side = { base = 0.49, fit = 2.28, right = 0.19 },
    center = { base = 0.32, fit = 1.49, right = 0.0 },
    -- Loadout do torneio (aba Torneio > Loadout): tamanho do Loadout normal, mas ao meio do ecrã (o painel do torneio
    -- fica mais para dentro do que o do Loadout e tapava a arma com o 'side').
    tour = { base = 0.49, fit = 2.28, right = 0.0 },
}
local weaponParts -- acessórios do clone (hashes separados por vírgulas)
local weaponObj, weaponHash, weaponLayout, weaponCam, weaponYaw
local weaponAt, weaponCenter -- ponto do mundo onde fica o meio da arma; meio do modelo em coordenadas locais
local weaponToken = 0
local target, current = vec2(0.0, 0.0), vec2(0.0, 0.0)
local rotating = false
local backdrop = false
local function resetRotation() target, current = vec2(0.0, 0.0), vec2(0.0, 0.0) end

--- Roda a arma e desloca-a para o meio do modelo ficar sempre no mesmo ponto (roda sobre o próprio centro).
local function placeWeapon(yaw, pitch)
    SetEntityRotation(weaponObj, pitch, 0.0, weaponYaw + yaw, 2, true)
    local c = GetOffsetFromEntityInWorldCoords(weaponObj, weaponCenter.x, weaponCenter.y, weaponCenter.z)
    local pos = GetEntityCoords(weaponObj) + (weaponAt - c)
    SetEntityCoordsNoOffset(weaponObj, pos.x, pos.y, pos.z, false, false, false)
end

function Lobby.ClearWeapon()
    weaponToken = weaponToken + 1
    WeaponSkins.Preview(nil, nil)
    if weaponObj and DoesEntityExist(weaponObj) then DeleteEntity(weaponObj) end
    weaponObj, weaponHash, weaponLayout, weaponParts = nil, nil, nil, nil
    if weaponCam then
        SetCamActive(weaponCam, false)
        DestroyCam(weaponCam, false)
        weaponCam = nil
        local back = focusCam or mainCam
        if Lobby.open and back then
            SetCamActive(back, true)
            RenderScriptCams(true, false, 0, true, true)
        end
    end
end

--- Mostra a arma (hash) com a skin (modelo, ou nil) e os acessórios (hashes de componentes) no enquadramento layout.
--- Se só mudar a skin, não recria a arma.
function Lobby.PreviewWeapon(hash, layout, skin, components)
    if not Lobby.open then return end
    local place = LAYOUTS[layout] or LAYOUTS.side
    components = components or {}
    local key = table.concat(components, ',')
    if weaponObj and weaponHash == hash and weaponLayout == layout and weaponParts == key and DoesEntityExist(weaponObj) then
        WeaponSkins.Preview(weaponObj, skin)
        return
    end
    WeaponSkins.Preview(nil, nil)

    if weaponObj and DoesEntityExist(weaponObj) then DeleteEntity(weaponObj) end
    weaponObj, weaponHash = nil, nil
    weaponToken = weaponToken + 1
    local token = weaponToken
    RequestWeaponAsset(hash, 31, 0)
    local timeout = GetGameTimer() + 5000
    while not HasWeaponAssetLoaded(hash) do
        if GetGameTimer() > timeout then return end
        Wait(0)
    end
    if token ~= weaponToken or not Lobby.open then return end -- entretanto pediram outra arma ou saíram

    local o = cfg.Origin
    local camPos = vec3(o.x, o.y, o.z + WEAPON_HEIGHT)
    local heading = o.w or 0.0
    if not weaponCam then
        weaponCam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', camPos.x, camPos.y, camPos.z,
            WEAPON_PITCH, 0.0, heading, WEAPON_FOV, false, 2)
        SetCamActive(weaponCam, true)
        RenderScriptCams(true, false, 0, true, true)
    end

    local h, p = math.rad(heading), math.rad(WEAPON_PITCH)
    local forward = vec3(-math.sin(h) * math.cos(p), math.cos(h) * math.cos(p), math.sin(p))
    local right = vec3(math.cos(h), math.sin(h), 0.0)

    if not backdrop then -- painel atrás da arma: tapa o céu com a cor do fundo da Loja
        local up = vec3(right.y * forward.z - right.z * forward.y, right.z * forward.x - right.x * forward.z,
            right.x * forward.y - right.y * forward.x)
        local c = camPos + forward * 4.0
        local s = 20.0
        local a, b, d, e = c - right * s + up * s, c + right * s + up * s, c + right * s - up * s, c - right * s - up * s
        local cam = weaponCam
        backdrop = true
        CreateThread(function()
            while weaponCam == cam do
                -- as duas faces de cada triângulo, para não depender da ordem dos vértices
                DrawPoly(a.x, a.y, a.z, b.x, b.y, b.z, d.x, d.y, d.z, BACKDROP[1], BACKDROP[2], BACKDROP[3], 255)
                DrawPoly(d.x, d.y, d.z, b.x, b.y, b.z, a.x, a.y, a.z, BACKDROP[1], BACKDROP[2], BACKDROP[3], 255)
                DrawPoly(a.x, a.y, a.z, d.x, d.y, d.z, e.x, e.y, e.z, BACKDROP[1], BACKDROP[2], BACKDROP[3], 255)
                DrawPoly(e.x, e.y, e.z, d.x, d.y, d.z, a.x, a.y, a.z, BACKDROP[1], BACKDROP[2], BACKDROP[3], 255)
                Wait(0)
            end
            backdrop = false
        end)
    end
    -- Modelos dos acessórios: têm de estar carregados antes de os pôr na arma.
    for _, c in ipairs(components) do
        local model = GetWeaponComponentTypeModel(c)
        if model ~= 0 then
            RequestModel(model)
            local limit = GetGameTimer() + 3000
            while not HasModelLoaded(model) and GetGameTimer() < limit do Wait(0) end
        end
    end
    if token ~= weaponToken or not Lobby.open then return end

    local obj = CreateWeaponObject(hash, 0, camPos.x, camPos.y, camPos.z, true, 1.0, 0)
    RemoveWeaponAsset(hash)
    if not obj or obj == 0 then return end
    for _, c in ipairs(components) do
        GiveWeaponComponentToWeaponObject(obj, c)
        local model = GetWeaponComponentTypeModel(c)
        if model ~= 0 then SetModelAsNoLongerNeeded(model) end
    end
    SetEntityCollision(obj, false, false)
    FreezeEntityPosition(obj, true)

    -- A origem de cada modelo é diferente (normalmente a pega): centra-se pelo meio da caixa do modelo.
    local min, max = GetModelDimensions(GetEntityModel(obj))
    weaponCenter = (min + max) / 2
    local size = max - min
    local distance = place.base + math.max(size.x, size.y, size.z) * place.fit
    weaponAt = camPos + forward * distance + right * (place.right * distance)

    weaponYaw = heading -- o cano fica de lado para a câmara
    resetRotation()
    weaponObj, weaponHash, weaponLayout, weaponParts = obj, hash, layout, key
    placeWeapon(0.0, 0.0)
    WeaponSkins.Preview(obj, skin)
end

-- Rotação pedida pela NUI (graus em relação à posição inicial). Os pedidos chegam aos saltos,
-- por isso um ciclo aproxima a rotação atual do alvo em cada frame.
function Lobby.RotateWeapon(yaw, pitch)
    target = vec2(yaw, pitch)
    if rotating then return end
    rotating = true
    CreateThread(function()
        while weaponObj and DoesEntityExist(weaponObj) do
            current = current + (target - current) * math.min(1.0, GetFrameTime() * 18.0)
            placeWeapon(current.x, current.y)
            Wait(0)
        end
        rotating = false
    end)
end

--- Posições no ecrã (0-1) por cima da cabeça de cada PED, para a NUI desenhar os nomes.
local function sendNameplates()
    local list = {}
    if not focusCam then
        for id, entry in pairs(peds) do
            if entry.ped and DoesEntityExist(entry.ped) then
                local head = GetPedBoneCoords(entry.ped, 31086, 0.0, 0.0, 0.0)
                local onScreen, x, y = GetScreenCoordFromWorldCoord(head.x, head.y, head.z + 0.32)
                if onScreen then list[#list + 1] = { id = id, x = x, y = y } end
            end
        end
    end
    PVP.SendUI('lobby:nameplates', list)
end

--- Volta a pôr a câmara do lobby (a do membro focado ou a geral), depois de uma câmara própria (pódio do Ranking).
function Lobby.RestoreCamera()
    local back = focusCam or mainCam
    if Lobby.open and back and DoesCamExist(back) then
        SetCamActive(back, true)
        RenderScriptCams(true, false, 0, true, true)
    end
end

--- Aproxima a câmara a um membro (id) ou volta à vista geral (nil). def/transition: câmara do editor.
function Lobby.Focus(id, def, transition)
    if not Lobby.open then return end
    local entry = id and peds[id]
    local from = focusCam or mainCam
    local to = entry and entry.ped and createCam(def or cfg.FocusCamera, entry.pos) or mainCam
    if to == from then return end

    transition = transition or cfg.FocusTransition
    focusedId = to ~= mainCam and id or nil
    focusCam = to ~= mainCam and to or nil
    SetCamActiveWithInterp(to, from, transition, 1, 1)
    Wait(transition)
    if from ~= mainCam and from ~= focusCam then destroyCam(from) end
end

local editCams = {}
for _, def in ipairs(cfg.EditCameras) do editCams[def.id] = def end

--- Câmara do editor (id de Config.Lobby.EditCameras) no próprio PED.
function Lobby.EditCamera(camId)
    local def = editCams[camId]
    if def and editing then Lobby.Focus(GetPlayerServerId(PlayerId()), def, cfg.EditTransition) end
end

local function selfEntry() return peds[GetPlayerServerId(PlayerId())] end

--- Quadrado desenhado dos dois lados (não depende da ordem dos vértices). Cantos em sequência a, b, c, d.
local function drawQuad(a, b, c, d, col, alpha)
    DrawPoly(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, col[1], col[2], col[3], alpha)
    DrawPoly(c.x, c.y, c.z, b.x, b.y, b.z, a.x, a.y, a.z, col[1], col[2], col[3], alpha)
    DrawPoly(a.x, a.y, a.z, c.x, c.y, c.z, d.x, d.y, d.z, col[1], col[2], col[3], alpha)
    DrawPoly(d.x, d.y, d.z, c.x, c.y, c.z, a.x, a.y, a.z, col[1], col[2], col[3], alpha)
end

-- Fundo do editor: parede atrás do PED e chão na cor do fundo dos outros menus (a NUI escurece os cantos por cima),
-- para o Vestuário ter o mesmo fundo do resto em vez do terraço e do céu. As câmaras do editor estão à frente do PED.
local EDIT_WALL = { back = 1.5, width = 6.0, height = 4.5 } -- metros atrás, para cada lado e para cima
local EDIT_FLOOR = 6.0                                      -- metros de chão à frente do PED
local EDIT_FADE = 350                                       -- ms do fade (igual à transição da NUI)
local backdropRunning = false

local TOE_BONES = { 20781, 6286 } -- SKEL_L_Toe0, SKEL_R_Toe0

--- Altura do chão por baixo dos pés do PED (relativa a pos.z). O chão desenhado fica colado aos pés:
--- à altura da Origin parecia que o PED não tocava no chão.
local function feetOffset(ped, pos)
    local lowest
    for _, bone in ipairs(TOE_BONES) do
        local z = GetPedBoneCoords(ped, bone, 0.0, 0.0, 0.0).z
        if not lowest or z < lowest then lowest = z end
    end
    return lowest and (lowest - 0.03 - pos.z) or 0.0 -- os dedos ficam ~3 cm acima da sola
end

--- Desenha o fundo enquanto o editor estiver aberto: entra com fade in e, ao sair, desaparece com fade out.
local function editorBackdrop(pos, ped)
    if backdropRunning then return end -- já está a desenhar (ex.: sair e voltar durante o fade out)
    backdropRunning = true
    local o = cfg.Origin
    local function at(x, y, z) return GetOffsetFromCoordAndHeadingInWorldCoords(pos.x, pos.y, pos.z, o.w, x, y, z) end
    local w, b = EDIT_WALL.width, -EDIT_WALL.back
    CreateThread(function()
        Wait(0) -- a pose do editor (sem animação) já está aplicada quando se medem os pés
        local floorZ = DoesEntityExist(ped) and feetOffset(ped, pos) or 0.0
        local wall = { at(-w, b, floorZ - 0.5), at(w, b, floorZ - 0.5), at(w, b, EDIT_WALL.height), at(-w, b, EDIT_WALL.height) }
        local floor = { at(-w, b, floorZ), at(w, b, floorZ), at(w, EDIT_FLOOR, floorZ), at(-w, EDIT_FLOOR, floorZ) }
        local alpha = 0.0
        while Lobby.open and (editing or alpha > 0) do
            local step = 255.0 * GetFrameTime() * 1000.0 / EDIT_FADE
            alpha = editing and math.min(255.0, alpha + step) or math.max(0.0, alpha - step)
            local a = math.floor(alpha)
            if a > 0 then
                drawQuad(wall[1], wall[2], wall[3], wall[4], BACKDROP, a)
                drawQuad(floor[1], floor[2], floor[3], floor[4], BACKDROP, a)
            end
            Wait(0)
        end
        backdropRunning = false
    end)
end

--- Esconde (ou volta a mostrar) os PEDs dos outros membros: no editor só aparece o próprio.
local function showOthers(visible)
    local me = selfEntry()
    for _, entry in pairs(peds) do
        if entry ~= me and entry.ped and DoesEntityExist(entry.ped) then SetEntityVisible(entry.ped, visible, false) end
    end
end

--- Entra/sai do editor: sem animação (só de pé) e câmara; ao sair repõe a animação e a orientação.
function Lobby.EditMode(on, camId)
    local was = editing
    editing = on
    turnDir = 0
    showOthers(not on)
    local entry = selfEntry()
    if on and not was and entry and entry.pos and entry.ped then editorBackdrop(entry.pos, entry.ped) end
    if entry and entry.ped and DoesEntityExist(entry.ped) then
        if not on then SetEntityHeading(entry.ped, cfg.Origin.w) end
        Lobby.PlayIdle(entry.ped, 1)
    end
    if on then Lobby.EditCamera(camId or cfg.EditCameras[1].id) else Lobby.Focus(nil) end
end

--- Rodar o próprio PED enquanto A (dir = -1) ou D (dir = 1) estiver carregado; 0 para.
function Lobby.Turn(dir)
    turnDir = editing and dir or 0
    if turning or turnDir == 0 then return end
    turning = true
    CreateThread(function()
        while turnDir ~= 0 and editing and Lobby.open do
            local entry = selfEntry()
            if entry and entry.ped and DoesEntityExist(entry.ped) then
                SetEntityHeading(entry.ped, GetEntityHeading(entry.ped) + turnDir * cfg.EditTurnSpeed * GetFrameTime())
            end
            Wait(0)
        end
        turning = false
    end)
end

local function sceneLoop()
    local nextPlates = 0
    while Lobby.open do
        -- O jogo também recebe o teclado (SetNuiFocusKeepInput, para o Alt+Enter): só o push-to-talk passa.
        DisableAllControlActions(0)
        EnableControlAction(0, 249, true)
        HideHudAndRadarThisFrame()
        NetworkOverrideClockTime(Lobby.skyHour or cfg.Hour, 0, 0) -- skyHour: pré-visualização das Definições (client/settings.lua)
        if GetGameTimer() >= nextPlates then
            nextPlates = GetGameTimer() + 250
            sendNameplates()
        end
        Wait(0)
    end
end

-- Cada entrada tem um número. Entrar espera vários segundos pela cena, e entretanto o jogador pode já ter ido para a
-- Ruína ou para uma partida: sem isto, no fim da espera ligava-se na mesma a câmara e o clima do lobby.
local visit = 0

function Lobby.Enter(members)
    if Lobby.open then return end
    Lobby.open = true
    visit = visit + 1
    local mine = visit
    local function left() return mine ~= visit or not Lobby.open end
    -- Silencia o som do mundo (vento, cidade, trânsito); os sons de interface continuam (ex.: pré-ouvir o som de kill).
    StartAudioScene('CHARACTER_CHANGE_IN_SKY_SCENE')
    -- O topo da Maze Bank (z 326) tem o vento forte de altitude do GTA, que a cena acima não cortava: vento a 0 m/s
    -- e ambiente do mundo mudo enquanto se está no lobby. Lobby.Leave repõe os dois antes da partida.
    StartAudioScene('FBI_HEIST_H5_MUTE_AMBIENCE_SCENE')
    StartAudioScene('MP_LEADERBOARD_SCENE') -- a cena dos ecrãs de resultados do GTA Online: mundo quase mudo
    SetWind(0.0)

    if not IsScreenFadedOut() then
        DoScreenFadeOut(250)
        while not IsScreenFadedOut() and not left() do Wait(0) end
        if left() then return end
    end

    local ped, o = PlayerPedId(), cfg.Origin
    returnCoords = returnCoords or GetEntityCoords(ped)
    -- O jogador (invisível) fica de pé no telhado, 4 m atrás dos lugares e com colisão: antes ficava no lugar 1 sem
    -- colisão, e o GTA tratava-o como se estivesse no ar (som do ar/vento de queda no lobby). Assim também não empurra
    -- o PED do lugar 1.
    local stand = GetOffsetFromCoordAndHeadingInWorldCoords(o.x, o.y, o.z, o.w, 0.0, -4.0, 0.0)
    SetEntityCoords(ped, stand.x, stand.y, o.z + 1.0, false, false, false, false) -- a posição de um PED é a da anca
    SetEntityHeading(ped, o.w)
    FreezeEntityPosition(ped, true)
    SetEntityVisible(ped, false, false)
    SetEntityCollision(ped, true, true)
    SetEntityInvincible(ped, true)

    RequestCollisionAtCoord(o.x, o.y, o.z)
    -- Texturas do topo da Maze Bank: às vezes o telhado aparecia liso/branco (modelos e texturas ainda em LOD).
    -- Força a área em alta definição e carrega a cena à volta antes de tirar o ecrã preto.
    -- O filtro do Boost FPS (sem luz direta) deixava a cena lisa; no lobby fica desligado (volta em Lobby.Leave).
    if PVP.Setting('boostFps') then PVP.BoostSceneFilter(false) end
    SetHdArea(o.x, o.y, o.z, 80.0)
    SetFocusPosAndVel(o.x, o.y, o.z, 0.0, 0.0, 0.0)
    NewLoadSceneStartSphere(o.x, o.y, o.z, 80.0, 0)
    local timeout = GetGameTimer() + 8000
    while (not HasCollisionLoadedAroundEntity(ped) or not IsNewLoadSceneLoaded()) and GetGameTimer() < timeout do
        DoScreenFadeOut(0) -- o ESX faz fade-in no fim do spawn; mantém preto até a câmara do lobby estar pronta
        Wait(0)
        if left() then return end -- Lobby.Leave já parou o carregamento
    end
    NewLoadSceneStop()
    ClearFocus()
    Wait(250) -- um pouco de margem para as texturas HD acabarem de entrar
    if left() then return end

    SetOverrideWeather(cfg.Weather)
    mainCam = createCam(cfg.Camera, vec3(o.x, o.y, slotPosition(1).z))
    SetCamActive(mainCam, true)
    RenderScriptCams(true, false, 0, true, true)

    CreateThread(sceneLoop)
    Lobby.SetRoster(members)
    DoScreenFadeIn(400)
end

function Lobby.Leave()
    if not Lobby.open then return end
    Lobby.open = false
    NewLoadSceneStop() -- se ainda estava a carregar a cena
    ClearFocus()
    StopAudioScene('CHARACTER_CHANGE_IN_SKY_SCENE')
    StopAudioScene('FBI_HEIST_H5_MUTE_AMBIENCE_SCENE')
    StopAudioScene('MP_LEADERBOARD_SCENE')
    -- SetWind(-1) devolve o vento ao jogo; com o Boost FPS ligado fica a 0 (como em PVP.ApplyBoostFps).
    if PVP.Setting('boostFps') then SetWindSpeed(0.0) else SetWind(-1.0) end
    Lobby.ClearWeapon()
    if Podium then Podium.Hide() end -- pódio da aba Ranking (client/podium.lua)
    if Lobby.ClearSky then Lobby.ClearSky() end -- pré-visualização do clima/hora (client/settings.lua)

    for _, entry in pairs(peds) do
        if entry.ped and DoesEntityExist(entry.ped) then DeleteEntity(entry.ped) end
    end
    peds = {}

    RenderScriptCams(false, false, 0, true, true)
    destroyCam(mainCam)
    destroyCam(focusCam)
    mainCam, focusCam, focusedId = nil, nil, nil

    ClearOverrideWeather()
    NetworkClearClockTimeOverride()
    ClearHdArea()
    if PVP.Setting('boostFps') then PVP.BoostSceneFilter(true) end

    local ped = PlayerPedId()
    if returnCoords then
        SetEntityCoords(ped, returnCoords.x, returnCoords.y, returnCoords.z, false, false, false, false)
        returnCoords = nil
    end
    SetEntityVisible(ped, true, false)
    SetEntityCollision(ped, true, true)
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
end
