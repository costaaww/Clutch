-- Modo Ruína (client), com a identidade do Clutch.
-- Safe zones com NPCs (os menus deles estão em client/ruin_npcs.lua), stashes e energético. O inventário (TAB), os
-- atalhos 1–5 e as malas no chão são do ox_inventory, ligado aqui ao entrar e desligado ao sair (exports setActive).
-- Squads, mercado, crew e perfil no painel J (ping no Z, nomes e barras de vida por cima, blips e HUD) e o chat (T), que
-- só existe aqui. Dentro de veículos não se dispara. O menu da staff está em client/ruin_staff.lua, o stand e a garagem
-- em client/ruin_cars.lua, as farms e o fabrico em client/ruin_work.lua e morrer no chão, revistar, reviver e carregar em client/ruin_body.lua.
-- Os avisos são sempre os nativos do GTA (feed, ajuda no canto e textos 3D); a NUI (web/src/components/Ruin.tsx) só
-- desenha os ecrãs. O servidor (server/ruin.lua) decide tudo o que vale: aqui só se mostra e se pede.
local R = Config.Ruin
Ruin.active = false

local screen           -- ecrã aberto na NUI: 'shop' | 'teleport' | 'squad' | 'chat' | 'staff' | nil
local page = 'squad'   -- aba do painel J: 'squad' | 'mercado' | 'crew' | 'perfil'
local keepInput = false -- painel J: o jogo continua a receber as teclas (anda-se com ele aberto)
local inSafe, leaving, leaveToken = false, false, 0
local dead = false
local falseDeadAt = nil -- desde quando está marcado como morto com o ped vivo (ver slowLoop)
local diedAt, diedSent = 0, 0 -- quando morri e quando avisei o servidor (o aviso repete-se até renascer)
local busy = false
local streak = 0          -- mortes seguidas sem morrer (conta o servidor)
local statSig            -- o que o HUD mostra agora
local npcOverrides = {}  -- [zona] = { [papel] = { x, y, z, h } } posições mudadas pela staff (/ruina npc)
local zoneNpcs = {}      -- [zona] = { { role, label, ped, x, y, z } }
local stashProps, zoneBlips = {}, {}
local squad = {}         -- membros da squad na Ruína (vazio = sozinho)
local tags, squadBlips = {}, {}
local hudSig
local near = { labels = {} }

-- Teclas que não chegam ao jogo com o painel J aberto.
local PANEL_CONTROLS = { 1, 2, 3, 4, 5, 6, 18, 24, 25, 26, 29, 36, 38, 46, 47, 51, 58, 69, 73, 79, 80, 85, 92, 106,
    122, 135, 140, 141, 142, 143, 144, 156, 176, 177, 199, 200, 202, 223, 229, 237, 245, 257, 263, 264, 303, 322, 329, 346 }
-- As teclas 1–9 e a roda das armas do GTA (TAB): quem escolhe a arma são os atalhos 1–5 do inventário.
local WEAPON_CONTROLS = { 37, 157, 158, 159, 160, 161, 162, 163, 164, 165 }
local SCROLL_CONTROLS = { 14, 15, 16, 17 }
-- Dentro de um veículo: apontar e disparar (drive-by), as armas do veículo (mísseis, metralhadoras), trocar de arma
-- do veículo e os socos de mota. Na Ruína não se dispara de dentro de veículos.
local VEHICLE_FIRE_CONTROLS = { 68, 69, 70, 91, 92, 99, 100, 114, 115, 116, 331, 345, 346, 347 }
local PING_CONTROL = 20   -- Z (INPUT_MULTIPLAYER_INFO): ping da squad, fixo na Ruína
local CHAT_CONTROL = 245  -- T do chat do FiveM (o chat da Ruína é o nosso, na tecla ruina_chat)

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

--- Ajuda no canto: mostra ~INPUT_PICKUP~ com a tecla do jogador.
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

--- Liga ou desliga o inventário (o ox_inventory só funciona dentro da Ruína; desligado, tira a arma da mão).
local function setInventory(on)
    if GetResourceState('ox_inventory') == 'started' then exports.ox_inventory:setActive(on) end
end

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
    Ruin.IslandTick(pos) -- se for para Cayo Perico, a ilha tem de já existir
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

--- Ao entrar e ao renascer: vida cheia, sem colete, sem ragdoll e sem dano de colisões.
local function setupPed(ped)
    SetEntityVisible(ped, true, false)
    SetEntityHealth(ped, 200)
    SetPedArmour(ped, 0) -- o colete compra-se
    SetPedRagdollOnCollision(ped, true)
    SetPedCanRagdoll(ped, false)
    SetEntityProofs(ped, false, false, false, true, false, false, false, false)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedSuffersCriticalHits(ped, true)
    ClearPedBloodDamage(ped)
end

-- ------------------------------------------------------------------ ecrãs da NUI

--- Abre um ecrã da NUI. keep: o jogo continua a receber as teclas (painel J: anda-se com ele aberto). cursor = false: sem rato (o chat só precisa do teclado).
local function openScreen(name, keep, cursor)
    screen, keepInput = name, keep
    SetNuiFocus(true, cursor ~= false)
    SetNuiFocusKeepInput(keep)
end

local function closeScreen()
    if not screen then return end
    screen, keepInput = nil, false
    SetNuiFocus(false, false)
    SetNuiFocusKeepInput(false)
    PVP.SendUI('ruin:close')
end

-- Para o menu da staff (client/ruin_staff.lua).
Ruin.OpenScreen, Ruin.CloseScreen, Ruin.MoveTo = openScreen, closeScreen, moveTo
--- Ecrã aberto: um dos nossos ou o inventário do ox ('inventory').
function Ruin.Screen() return screen or (LocalPlayer.state.invOpen and 'inventory') or nil end
function Ruin.IsDead() return dead end

--- Dados de uma aba do painel J (mercado, crew ou perfil): vêm do servidor sempre que se abre a aba.
local function sendPage(p, res)
    if type(res) ~= 'table' or not res.ok or not Ruin.active then return end
    if p == 'mercado' then
        PVP.SendUI('ruin:market', { items = res.items })
        PVP.SendUI('ruin:myOffers', { items = res.mine, sellable = res.sellable })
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
    if screen == 'squad' then sendPage(p, res) end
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
-- (norte → sul): o mapa fica deitado com o norte à esquerda.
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
    page = type(data) == 'table' and data.page or 'squad'
    if screen == 'squad' then loadPage(page) end
end)

-- Lojas dos NPCs ARMAS e CARROS.
RegisterNUICallback('ruin:shop:buy', function(data, cb)
    cb({})
    call('pvp:ruin:shop:buy', data)
end)
-- Teleporte (NPC TELEPORTAR): só entre safe zones.
RegisterNUICallback('ruin:teleport:go', function(data, cb)
    cb({})
    local res = call('pvp:ruin:teleport', data)
    if not res or not Ruin.active then return end
    closeScreen()
    moveTo(res.pos)
end)

-- Mercado (aba MERCADO do painel J): só se compra e anuncia dentro de uma safe zone.
local function needSafe()
    if inSafe then return true end
    feed('Não estás em uma safe zone', 'error')
    return false
end
RegisterNUICallback('ruin:market:select', function(data, cb)
    cb({})
    local res = call('pvp:ruin:market:offers', data)
    if res and screen == 'squad' then PVP.SendUI('ruin:offers', { item = res.item, items = res.items }) end
end)
for _, action in ipairs({ 'buy', 'publish', 'claim', 'delete' }) do
    RegisterNUICallback('ruin:market:' .. action, function(data, cb)
        cb({})
        if needSafe() then call('pvp:ruin:market:' .. action, data) end
    end)
end
RegisterNetEvent('pvp:ruin:market:changed', function()
    if Ruin.active and screen == 'squad' and page == 'mercado' then loadPage('mercado') end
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

-- Crew (aba Crew do painel J): criar, convidar, aceitar, sair, expulsar, mudar cargos e passar a liderança. As crews
-- ficam gravadas no servidor e não mexem no dano nem nos blips (isso é das squads).
local function refreshCrew()
    if screen == 'squad' and page == 'crew' then loadPage('crew') end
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

-- ------------------------------------------------------------------ mapa, NPCs e stashes

local function createZoneBlips()
    for _, z in ipairs(R.SafeZones) do
        if not z.interior then
            local area = AddBlipForRadius(z.x, z.y, z.z, R.SafeRadius)
            SetBlipSprite(area, 9)
            SetBlipAlpha(area, 99)
            SetBlipColour(area, 2)
            local blip = AddBlipForCoord(z.x, z.y, z.z)
            SetBlipSprite(blip, 473)
            SetBlipScale(blip, 0.8)
            SetBlipColour(blip, 2)
            SetBlipAsShortRange(blip, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName('Safe zone ' .. z.label)
            EndTextCommandSetBlipName(blip)
            zoneBlips[#zoneBlips + 1] = area
            zoneBlips[#zoneBlips + 1] = blip
        end
    end
end

local function removeZoneBlips()
    for _, b in ipairs(zoneBlips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    zoneBlips = {}
end

--- Um NPC parado e invencível, só neste client. (x, y, z) = o chão. nil se não deu.
function Ruin.SpawnNpc(model, x, y, z, h)
    local hash = loadModel(model)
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
    return ped
end

local function createNpc(zoneId, def)
    local x, y, z, h = Ruin.NpcSpot(zoneId, def.role, npcOverrides[zoneId] and npcOverrides[zoneId][def.role])
    local ped = x and Ruin.SpawnNpc(def.model, x, y, z, h)
    if not ped then return nil end
    return { role = def.role, label = tr(def.label), ped = ped, x = x, y = y, z = z, h = h + 0.0 }
end

local function deleteNpc(n)
    if n and n.ped and DoesEntityExist(n.ped) then DeleteEntity(n.ped) end
end

local function spawnZoneNpcs(zone)
    local list = {}
    zoneNpcs[zone.id] = list
    for _, def in ipairs(R.Npcs) do
        local n = createNpc(zone.id, def)
        if zoneNpcs[zone.id] ~= list then deleteNpc(n) return end -- apagados entretanto
        if n then list[#list + 1] = n end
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
    for _, zone in ipairs(R.SafeZones) do
        local dx, dy, dz = pos.x - zone.x, pos.y - zone.y, pos.z - zone.z
        local d2 = dx * dx + dy * dy + dz * dz
        if d2 < 150.0 * 150.0 then
            if not zoneNpcs[zone.id] then spawnZoneNpcs(zone) end
        elseif d2 > 250.0 * 250.0 and zoneNpcs[zone.id] then
            removeZoneNpcs(zone.id)
        end
    end
end

local function createStashes()
    for _, s in ipairs(R.StashBoxes) do
        local hash = loadModel(s.model)
        local obj = hash and CreateObjectNoOffset(hash, s.x, s.y, s.z - 1.0, false, false, false) or 0
        if hash then SetModelAsNoLongerNeeded(hash) end
        if obj ~= 0 then
            SetEntityAsMissionEntity(obj, true, true)
            SetEntityHeading(obj, s.h + 0.0)
            PlaceObjectOnGroundProperly(obj)
            FreezeEntityPosition(obj, true)
            stashProps[#stashProps + 1] = obj
        end
    end
end

local function removeStashes()
    for _, obj in ipairs(stashProps) do if DoesEntityExist(obj) then DeleteEntity(obj) end end
    stashProps = {}
end

-- ------------------------------------------------------------------ safe zones

local function zoneTick(ped, pos)
    if Ruin.carsBusy then
        SetEntityInvincible(ped, true)
        return
    end
    local zone = Ruin.SafeZoneAt(pos.x, pos.y, pos.z)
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
        -- Ao sair: 5 s invencível e meio transparente.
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

-- ------------------------------------------------------------------ NPCs: o que cada um faz

local function npcAction(role, npc)
    if busy or Ruin.carsBusy then return end
    busy = true
    CreateThread(function()
        if role == 'loja' or role == 'vip' then openShop(role)
        elseif role == 'banco' then Ruin.OpenBank()
        elseif role == 'mercado' then Ruin.OpenPanel('mercado')
        elseif role == 'crew' then Ruin.OpenPanel('crew')
        elseif role == 'geral' then Ruin.OpenGeneral(npc, function() openShop('loja') end)
        elseif role == 'stand' then Ruin.OpenStand(npc)
        elseif role == 'teleportar' then openTeleport()
        elseif role == 'lobby' then Ruin.Leave() end
        busy = false
    end)
end

RegisterNetEvent('pvp:ruin:npcs', function(t)
    if not Ruin.active or type(t) ~= 'table' then return end
    npcOverrides = t
    removeZoneNpcs()
end)

--- O que está perto (calculado 4x por segundo; desenha-se em todos os frames).
local function nearTick(pos)
    local labels, npcRole, npcDist, stash, stashDist = {}, nil, 2.2, nil, 3.0
    local npcObj
    local function scan(n)
        if not n then return end
        local d = #(pos - vector3(n.x, n.y, n.z + 1.0))
        if d <= 15.0 then
            labels[#labels + 1] = { x = n.x, y = n.y, z = n.z + 2.2, text = tr(n.label) }
            if d <= npcDist then npcRole, npcDist, npcObj = n.role, d, n end
        end
    end
    for _, list in pairs(zoneNpcs) do
        for _, n in ipairs(list) do scan(n) end
    end
    for _, s in ipairs(R.StashBoxes) do
        local v = vector3(s.x, s.y, s.z)
        local d = #(pos - v)
        if d <= 15.0 then
            labels[#labels + 1] = { x = s.x, y = s.y, z = s.z + 1.2, text = 'STASH' }
            if d <= stashDist then stash, stashDist = v, d end
        end
    end
    near = { labels = labels, npc = npcRole, npcObj = npcObj, stash = stash, work = Ruin.WorkNear(pos, labels), solo = Ruin.DomsNear(pos, labels),
        rental = Ruin.RentalNear(pos, labels), broken = Ruin.RepairNear(pos) }
end

-- ------------------------------------------------------------------ energético

local energy = 0 -- muda a cada energético e ao sair: só o último repõe a velocidade

-- O ox avisa quando um item acabou de ser usado (a ligadura, o kit e o colete já fizeram efeito lá).
AddEventHandler('ox_inventory:usedItem', function(name)
    if name ~= 'energetico' or not Ruin.active then return end
    energy = energy + 1
    local mine = energy
    SetRunSprintMultiplierForPlayer(PlayerId(), R.EnergySpeed)
    feed('Bebeste um energético', 'success')
    SetTimeout(R.EnergySeconds * 1000, function()
        if energy ~= mine then return end
        SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
        feed('O efeito do energético terminou')
    end)
end)

local function stopEnergy()
    energy = energy + 1
    SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
end

-- ------------------------------------------------------------------ squads (painel J, ping Z, nomes, blips e HUD)

--- Painel da squad (J): os membros com a vida e o colete, os convites, convidar pelo ID ou da lista de quem está na
--- Ruína, sair, e para o líder expulsar e passar a líder.
local function openSquad(tab)
    if Ruin.Screen() or dead then return end
    local res = lib.callback.await('pvp:ruin:squad:info', false)
    local info = type(res) == 'table' and res.ok and res.squad
    if not info or not Ruin.active or Ruin.Screen() or dead then return end
    page = tab or 'squad'
    PVP.SendUI('ruin:squadInfo', info)
    PVP.SendUI('ruin:squadOpen', { page = page })
    openScreen('squad', true)
    if page ~= 'squad' then loadPage(page) end
end
Ruin.OpenPanel = openSquad -- os NPCs MARKETPLACE e CREW abrem o painel já na aba deles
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

local function onDeath(attacker, weaponHash)
    if dead then return end
    if Ruin.CloseCars then Ruin.CloseCars() end
    dead, streak = true, 0
    diedAt, diedSent = GetGameTimer(), GetGameTimer()
    TriggerServerEvent('pvp:ruin:died') -- o servidor confirma pela vida do ped e manda renascer
    PVP.SendUI('ruin:progress', false)
    closeScreen()
end

AddEventHandler('gameEventTriggered', function(name, args)
    if not Ruin.active or name ~= 'CEventNetworkEntityDamage' or type(args) ~= 'table' then return end
    local victim, attacker = args[1], args[2]
    local me = PlayerPedId()
    if victim ~= me then return end
    if args[6] == 1 or isDead(me) then onDeath(attacker, math.tointeger(tonumber(args[7])) or 0) end
end)

RegisterNetEvent('pvp:ruin:respawn', function(spawn)
    if not Ruin.active or type(spawn) ~= 'table' then return end
    Ruin.GetUp()
    local ped
    if spawn.here then -- reviveram-no: levanta-se onde está
        ped = isDead(PlayerPedId()) and resurrect(spawn) or PlayerPedId()
        ClearPedTasksImmediately(ped)
        TriggerEvent('esx:onPlayerSpawn')
    else
        ped = moveTo(spawn, true)
    end
    setupPed(ped)
    RemoveAllPedWeapons(ped, true)
    setInventory(true)
    dead = false
end)

-- Matou um jogador: vida cheia e o som de kill das definições.
RegisterNetEvent('pvp:ruin:killReward', function(count)
    if not Ruin.active or dead then return end
    streak = tonumber(count) or 0
    local ped = PlayerPedId()
    SetEntityHealth(ped, 200)
    if PVP.Setting and PVP.PlayKillSound and PVP.Setting('killSound') then PVP.PlayKillSound(PVP.Setting('killSoundId')) end
end)

-- ------------------------------------------------------------------ chat (só na Ruína)

-- T abre o chat da Ruína: as mensagens vão para todos os jogadores da Ruína (o servidor reenvia). Começar por / corre
-- um comando, como no chat do FiveM. No lobby, no veto e nas partidas não há chat.
RegisterCommand('ruina_chat', function()
    if not Ruin.active or Ruin.Screen() or IsPauseMenuActive() then return end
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

RegisterNetEvent('pvp:ruin:notify', function(text, kind)
    if Ruin.active then feed(text, kind) end
end)

-- ------------------------------------------------------------------ HUD e dano das armas

--- A vida, o colete e as mortes seguidas, por baixo ao centro. Só manda quando muda.
local function statTick(ped)
    local hp = dead and 0 or math.max(0, math.min(100, GetEntityHealth(ped) - 100))
    local armour = math.min(100, GetPedArmour(ped))
    local sig = hp .. ':' .. armour .. ':' .. streak
    if sig == statSig then return end
    statSig = sig
    PVP.SendUI('ruin:stats', { health = hp, armour = armour, streak = streak })
end

local function setDamage(on)
    for name, v in pairs(R.WeaponDamage) do SetWeaponDamageModifier(GetHashKey(name), on and v or 1.0) end
end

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
            for _, c in ipairs(PANEL_CONTROLS) do DisableControlAction(0, c, true) end
        end
        if not dead and not Ruin.Screen() then
            if IsDisabledControlJustPressed(0, PING_CONTROL) and not IsPauseMenuActive() then ping() end
            for _, l in ipairs(near.labels) do text3d(l.x, l.y, l.z, l.text, 2.25) end
            if near.npc and not Ruin.carsBusy then
                help('Pressione ~INPUT_PICKUP~ para interagir')
                if IsControlJustReleased(0, 38) then npcAction(near.npc, near.npcObj) end
            elseif near.stash then
                help('Pressione ~INPUT_PICKUP~ para interagir')
                if IsControlJustPressed(0, 38) and not busy then
                    busy = true
                    CreateThread(function() Ruin.OpenStashes(); busy = false end)
                end
            elseif near.work and not Ruin.IsWorking() and not Ruin.BodyNear() then
                help('Pressione ~INPUT_PICKUP~ para interagir')
                if IsControlJustReleased(0, 38) and not busy then
                    busy = true
                    local place = near.work
                    CreateThread(function() Ruin.WorkAction(place); busy = false end)
                end
            elseif near.solo and not Ruin.BodyNear() then
                help('Pressione ~INPUT_PICKUP~ para dominar')
                if IsControlJustReleased(0, 38) and not busy then
                    busy = true
                    local index = near.solo
                    CreateThread(function() Ruin.StartSolo(index); busy = false end)
                end
            elseif near.rental and not Ruin.carsBusy and not Ruin.BodyNear() then
                help('Pressione ~INPUT_PICKUP~ para interagir')
                if IsControlJustReleased(0, 38) and not busy then
                    busy = true
                    local garage = near.rental
                    CreateThread(function() Ruin.OpenGarage(garage); busy = false end)
                end
            elseif near.broken and not Ruin.IsWorking() and not Ruin.BodyNear() then
                help('Pressione ~INPUT_DETONATE~ para reparar o veículo')
                if IsControlJustReleased(0, 47) then
                    local veh = near.broken
                    CreateThread(function() Ruin.Repair(veh) end)
                end
            end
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
        -- marcado como morto para sempre (sem interações). Vivo há 3 s = não morreu.
        if dead and not Ruin.IsDown() and not isDead(ped) and GetEntityHealth(ped) > 100 then
            falseDeadAt = falseDeadAt or GetGameTimer()
            if GetGameTimer() - falseDeadAt > 3000 then
                dead, falseDeadAt = false, nil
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
            -- Stamina cheia.
            RestorePlayerStamina(PlayerId(), 1.0)
        end
        if not dead then Ruin.IslandTick(pos) end
        npcTick(pos)
        Ruin.WorkTick(pos)
        Ruin.VehiclesTick(pos)
        nearTick(pos)
        squadTick(pos)
        statTick(ped)
        Ruin.ZonesTick(ped)
        Wait(250)
    end
end

-- ------------------------------------------------------------------ entrar / sair

local function start(res)
    PVP.CloseLobby()
    Ruin.active = true
    screen, page, keepInput = nil, 'squad', false
    inSafe, leaving, dead, busy = false, false, false, false
    leaveToken = leaveToken + 1
    squad, near, hudSig = {}, { labels = {} }, nil
    npcOverrides = type(res.npcs) == 'table' and res.npcs or {}
    -- Menu da staff (F9, client/ruin_staff.lua); o servidor confirma cada ação. Aceita 1: é o que o IsPlayerAceAllowed
    -- devolve (natives BOOL dão 1 ou false), caso um servidor antigo o mande assim.
    Ruin.staff = res.staff == true or res.staff == 1
    PVP.SendUI('ruin:start', { links = type(res.links) == 'table' and res.links or {}, staff = Ruin.staff })
    Ruin.LoadInterior()
    local ped = moveTo(res.spawn, isDead(PlayerPedId()))
    setupPed(ped)
    RemoveAllPedWeapons(ped, true)
    setInventory(true)
    SetPlayerCanDoDriveBy(PlayerId(), false) -- sem disparar de dentro de veículos
    DisplayRadar(true)
    createZoneBlips()
    createStashes()
    Ruin.WorkStart()
    Ruin.VehiclesStart()
    Ruin.ZonesStart()
    Ruin.DomsStart()
    streak, statSig = 0, nil
    setDamage(true)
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
    stopEnergy()
    setDamage(false)
    Ruin.GetUp()
    Ruin.active = false
    if Ruin.StaffStop then Ruin.StaffStop() end -- noclip e espectar da staff (client/ruin_staff.lua)
    if Ruin.CloseCars then Ruin.CloseCars() end -- stand e test drive (client/ruin_cars.lua)
    closeScreen()
    setInventory(false)
    Ruin.CrewStop()
    removeZoneNpcs()
    removeStashes()
    Ruin.WorkStop()
    Ruin.VehiclesStop()
    Ruin.ZonesStop()
    Ruin.DomsStop()
    removeZoneBlips()
    clearSquad()
    Ping.Clear()
    inSafe, leaving, dead = false, false, false
    leaveToken = leaveToken + 1
    squad = {}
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
    Ruin.UnloadMap()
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
    Ruin.UnloadMap()
    removeZoneNpcs()
    removeStashes()
    Ruin.WorkStop()
    Ruin.VehiclesStop()
    Ruin.ZonesStop()
    Ruin.DomsStop()
    removeZoneBlips()
    clearSquad()
    Ping.Clear()
    local ped = PlayerPedId()
    SetEntityInvincible(ped, false)
    ResetEntityAlpha(ped)
    SetPlayerCanDoDriveBy(PlayerId(), true)
end)
