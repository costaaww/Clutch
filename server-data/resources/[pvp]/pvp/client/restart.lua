-- Restart agendado (server/restart.lua): avisos a todos. Aviso grande no meio do ecrã (o mesmo do "PARTIDA CANCELADA")
-- e a faixa do topo, que também se vê no lobby (a NUI do lobby tapa o meio do ecrã).
local T = Config.Text

local function bigMessage(title, text, ms)
    local sf = RequestScaleformMovie('MP_BIG_MESSAGE_FREEMODE')
    local timeout = GetGameTimer() + 2000
    while not HasScaleformMovieLoaded(sf) and GetGameTimer() < timeout do Wait(0) end
    if not HasScaleformMovieLoaded(sf) then return end
    BeginScaleformMovieMethod(sf, 'SHOW_SHARD_WASTED_MP_MESSAGE')
    ScaleformMovieMethodAddParamTextureNameString(title)
    ScaleformMovieMethodAddParamTextureNameString(text)
    ScaleformMovieMethodAddParamInt(5)
    EndScaleformMovieMethod()
    local untilAt = GetGameTimer() + ms
    while GetGameTimer() < untilAt do
        DrawScaleformMovieFullscreen(sf, 255, 255, 255, 255, 0)
        Wait(0)
    end
    SetScaleformMovieAsNoLongerNeeded(sf)
end

local function minutesText(m)
    if m <= 1 then return PVP.T(T.RestartInOne) end
    return PVP.T(T.RestartInMinutes):format(m)
end

RegisterNetEvent('pvp:restart:announce', function(info)
    if type(info) ~= 'table' then return end
    local text
    if info.kind == 'warn' then
        text = minutesText(math.floor(tonumber(info.minutes) or 1))
    elseif info.kind == 'scheduled' then
        text = PVP.T(T.RestartAnnounced):format(math.max(1, math.ceil((tonumber(info.left) or 60) / 60)))
    elseif info.kind == 'cancelled' then
        text = PVP.T(T.RestartCancelledAll)
    else
        return
    end
    PlaySoundFrontend(-1, 'TIMER_STOP', 'HUD_MINI_GAME_SOUNDSET', true)
    PVP.SendUI('warning', { text = text })
    if info.kind ~= 'cancelled' then
        CreateThread(function() bigMessage(PVP.T(T.RestartTitle), text, 7000) end)
    end
end)
