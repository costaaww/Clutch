-- Modo Ruína (client), com a identidade do Clutch.
-- Safe zones com NPCs (os menus deles estão em client/ruin_npcs.lua), stashes e energético. O inventário (TAB), os
-- atalhos 1–5 e as malas no chão são do ox_inventory, ligado aqui ao entrar e desligado ao sair (exports setActive).
-- Os menus são os do inventário (client/ruin_ui.lua): squad (J, client/ruin_squad.lua), crew (client/ruin_crew.lua) e teleporte; as lojas e o banco são
-- ecrãs do ox_inventory, tal como o marketplace (client/ruin_market.lua). O menu radial (Z) está em client/ruin_menu.lua. Aqui estão o ping, os nomes e as barras de vida
-- por cima, os blips, o HUD e o chat (T): é o recurso chat do FiveM, que só abre aqui. Dentro de veículos não se dispara. O menu da staff está em client/ruin_staff.lua, o stand e a garagem
-- em client/ruin_cars.lua, as farms e o fabrico em client/ruin_work.lua e morrer no chão, revistar, reviver e carregar em client/ruin_body.lua.
-- Os avisos são as notificações do Clutch, como no lobby; do GTA só a ajuda no canto ("Pressione E...") e os textos 3D. A NUI
-- (web/src/components/Ruin.tsx) só desenha os ecrãs. O servidor (server/ruin.lua) decide tudo o que vale: aqui só se mostra e se pede.
local R = Config.Ruin
Ruin.active = false

local screen           -- ecrã aberto na NUI: 'staff' | nil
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

-- As teclas 1–9 e a roda das armas do GTA (TAB): quem escolhe a arma são os atalhos 1–5 do inventário.
local WEAPON_CONTROLS = { 37, 157, 158, 159, 160, 161, 162, 163, 164, 165 }
local MELEE_CONTROLS = { 140, 141, 142 }
local SCROLL_CONTROLS = { 14, 15, 16, 17 }
-- Dentro de um veículo: apontar e disparar (drive-by), as armas do veículo (mísseis, metralhadoras), trocar de arma
-- do veículo e os socos de mota. Na Ruína não se dispara de dentro de veículos.
local VEHICLE_FIRE_CONTROLS = { 68, 69, 70, 91, 92, 99, 100, 114, 115, 116, 331, 345, 346, 347 }
local INFO_CONTROL = 20   -- Z do GTA (INPUT_MULTIPLAYER_INFO): na Ruína o Z é o menu radial
local CHAT_CONTROL = 245  -- T do chat do FiveM

-- ------------------------------------------------------------------ avisos

--- Notificação do Clutch (a mesma do lobby e das partidas). kind: 'success', 'error' ou outro (informação).
function Ruin.Feed(text, kind)
    if type(text) ~= 'string' or text == '' then return end
    PVP.SendUI('notify', { type = (kind == 'success' or kind == 'error') and kind or 'info', text = PVP.T(text) })
end
local feed = Ruin.Feed

--- Convite para a squad (client/party.lua): na Ruína é um aviso e aceita-se no menu da squad (J).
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

--- Pede ao servidor; o erro ou a mensagem da resposta aparecem numa notificação. Devolve a resposta só se correu bem.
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
local function fadeOut()
    if IsScreenFadedOut() then return end
    if not IsScreenFadingOut() then DoScreenFadeOut(250) end
    local t = GetGameTimer() + 1500
    while not IsScreenFadedOut() and GetGameTimer() < t do Wait(0) end
end

--- onArrive: o que ainda falta carregar no destino, antes de o ecrã voltar.
local function moveTo(pos, revive, onArrive)
    fadeOut()
    Ruin.IslandTick(pos) -- se for para Cayo Perico, a ilha tem de já existir
    local ped = PlayerPedId()
    if revive or isDead(ped) then ped = resurrect(pos) end
    if IsPedInAnyVehicle(ped, true) then ClearPedTasksImmediately(ped) end
    FreezeEntityPosition(ped, true)
    SetEntityCoordsNoOffset(ped, pos.x, pos.y, pos.z, false, false, false)
    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    if onArrive then onArrive() end
    local timeout = GetGameTimer() + 4000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < timeout do Wait(0) end
    SetEntityCoordsNoOffset(ped, pos.x, pos.y, Ruin.GroundZ(pos.x, pos.y, pos.z - 1.0) + 1.0, false, false, false)
    SetEntityHeading(ped, (pos.h or 0.0) + 0.0)
    SetGameplayCamRelativeHeading(0.0) -- câmara atrás do jogador
    SetGameplayCamRelativePitch(0.0, 1.0)
    FreezeEntityPosition(ped, false)
    DoScreenFadeIn(400)
    return ped
end

--- Ao entrar e ao renascer: vida cheia, sem colete, sem ragdoll e sem dano de colisões.
local function setupPed(ped)
    SetEntityVisible(ped, true, false)
    SetEntityHealth(ped, 200)
    SetPedArmour(ped, 0) -- o colete compra-se
    SetPedCanRagdoll(ped, false)
    SetEntityProofs(ped, false, false, false, true, false, false, false, false)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedSuffersCriticalHits(ped, true)
    ClearPedBloodDamage(ped)
end

-- ------------------------------------------------------------------ ecrãs da NUI

--- Abre um ecrã da NUI, com o rato.
local function openScreen(name)
    screen = name
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(false)
end

local function closeScreen()
    if not screen then return end
    screen = nil
    SetNuiFocus(false, false)
    PVP.SendUI('ruin:close')
end

--- Fecha os menus e as perguntas (ao morrer e ao sair).
local function closeMenus()
    Ruin.HideMenu()
    lib.closeInputDialog()
    lib.closeAlertDialog()
end

-- Para o menu da staff (client/ruin_staff.lua) e os teleportes.
Ruin.OpenScreen, Ruin.CloseScreen, Ruin.MoveTo = openScreen, closeScreen, moveTo
--- Ecrã aberto: um dos nossos ou o inventário do ox ('inventory').
function Ruin.Screen() return screen or (LocalPlayer.state.invOpen and 'inventory') or nil end
function Ruin.IsDead() return dead end
function Ruin.IsProtected() return inSafe end -- numa safe zone ou nos segundos de invencibilidade à saída

--- Loja do NPC, no ox_inventory (server/ruin_shop.lua confirma e cobra).
local function openShop(shopType)
    if Ruin.Screen() or dead then return end
    exports.ox_inventory:openInventory('shop', { type = shopType })
end

--- NPC TELEPORTAR: uma linha por safe zone; escolher uma leva logo para lá.
local function openTeleport()
    if Ruin.Screen() or dead then return end
    local options = {}
    for _, z in ipairs(R.SafeZones) do
        options[#options + 1] = { title = z.label, onSelect = function()
            CreateThread(function()
                local res = call('pvp:ruin:teleport', { id = z.id })
                if res and Ruin.active and not dead then moveTo(res.pos) end
            end)
        end }
    end
    Ruin.RegisterMenu({ id = 'ruin_teleport', title = tr('Teleporte'), options = options })
    Ruin.ShowMenu('ruin_teleport')
end

RegisterNUICallback('ruin:close', function(_, cb)
    cb({})
    closeScreen()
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
            AddTextComponentSubstringPlayerName('Safe zone') -- todas iguais: uma só linha na legenda do mapa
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

--- Altura verdadeira do chão em (x, y), se o jogo a souber e estiver perto de z (também é o chão); senão, z.
function Ruin.GroundZ(x, y, z)
    local found, gz = GetGroundZFor_3dCoord(x, y, z + 1.6, false)
    return found and math.abs(gz - z) <= 2.5 and gz or z
end

--- Um NPC parado e invencível, só neste client. (x, y, z) = o chão. nil se não deu.
function Ruin.SpawnNpc(model, x, y, z, h)
    local hash = loadModel(model)
    if not hash or not Ruin.active then return nil end
    z = Ruin.GroundZ(x, y, z)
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
        elseif role == 'mercado' then Ruin.OpenMarket()
        elseif role == 'crew' then Ruin.OpenCrew()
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

-- ------------------------------------------------------------------ squads (ping Z, nomes, blips e HUD)

--- Marca para onde se aponta (menu radial ou a tecla ruina_ping). Com squad vai para todos (pelo servidor); sozinho só se vê aqui.
local function ping()
    local coords, entity = Ping.AimPoint()
    if not coords then return end
    if #squad > 1 then
        TriggerServerEvent('pvp:ruin:marker', coords.x, coords.y, coords.z, Ping.NetIdOf(entity)) -- volta também para mim
    else
        CreateThread(function() Ping.Show(coords, entity, GetPlayerServerId(PlayerId()), '') end)
    end
end

function Ruin.Ping()
    if Ruin.active and not dead and not Ruin.Screen() and not IsPauseMenuActive() then ping() end
end
RegisterCommand('ruina_ping', Ruin.Ping, false)
RegisterKeyMapping('ruina_ping', 'Ruína: marcar para a squad', 'keyboard', 'B')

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
function Ruin.IsSquadmate(id)
    for _, m in ipairs(squad) do if m.id == id then return true end end
    return false
end

local function squadTick(pos)
    local hud, seen = {}, {}
    local me = GetPlayerServerId(PlayerId())
    for _, m in ipairs(#squad > 1 and squad or {}) do
        local entry = { id = m.pid, name = m.name }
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
    TriggerServerEvent('pvp:ruin:died', Ruin.TankKiller()) -- o servidor confirma pela vida do ped e manda renascer
    PVP.SendUI('ruin:progress', false)
    closeScreen()
    closeMenus()
    lib.disableRadial(true)
end

function Ruin.Died() onDeath(nil, 0) end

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
    lib.disableRadial(false)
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

-- É o recurso chat do FiveM, sem alterações. O servidor (server/ruin.lua) só manda as mensagens aos jogadores da Ruína;
-- aqui, fora da Ruína, o T não o abre, a janela não fica à vista e o que lá chegar apaga-se logo.
local chatPinned = false -- o jogador tem a janela sempre à vista (/toggleChat): volta a ficar ao entrar

local COMMANDS = {
    { 'id', 'O teu ID fixo' },
    { 'daily', 'Prémio diário' }, { 'stats', 'As tuas estatísticas' }, { 'top', 'Os melhores jogadores e crews' },
    { 'fps', 'Boost FPS', 'on/off' }, { 'copiarpreset', 'Copiar a roupa de um colega', 'id' }, { 'mortes', 'Os últimos que te mataram' },
    { 'revistar', 'Revistar quem está no chão' }, { 'reviver', 'Reviver quem está no chão' }, { 'carregar', 'Carregar quem está no chão' },
    { 'tunning', 'Tuning do veículo' }, { 'resgatar', 'Resgatar um código', 'código' }, { 'report', 'Pedir ajuda à staff', 'motivo' },
    { 'cancelar', 'Cancelar o pedido de ajuda' }, { 'lobby', 'Voltar ao lobby' },
}

local function chatStarted() return GetResourceState('chat') == 'started' end

local function chatStart()
    if not chatStarted() then return end
    TriggerEvent('chat:clear')
    if chatPinned then ExecuteCommand('toggleChat visible') end
    chatPinned = false
    for _, c in ipairs(COMMANDS) do
        TriggerEvent('chat:addSuggestion', '/' .. c[1], tr(c[2]), c[3] and { { name = tr(c[3]), help = '' } } or nil)
    end
end

for _, name in ipairs({ 'chat:addMessage', 'chatMessage', '__cfx_internal:serverPrint' }) do
    RegisterNetEvent(name, function()
        if not Ruin.active then SetTimeout(0, function() if not Ruin.active then TriggerEvent('chat:clear') end end) end
    end)
end

CreateThread(function()
    local nextCheck = 0
    while true do
        if Ruin.active or not chatStarted() then
            Wait(500)
        else
            DisableControlAction(0, CHAT_CONTROL, true)
            if GetGameTimer() >= nextCheck then
                nextCheck = GetGameTimer() + 1000
                if GetExternalKvpString('chat', 'hideState') == '1' then
                    chatPinned = true
                    ExecuteCommand('toggleChat hidden')
                end
            end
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
        -- O mesmo que as partidas fazem ao boneco (client/game.lua): sem ragdoll, sem coronhadas com uma arma de fogo na
        -- mão, capacetes que não param balas e sempre críticos.
        SetPedCanRagdoll(ped, false)
        if IsPedArmed(ped, 4) then
            for _, c in ipairs(MELEE_CONTROLS) do DisableControlAction(0, c, true) end
        end
        SetPedConfigFlag(ped, 438, true)
        SetPedSuffersCriticalHits(ped, true)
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
        -- Sem modo furtivo do GTA: o Ctrl (INPUT_DUCK) fica desligado e o client/crouch.lua lê-o para agachar.
        DisableControlAction(0, 36, true)
        if GetPedStealthMovement(ped) then SetPedStealthMovement(ped, false, 'DEFAULT_ACTION') end
        Game.HideRadarBars() -- a vida e o colete estão no HUD da NUI
        if Ruin.Screen() or IsNuiFocused() then DisableControlAction(0, CHAT_CONTROL, true) end -- a escrever noutro ecrã, o T não abre o chat
        DisableControlAction(0, INFO_CONTROL, true)
        if not dead and not Ruin.Screen() then
            for _, l in ipairs(near.labels) do text3d(l.x, l.y, l.z, l.text, 2.25) end
            if near.npc and not Ruin.carsBusy then
                local general = near.npc == 'geral' and veh == 0
                help(general and 'Pressione ~INPUT_PICKUP~ para interagir~n~Pressione ~INPUT_VEH_DUCK~ para spawnar o último carro'
                    or 'Pressione ~INPUT_PICKUP~ para interagir')
                if IsControlJustReleased(0, 38) then npcAction(near.npc, near.npcObj)
                elseif general and IsControlJustReleased(0, 73) and not busy then
                    busy = true
                    local npc = near.npcObj
                    CreateThread(function() Ruin.TakeLast(npc); busy = false end)
                end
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
                lib.disableRadial(false)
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
    fadeOut() -- fechar o lobby põe o jogador onde estava antes: só com o ecrã já preto
    PVP.CloseLobby()
    Ruin.active = true
    screen = nil
    inSafe, leaving, dead, busy = false, false, false, false
    leaveToken = leaveToken + 1
    squad, near, hudSig = {}, { labels = {} }, nil
    npcOverrides = type(res.npcs) == 'table' and res.npcs or {}
    -- Menu da staff (F9, client/ruin_staff.lua); o servidor confirma cada ação. Aceita 1: é o que o IsPlayerAceAllowed
    -- devolve (natives BOOL dão 1 ou false), caso um servidor antigo o mande assim.
    Ruin.staff = res.staff == true or res.staff == 1
    PVP.SendUI('ruin:start', { staff = Ruin.staff })
    -- O interior da MAIN só acaba de carregar com o jogador lá: primeiro vai-se para o sítio, ainda às escuras.
    local ped = moveTo(res.spawn, isDead(PlayerPedId()), Ruin.LoadInterior)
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
    Ruin.TerritoryStart()
    Ruin.RadialStart()
    chatStart()
    streak, statSig = 0, nil
    setDamage(true)
    CreateThread(frameLoop)
    CreateThread(slowLoop)
    TriggerServerEvent('pvp:ruin:ready')
end

function Ruin.Stop()
    if not Ruin.active then return end
    stopEnergy()
    setDamage(false)
    Ruin.GetUp()
    Ruin.active = false
    Ruin.RadialStop()
    TriggerEvent('chat:clear')
    if Ruin.StaffStop then Ruin.StaffStop() end -- noclip e espectar da staff (client/ruin_staff.lua)
    if Ruin.CloseCars then Ruin.CloseCars() end -- stand e test drive (client/ruin_cars.lua)
    closeScreen()
    closeMenus()
    setInventory(false)
    Ruin.CrewStop()
    removeZoneNpcs()
    removeStashes()
    Ruin.WorkStop()
    Ruin.VehiclesStop()
    Ruin.ZonesStop()
    Ruin.DomsStop()
    Ruin.TerritoryStop()
    Ruin.BountyStop()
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
    local began = GetGameTimer()
    if not Ruin.active then DoScreenFadeOut(200) end -- escurece por trás do lobby enquanto o servidor responde
    local res = PVP.Localize(lib.callback.await('pvp:ruin:enter', false))
    cb(res)
    if res.ok and not Ruin.active then
        start(res)
        print(('[pvp] ruína: entrada em %d ms'):format(GetGameTimer() - began))
    elseif not Ruin.active then
        DoScreenFadeIn(200)
    end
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
    Ruin.TerritoryStop()
    Ruin.BountyStop()
    removeZoneBlips()
    clearSquad()
    Ping.Clear()
    local ped = PlayerPedId()
    SetEntityInvincible(ped, false)
    ResetEntityAlpha(ped)
    SetPlayerCanDoDriveBy(PlayerId(), true)
end)
