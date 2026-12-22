-- Ping (marcar um sítio): o mesmo marcador na Ruína (menu radial ou tecla ruina_ping, para a squad) e nas partidas (tecla das Definições,
-- Z por defeito, para a equipa). Ponto pequeno no mapa, coluna vermelha até 100 m, o nome de quem marcou e a distância
-- mais longe, um som e 5 s de duração. Um ping novo da mesma pessoa troca o anterior.
Ping = {}

local DURATION = 5000
local markers = {} -- [server id de quem marcou] = { blip, coords, entity, follow }

local function drawText(coords, text)
    SetTextScale(0.0, 0.55 * 0.5625)
    SetTextFont(4)
    SetTextColour(255, 255, 255, 255)
    SetTextDropShadow()
    SetTextCentre(true)
    SetTextProportional(true)
    SetDrawOrigin(coords.x, coords.y, coords.z, 0)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.0, 0.0)
    ClearDrawOrigin()
end

local function remove(from)
    local m = markers[from]
    if not m then return end
    if DoesBlipExist(m.blip) then RemoveBlip(m.blip) end
    markers[from] = nil
end

--- Para onde a câmara aponta (até 1 km): coords e entidade, ou nil se não acertar em nada.
function Ping.AimPoint()
    local rot, cam = GetGameplayCamRot(2), GetGameplayCamCoord()
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    local dir = vector3(-math.sin(rz) * math.abs(math.cos(rx)), math.cos(rz) * math.abs(math.cos(rx)), math.sin(rx))
    local to = cam + dir * 1000.0
    local ray = StartExpensiveSynchronousShapeTestLosProbe(cam.x, cam.y, cam.z, to.x, to.y, to.z, -1, PlayerPedId(), 7)
    local _, hit, coords, _, entity = GetShapeTestResult(ray)
    if not (hit == true or hit == 1) or not coords or (coords.x == 0.0 and coords.y == 0.0 and coords.z == 0.0) then return nil end
    return coords, entity
end

--- Rede: o netId da entidade apontada (0 se não for de rede), para os outros seguirem um carro ou um jogador.
function Ping.NetIdOf(entity)
    if entity and entity ~= 0 and DoesEntityExist(entity) and NetworkGetEntityIsNetworked(entity) then
        return NetworkGetNetworkIdFromEntity(entity)
    end
    return 0
end

--- A entidade de um netId recebido (0 se já não existir aqui).
function Ping.EntityOf(netId)
    netId = math.tointeger(tonumber(netId)) or 0
    return netId ~= 0 and NetworkDoesNetworkIdExist(netId) and NetworkGetEntityFromNetworkId(netId) or 0
end

--- Mostra o ping de `from` (server id de quem marcou) durante 5 s. Bloqueia: chamar dentro de um CreateThread.
function Ping.Show(coords, entity, from, name)
    remove(from)
    if #(GetEntityCoords(PlayerPedId()) - coords) < 5.0 then return end
    local kind = entity and entity ~= 0 and DoesEntityExist(entity) and GetEntityType(entity) or 0
    local m = { coords = coords, entity = entity, follow = kind == 1 or kind == 2 }
    m.blip = AddBlipForCoord(coords.x, coords.y, coords.z)
    SetBlipSprite(m.blip, 148)
    SetBlipScale(m.blip, 0.25)
    SetBlipColour(m.blip, 1)
    PlaySoundFrontend(-1, '10_SEC_WARNING', 'HUD_MINI_GAME_SOUNDSET', true)
    markers[from] = m
    local label = (name and name ~= '') and (name .. '\n') or ''
    local untilAt = GetGameTimer() + DURATION
    while markers[from] == m and GetGameTimer() < untilAt do
        Wait(0)
        if m.follow then
            if not DoesEntityExist(m.entity) then break end
            m.coords = GetEntityCoords(m.entity)
            SetBlipCoords(m.blip, m.coords.x, m.coords.y, m.coords.z)
        end
        local dist = #(GetEntityCoords(PlayerPedId()) - m.coords)
        if dist < 5.0 then break end
        local onScreen = World3dToScreen2d(m.coords.x, m.coords.y, m.coords.z)
        if onScreen and dist < 100.0 then
            local found, gz = GetGroundZFor_3dCoord(m.coords.x, m.coords.y, m.coords.z, true)
            local alpha = math.floor(50 + 100 * math.min(dist / 100.0, 1.0))
            DrawMarker(1, m.coords.x, m.coords.y, found and gz or m.coords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
                0.25, 0.25, 500.0, 255, 0, 0, alpha, false, false, 2, false, nil, nil, false)
        else
            drawText(m.coords, ('%s%dm'):format(label, math.floor(dist)))
        end
    end
    if markers[from] == m then remove(from) end
end

--- Apaga todos os pings (ao sair da Ruína ou da partida).
function Ping.Clear()
    for from in pairs(markers) do remove(from) end
end

-- ------------------------------------------------------------------ partidas (tecla "Marcar (ping)" das Definições)

--- Marca para onde se aponta e manda à equipa (o servidor reenvia aos colegas da partida e volta para mim).
function Ping.Match()
    if not Game.IsAlive() then return end
    local coords, entity = Ping.AimPoint()
    if not coords then return end
    TriggerServerEvent('pvp:game:ping', coords.x, coords.y, coords.z, Ping.NetIdOf(entity))
end

RegisterNetEvent('pvp:game:ping', function(x, y, z, netId, from, name)
    if not Game.active or not tonumber(x) or not tonumber(y) or not tonumber(z) then return end
    local coords, entity = vector3(x + 0.0, y + 0.0, z + 0.0), Ping.EntityOf(netId)
    CreateThread(function() Ping.Show(coords, entity, from, type(name) == 'string' and name or '') end)
end)
