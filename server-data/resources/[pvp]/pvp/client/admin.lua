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

-- ------------------------------------------------------------------ câmara de quem assiste (staff e casters)
-- Uma só câmara (CreateCam uma vez ao entrar, destruída só ao sair) para seguir um jogador (órbita) e para a câmara
-- livre (F): trocar de modo só muda a posição dela. Nada de RenderScriptCams com transição + DestroyCam a meio nem de
-- NetworkSetInSpectatorMode (o modo espectador nativo): as duas coisas crashavam o GTA (ecrã preto e o FiveM a fechar,
-- 21/12) ao entrar, ao trocar de jogador (Q/E) e ao ligar a câmara livre (F).
-- O PED de quem assiste fica escondido, congelado e sem colisão, 8 m por baixo do jogador seguido (o OneSync continua a
-- enviá-lo); na câmara livre fica onde estava. O mapa carrega à volta da câmara (SetFocusPosAndVel, sempre num ponto).
local spec = { cam = nil, yaw = 0.0, pitch = -12.0, dist = 4.5 }

local function ensureCam()
    if spec.cam and DoesCamExist(spec.cam) then return spec.cam end
    spec.cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamFov(spec.cam, 60.0)
    SetCamActive(spec.cam, true)
    RenderScriptCams(true, false, 0, true, false) -- sem transição
    return spec.cam
end

local function destroyCam()
    RenderScriptCams(false, false, 0, true, false) -- primeiro deixa de a usar, sem transição; só depois a destrói
    if spec.cam and DoesCamExist(spec.cam) then DestroyCam(spec.cam, false) end
    spec.cam = nil
    ClearFocus()
end

local function focusAt(x, y, z)
    SetFocusPosAndVel(x + 0.0, y + 0.0, z + 0.0, 0.0, 0.0, 0.0)
end

local function orbitCamera(tped)
    local cam = ensureCam()
    spec.yaw = spec.yaw - GetDisabledControlNormal(0, 1) * 8.0                       -- rato X
    spec.pitch = math.max(-70.0, math.min(40.0, spec.pitch - GetDisabledControlNormal(0, 2) * 6.0)) -- rato Y
    if IsDisabledControlJustPressed(0, 241) then spec.dist = math.max(1.5, spec.dist - 0.6) end  -- roda para cima
    if IsDisabledControlJustPressed(0, 242) then spec.dist = math.min(14.0, spec.dist + 0.6) end -- roda para baixo
    local c = GetEntityCoords(tped)
    local cx, cy, cz = Utils.SafeWorldPos(c.x, c.y, c.z + 0.6)
    if not cx then return end
    local y, p = math.rad(spec.yaw), math.rad(spec.pitch)
    local x = cx + math.sin(y) * math.cos(p) * spec.dist
    local yy = cy - math.cos(y) * math.cos(p) * spec.dist
    local z = cz - math.sin(p) * spec.dist
    x, yy, z = Utils.SafeWorldPos(x, yy, z)
    if not x then return end
    SetCamCoord(cam, x + 0.0, yy + 0.0, z + 0.0)
    PointCamAtCoord(cam, cx + 0.0, cy + 0.0, cz + 0.0)
end

-- ------------------------------------------------------------------ câmara livre (anda pelo mapa)
-- WASD anda, rato olha, Espaço sobe, Ctrl desce, Shift mais rápido, Alt mais devagar. Atravessa paredes.
local FREE_SPEED = 0.25 -- metros por frame

local function startFree()
    local cam = ensureCam()
    local c, r = GetCamCoord(cam), GetCamRot(cam, 2)
    local x, y, z = Utils.SafeWorldPos(c.x, c.y, c.z)
    if not x then -- câmara ainda sem posição: começa por cima do PED (escondido)
        local pc = GetEntityCoords(PlayerPedId())
        x, y, z = Utils.SafeWorldPos(pc.x, pc.y, pc.z + 10.0)
        x, y, z = x or 0.0, y or 0.0, z or 100.0
    end
    StopCamPointing(cam)
    free = { x = x, y = y, z = z, heading = (r.z == r.z) and r.z or 0.0, pitch = (r.x == r.x) and math.max(-85.0, math.min(85.0, r.x)) or -15.0 }
    SetCamCoord(cam, x + 0.0, y + 0.0, z + 0.0)
    SetCamRot(cam, free.pitch + 0.0, 0.0, free.heading + 0.0, 2)
    sendOverlay()
end

local function stopFree()
    free = nil -- a mesma câmara volta a seguir um jogador no ciclo seguinte
end

local function freeStep()
    local cam = ensureCam()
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
    local x, y, z = Utils.SafeWorldPos(free.x + mx * speed, free.y + my * speed, free.z + mz * speed)
    if x then free.x, free.y, free.z = x, y, z end -- NaN ou fora do mundo: fica onde estava
    if free.heading ~= free.heading then free.heading = 0.0 end
    if free.pitch ~= free.pitch then free.pitch = 0.0 end
    SetCamCoord(cam, free.x + 0.0, free.y + 0.0, free.z + 0.0)
    SetCamRot(cam, free.pitch + 0.0, 0.0, free.heading + 0.0, 2)
    focusAt(free.x, free.y, free.z) -- o mapa carrega à volta da câmara
end

local lastSwitch = 0 -- GetGameTimer() da última troca de jogador (Q/E)
local exitRequested = false -- Backspace (só o teclado: ver RegisterKeyMapping mais abaixo)

-- Sair do modo espectador: só a tecla Backspace (mapeamento próprio, muda-se nas teclas do FiveM). O control do GTA
-- usado antes (177, INPUT_CELLPHONE_CANCEL) é também o botão direito do rato e o Esc: o caster saía sem querer.
RegisterCommand('+pvp_sair_espectador', function() if watching then exitRequested = true end end, false)
RegisterCommand('-pvp_sair_espectador', function() end, false)
RegisterKeyMapping('+pvp_sair_espectador', 'Sair do modo espectador (torneio/staff)', 'keyboard', 'BACK')

-- Nomes por cima de cada jogador vivo (só para quem assiste), na cor da equipa: atacantes vermelho, defensores azul.
local NAME_COLOR = { attackers = { 255, 79, 94 }, defenders = { 79, 155, 255 } }
local function drawNames()
    if not watching or not spec.cam then return end
    local cc = GetCamCoord(spec.cam)
    for side, color in pairs(NAME_COLOR) do
        for _, p in ipairs(watching.teams and watching.teams[side] or {}) do
            if p.alive and not p.left then
                local pl = GetPlayerFromServerId(p.id)
                local tped = pl ~= -1 and GetPlayerPed(pl) or 0
                if tped ~= 0 and DoesEntityExist(tped) then
                    local c = GetEntityCoords(tped)
                    local d = #(c - cc)
                    if d < 300.0 then
                        local onScreen, sx, sy = World3dToScreen2d(c.x + 0.0, c.y + 0.0, c.z + 1.15)
                        if onScreen then
                            local scale = math.max(0.25, math.min(0.42, 0.42 - d * 0.0012))
                            SetTextFont(4)
                            SetTextScale(0.0, scale + 0.0)
                            SetTextColour(color[1], color[2], color[3], 235)
                            SetTextOutline()
                            SetTextCentre(true)
                            BeginTextCommandDisplayText('STRING')
                            AddTextComponentSubstringPlayerName((tostring(p.name or ''):gsub('~', '')))
                            EndTextCommandDisplayText(sx + 0.0, sy + 0.0)
                        end
                    end
                end
            end
        end
    end
end
local coordsPending = false -- à espera de pvp:admin:spectateCoords (nunca dois pedidos ao mesmo tempo)

--- Sai do modo espectador do lado do cliente (câmara, foco, PED, ecrã). Também é o caminho de erro.
local function leaveLocal()
    watching, target, free = nil, nil, nil
    Game.SetSpectatorStorm(nil)
    destroyCam()
    local ped = PlayerPedId()
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end
    SetEntityVisible(ped, true, false)
    SetEntityCollision(ped, true, true)
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
    PVP.SendUI('admin:spectate', false)
    PVP.SendUI('admin:spectateHud', false)
end

--- Um ciclo (~0,5 s) do modo espectador. Devolve 'exit' quando carrega em Backspace.
local function spectateStep(state)
    local ped = PlayerPedId()
    SetEntityVisible(ped, false, false)
    SetEntityCollision(ped, false, false)
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    RemoveAllPedWeapons(ped, true) -- quem assiste nunca tem armas
    ensureCam()

    local player = (not free and target) and GetPlayerFromServerId(target) or -1
    local tped = player ~= -1 and GetPlayerPed(player) or 0
    local hasTarget = tped ~= 0 and DoesEntityExist(tped)
    if not free and hasTarget then
        -- O próprio PED acompanha o observado (escondido por baixo dele) para o OneSync continuar a enviá-lo.
        local c = GetEntityCoords(tped)
        local x, y, z = Utils.SafeWorldPos(c.x, c.y, c.z - 8.0)
        if x then
            SetEntityCoordsNoOffset(ped, x, y, z, false, false, false)
            focusAt(c.x, c.y, c.z)
        end
    elseif not free and target and not coordsPending then
        -- Q/E para alguém longe: o PED dele ainda não chegou a este cliente. Vai para a posição que o servidor diz
        -- (o OneSync passa a enviá-lo); nenhuma native recebe a entidade antes de ela existir.
        coordsPending = true
        local asked = target
        lib.callback('pvp:admin:spectateCoords', false, function(c)
            coordsPending = false
            if not (watching and target == asked and type(c) == 'table') then return end
            local x, y, z = Utils.SafeWorldPos(tonumber(c.x), tonumber(c.y), (tonumber(c.z) or 0) - 8.0)
            if x then
                local me = PlayerPedId()
                SetEntityCoordsNoOffset(me, x, y, z, false, false, false)
                focusAt(x, y, z + 8.0)
            end
        end, asked)
        SetTimeout(3000, function() coordsPending = false end) -- sem resposta: volta a poder pedir
    end

    -- HUD do observado (vida, colete, munição, arma na mão): só vai para a NUI quando muda.
    if target and not free then
        local v, pub = Game.RemoteHud(target)
        local weapon = pub.slot == 'knife' and 'knife' or pub.slot and pub[pub.slot] or nil
        local hud = { hp = v.hp, armour = v.armour, clip = v.clip, reserve = v.reserve, weapon = weapon }
        local key = json.encode(hud)
        if key ~= state.lastHud then
            state.lastHud = key
            PVP.SendUI('admin:spectateHud', hud)
        end
    elseif state.lastHud then
        state.lastHud = nil
        PVP.SendUI('admin:spectateHud', false)
    end

    for _ = 1, 25 do -- ~0,5 s a ler teclas antes de reposicionar
        -- Tudo desligado (cliques do rato, Q de cobertura e E incluídos): aqui as teclas só fazem o que está abaixo.
        -- Sem push-to-talk: quem assiste nunca fala na partida.
        DisableAllControlActions(0)
        -- Zona da partida (como a veem os jogadores, sem dano nem efeitos) e os nomes por cima de cada jogador.
        local s = Game.DrawSpectatorStorm()
        if s and s.shrinking and s.phase ~= state.closingPhase then
            state.closingPhase = s.phase
            PVP.SendUI('game:stormClosing', true)
        elseif not s or (state.closingPhase and s.phase < state.closingPhase) then
            state.closingPhase = nil
        end
        drawNames()
        if free then
            freeStep()
        elseif hasTarget and DoesEntityExist(tped) then
            orbitCamera(tped) -- se o PED desaparecer a meio (resync), a câmara fica parada até ao próximo ciclo
        end
        local goNext = IsDisabledControlJustPressed(0, 175) or IsDisabledControlJustPressed(0, 38)  -- seta direita / E
        local prev = IsDisabledControlJustPressed(0, 174) or IsDisabledControlJustPressed(0, 44)  -- seta esquerda / Q
        local now = GetGameTimer()
        if (goNext or prev) and now - lastSwitch >= 250 then -- no máximo uma troca a cada 250 ms
            lastSwitch = now
            if free then stopFree() end -- Q / E na câmara livre: volta a seguir um jogador
            cycle(goNext and 1 or -1)
            return
        end
        if IsDisabledControlJustPressed(0, 23) and now - lastSwitch >= 250 then -- F: câmara livre / seguir jogador
            lastSwitch = now
            if free then
                stopFree()
                cycle(1)
            else
                startFree()
            end
            return
        end
        if IsDisabledControlJustPressed(0, 74) then -- H: esconder/mostrar as teclas
            showKeys = not showKeys
            sendOverlay()
        end
        if exitRequested then exitRequested = false return 'exit' end -- Backspace (só o teclado): a única forma de sair
        if not watching then return end
        Wait(0)
    end
end

local function spectateLoop()
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end -- nunca fica preso no preto
    local state = {}
    while watching do
        local ok, res = pcall(spectateStep, state)
        if res == 'exit' then -- Backspace: o servidor tira-o da partida e manda pvp:admin:spectateEnd (limpa e abre o lobby)
            lib.callback.await('pvp:admin:stopSpectate', false)
            if watching then leaveLocal() PVP.OpenLobby() end -- a resposta chegou antes do evento (ou falhou)
            return
        end
        if not ok then -- erro: nunca fica preso no preto; sai de forma limpa e volta ao lobby
            print('^1[pvp] espectador: ' .. tostring(res) .. '^7')
            leaveLocal()
            lib.callback.await('pvp:admin:stopSpectate', false)
            PVP.OpenLobby()
            return
        end
    end
end

RegisterNetEvent('pvp:admin:spectate', function(data)
    if watching or type(data) ~= 'table' then return end -- já a assistir: ignora (o servidor também recusa)
    PVP.CloseLobby()
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(300) end
    watching, target, free = data.state, nil, nil
    exitRequested = false
    spec.yaw, spec.pitch, spec.dist = 0.0, -12.0, 4.5
    Game.SetSpectatorStorm(data.state and data.state.storm, data.state and data.state.stormZ)
    local ped = PlayerPedId()
    RemoveAllPedWeapons(ped, true)
    SetEntityVisible(ped, false, false)
    SetEntityCollision(ped, false, false)
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    local c = data.center -- vector3 (ou nil): só se usa se tiver números válidos
    local x, y, z
    if c then x, y, z = Utils.SafeWorldPos(tonumber(c.x), tonumber(c.y), (tonumber(c.z) or 0) + 30.0) end
    if x then
        SetEntityCoordsNoOffset(ped, x, y, z, false, false, false)
        local cam = ensureCam()
        SetCamCoord(cam, x + 0.0, y + 0.0, z + 0.0)
        PointCamAtCoord(cam, x + 0.0, y + 0.0, z - 30.0)
        focusAt(x, y, z)
    end
    SetTimeout(1500, function() if watching and not free then cycle(1) end end) -- dá tempo ao OneSync de enviar os jogadores
    sendOverlay()
    CreateThread(spectateLoop)
end)

RegisterNetEvent('pvp:admin:spectateState', function(state)
    if not watching then return end
    watching = state
    Game.SetSpectatorStorm(state and state.storm, state and state.stormZ)
    if free then return sendOverlay() end
    local still = false
    for _, p in ipairs(alivePlayers()) do
        if p.id == target then still = true end
    end
    if still then sendOverlay() else cycle(1) end
end)

-- Kill feed da partida para quem assiste (o servidor manda o mesmo dos jogadores).
RegisterNetEvent('pvp:admin:spectateKill', function(feed)
    if not watching or type(feed) ~= 'table' then return end
    feed.mine = false
    PVP.SendUI('game:kill', feed)
end)

RegisterNetEvent('pvp:admin:spectateEnd', function()
    if not watching then return end
    leaveLocal()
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
