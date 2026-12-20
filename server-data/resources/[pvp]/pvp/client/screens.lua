-- Capturas do ecrã para o painel da staff (server/screens.lua). O servidor pede; aqui tira-se a captura com o
-- screenshot-basic, a NUI reduz para webp pequeno (screenShrink.ts) e segue para o servidor por evento latente.
local busy, token, pending = false, 0, {}
local liveOn, liveId = false, 0

RegisterNUICallback('screens:shrunk', function(data, cb)
    cb({})
    local p = type(data) == 'table' and pending[data.token]
    if not p then return end
    pending[data.token] = nil
    p:resolve(type(data.image) == 'string' and data.image or '')
end)

--- Captura reduzida (data URI webp) ou nil.
local function capture(width, quality)
    if GetResourceState('screenshot-basic') ~= 'started' then return nil end
    local shot = promise.new()
    local answered = false
    exports['screenshot-basic']:requestScreenshot({ encoding = 'jpg', quality = 0.8 }, function(data)
        if not answered then answered = true; shot:resolve(data) end
    end)
    SetTimeout(4000, function() if not answered then answered = true; shot:resolve(false) end end)
    local image = Citizen.Await(shot)
    if not image then return nil end
    token = token + 1
    local p, t = promise.new(), token
    pending[t] = p
    SendNUIMessage({ action = 'screens:shrink', data = { token = t, image = image, width = width, quality = quality } })
    SetTimeout(4000, function() if pending[t] then pending[t] = nil; p:resolve('') end end)
    local out = Citizen.Await(p)
    return out ~= '' and out or nil
end

-- O anti-batota grava o ecrã de suspeitos com esta mesma captura (client/anticheat.lua).
PVP.CaptureScreen = capture

-- Vídeo ao vivo por WebRTC (web/src/screenStream.ts): o servidor só passa a oferta e a resposta.
local rtcSid = nil
RegisterNetEvent('pvp:screens:rtc', function(kind, sid, a)
    if type(sid) ~= 'string' then return end
    if kind == 'start' then
        rtcSid = sid
        SendNUIMessage({ action = 'screens:rtc', data = { kind = 'start', sid = sid, cfg = a } })
    elseif kind == 'answer' and sid == rtcSid then
        SendNUIMessage({ action = 'screens:rtc', data = { kind = 'answer', sid = sid, sdp = a } })
    elseif kind == 'stop' then
        if sid == rtcSid or sid == '*' then rtcSid = nil end
        SendNUIMessage({ action = 'screens:rtc', data = { kind = 'stop', sid = sid } })
    end
end)

RegisterNUICallback('screens:rtcOut', function(data, cb)
    cb({})
    if type(data) ~= 'table' or data.sid ~= rtcSid then return end
    if data.kind == 'fail' then rtcSid = nil end
    TriggerLatentServerEvent('pvp:screens:rtcOut', 100000, tostring(data.kind), data.sid, data.data)
end)

RegisterNetEvent('pvp:screens:thumb', function(width, quality)
    if busy or liveOn or rtcSid then return end
    busy = true
    local img = capture(width, quality)
    busy = false
    if img then TriggerLatentServerEvent('pvp:screens:frame', 60000, 'thumb', img) end
end)

RegisterNetEvent('pvp:screens:live', function(on, width, quality, fps)
    liveOn = on == true
    if not liveOn then return end
    liveId = liveId + 1
    local id = liveId
    CreateThread(function()
        while liveOn and id == liveId do
            local started = GetGameTimer()
            local img = capture(width, quality)
            if not (liveOn and id == liveId) then break end
            if img then TriggerLatentServerEvent('pvp:screens:frame', 500000, 'live', img) end
            local wait = math.floor(1000 / math.max(1, fps or 4)) - (GetGameTimer() - started)
            Wait(math.max(30, wait))
        end
    end)
end)
