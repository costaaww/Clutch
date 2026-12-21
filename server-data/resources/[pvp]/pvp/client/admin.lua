-- Aba Admin (client): só reencaminha para o servidor, que verifica a permissão em cada ação.
for _, name in ipairs({ 'get', 'kick', 'ban', 'unban', 'endMatch', 'spectate', 'closeReport', 'clip', 'store', 'warn', 'restart' }) do
    PVP.Forward('admin:' .. name, 'pvp:admin:' .. name)
end

local roaming = false -- saiu do lobby pela aba Admin (o noclip fora do lobby, no fim deste ficheiro, só funciona assim)

-- Sair do lobby: o servidor confirma (admin e disponível) e o lobby fecha. Voltar: /lobby.
RegisterNUICallback('admin:leaveLobby', function(_, cb)
    local res = PVP.Localize(lib.callback.await('pvp:admin:leaveLobby', false))
    cb(res)
    if res.ok then
        PVP.CloseLobby()
        roaming = true
    end
end)

-- Aviso da staff a todos (/aviso ou aba Admin > Aviso): faixa no topo do ecrã + som, no lobby e em jogo.
RegisterNetEvent('pvp:warning', function(text)
    if type(text) ~= 'string' or text == '' then return end
    PlaySoundFrontend(-1, 'TIMER_STOP', 'HUD_MINI_GAME_SOUNDSET', true)
    PVP.SendUI('warning', { text = text })
end)

-- Passou a admin / deixou de ser (/pvpgrupo): a NUI mostra ou esconde a aba Admin.
RegisterNetEvent('pvp:admin:changed', function(admin, staff) PVP.SendUI('lobby:admin', { admin = admin == true, staff = staff == true }) end)

local watching   -- estado da partida observada (pvp:admin:spectateState)
local target     -- server id do jogador observado
local free       -- câmara livre: { cam, x, y, z, heading, pitch } (F alterna; anda pelo mapa)
local showKeys = true -- H esconde/mostra as teclas (para a live ficar limpa)

local function alivePlayers()
    local list = {}
    for _, side in ipairs({ 'attackers', 'defenders' }) do
        for _, p in ipairs(watching and watching.teams[side] or {}) do
            if p.alive and not p.left then list[#list + 1] = p end
        end
    end
    return list
end

local function sendOverlay()
    local name, side
    if not free then
        for _, s in ipairs({ 'attackers', 'defenders' }) do
            for _, p in ipairs(watching and watching.teams[s] or {}) do
                if p.id == target and p.alive and not p.left then name, side = p.name, s end
            end
        end
    end
    PVP.SendUI('admin:spectate', { state = watching, target = name, targetSide = side or false, free = free ~= nil, keys = showKeys })
end

--- Passa ao jogador vivo seguinte (dir = 1) ou anterior (dir = -1).
local function cycle(dir)
    local list = alivePlayers()
    if #list == 0 then target = nil return sendOverlay() end
    local index = 0
    for i, p in ipairs(list) do
        if p.id == target then index = i end
    end
    target = list[index == 0 and 1 or (index - 1 + dir) % #list + 1].id
    sendOverlay()
end

-- Câmara própria à volta do observado: o rato roda (órbita), a roda do rato aproxima/afasta.
local orbit = { cam = nil, yaw = 0.0, pitch = -12.0, dist = 4.5 }

local function orbitCamera(tped)
    if not orbit.cam then
        orbit.cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
        orbit.yaw = GetEntityHeading(tped)
        RenderScriptCams(true, true, 300, true, false)
    end
    orbit.yaw = orbit.yaw - GetDisabledControlNormal(0, 1) * 8.0                       -- rato X
    orbit.pitch = math.max(-70.0, math.min(40.0, orbit.pitch - GetDisabledControlNormal(0, 2) * 6.0)) -- rato Y
    if IsDisabledControlJustPressed(0, 241) then orbit.dist = math.max(1.5, orbit.dist - 0.6) end  -- roda para cima
    if IsDisabledControlJustPressed(0, 242) then orbit.dist = math.min(14.0, orbit.dist + 0.6) end -- roda para baixo
    local c = GetEntityCoords(tped) + vec3(0.0, 0.0, 0.6)
    local y, p = math.rad(orbit.yaw), math.rad(orbit.pitch)
    local x = c.x + math.sin(y) * math.cos(p) * orbit.dist
    local yy = c.y - math.cos(y) * math.cos(p) * orbit.dist
    local z = c.z - math.sin(p) * orbit.dist
    SetCamCoord(orbit.cam, x + 0.0, yy + 0.0, z + 0.0)
    PointCamAtCoord(orbit.cam, c.x + 0.0, c.y + 0.0, c.z + 0.0)
end

local function stopOrbit()
    if not orbit.cam then return end
    RenderScriptCams(false, true, 300, true, false)
    DestroyCam(orbit.cam, false)
    orbit.cam = nil
end

-- ------------------------------------------------------------------ câmara livre (anda pelo mapa)
-- WASD anda, rato olha, Espaço sobe, Ctrl desce, Shift mais rápido, Alt mais devagar. Atravessa paredes.
local FREE_SPEED = 0.25 -- metros por frame

local function startFree()
    local x, y, z, heading, pitch
    if orbit.cam then
        local c, r = GetCamCoord(orbit.cam), GetCamRot(orbit.cam, 2)
        x, y, z, heading, pitch = c.x, c.y, c.z, r.z, r.x
    else
        local c = GetGameplayCamCoord()
        x, y, z, heading, pitch = c.x, c.y, c.z + 2.0, GetGameplayCamRot(2).z, -15.0
    end
    stopOrbit()
    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(cam, x + 0.0, y + 0.0, z + 0.0)
    SetCamRot(cam, pitch + 0.0, 0.0, heading + 0.0, 2)
    SetCamFov(cam, 60.0)
    RenderScriptCams(true, true, 300, true, false)
    free = { cam = cam, x = x, y = y, z = z, heading = heading, pitch = pitch }
    sendOverlay()
end

local function stopFree()
    if not free then return end
    RenderScriptCams(false, true, 300, true, false)
    DestroyCam(free.cam, false)
    ClearFocus()
    free = nil
end

local function freeStep()
    free.heading = free.heading - GetDisabledControlNormal(0, 1) * 8.0
    free.pitch = math.max(-85.0, math.min(85.0, free.pitch - GetDisabledControlNormal(0, 2) * 6.0))
    local speed = FREE_SPEED
    if IsDisabledControlPressed(0, 21) then speed = speed * 4.0 end  -- Shift
    if IsDisabledControlPressed(0, 19) then speed = speed * 0.25 end -- Alt
    local h, p = math.rad(free.heading), math.rad(free.pitch)
    local fx, fy, fz = -math.sin(h) * math.cos(p), math.cos(h) * math.cos(p), math.sin(p) -- para a frente (com a inclinação)
    local rx, ry = math.cos(h), math.sin(h)                                               -- para a direita
    local mx, my, mz = 0.0, 0.0, 0.0
    if IsDisabledControlPressed(0, 32) then mx, my, mz = mx + fx, my + fy, mz + fz end -- W
    if IsDisabledControlPressed(0, 33) then mx, my, mz = mx - fx, my - fy, mz - fz end -- S
    if IsDisabledControlPressed(0, 35) then mx, my = mx + rx, my + ry end              -- D
    if IsDisabledControlPressed(0, 34) then mx, my = mx - rx, my - ry end              -- A
    if IsDisabledControlPressed(0, 22) then mz = mz + 1.0 end                          -- Espaço
    if IsDisabledControlPressed(0, 36) then mz = mz - 1.0 end                          -- Ctrl
    free.x, free.y, free.z = free.x + mx * speed, free.y + my * speed, free.z + mz * speed
    SetCamCoord(free.cam, free.x + 0.0, free.y + 0.0, free.z + 0.0)
    SetCamRot(free.cam, free.pitch + 0.0, 0.0, free.heading + 0.0, 2)
    SetFocusPosAndVel(free.x + 0.0, free.y + 0.0, free.z + 0.0, 0.0, 0.0, 0.0) -- o mapa carrega à volta da câmara
end

-- Sem NetworkSetInSpectatorMode: a câmara é sempre a nossa (órbita ou livre) e o PED escondido vai com o observado
-- para o OneSync continuar a enviar os jogadores. O modo espectador nativo preso a um PED remoto fazia o GTA crashar
-- (ecrã preto e fecho do jogo, 21/12) quando esse PED desaparecia do cliente: a cada ronda o servidor refaz as cópias
-- dos jogadores (resync: saem do bucket 300 ms), ao trocar de lado/morrer, ou quando a partida acaba.
local lastSwitch = 0 -- GetGameTimer() da última troca de jogador (Q/E)

local function spectateLoop()
    local ped = PlayerPedId()
    local lastHud
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end -- nunca fica preso no preto
    while watching do
        ped = PlayerPedId()
        SetEntityVisible(ped, false, false)
        SetEntityCollision(ped, false, false)
        FreezeEntityPosition(ped, true)
        SetEntityInvincible(ped, true)
        RemoveAllPedWeapons(ped, true) -- quem assiste nunca tem armas

        local player = (not free and target) and GetPlayerFromServerId(target) or -1
        local tped = player ~= -1 and GetPlayerPed(player) or 0
        if free then
            -- Câmara livre: o PED escondido vai com a câmara (por baixo dela) para o OneSync enviar quem está perto.
            SetEntityCoordsNoOffset(ped, free.x + 0.0, free.y + 0.0, free.z - 8.0, false, false, false)
        elseif tped ~= 0 and DoesEntityExist(tped) then
            -- O próprio PED acompanha o observado (escondido por baixo dele) para o OneSync continuar a enviá-lo,
            -- e o mapa carrega à volta dele (foco no ponto, não na entidade: um foco numa entidade que desaparece crasha).
            local c = GetEntityCoords(tped)
            SetEntityCoordsNoOffset(ped, c.x + 0.0, c.y + 0.0, c.z - 8.0, false, false, false)
            SetFocusPosAndVel(c.x + 0.0, c.y + 0.0, c.z + 0.0, 0.0, 0.0, 0.0)
        elseif target and not free then
            -- Q/E para alguém longe: o PED dele ainda não chegou a este cliente. Vai para a posição que o servidor diz
            -- (o OneSync passa a enviá-lo); nenhuma native recebe a entidade até ela existir.
            local c = lib.callback.await('pvp:admin:spectateCoords', false, target)
            if c and watching then
                SetEntityCoordsNoOffset(ped, c.x + 0.0, c.y + 0.0, c.z - 8.0, false, false, false)
                SetFocusPosAndVel(c.x + 0.0, c.y + 0.0, c.z + 0.0, 0.0, 0.0, 0.0)
            end
        end

        -- HUD do observado (vida, colete, munição, arma na mão): só vai para a NUI quando muda.
        if target and not free then
            local v, pub = Game.RemoteHud(target)
            local weapon = pub.slot == 'knife' and 'knife' or pub.slot and pub[pub.slot] or nil
            local hud = { hp = v.hp, armour = v.armour, clip = v.clip, reserve = v.reserve, weapon = weapon }
            local key = json.encode(hud)
            if key ~= lastHud then
                lastHud = key
                PVP.SendUI('admin:spectateHud', hud)
            end
        elseif lastHud then
            lastHud = nil
            PVP.SendUI('admin:spectateHud', false)
        end

        for _ = 1, 25 do -- ~0,5 s a ler teclas antes de reposicionar
            -- Tudo desligado (cliques do rato, Q de cobertura e E incluídos): aqui as teclas só fazem o que está abaixo.
            -- Sem push-to-talk: quem assiste nunca fala na partida.
            DisableAllControlActions(0)
            if free then
                freeStep()
            elseif tped ~= 0 and DoesEntityExist(tped) then
                orbitCamera(tped) -- se o PED desaparecer a meio (resync), a câmara fica parada até ao próximo ciclo
            end
            local goNext = IsDisabledControlJustPressed(0, 175) or IsDisabledControlJustPressed(0, 38)  -- seta direita / E
            local prev = IsDisabledControlJustPressed(0, 174) or IsDisabledControlJustPressed(0, 44)  -- seta esquerda / Q
            if (goNext or prev) and GetGameTimer() - lastSwitch >= 250 then -- no máximo uma troca a cada 250 ms
                lastSwitch = GetGameTimer()
                if free then stopFree() end -- Q / E na câmara livre: volta a seguir um jogador
                cycle(goNext and 1 or -1)
                break
            end
            if IsDisabledControlJustPressed(0, 23) then -- F: câmara livre / seguir jogador
                if free then
                    stopFree()
                    cycle(1)
                else
                    startFree()
                end
                break
            end
            if IsDisabledControlJustPressed(0, 74) then -- H: esconder/mostrar as teclas
                showKeys = not showKeys
                sendOverlay()
            end
            if IsDisabledControlJustPressed(0, 177) then -- Backspace: a única forma de sair
                stopFree()
                stopOrbit()
                ClearFocus()
                lib.callback.await('pvp:admin:stopSpectate', false)
                return
            end
            if not watching then break end
            Wait(0)
        end
    end
end

RegisterNetEvent('pvp:admin:spectate', function(data)
    if watching then return end -- já a assistir: ignora (o servidor também recusa)
    PVP.CloseLobby()
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end
    watching, target = data.state, nil
    local ped = PlayerPedId()
    RemoveAllPedWeapons(ped, true)
    SetEntityVisible(ped, false, false)
    SetEntityCollision(ped, false, false)
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    SetEntityCoordsNoOffset(ped, data.center.x + 0.0, data.center.y + 0.0, data.center.z + 30.0, false, false, false)
    SetTimeout(1500, function() if watching and not free then cycle(1) end end) -- dá tempo ao OneSync de enviar os jogadores
    sendOverlay()
    CreateThread(spectateLoop)
end)

RegisterNetEvent('pvp:admin:spectateState', function(state)
    if not watching then return end
    watching = state
    if free then return sendOverlay() end
    local still = false
    for _, p in ipairs(alivePlayers()) do
        if p.id == target then still = true end
    end
    if still then sendOverlay() else cycle(1) end
end)

RegisterNetEvent('pvp:admin:spectateEnd', function()
    if not watching then return end
    watching, target = nil, nil
    stopFree()
    stopOrbit()
    ClearFocus()
    local ped = PlayerPedId()
    NetworkSetInSpectatorMode(false, ped) -- por segurança (versões antigas ligavam-no); sem efeito se estiver desligado
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end
    SetEntityVisible(ped, true, false)
    SetEntityCollision(ped, true, true)
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
    PVP.SendUI('admin:spectate', false)
    PVP.SendUI('admin:spectateHud', false)
    PVP.OpenLobby()
end)

-- Torneio: casters e staff assistem à partida a decorrer (o servidor confirma quem pode). Também o botão na aba Torneio.
PVP.Forward('tournament:watch', 'pvp:tournament:watch')
RegisterCommand('assistir', function()
    if watching or Game.active then return end
    CreateThread(function()
        local res = PVP.Localize(lib.callback.await('pvp:tournament:watch', false))
        if not res.ok then PVP.SendUI('notify', { type = 'error', text = res.error }) end
    end)
end, false)

-- ------------------------------------------------------------------ noclip fora do lobby
-- Depois de "Sair do lobby", a staff liga e desliga o noclip com F9 (a tecla do menu da staff da Ruína: na Ruína o
-- F9 abre esse menu e isto não faz nada) ou /pvp_noclip. Mesmo movimento do noclip da Ruína (client/noclip.lua).
-- O servidor confirma que é staff e que está disponível, fora de partidas e da Ruína. Desliga-se sozinho ao voltar
-- ao lobby, entrar numa partida ou na Ruína, ao assistir uma partida ou ao morrer.
local freeNoclip = false

local function notify(kind, text) PVP.SendUI('notify', { type = kind, text = PVP.T(text) }) end

local function noclipBlocked() return Lobby.open or Game.active or Ruin.active or watching ~= nil end

--- restore: devolve o ped ao normal (visível, com colisões, pousado). Sem restore, quem tomou conta do ped
--- (lobby, Ruína, assistir) já o põe como precisa.
local function stopFreeNoclip(restore)
    if not freeNoclip then return end
    freeNoclip = false
    local ped = PlayerPedId()
    if restore then
        Noclip.Hide(ped, false)
        if not IsEntityDead(ped) then Noclip.Land(ped) end
    else
        SetEveryoneIgnorePlayer(PlayerId(), false)
        SetPlayerCanBeHassledByGangs(PlayerId(), true)
    end
end

local function freeNoclipLoop()
    while freeNoclip do
        local ped = PlayerPedId()
        if Lobby.open or Ruin.active or watching then stopFreeNoclip(false) break end
        if Game.active or IsEntityDead(ped) or IsPedFatallyInjured(ped) then stopFreeNoclip(true) break end
        Noclip.Step(ped)
        Wait(0)
    end
end

local function toggleFreeNoclip()
    if freeNoclip then
        stopFreeNoclip(true)
        return notify('info', 'Noclip desligado.')
    end
    if not roaming or noclipBlocked() then return end
    local res = PVP.Localize(lib.callback.await('pvp:admin:noclip', false, { on = true }))
    if not res.ok then return notify('error', res.error) end
    if freeNoclip or not roaming or noclipBlocked() then return end
    local ped = PlayerPedId()
    if IsEntityDead(ped) or IsPedFatallyInjured(ped) then return end
    Noclip.LeaveVehicle(ped)
    freeNoclip = true
    Noclip.Hide(ped, true)
    notify('success', 'Noclip ligado. Espaço sobe, Ctrl desce, Shift mais rápido.')
    CreateThread(freeNoclipLoop)
end

RegisterCommand('pvp_noclip', function() CreateThread(toggleFreeNoclip) end, false)
RegisterKeyMapping('pvp_noclip', 'Staff: noclip fora do lobby', 'keyboard', (Config.Ruin and Config.Ruin.StaffKey) or 'F9')

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() or not freeNoclip then return end
    Noclip.Hide(PlayerPedId(), false)
end)

-- Volta ao lobby depois de "Sair do lobby". Não faz nada a meio de uma partida ou enquanto assiste.
RegisterCommand('lobby', function()
    -- Na Ruína volta-se ao lobby só pelo NPC LOBBY de uma safe zone: uma tecla ligada ao /lobby (ex.: F2, que lá é o
    -- curar colete) não faz nada, nem aviso.
    if Ruin.active then return end
    if Game.active or watching then return end
    stopFreeNoclip(true)
    roaming = false
    PVP.OpenLobby()
end, false)
