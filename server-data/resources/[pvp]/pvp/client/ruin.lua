-- Modo Ruína (client): porte do modo extinction da LATINOS (o servidor antigo do Antonio) com a identidade do Clutch.
-- Safe zones com NPCs (armas, carros, teleporte, Farm Zone e lobby), stashes, inventário (TAB), atalhos 1–7, K para
-- guardar o veículo, F1/F2 vida e colete, malas no chão (E), Farm Zone com zombies para vasculhar (E), câmara da morte,
-- squads (J abre o painel da squad, ping no Z, nomes e barras de vida por cima, blips e HUD) e o chat (T), que só existe
-- aqui. Dentro de veículos não se dispara nem há armas dos veículos. O menu da staff está em client/ruin_staff.lua.
-- Os avisos são sempre os nativos do GTA (feed, ajuda no canto e textos 3D); a NUI (web/src/components/Ruin.tsx) só
-- desenha os ecrãs. O servidor (server/ruin.lua) decide tudo o que vale: aqui só se mostra e se pede.
local R = Config.Ruin
local Z = R.Zombies
Ruin.active = false

local inv              -- último inventário enviado pelo servidor (RuinInv da NUI)
local screen           -- ecrã aberto na NUI: 'main' | 'stash' | 'shop' | 'teleport' | 'squad' | 'chat' | 'staff' | nil
local page = 'inventory'
local keepInput = false -- inventário e stash: o jogo continua a receber as teclas (anda-se com eles abertos)
local stashAt          -- stash aberto (fecha a mais de 4 m)
local bagOpen          -- mala aberta (fecha a mais de 3 m)
local inSafe, leaving, leaveToken = false, false, 0
local inFarm = false
local dead = false
local falseDeadAt = nil -- desde quando está marcado como morto com o ped vivo (ver slowLoop)
local diedAt, diedSent = 0, 0 -- quando morri e quando avisei o servidor (o aviso repete-se até renascer)
local lastOther        -- último stash/mala mandado à NUI (vai na resposta de cada jogada do inventário)
local lastMoveAt = 0
local lastShot = -100000
local healing, busy, looting = false, false, false
local deathCam
local hits, damageBy = 0, {} -- tiros levados desde a última morte e dano de cada atacante (câmara da morte)
local npcOverrides = {}  -- [zona] = { [papel] = { x, y, z, h } } posições mudadas pela staff (/ruina npc)
local zoneNpcs = {}      -- [zona] = { { role, label, ped, x, y, z } }
local farmNpc
local stashProps, zoneBlips = {}, {}
local bags = {}          -- [id] = { id, x, y, z, entity }
local zombies = {}       -- { entity, object }
local squad = {}         -- membros da squad na Ruína (vazio = sozinho)
local tags, squadBlips = {}, {}
local hudSig
local near = { labels = {} }

local UNARMED = GetHashKey('WEAPON_UNARMED')
local ZOMBIE_GROUP = GetHashKey('zombie')
local PLAYER_GROUP = GetHashKey('PLAYER')
AddRelationshipGroup('zombie')

-- Teclas que não chegam ao jogo com o inventário ou o stash abertos (as mesmas da LATINOS).
local INVENTORY_CONTROLS = { 1, 2, 3, 4, 5, 6, 18, 24, 25, 26, 29, 36, 38, 46, 47, 51, 58, 69, 73, 79, 80, 85, 92, 106,
    122, 135, 140, 141, 142, 143, 144, 156, 176, 177, 199, 200, 202, 223, 229, 237, 245, 257, 263, 264, 303, 322, 329, 346 }
-- As teclas 1–9 e a roda das armas do GTA (TAB): quem escolhe a arma são os atalhos 1–7 da Ruína.
local WEAPON_CONTROLS = { 37, 157, 158, 159, 160, 161, 162, 163, 164, 165 }
local SCROLL_CONTROLS = { 14, 15, 16, 17 }
-- Dentro de um veículo: apontar e disparar (drive-by), as armas do veículo (mísseis, metralhadoras), trocar de arma
-- do veículo e os socos de mota. Na Ruína não se dispara de dentro de veículos.
local VEHICLE_FIRE_CONTROLS = { 68, 69, 70, 91, 92, 99, 100, 114, 115, 116, 331, 345, 346, 347 }
local PING_CONTROL = 20   -- Z (INPUT_MULTIPLAYER_INFO): ping da squad, fixo na Ruína
local CHAT_CONTROL = 245  -- T do chat do FiveM (o chat da Ruína é o nosso, na tecla ruina_chat)

local WEAPON_LABEL = {}
for _, it in ipairs(Ruin.ItemList) do
    if it.type == 'weapon' then WEAPON_LABEL[GetHashKey(it.name) & 0xFFFFFFFF] = it.label end
end

-- ------------------------------------------------------------------ avisos nativos do GTA

local KIND_COLOUR = { success = '~g~', error = '~r~' }

--- Aviso no feed do GTA (por cima do minimapa). kind: 'success' (verde), 'error' (vermelho) ou outro (branco).
function Ruin.Feed(text, kind)
    if type(text) ~= 'string' or text == '' then return end
    BeginTextCommandThefeedPost('STRING')
    AddTextComponentSubstringPlayerName((KIND_COLOUR[kind] or '') .. PVP.T(text))
    EndTextCommandThefeedPostTicker(false, true)
end
local feed = Ruin.Feed

--- Convite para a squad (client/party.lua): na Ruína é um aviso do GTA e aceita-se no menu da squad (J).
function Ruin.Invited(invite)
    local from = type(invite) == 'table' and type(invite.from) == 'table' and invite.from.name
    if type(from) ~= 'string' then return feed('Recebeste um convite para uma squad.') end
    feed(PVP.T('%s convidou-te para a squad. Aceita no menu da squad (J).'):format(from))
end

-- Traduções guardadas (a ajuda e os textos 3D desenham-se em todos os frames).
local tcache, tlang = {}, nil
local function tr(text)
    local lang = PVP.settings and PVP.settings.language
    if lang ~= tlang then tcache, tlang = {}, lang end
    local v = tcache[text]
    if not v then v = PVP.T(text); tcache[text] = v end
    return v
end

--- Ajuda no canto (como o ESX.ShowHelpNotification da LATINOS): mostra ~INPUT_PICKUP~ com a tecla do jogador.
local function help(text)
    AddTextEntry('ruinHelp', tr(text))
    DisplayHelpTextThisFrame('ruinHelp', false)
end

--- Texto 3D com o tamanho a acompanhar a distância (NPCs e stashes).
local function text3d(x, y, z, text, size)
    local dist = #(vector3(x, y, z) - GetFinalRenderedCamCoord())
    local scale = (size / math.max(dist, 0.1)) * 2 * (1 / GetGameplayCamFov()) * 100
    SetTextScale(0.0, 0.55 * scale)
    SetTextFont(4)
    SetTextProportional(true)
    SetTextColour(255, 255, 255, 215)
    SetTextOutline()
    SetTextCentre(true)
    SetDrawOrigin(x, y, z, 0)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.0, 0.0)
    ClearDrawOrigin()
end

--- Texto pequeno por cima de um zombie morto (vai desaparecendo com a distância).
local function lootText(x, y, z, alpha, text)
    local onScreen, sx, sy = World3dToScreen2d(x, y, z)
    if not onScreen then return end
    SetTextScale(0.25, 0.25)
    SetTextFont(0)
    SetTextProportional(true)
    SetTextColour(255, 255, 255, math.max(0, math.min(255, alpha)))
    SetTextCentre(true)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(sx, sy)
end

-- ------------------------------------------------------------------ utilitários

local function loadModel(model)
    local hash = type(model) == 'number' and model or GetHashKey(model)
    if not IsModelInCdimage(hash) then return nil end
    RequestModel(hash)
    local timeout = GetGameTimer() + 5000
    while not HasModelLoaded(hash) do
        if GetGameTimer() > timeout then return nil end
        Wait(0)
    end
    return hash
end

local function loadDict(dict)
    RequestAnimDict(dict)
    local timeout = GetGameTimer() + 3000
    while not HasAnimDictLoaded(dict) and GetGameTimer() < timeout do Wait(0) end
    return HasAnimDictLoaded(dict)
end

local function loadClipset(set)
    RequestAnimSet(set)
    local timeout = GetGameTimer() + 3000
    while not HasAnimSetLoaded(set) and GetGameTimer() < timeout do Wait(0) end
    return HasAnimSetLoaded(set)
end

--- Pede ao servidor; o erro ou a mensagem da resposta aparecem no feed do GTA. Devolve a resposta só se correu bem.
local function call(name, data)
    local res = lib.callback.await(name, false, data)
    if type(res) ~= 'table' then
        feed(Config.Text.ServerError, 'error')
        return nil
    end
    if not res.ok then
        if res.error then feed(res.error, 'error') end
        return nil
    end
    if res.message then feed(res.message, res.kind or 'success') end
    return res
end

local function isDead(ped) return IsEntityDead(ped) or IsPedFatallyInjured(ped) end
local function inCombat() return GetGameTimer() - lastShot < R.CombatSeconds * 1000 end

local function resurrect(pos)
    NetworkResurrectLocalPlayer(pos.x, pos.y, pos.z, (pos.h or 0.0) + 0.0, 0, false)
    TriggerEvent('esx:onPlayerSpawn') -- o ESX volta a marcar o jogador como vivo
    return PlayerPedId()
end

--- Leva o jogador a pos (com ecrã preto enquanto o mapa carrega). revive: renasce lá.
local function moveTo(pos, revive)
    DoScreenFadeOut(250)
    local t = GetGameTimer() + 1500
    while not IsScreenFadedOut() and GetGameTimer() < t do Wait(0) end
    local ped = PlayerPedId()
    if revive or isDead(ped) then ped = resurrect(pos) end
    if IsPedInAnyVehicle(ped, true) then ClearPedTasksImmediately(ped) end
    FreezeEntityPosition(ped, true)
    SetEntityCoordsNoOffset(ped, pos.x, pos.y, pos.z, false, false, false)
    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    local timeout = GetGameTimer() + 4000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < timeout do Wait(0) end
    SetEntityHeading(ped, (pos.h or 0.0) + 0.0)
    FreezeEntityPosition(ped, false)
    DoScreenFadeIn(400)
    return ped
end

--- Como a LATINOS ao entrar e ao renascer: vida e colete cheios, sem ragdoll e sem dano de colisões.
local function setupPed(ped)
    SetEntityVisible(ped, true, false)
    SetEntityHealth(ped, 200)
    SetPedArmour(ped, 100)
    SetPedRagdollOnCollision(ped, true)
    SetPedCanRagdoll(ped, false)
    SetEntityProofs(ped, false, false, false, true, false, false, false, false)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedSuffersCriticalHits(ped, true)
    SetPedRelationshipGroupHash(ped, PLAYER_GROUP)
    ClearPedBloodDamage(ped)
end

-- ------------------------------------------------------------------ ecrãs da NUI

local function setInv(payload)
    if type(payload) ~= 'table' then return end
    inv = payload
    PVP.SendUI('ruin:inv', payload)
end

--- Abre um ecrã da NUI. keep: o jogo continua a receber as teclas (inventário, stash e squad: anda-se com eles
--- abertos). cursor = false: sem rato (o chat só precisa do teclado).
local function openScreen(name, keep, cursor)
    screen, keepInput = name, keep
    SetNuiFocus(true, cursor ~= false)
    SetNuiFocusKeepInput(keep)
end

local function closeScreen()
    if not screen then return end
    local wasStash = screen == 'stash'
    screen, stashAt, bagOpen, keepInput, lastOther = nil, nil, nil, false, nil
    SetNuiFocus(false, false)
    SetNuiFocusKeepInput(false)
    PVP.SendUI('ruin:close')
    if wasStash then lib.callback('pvp:ruin:closed', false, function() end) end
end

-- Para o menu da staff (client/ruin_staff.lua).
Ruin.OpenScreen, Ruin.CloseScreen, Ruin.MoveTo = openScreen, closeScreen, moveTo
function Ruin.Screen() return screen end
function Ruin.IsDead() return dead end

--- Dados de uma aba do inventário. O mercado, a crew e o perfil já vêm ao abrir o inventário (ficam guardados na NUI,
--- por isso as abas abrem logo) e voltam a vir do servidor sempre que se abre a aba.
local function sendPage(p, res)
    if type(res) ~= 'table' or not res.ok or not Ruin.active then return end
    if p == 'mercado' then
        PVP.SendUI('ruin:market', { items = res.items })
        PVP.SendUI('ruin:myOffers', { items = res.mine })
    elseif p == 'crew' then
        PVP.SendUI('ruin:crew', res.crew)
    elseif p == 'perfil' then
        PVP.SendUI('ruin:profile', res.profile)
    end
end
local PAGE_CALLBACK = { mercado = 'pvp:ruin:market', crew = 'pvp:ruin:crew', perfil = 'pvp:ruin:profile' }

local function loadPage(p)
    local name = PAGE_CALLBACK[p]
    if not name then return end
    local res = lib.callback.await(name, false)
    if screen == 'main' or screen == 'squad' then sendPage(p, res) end
end

local function toggleInventory()
    if not Ruin.active then return end
    if screen == 'main' or screen == 'stash' then return closeScreen() end
    if screen or dead or isDead(PlayerPedId()) or IsPauseMenuActive() then return end
    page = 'inventory'
    if inv then PVP.SendUI('ruin:inv', inv) end
    PVP.SendUI('ruin:open', { page = page })
    openScreen('main', true)
    CreateThread(function()
        local res = lib.callback.await('pvp:ruin:inv', false)
        if Ruin.active and type(res) == 'table' and res.ok then setInv(res.inv) end
        -- As outras abas carregam já, em fundo: ao carregar nelas aparecem logo (sem ecrã "A carregar").
        for _, p in ipairs({ 'perfil', 'crew', 'mercado' }) do
            if screen ~= 'main' then break end
            sendPage(p, lib.callback.await(PAGE_CALLBACK[p], false))
        end
    end)
end
RegisterCommand('ruina_inventario', toggleInventory, false)
RegisterKeyMapping('ruina_inventario', 'Ruína: abrir/fechar o inventário', 'keyboard', 'TAB')

local function openStash(coords)
    if screen or dead then return end
    local res = call('pvp:ruin:stash:open')
    if not res or not Ruin.active or dead or screen then return end
    setInv(res.inv)
    stashAt, lastOther = coords, res.other
    PVP.SendUI('ruin:stash', res.other)
    openScreen('stash', true)
end

local function openBag(bag)
    if screen or dead then return end
    local res = call('pvp:ruin:bag:open', { id = bag.id })
    if not res or not Ruin.active or dead or screen then return end
    setInv(res.inv)
    bagOpen, lastOther = bag.id, res.other
    PVP.SendUI('ruin:stash', res.other)
    openScreen('stash', true)
end

local function openShop(shopType)
    if screen then return end
    local res = call('pvp:ruin:shop', { type = shopType })
    if not res or not Ruin.active or screen then return end
    PVP.SendUI('ruin:shop', { type = res.type, items = res.items })
    openScreen('shop', false)
end

-- Mapa do teleporte, desenhado com os dados do próprio jogo (sem imagens): a altura do terreno (heightmap do GTA, que
-- existe para o mapa todo mesmo longe) e a água. Uma letra por célula de MAP.Step metros: '.' água, '0'–'z' terra pela
-- altura. Linhas de cima para baixo = x a descer (leste → oeste); colunas da esquerda para a direita = y a descer
-- (norte → sul): o mapa fica deitado com o norte à esquerda, como o teleporte da LATINOS.
local MAP = R.Map
local MAP_LEVELS = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'
local mapData, mapBuilding = nil, false

local function mapCell(x, y)
    -- Os natives do GTA querem float: um inteiro do Lua (MinX, Step...) chega ao jogo como outro número e o mapa saía
    -- só com um retângulo cinzento (só o canto com x e y positivos tinha terra, toda à mesma altura).
    x, y = x + 0.0, y + 0.0
    local top = GetHeightmapTopZForPosition(x, y)
    if not top or top <= 0.5 then return '.' end
    local water, wz = GetWaterHeightNoWaves(x, y, top + 100.0)
    if water and wz and wz >= top - 0.5 then return '.' end -- lagos e rios: a água está por cima do fundo
    local level = math.floor(math.max(0.0, GetHeightmapBottomZForPosition(x, y) or 0.0) / MAP.LevelStep)
    level = math.max(0, math.min(#MAP_LEVELS - 1, level))
    return MAP_LEVELS:sub(level + 1, level + 1)
end

--- Faz o mapa aos poucos (meia linha por frame) e guarda-o até sair do jogo. Se o jogo não der a altura do terreno
--- (quase tudo água, quase tudo terra ou terra toda à mesma altura), fica a grelha.
local function buildMap()
    if mapData or mapBuilding then return end
    mapBuilding = true
    local rows, land, total, budget = {}, 0, 0, 0
    local heights, kinds = {}, 0 -- alturas diferentes na terra: o mapa a sério tem dezenas
    local x = MAP.MaxX
    while x > MAP.MinX do
        local cells, y = {}, MAP.MaxY
        while y > MAP.MinY do
            local c = mapCell(x, y)
            if c ~= '.' then
                land = land + 1
                if not heights[c] then heights[c] = true; kinds = kinds + 1 end
            end
            total = total + 1
            cells[#cells + 1] = c
            y = y - MAP.Step
            budget = budget + 1
            if budget >= 170 then budget = 0; Wait(0) end
        end
        rows[#rows + 1] = table.concat(cells)
        x = x - MAP.Step
    end
    mapBuilding = false
    local share = land / math.max(1, total)
    if share < 0.05 or share > 0.95 or kinds < 4 then
        print(('[pvp] ruína: o mapa do teleporte ficou sem terreno (%.0f%% terra, %d alturas); fica a grelha'):format(share * 100, kinds))
        return
    end
    mapData = { minX = MAP.MinX, maxX = MAP.MaxX, minY = MAP.MinY, maxY = MAP.MaxY, rows = rows }
    if Ruin.active then PVP.SendUI('ruin:map', mapData) end
end

local function openTeleport()
    if screen then return end
    local list = {}
    for _, z in ipairs(R.SafeZones) do list[#list + 1] = { id = z.id, label = z.label, x = z.x, y = z.y } end
    PVP.SendUI('ruin:teleport', { locations = list })
    openScreen('teleport', false)
    if not mapData then CreateThread(buildMap) end -- ainda não estava feito: aparece quando acabar
end

RegisterNUICallback('ruin:close', function(_, cb)
    cb({})
    closeScreen()
end)

-- A escrever (pesquisa, preço) o jogo deixa de receber as teclas.
RegisterNUICallback('ruin:typing', function(data, cb)
    cb({})
    if screen and keepInput then SetNuiFocusKeepInput(not (type(data) == 'table' and data.typing == true)) end
end)

RegisterNUICallback('ruin:page', function(data, cb)
    cb({})
    page = type(data) == 'table' and data.page or 'inventory'
    if screen == 'main' then loadPage(page) end
end)

-- Arrastar itens (inventário, contentor protegido, atalhos, stash e malas). A NUI já mostra a jogada e manda uma de
-- cada vez; a resposta leva o inventário (e o stash ou a mala) que o servidor mandou, que fica no lugar do da NUI.
RegisterNUICallback('ruin:move', function(data, cb)
    if type(data) ~= 'table' or not Ruin.active then return cb({ ok = false }) end
    if data.action == 'putProtected' and inCombat() then
        feed('Estas em combat mode.', 'error')
        return cb({ ok = false, inv = inv, other = lastOther })
    end
    local wait = lastMoveAt + 35 - GetGameTimer() -- o servidor recusa jogadas com menos de 25 ms entre elas
    if wait > 0 then Wait(wait) end
    lastMoveAt = GetGameTimer()
    local res = call('pvp:ruin:move', data)
    cb({ ok = res ~= nil, inv = inv, other = lastOther })
end)

-- Lojas dos NPCs ARMAS e CARROS.
RegisterNUICallback('ruin:shop:sellList', function(data, cb)
    cb({})
    local res = call('pvp:ruin:shop:sellList', data)
    if res and screen == 'shop' then PVP.SendUI('ruin:shopSell', { items = res.items }) end
end)
RegisterNUICallback('ruin:shop:buy', function(data, cb)
    cb({})
    call('pvp:ruin:shop:buy', data)
end)
RegisterNUICallback('ruin:shop:sell', function(data, cb)
    cb({})
    local res = call('pvp:ruin:shop:sell', data)
    if res and screen == 'shop' then PVP.SendUI('ruin:shopSell', { items = res.items }) end
end)

-- Teleporte (NPC TELEPORTAR): só entre safe zones.
RegisterNUICallback('ruin:teleport:go', function(data, cb)
    cb({})
    local res = call('pvp:ruin:teleport', data)
    if not res or not Ruin.active then return end
    closeScreen()
    moveTo(res.pos)
end)

-- Mercado (aba MERCADO): como na LATINOS, só se compra e anuncia dentro de uma safe zone.
local function needSafe()
    if inSafe and not inFarm then return true end
    feed('Não estás em uma safe zone', 'error')
    return false
end
RegisterNUICallback('ruin:market:select', function(data, cb)
    cb({})
    local res = call('pvp:ruin:market:offers', data)
    if res and screen == 'main' then PVP.SendUI('ruin:offers', { item = res.item, items = res.items }) end
end)
for _, action in ipairs({ 'buy', 'publish', 'claim', 'delete' }) do
    RegisterNUICallback('ruin:market:' .. action, function(data, cb)
        cb({})
        if needSafe() then call('pvp:ruin:market:' .. action, data) end
    end)
end
RegisterNetEvent('pvp:ruin:market:changed', function()
    if Ruin.active and screen == 'main' and page == 'mercado' then loadPage('mercado') end
end)

-- Squad (painel J): convidar, aceitar, sair, expulsar e passar a líder. As squads são os grupos do lobby.
local function refreshSquad()
    if screen ~= 'squad' then return end
    local res = lib.callback.await('pvp:ruin:squad:info', false)
    if screen == 'squad' and type(res) == 'table' and res.ok then PVP.SendUI('ruin:squadInfo', res.squad) end
end
for _, action in ipairs({ 'invite', 'respond', 'leave', 'kick', 'owner' }) do
    RegisterNUICallback('ruin:squad:' .. action, function(data, cb)
        cb({})
        call('pvp:ruin:squad:' .. action, data)
        refreshSquad()
    end)
end
RegisterNetEvent('pvp:party:update', function()
    if Ruin.active then refreshSquad() end
end)
RegisterNetEvent('pvp:party:invited', function()
    if Ruin.active then refreshSquad() end -- o convite novo aparece logo no painel aberto
end)

-- Crew (aba Crew do inventário): criar, convidar, aceitar, sair, expulsar, mudar cargos e passar a liderança. As crews
-- ficam gravadas no servidor e não mexem no dano nem nos blips (isso é das squads).
local function refreshCrew()
    if screen == 'main' and page == 'crew' then loadPage('crew') end
end
RegisterNUICallback('ruin:crew:create', function(data, cb)
    local res = call('pvp:ruin:crew:create', data)
    cb({ ok = res ~= nil }) -- a NUI só limpa o nome escrito se a crew foi criada
    refreshCrew()
end)
for _, action in ipairs({ 'invite', 'respond', 'leave', 'kick', 'rank', 'owner' }) do
    RegisterNUICallback('ruin:crew:' .. action, function(data, cb)
        cb({})
        call('pvp:ruin:crew:' .. action, data)
        refreshCrew()
    end)
end
RegisterNetEvent('pvp:ruin:crew:changed', function()
    if Ruin.active then refreshCrew() end
end)

-- ------------------------------------------------------------------ mapa, NPCs, stashes e malas

local function createZoneBlips()
    for _, z in ipairs(R.SafeZones) do
        local blip = AddBlipForRadius(z.x, z.y, 0.0, R.SafeRadius)
        SetBlipSprite(blip, 9)
        SetBlipAlpha(blip, 99)
        SetBlipColour(blip, 2)
        zoneBlips[#zoneBlips + 1] = blip
    end
end

local function removeZoneBlips()
    for _, b in ipairs(zoneBlips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    zoneBlips = {}
end

--- Onde fica um NPC: a posição escolhida pela staff ou, por defeito, um ângulo e uma distância a partir do centro.
local function npcSpot(zoneId, center, def)
    local o = npcOverrides[zoneId] and npcOverrides[zoneId][def.role]
    if type(o) == 'table' and tonumber(o.x) and tonumber(o.y) and tonumber(o.z) then
        return tonumber(o.x), tonumber(o.y), tonumber(o.z), tonumber(o.h) or 0.0
    end
    local a = math.rad(def.angle)
    local x, y = center.x + math.cos(a) * def.dist, center.y + math.sin(a) * def.dist
    local z = center.z - 1.0
    local found, gz = GetGroundZFor_3dCoord(x, y, center.z + 3.0, false)
    if found and math.abs(gz - z) < 5.0 then z = gz end
    return x, y, z, GetHeadingFromVector_2d(center.x - x, center.y - y) -- virado para o centro
end

local function createNpc(zoneId, center, def)
    local x, y, z, h = npcSpot(zoneId, center, def)
    local hash = loadModel(def.model)
    if not hash or not Ruin.active then return nil end
    local ped = CreatePed(4, hash, x, y, z, h + 0.0, false, true)
    SetModelAsNoLongerNeeded(hash)
    if ped == 0 then return nil end
    SetEntityHeading(ped, h + 0.0)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedDiesWhenInjured(ped, false)
    SetPedCanPlayAmbientAnims(ped, true)
    SetPedCanRagdollFromPlayerImpact(ped, false)
    SetPedCanRagdoll(ped, false)
    SetPedFleeAttributes(ped, 0, false)
    SetEntityInvincible(ped, true)
    FreezeEntityPosition(ped, true)
    return { role = def.role, label = tr(def.label), ped = ped, x = x, y = y, z = z }
end

local function deleteNpc(n)
    if n and n.ped and DoesEntityExist(n.ped) then DeleteEntity(n.ped) end
end

local function spawnZoneNpcs(zone)
    local list = {}
    zoneNpcs[zone.id] = list
    for _, def in ipairs(R.Npcs) do
        local n = createNpc(zone.id, zone, def)
        if zoneNpcs[zone.id] ~= list then deleteNpc(n) return end -- apagados entretanto
        list[#list + 1] = n
    end
end

local function removeZoneNpcs(zoneId)
    for id, list in pairs(zoneNpcs) do
        if not zoneId or id == zoneId then
            for _, n in ipairs(list) do deleteNpc(n) end
            zoneNpcs[id] = nil
        end
    end
end

--- NPCs só à volta das safe zones perto do jogador (ao longe o chão ainda não carregou).
local function npcTick(pos)
    if inFarm then return end
    for _, zone in ipairs(R.SafeZones) do
        local dx, dy = pos.x - zone.x, pos.y - zone.y
        local d2 = dx * dx + dy * dy
        if d2 < 150.0 * 150.0 then
            if not zoneNpcs[zone.id] then spawnZoneNpcs(zone) end
        elseif d2 > 250.0 * 250.0 and zoneNpcs[zone.id] then
            removeZoneNpcs(zone.id)
        end
    end
end

local function createStashes()
    local hash = loadModel('prop_box_ammo03a_set2')
    if not hash then return end
    for _, s in ipairs(R.Stashes) do
        local obj = CreateObject(hash, s.x, s.y, s.z - 1.0, false, false, false)
        if obj ~= 0 then
            SetEntityAsMissionEntity(obj, true, true)
            PlaceObjectOnGroundProperly(obj)
            FreezeEntityPosition(obj, true)
            SetEntityCollision(obj, true, true)
            stashProps[#stashProps + 1] = obj
        end
    end
    SetModelAsNoLongerNeeded(hash)
end

local function removeStashes()
    for _, obj in ipairs(stashProps) do if DoesEntityExist(obj) then DeleteEntity(obj) end end
    stashProps = {}
end

local function addBag(b)
    if type(b) ~= 'table' or not tonumber(b.id) or bags[b.id] then return end
    local entry = { id = b.id, x = b.x, y = b.y, z = b.z }
    bags[b.id] = entry
    CreateThread(function()
        local hash = loadModel('prop_big_bag_01')
        if not hash then return end
        if bags[b.id] ~= entry or not Ruin.active then return SetModelAsNoLongerNeeded(hash) end
        local obj = CreateObject(hash, b.x, b.y, b.z - 0.98, false, false, false)
        SetModelAsNoLongerNeeded(hash)
        if obj == 0 then return end
        SetEntityAsMissionEntity(obj, true, true)
        PlaceObjectOnGroundProperly(obj)
        FreezeEntityPosition(obj, true)
        SetEntityCollision(obj, false, false)
        entry.entity = obj
        local c = GetEntityCoords(obj)
        entry.x, entry.y, entry.z = c.x, c.y, c.z
    end)
end

local function removeBag(id)
    local b = bags[id]
    if not b then return end
    bags[id] = nil
    if b.entity and DoesEntityExist(b.entity) then DeleteEntity(b.entity) end
    if bagOpen == id then closeScreen() end
end

local function removeBags()
    for id in pairs(bags) do removeBag(id) end
    bags = {}
end

RegisterNetEvent('pvp:ruin:bags', function(list)
    if not Ruin.active or type(list) ~= 'table' then return end
    removeBags()
    if inFarm then return end
    for _, b in ipairs(list) do addBag(b) end
end)
RegisterNetEvent('pvp:ruin:bag:add', function(b)
    if Ruin.active and not inFarm then addBag(b) end
end)
RegisterNetEvent('pvp:ruin:bag:remove', function(id)
    if Ruin.active then removeBag(id) end
end)

-- ------------------------------------------------------------------ safe zones

local function zoneTick(ped, pos)
    if inFarm then
        SetEntityInvincible(ped, true)
        return
    end
    local zone = Ruin.SafeZoneAt(pos.x, pos.y)
    if zone then
        if not inSafe or leaving then
            local entering = not inSafe
            inSafe, leaving = true, false
            leaveToken = leaveToken + 1 -- voltou a entrar antes dos 5 s: cancela a saída
            NetworkSetFriendlyFireOption(false)
            ResetEntityAlpha(ped)
            if entering then feed('Entraste numa safe zone', 'success') end
        end
    elseif inSafe and not leaving then
        -- Ao sair: 5 s invencível e meio transparente, como na LATINOS.
        leaving = true
        leaveToken = leaveToken + 1
        local token = leaveToken
        feed(('Estás %d segundos invencivel'):format(R.ExitInvincible), 'error')
        SetEntityAlpha(ped, 75, false)
        SetTimeout(R.ExitInvincible * 1000, function()
            if token ~= leaveToken or not Ruin.active then return end
            inSafe, leaving = false, false
            local p = PlayerPedId()
            NetworkSetFriendlyFireOption(true)
            ResetEntityAlpha(p)
            SetEntityInvincible(p, false)
            feed('Já estás visivel e sem invencibilidade', 'success')
        end)
    end
    -- Reaplicado a cada volta: o ped muda ao renascer.
    SetEntityInvincible(ped, inSafe)
    if leaving then SetEntityAlpha(ped, 75, false) end
end

-- ------------------------------------------------------------------ Farm Zone e zombies

local function removeZombie(zb)
    if zb.object and DoesEntityExist(zb.object) then DeleteEntity(zb.object) end
    if zb.entity and DoesEntityExist(zb.entity) then DeleteEntity(zb.entity) end
    for i = #zombies, 1, -1 do
        if zombies[i] == zb then table.remove(zombies, i) end
    end
end

local function removeAllZombies()
    for i = #zombies, 1, -1 do removeZombie(zombies[i]) end
    zombies = {}
end

local function pickClass()
    local total = 0
    for _, c in ipairs(Z.Classes) do total = total + c.rate end
    local roll, acc = math.random() * total, 0
    for _, c in ipairs(Z.Classes) do
        acc = acc + c.rate
        if roll <= acc then return c end
    end
    return Z.Classes[1]
end

--- Um zombie à frente do jogador (40 m, com 3–5 m ao lado), como na LATINOS. Só existe neste client.
local function spawnZombie()
    local ped = PlayerPedId()
    local c = pickClass()
    local base = GetEntityCoords(ped) + GetEntityForwardVector(ped) * Z.Ahead
    local found, gz = GetGroundZFor_3dCoord(base.x, base.y, base.z + 10.0, false)
    if not found or gz <= 2.0 then return end
    local hash = loadModel(c.models[math.random(#c.models)])
    if not hash then return end
    loadClipset(c.clipset)
    if not inFarm or not Ruin.active then return SetModelAsNoLongerNeeded(hash) end
    local zombie = CreatePed(4, hash, base.x + math.random(Z.MinDst, Z.MaxDst), base.y + math.random(Z.MinDst, Z.MaxDst), gz, 0.0, false, false)
    SetModelAsNoLongerNeeded(hash)
    if zombie == 0 then return end
    SetEntityAsMissionEntity(zombie, true, true)
    SetPedRandomProps(zombie)
    SetPedRandomComponentVariation(zombie, true)
    SetPedMovementClipset(zombie, c.clipset, 1.0)
    ApplyPedDamagePack(zombie, Z.Blood[math.random(#Z.Blood)], 0.0, 1.0)

    SetPedRelationshipGroupHash(zombie, ZOMBIE_GROUP)
    SetCanAttackFriendly(zombie, false, false)
    SetBlockingOfNonTemporaryEvents(zombie, true)
    SetPedPathCanUseClimbovers(zombie, true)
    SetPedPathCanUseLadders(zombie, false)
    SetPedFleeAttributes(zombie, 0, false)
    SetPedSeeingRange(zombie, 10000.0)
    SetPedHearingRange(zombie, 10000.0)
    SetPedAccuracy(zombie, 25)
    SetPedEnableWeaponBlocking(zombie, false)
    SetPedDiesInWater(zombie, false)
    SetPedCanPlayGestureAnims(zombie, false)
    SetPedCanPlayAmbientAnims(zombie, false)
    SetPedDiesWhenInjured(zombie, false)
    SetPedConfigFlag(zombie, 100, true)
    SetPedConfigFlag(zombie, 400, true)
    DisablePedPainAudio(zombie, true)
    StopPedSpeaking(zombie, true)
    SetPedIsDrunk(zombie, true)
    SetPedSuffersCriticalHits(zombie, c.headshot)
    SetPedKeepTask(zombie, true)
    SetPedCombatAbility(zombie, 0)
    SetPedAlertness(zombie, 3)
    SetPedCanEvasiveDive(zombie, false)
    SetPedCombatAttributes(zombie, 0, false)
    SetPedCombatAttributes(zombie, 1, false)
    SetPedCombatAttributes(zombie, 2, false)
    SetPedCombatAttributes(zombie, 16, true)
    SetPedCombatAttributes(zombie, 46, true)
    SetPedCombatMovement(zombie, 3)
    SetPedDropsWeaponsWhenDead(zombie, false)
    SetEntityProofs(zombie, false, false, false, true, false, false, false, false)
    RemoveAllPedWeapons(zombie, true)
    SetEntityMaxHealth(zombie, c.health)
    SetEntityHealth(zombie, c.health)
    TaskGoToEntity(zombie, ped, -1, 0.0, c.fast and 2.0 or 1.5, 1073741824, 0)

    local entry = { entity = zombie }
    local o = c.object
    if o then
        local objHash = loadModel(o.model)
        if objHash and DoesEntityExist(zombie) then
            local obj = CreateObjectNoOffset(objHash, 0.0, 0.0, 0.0, false, true, false)
            SetModelAsNoLongerNeeded(objHash)
            if obj ~= 0 then
                SetEntityInvincible(obj, true)
                AttachEntityToEntity(obj, zombie, GetPedBoneIndex(zombie, o.bone), o.offset[1], o.offset[2], o.offset[3],
                    o.rotation[1], o.rotation[2], o.rotation[3], false, false, false, false, 2, true)
                entry.object = obj
            end
        end
    end
    zombies[#zombies + 1] = entry
end

local function zombieSpawnLoop()
    while Ruin.active and inFarm do
        Wait(Z.SpawnWait)
        if not Ruin.active or not inFarm then break end
        local ped = PlayerPedId()
        if IsEntityInWater(ped) or IsPedInAnyBoat(ped) or IsPedInAnyHeli(ped) or IsPedInAnyPlane(ped) then
            removeAllZombies()
        elseif not dead and not isDead(ped) and GetVehiclePedIsIn(ped, false) == 0 and #zombies <= Z.Max then
            spawnZombie()
        end
    end
end

--- Zombie ao pé de um carro: estraga-o (ou deita abaixo quem vai de mota/bicicleta).
local function vehicleAttack(ped, zombie)
    local veh = GetVehiclePedIsIn(ped, false)
    local model = GetEntityModel(veh)
    if IsThisModelABicycle(model) or IsThisModelAQuadbike(model) or IsThisModelABike(model) then
        SetPedToRagdoll(ped, 0, 0, 0, true, true, false)
        return
    end
    local off = GetOffsetFromEntityGivenWorldCoords(veh, GetEntityCoords(zombie))
    SetVehicleDamage(veh, off.x, off.y, 0.2, 200.0, 100.0, true)
    if GetVehicleEngineHealth(veh) > 0.0 then SetVehicleEngineHealth(veh, GetVehicleEngineHealth(veh) - 15.0) end
    if GetVehicleBodyHealth(veh) > 0.0 then SetVehicleBodyHealth(veh, GetVehicleBodyHealth(veh) - 15.0) end
end

local function zombieAttackLoop()
    while Ruin.active and inFarm do
        Wait(Z.AttackEvery)
        local ped = PlayerPedId()
        local pos = GetEntityCoords(ped)
        local inVehicle = IsPedInAnyVehicle(ped, false)
        local range = inVehicle and Z.AttackDistVehicle or Z.AttackDist
        for i = #zombies, 1, -1 do
            local zb = zombies[i]
            if not zb or not DoesEntityExist(zb.entity) then
                if zb then removeZombie(zb) end
            else
                local d = #(pos - GetEntityCoords(zb.entity))
                if d < range and not IsEntityDead(zb.entity) and not IsPedRagdoll(zb.entity) and not IsPedGettingUp(zb.entity) then
                    if loadDict('rcmbarry') then TaskPlayAnim(zb.entity, 'rcmbarry', 'bar_1_teleport_aln', 1.0, 1.0, 500, 9, 1.0, false, false, false) end
                    if inVehicle then vehicleAttack(ped, zb.entity) else ApplyDamageToPed(ped, Z.Damage, false) end
                    TaskGoToEntity(zb.entity, ped, -1, 0.0, 1.5, 1073741824, 0)
                end
                if d >= Z.Despawn then removeZombie(zb) end
            end
        end
    end
end

--- Zombies mortos a menos de 7 m: E para vasculhar (o servidor dá Points ou um item e avisa no feed).
local function lootTick(ped, pos)
    for i = #zombies, 1, -1 do
        local zb = zombies[i]
        if zb and DoesEntityExist(zb.entity) and IsEntityDead(zb.entity) then
            local zp = GetEntityCoords(zb.entity)
            local d = #(pos - zp)
            if d <= Z.LootDist then
                lootText(zp.x, zp.y, zp.z + 0.35, 215 - math.floor(d) * 20, tr('Pressiona [~b~E~w~] para lootear'))
                if not looting and IsControlJustPressed(0, 38) then
                    if IsPedInAnyVehicle(ped, false) then
                        feed('Estás em um carro')
                    elseif isDead(ped) then
                        feed('Estás morto')
                    else
                        looting = true
                        CreateThread(function()
                            local res = lib.callback.await('pvp:ruin:loot', false)
                            if type(res) == 'table' and res.ok then removeZombie(zb) end
                            Wait(100)
                            looting = false
                        end)
                    end
                end
            end
        end
    end
end

local function spawnFarmNpc()
    local n = createNpc('farm', R.Farm, R.FarmNpc)
    if not inFarm then return deleteNpc(n) end
    farmNpc = n
end

local function removeFarmNpc()
    deleteNpc(farmNpc)
    farmNpc = nil
end

local function enterFarm()
    local res = call('pvp:ruin:farm', { enter = true })
    if not res or not Ruin.active then return end
    closeScreen()
    inFarm, inSafe, leaving = true, true, false
    leaveToken = leaveToken + 1
    NetworkSetFriendlyFireOption(false)
    removeZoneBlips()
    removeZoneNpcs()
    removeBags()
    local ped = moveTo(res.pos)
    ResetEntityAlpha(ped)
    SetEntityInvincible(ped, true)
    feed('Entraste na Farm Zone', 'success')
    spawnFarmNpc()
    CreateThread(zombieSpawnLoop)
    CreateThread(zombieAttackLoop)
end

local function leaveFarm()
    local res = call('pvp:ruin:farm', { enter = false })
    if not res or not Ruin.active then return end
    closeScreen()
    inFarm = false
    removeFarmNpc()
    removeAllZombies()
    moveTo(res.pos)
    createZoneBlips()
    -- Fica na MAIN, ainda numa safe zone (sem aviso, como na LATINOS). As malas voltam pelo servidor.
end

-- ------------------------------------------------------------------ NPCs: o que cada um faz

local function npcAction(role)
    if busy then return end
    busy = true
    CreateThread(function()
        if role == 'armas' then openShop('weapons')
        elseif role == 'carros' then openShop('vehicles')
        elseif role == 'teleportar' then openTeleport()
        elseif role == 'enterzone' then enterFarm()
        elseif role == 'leavezone' then leaveFarm()
        elseif role == 'lobby' then Ruin.Leave() end
        busy = false
    end)
end

RegisterNetEvent('pvp:ruin:npcs', function(t)
    if not Ruin.active or type(t) ~= 'table' then return end
    npcOverrides = t
    removeZoneNpcs()
    if inFarm then
        removeFarmNpc()
        CreateThread(spawnFarmNpc)
    end
end)

--- O que está perto (calculado 4x por segundo; desenha-se em todos os frames).
local function nearTick(pos)
    local labels, npcRole, npcDist, stash, stashDist, bag, bagDist = {}, nil, 2.2, nil, 3.0, nil, 2.0
    local function scan(n)
        if not n then return end
        local d = #(pos - vector3(n.x, n.y, n.z + 1.0))
        if d <= 15.0 then
            labels[#labels + 1] = { x = n.x, y = n.y, z = n.z + 2.2, text = tr(n.label) }
            if d <= npcDist then npcRole, npcDist = n.role, d end
        end
    end
    if inFarm then
        scan(farmNpc)
    else
        for _, list in pairs(zoneNpcs) do
            for _, n in ipairs(list) do scan(n) end
        end
        for _, s in ipairs(R.Stashes) do
            local v = vector3(s.x, s.y, s.z)
            local d = #(pos - v)
            if d <= 15.0 then
                labels[#labels + 1] = { x = s.x, y = s.y, z = s.z + 1.2, text = 'STASH' }
                if d <= stashDist then stash, stashDist = v, d end
            end
        end
        for _, b in pairs(bags) do
            local dx, dy = pos.x - b.x, pos.y - b.y
            local d = math.sqrt(dx * dx + dy * dy)
            if d < bagDist then bag, bagDist = b, d end
        end
    end
    near = { labels = labels, npc = npcRole, stash = stash, bag = bag }
end

-- ------------------------------------------------------------------ atalhos 1–7, veículos, K, F1 e F2

local function spawnVehicle(model, token)
    local netId = 0
    local hash = loadModel(model)
    local ped = PlayerPedId()
    if hash and Ruin.active and not dead then
        local vel = GetEntityVelocity(ped) * 2.5
        ClearPedTasksImmediately(ped)
        local pos = GetEntityCoords(ped)
        local veh = CreateVehicle(hash, pos.x, pos.y, pos.z, GetEntityHeading(ped), true, true)
        if veh ~= 0 then
            SetVehicleNumberPlateText(veh, R.Plate)
            SetVehicleHasBeenOwnedByPlayer(veh, true)
            TaskWarpPedIntoVehicle(ped, veh, -1)
            SetVehicleEngineOn(veh, true, true, false)
            SetVehicleForwardSpeed(veh, 20.0)
            SetEntityVelocity(veh, vel.x, vel.y, vel.z)
            SetVehicleOnGroundProperly(veh)
            local timeout = GetGameTimer() + 3000
            while not NetworkGetEntityIsNetworked(veh) and GetGameTimer() < timeout do Wait(0) end
            if NetworkGetEntityIsNetworked(veh) then
                netId = NetworkGetNetworkIdFromEntity(veh)
                SetNetworkIdCanMigrate(netId, true)
            else
                DeleteEntity(veh)
            end
        end
    end
    if hash then SetModelAsNoLongerNeeded(hash) end
    TriggerServerEvent('pvp:ruin:vehicleSpawned', token, netId) -- 0 = não apareceu (o veículo volta ao inventário)
end

-- O servidor nunca chegou a ver o veículo (a rede não o sincronizou a tempo): voltou ao inventário, por isso este
-- desaparece aqui (assim nunca ficam dois).
RegisterNetEvent('pvp:ruin:vehicleGone', function(netId)
    local veh = Ping.EntityOf(netId)
    if veh == 0 or not DoesEntityExist(veh) or GetEntityType(veh) ~= 2 then return end
    local ped = PlayerPedId()
    if GetVehiclePedIsIn(ped, false) == veh then
        local p = GetEntityCoords(ped)
        ClearPedTasksImmediately(ped)
        SetEntityCoordsNoOffset(ped, p.x, p.y, p.z + 0.5, false, false, false)
    end
    SetEntityAsMissionEntity(veh, true, true)
    DeleteEntity(veh)
    feed('O veículo não carregou e voltou ao inventário.', 'error')
end)

local function useSlot(i)
    if not Ruin.active or dead or screen or IsPauseMenuActive() then return end
    local name = inv and type(inv.fast) == 'table' and inv.fast[i]
    if type(name) ~= 'string' or name == '' then return end
    local res = lib.callback.await('pvp:ruin:slot', false, { slot = i })
    if type(res) ~= 'table' then return end
    if not res.ok then
        if res.error then feed(res.error, 'error') end
        return
    end
    if res.vehicle and res.token then spawnVehicle(res.vehicle, res.token) end
end
for i = 1, R.FastSlots do
    RegisterCommand('ruina_slot_' .. i, function() CreateThread(function() useSlot(i) end) end, false)
    RegisterKeyMapping('ruina_slot_' .. i, ('Ruína: usar o atalho %d'):format(i), 'keyboard', tostring(i))
end

-- A arma saiu dos atalhos (arrastada para fora): fica desarmado, como no TakeFromFast da LATINOS.
RegisterNetEvent('pvp:ruin:unequip', function(name)
    if not Ruin.active or type(name) ~= 'string' then return end
    local ped = PlayerPedId()
    if (GetSelectedPedWeapon(ped) & 0xFFFFFFFF) == (GetHashKey(name) & 0xFFFFFFFF) then SetCurrentPedWeapon(ped, UNARMED, true) end
end)

RegisterCommand('ruina_guardar', function()
    if not Ruin.active or dead then return end
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 or GetPedInVehicleSeat(veh, -1) ~= ped then return end
    if GetEntitySpeed(veh) * 3.6 >= R.StoreMaxSpeed then return feed('Estás a andar demasiado rápido!') end
    CreateThread(function() call('pvp:ruin:storeVehicle') end)
end, false)
RegisterKeyMapping('ruina_guardar', 'Ruína: guardar o veículo', 'keyboard', 'K')

--- F1 (vida) e F2 (colete): de joelhos 1,2 s e fica cheio. Grátis, como na LATINOS.
local function heal(armour)
    if not Ruin.active or dead or healing then return end
    local ped = PlayerPedId()
    if isDead(ped) then return end
    healing = true
    if not IsPedInAnyVehicle(ped, false) and loadDict('amb@medic@standing@kneel@base') then
        TaskPlayAnim(ped, 'amb@medic@standing@kneel@base', 'base', 2.5, -2.0, -1, 1, 0.5, false, false, false)
    end
    PVP.SendUI('ruin:progress', { text = tr(armour and 'Colete...' or 'Vida...'), time = 1200 })
    Wait(1200)
    PVP.SendUI('ruin:progress', false) -- a barra sai (a NUI também a tira sozinha pouco depois do tempo acabar)
    healing = false
    ped = PlayerPedId()
    if not Ruin.active or dead or isDead(ped) then return end
    if GetVehiclePedIsIn(ped, false) == 0 then ClearPedTasksImmediately(ped) end
    if armour then AddArmourToPed(ped, 100) else SetEntityHealth(ped, 200) end
end
RegisterCommand('ruina_vida', function() CreateThread(function() heal(false) end) end, false)
RegisterKeyMapping('ruina_vida', 'Ruína: curar (vida)', 'keyboard', 'F1')
RegisterCommand('ruina_colete', function() CreateThread(function() heal(true) end) end, false)
RegisterKeyMapping('ruina_colete', 'Ruína: curar (colete)', 'keyboard', 'F2')

-- ------------------------------------------------------------------ squads (painel J, ping Z, nomes, blips e HUD)

--- Painel da squad (J): os membros com a vida e o colete, os convites, convidar pelo ID ou da lista de quem está na
--- Ruína, sair, e para o líder expulsar e passar a líder.
local function openSquad()
    if screen or dead then return end
    local res = lib.callback.await('pvp:ruin:squad:info', false)
    local info = type(res) == 'table' and res.ok and res.squad
    if not info or not Ruin.active or screen or dead then return end
    PVP.SendUI('ruin:squadInfo', info)
    PVP.SendUI('ruin:squadOpen')
    openScreen('squad', true)
end
RegisterCommand('ruina_squad', function()
    if not Ruin.active then return end
    if screen == 'squad' then return closeScreen() end
    if not busy then
        busy = true
        CreateThread(function() openSquad(); busy = false end)
    end
end, false)
RegisterKeyMapping('ruina_squad', 'Ruína: painel da squad', 'keyboard', 'J')

--- Z: marca para onde se aponta. Com squad vai para todos (pelo servidor); sozinho só se vê aqui.
local function ping()
    local coords, entity = Ping.AimPoint()
    if not coords then return end
    if #squad > 1 then
        TriggerServerEvent('pvp:ruin:marker', coords.x, coords.y, coords.z, Ping.NetIdOf(entity)) -- volta também para mim
    else
        CreateThread(function() Ping.Show(coords, entity, GetPlayerServerId(PlayerId()), '') end)
    end
end

RegisterNetEvent('pvp:ruin:marker', function(x, y, z, netId, from, name)
    if not Ruin.active or not tonumber(x) or not tonumber(y) or not tonumber(z) then return end
    local coords, entity = vector3(x + 0.0, y + 0.0, z + 0.0), Ping.EntityOf(netId)
    CreateThread(function() Ping.Show(coords, entity, from, type(name) == 'string' and name or '') end)
end)

local function clearSquad()
    for sid, t in pairs(tags) do
        RemoveMpGamerTag(t.tag)
        tags[sid] = nil
    end
    for sid, b in pairs(squadBlips) do
        if DoesBlipExist(b.blip) then RemoveBlip(b.blip) end
        squadBlips[sid] = nil
    end
    hudSig = nil
end

RegisterNetEvent('pvp:ruin:squad', function(list)
    if not Ruin.active then return end
    squad = type(list) == 'table' and list or {}
end)

--- Nomes e barras de vida por cima dos colegas (até 200 m), blips no mapa e o HUD da squad (canto de cima).
local function squadTick(pos)
    local hud, seen = {}, {}
    local me = GetPlayerServerId(PlayerId())
    for _, m in ipairs(#squad > 1 and squad or {}) do
        local entry = { id = m.pid or m.id, name = m.name }
        local player = GetPlayerFromServerId(m.id)
        local ped = player ~= -1 and GetPlayerPed(player) or 0
        if ped ~= 0 and DoesEntityExist(ped) then
            local hp = GetEntityHealth(ped)
            entry.health = hp > 100 and math.min(100, hp - 100) or 0
            entry.armour = math.min(100, GetPedArmour(ped))
            if m.id ~= me then
                seen[m.id] = true
                local t = tags[m.id]
                if not t or t.ped ~= ped or not IsMpGamerTagActive(t.tag) then
                    if t then RemoveMpGamerTag(t.tag) end
                    t = { tag = CreateFakeMpGamerTag(ped, m.name, false, false, '', 0), ped = ped }
                    SetMpGamerTagHealthBarColour(t.tag, 129)
                    SetMpGamerTagAlpha(t.tag, 2, 255)
                    tags[m.id] = t
                end
                local close = #(pos - GetEntityCoords(ped)) <= 200.0 and IsEntityVisible(ped)
                SetMpGamerTagVisibility(t.tag, 0, close)
                SetMpGamerTagVisibility(t.tag, 2, close)
                local b = squadBlips[m.id]
                if not b or b.ped ~= ped or not DoesBlipExist(b.blip) then
                    if b and DoesBlipExist(b.blip) then RemoveBlip(b.blip) end
                    local blip = AddBlipForEntity(ped)
                    SetBlipColour(blip, 3)
                    SetBlipScale(blip, 0.7)
                    SetBlipCategory(blip, 7)
                    SetBlipShowCone(blip, true)
                    BeginTextCommandSetBlipName('STRING')
                    AddTextComponentSubstringPlayerName(m.name)
                    EndTextCommandSetBlipName(blip)
                    squadBlips[m.id] = { blip = blip, ped = ped }
                end
            end
        end
        hud[#hud + 1] = entry
    end
    for sid, t in pairs(tags) do
        if not seen[sid] then RemoveMpGamerTag(t.tag); tags[sid] = nil end
    end
    for sid, b in pairs(squadBlips) do
        if not seen[sid] then
            if DoesBlipExist(b.blip) then RemoveBlip(b.blip) end
            squadBlips[sid] = nil
        end
    end
    local sig = json.encode(hud)
    if sig ~= hudSig then
        hudSig = sig
        PVP.SendUI('ruin:squad', #hud > 0 and { players = hud } or false)
    end
end

-- ------------------------------------------------------------------ mortes

local function stopDeathCam()
    if not deathCam then return end
    PVP.SendUI('ruin:deathcam', false)
    DestroyCam(deathCam, false)
    RenderScriptCams(false, false, 0, true, true)
    deathCam = nil
end

local function weaponLabel(hash)
    hash = math.tointeger(tonumber(hash)) or 0
    return WEAPON_LABEL[hash & 0xFFFFFFFF] or tr('Desconhecida')
end

--- Câmara da morte (4 s), como o zdeathcam da LATINOS: quem matou, a vida e o colete dele, a arma, os tiros, o dano
--- e a distância.
local function showDeathCam(attacker, weaponHash)
    local player = NetworkGetPlayerIndexFromPed(attacker)
    local st = Player(GetPlayerServerId(player)).state.ruin
    local maxHp, hp = GetEntityMaxHealth(attacker), GetEntityHealth(attacker)
    PVP.SendUI('ruin:deathcam', {
        name = type(st) == 'table' and st.name or GetPlayerName(player) or '?',
        health = maxHp > 100 and math.max(0, math.min(100, (hp - 100) * 100 / (maxHp - 100))) or 0,
        armor = GetPedArmour(attacker),
        weapon = weaponLabel(weaponHash ~= 0 and weaponHash or GetSelectedPedWeapon(attacker)),
        hits = hits,
        damage = damageBy[attacker] or 0,
        distance = #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(attacker)),
    })
    hits, damageBy = 0, {}
    stopDeathCam()
    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    deathCam = cam
    AttachCamToEntity(cam, attacker, 0.0, 5.0, 0.8, true)
    SetCamFov(cam, 50.0)
    PointCamAtEntity(cam, attacker, 0.0, 0.0, 0.0, true)
    RenderScriptCams(true, true, 350, true, true)
    local untilAt = GetGameTimer() + 4000
    while deathCam == cam and GetGameTimer() < untilAt and DoesEntityExist(attacker) do Wait(0) end
    if deathCam == cam then stopDeathCam() end
end

local function onDeath(attacker, weaponHash)
    if dead then return end
    dead, healing = true, false
    diedAt, diedSent = GetGameTimer(), GetGameTimer()
    TriggerServerEvent('pvp:ruin:died') -- o servidor confirma pela vida do ped e manda renascer
    PVP.SendUI('ruin:progress', false)
    closeScreen()
    if attacker and attacker ~= PlayerPedId() and DoesEntityExist(attacker) and IsEntityAPed(attacker) and IsPedAPlayer(attacker) then
        CreateThread(function() showDeathCam(attacker, weaponHash) end)
    end
end

--- Dano de um tiro: args[3] traz os bits de um float (como lia o zdeathcam da LATINOS).
local function damageOf(raw)
    local n = math.tointeger(tonumber(raw))
    if not n then return 0 end
    local ok, v = pcall(function() return string.unpack('f', string.pack('i4', n)) end)
    if not ok or v ~= v or v < 0 or v > 10000 then return 0 end
    return v
end

AddEventHandler('gameEventTriggered', function(name, args)
    if not Ruin.active or name ~= 'CEventNetworkEntityDamage' or type(args) ~= 'table' then return end
    local victim, attacker = args[1], args[2]
    local me = PlayerPedId()
    if victim ~= me then return end
    if attacker and attacker ~= me and attacker ~= 0 and DoesEntityExist(attacker) and IsEntityAPed(attacker) then
        hits = hits + 1
        damageBy[attacker] = (damageBy[attacker] or 0) + damageOf(args[3])
    end
    if args[6] == 1 or isDead(me) then onDeath(attacker, math.tointeger(tonumber(args[7])) or 0) end
end)

RegisterNetEvent('pvp:ruin:respawn', function(spawn)
    if not Ruin.active or type(spawn) ~= 'table' then return end
    stopDeathCam()
    local ped = moveTo(spawn, true)
    setupPed(ped)
    RemoveAllPedWeapons(ped, true)
    dead, healing, hits, damageBy, lastShot = false, false, 0, {}, -100000
end)

-- Matou um jogador: vida e colete cheios e o som de kill das definições (como na LATINOS).
RegisterNetEvent('pvp:ruin:killReward', function()
    if not Ruin.active or dead then return end
    local ped = PlayerPedId()
    SetEntityHealth(ped, 200)
    SetPedArmour(ped, 100)
    if PVP.Setting and PVP.PlayKillSound and PVP.Setting('killSound') then PVP.PlayKillSound(PVP.Setting('killSoundId')) end
end)

-- ------------------------------------------------------------------ chat (só na Ruína)

-- T abre o chat da Ruína: as mensagens vão para todos os jogadores da Ruína (o servidor reenvia). Começar por / corre
-- um comando, como no chat do FiveM. No lobby, no veto e nas partidas não há chat.
RegisterCommand('ruina_chat', function()
    if not Ruin.active or screen or IsPauseMenuActive() then return end
    PVP.SendUI('ruin:chatOpen')
    openScreen('chat', false, false)
end, false)
RegisterKeyMapping('ruina_chat', 'Ruína: chat', 'keyboard', 'T')

RegisterNUICallback('ruin:chat:send', function(data, cb)
    cb({})
    if screen == 'chat' then closeScreen() end
    local text = type(data) == 'table' and type(data.text) == 'string' and data.text or ''
    text = text:gsub('^%s+', ''):gsub('%s+$', '')
    if text == '' or not Ruin.active then return end
    if text:sub(1, 1) == '/' then
        ExecuteCommand(text:sub(2))
    else
        TriggerServerEvent('pvp:ruin:chat', text)
    end
end)

RegisterNetEvent('pvp:ruin:chat', function(msg)
    if Ruin.active and type(msg) == 'table' then PVP.SendUI('ruin:chat', msg) end
end)

-- Fora da Ruína o T não abre o chat do FiveM, se o recurso chat estiver ligado no servidor.
CreateThread(function()
    while true do
        if Ruin.active or GetResourceState('chat') ~= 'started' then
            Wait(1000)
        else
            DisableControlAction(0, CHAT_CONTROL, true)
            Wait(0)
        end
    end
end)

-- ------------------------------------------------------------------ eventos do servidor

RegisterNetEvent('pvp:ruin:inv', function(payload)
    if Ruin.active then setInv(payload) end
end)
RegisterNetEvent('pvp:ruin:other', function(payload)
    if Ruin.active and screen == 'stash' and type(payload) == 'table' then
        lastOther = payload
        PVP.SendUI('ruin:other', payload)
    end
end)
RegisterNetEvent('pvp:ruin:notify', function(text, kind)
    if Ruin.active then feed(text, kind) end
end)

-- ------------------------------------------------------------------ ciclos

local function frameLoop()
    local player = PlayerId()
    while Ruin.active do
        local ped = PlayerPedId()
        for _, c in ipairs(WEAPON_CONTROLS) do DisableControlAction(0, c, true) end
        local veh = GetVehiclePedIsIn(ped, false)
        if veh == 0 then
            for _, c in ipairs(SCROLL_CONTROLS) do DisableControlAction(0, c, true) end
        else
            -- Dentro de veículos não se dispara: nem a arma da mão (drive-by) nem as armas do veículo (mísseis da
            -- Oppressor, metralhadoras...). O servidor também cancela o dano, os projéteis e as explosões.
            DisablePlayerFiring(player, true)
            for _, c in ipairs(VEHICLE_FIRE_CONTROLS) do DisableControlAction(0, c, true) end
            local has, vweapon = GetCurrentPedVehicleWeapon(ped)
            if has and vweapon and vweapon ~= 0 then DisableVehicleWeapon(true, vweapon, veh, ped) end
        end
        HideHudComponentThisFrame(19)
        HideHudComponentThisFrame(20)
        DisableControlAction(0, CHAT_CONTROL, true) -- o chat do FiveM não abre: o da Ruína é o nosso (T)
        DisableControlAction(0, PING_CONTROL, true)
        if screen and keepInput then
            for _, c in ipairs(INVENTORY_CONTROLS) do DisableControlAction(0, c, true) end
        end
        if IsPedShooting(ped) and not inSafe then lastShot = GetGameTimer() end
        if not screen and not dead then
            if IsDisabledControlJustPressed(0, PING_CONTROL) and not IsPauseMenuActive() then ping() end
            for _, l in ipairs(near.labels) do text3d(l.x, l.y, l.z, l.text, 2.25) end
            if near.npc then
                help('Pressione ~INPUT_PICKUP~ para interagir')
                if IsControlJustReleased(0, 38) then npcAction(near.npc) end
            elseif near.stash then
                help('Pressione ~INPUT_PICKUP~ para interagir')
                if IsControlJustPressed(0, 38) and not busy then
                    local at = near.stash
                    busy = true
                    CreateThread(function() openStash(at); busy = false end)
                end
            elseif near.bag then
                help('Pressione ~INPUT_PICKUP~ para procurar')
                if IsControlJustPressed(0, 51) and not busy and veh == 0 and IsEntityVisible(ped) then
                    local bag = near.bag
                    busy = true
                    CreateThread(function() openBag(bag); busy = false end)
                end
            end
            if inFarm and #zombies > 0 then lootTick(ped, GetEntityCoords(ped)) end
        end
        Wait(0)
    end
end

local function slowLoop()
    while Ruin.active do
        local ped = PlayerPedId()
        local pos = GetEntityCoords(ped)
        if not dead and isDead(ped) then onDeath(nil, 0) end
        -- Dano de fogo ou de explosão (bombas de gasolina) às vezes chega com o bit de morte sem o jogador morrer: ficava
        -- marcado como morto para sempre (sem loot dos zombies nem interações). Vivo há 3 s = não morreu.
        if dead and not isDead(ped) and GetEntityHealth(ped) > 100 then
            falseDeadAt = falseDeadAt or GetGameTimer()
            if GetGameTimer() - falseDeadAt > 3000 then
                dead, falseDeadAt = false, nil
                stopDeathCam()
            end
        else
            falseDeadAt = nil
        end
        -- Ainda morto muito depois do tempo de renascer: avisa outra vez (o servidor ignora se já tratou da morte).
        if dead and isDead(ped) and GetGameTimer() - diedAt > (R.RespawnSeconds + 4) * 1000 and GetGameTimer() - diedSent > 5000 then
            diedSent = GetGameTimer()
            TriggerServerEvent('pvp:ruin:died')
        end
        local hidden = Ruin.StaffHidden and Ruin.StaffHidden() -- a staff em noclip ou spectate não passa pelas zonas
        if not dead and not hidden then
            zoneTick(ped, pos)
            -- Munições sem fim nas armas de fogo e stamina cheia, como na LATINOS.
            if IsPedArmed(ped, 4) then
                local weapon = GetSelectedPedWeapon(ped)
                if GetAmmoInPedWeapon(ped, weapon) < 250 then SetPedAmmo(ped, weapon, 250) end
            end
            RestorePlayerStamina(PlayerId(), 1.0)
        end
        npcTick(pos)
        nearTick(pos)
        -- O stash fecha a mais de 4 m e a mala a mais de 3 m (ou quando alguém a esvazia).
        if screen == 'stash' then
            if stashAt and #(pos - stashAt) > 4.0 then
                closeScreen()
            elseif bagOpen then
                local b = bags[bagOpen]
                if not b or math.sqrt((pos.x - b.x) ^ 2 + (pos.y - b.y) ^ 2) > 3.0 then closeScreen() end
            end
        end
        squadTick(pos)
        Wait(250)
    end
end

-- ------------------------------------------------------------------ entrar / sair

local function start(res)
    PVP.CloseLobby()
    Ruin.active = true
    screen, page, keepInput, stashAt, bagOpen = nil, 'inventory', false, nil, nil
    inSafe, leaving, inFarm, dead, healing, busy, looting = false, false, false, false, false, false, false
    leaveToken = leaveToken + 1
    hits, damageBy, squad, bags, zombies, near, hudSig = 0, {}, {}, {}, {}, { labels = {} }, nil
    lastShot = -100000
    npcOverrides = type(res.npcs) == 'table' and res.npcs or {}
    SetRelationshipBetweenGroups(5, ZOMBIE_GROUP, PLAYER_GROUP)
    SetRelationshipBetweenGroups(5, PLAYER_GROUP, ZOMBIE_GROUP)
    SetRelationshipBetweenGroups(0, ZOMBIE_GROUP, ZOMBIE_GROUP)
    -- Menu da staff (F9, client/ruin_staff.lua); o servidor confirma cada ação. Aceita 1: é o que o IsPlayerAceAllowed
    -- devolve (natives BOOL dão 1 ou false), caso um servidor antigo o mande assim.
    Ruin.staff = res.staff == true or res.staff == 1
    PVP.SendUI('ruin:start', { links = type(res.links) == 'table' and res.links or {}, staff = Ruin.staff })
    setInv(res.inv)
    local ped = moveTo(res.spawn, isDead(PlayerPedId()))
    setupPed(ped)
    RemoveAllPedWeapons(ped, true)
    SetPlayerCanDoDriveBy(PlayerId(), false) -- sem disparar de dentro de veículos
    DisplayRadar(true)
    createZoneBlips()
    createStashes()
    CreateThread(frameLoop)
    CreateThread(slowLoop)
    if mapData then
        PVP.SendUI('ruin:map', mapData)
    else
        SetTimeout(8000, function() if Ruin.active then buildMap() end end) -- o mapa do teleporte faz-se em fundo
    end
end

function Ruin.Stop()
    if not Ruin.active then return end
    Ruin.active = false
    if Ruin.StaffStop then Ruin.StaffStop() end -- noclip e espectar da staff (client/ruin_staff.lua)
    closeScreen()
    stopDeathCam()
    removeAllZombies()
    removeFarmNpc()
    removeZoneNpcs()
    removeStashes()
    removeBags()
    removeZoneBlips()
    clearSquad()
    Ping.Clear()
    inFarm, inSafe, leaving, dead, healing = false, false, false, false, false
    leaveToken = leaveToken + 1
    squad, inv = {}, nil
    local ped = PlayerPedId()
    if isDead(ped) then
        local p = GetEntityCoords(ped)
        ped = resurrect({ x = p.x, y = p.y, z = p.z, h = 0.0 })
    end
    SetEntityInvincible(ped, false)
    ResetEntityAlpha(ped)
    NetworkSetFriendlyFireOption(true)
    SetEntityProofs(ped, false, false, false, false, false, false, false, false)
    SetPedRagdollOnCollision(ped, false)
    SetPedCanRagdoll(ped, true)
    RemoveAllPedWeapons(ped, true)
    SetPlayerCanDoDriveBy(PlayerId(), true)
    DisplayRadar(false)
    PVP.SendUI('ruin:squad', false)
    PVP.SendUI('ruin:stop')
end

--- Volta ao lobby (NPC LOBBY ou /lobby). O servidor recusa em combate fora de uma safe zone.
function Ruin.Leave()
    local res = lib.callback.await('pvp:ruin:leave', false)
    if type(res) ~= 'table' or not res.ok then
        feed(type(res) == 'table' and res.error or Config.Text.ServerError, 'error')
        return PVP.Localize(res)
    end
    Ruin.Stop()
    Wait(200)
    PVP.OpenLobby()
    return PVP.Localize(res)
end

RegisterNUICallback('ruin:enter', function(_, cb)
    local res = PVP.Localize(lib.callback.await('pvp:ruin:enter', false))
    cb(res)
    if res.ok and not Ruin.active then start(res) end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() or not Ruin.active then return end
    SetNuiFocus(false, false)
    stopDeathCam()
    for _, zb in ipairs(zombies) do
        if zb.object and DoesEntityExist(zb.object) then DeleteEntity(zb.object) end
        if DoesEntityExist(zb.entity) then DeleteEntity(zb.entity) end
    end
    removeFarmNpc()
    removeZoneNpcs()
    removeStashes()
    for _, b in pairs(bags) do
        if b.entity and DoesEntityExist(b.entity) then DeleteEntity(b.entity) end
    end
    removeZoneBlips()
    clearSquad()
    Ping.Clear()
    local ped = PlayerPedId()
    SetEntityInvincible(ped, false)
    ResetEntityAlpha(ped)
    SetPlayerCanDoDriveBy(PlayerId(), true)
end)
