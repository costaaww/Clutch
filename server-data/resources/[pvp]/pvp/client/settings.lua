-- Definições (client): guardar e pré-visualizar o som de kill.
local sounds = {}
for _, sound in ipairs(Config.Settings.KillSounds) do sounds[sound.id] = sound end

function PVP.Setting(key)
    local s = PVP.settings or Config.Settings.Defaults
    return s[key]
end

function PVP.PlayKillSound(id)
    local sound = sounds[id]
    if sound then PlaySoundFrontend(-1, sound.name, sound.set, true) end
end


-- Boost FPS (Definições): menos sombras, luzes, detalhe ao longe e efeitos de ecrã. Guardado no servidor com as outras
-- definições e aplicado ao entrar (PVP.OpenLobby) e sempre que muda. O clima não é tocado: tem opção própria.
local boost = false

--- Filtro de imagem do Boost FPS (sem luz direta) e fim da área HD. Fora do lobby, com o Boost ligado.
function PVP.BoostSceneFilter(on)
    if on then
        ClearHdArea()
        ClearExtraTimecycleModifier()
        SetTimecycleModifier('yell_tunnel_nodirect')
        SetTimecycleModifierStrength(1.0) -- a 0.0 o filtro não tinha efeito nenhum
    else
        ClearTimecycleModifier()
        ClearExtraTimecycleModifier()
    end
end
function PVP.ApplyBoostFps(on)
    on = on == true
    if on == boost then return end
    boost = on
    if on then
        local ped = PlayerPedId()
        ClearPedBloodDamage(ped)
        ClearPedWetness(ped)
        ClearPedEnvDirt(ped)
        ResetPedVisibleDamage(ped)
        ClearAllBrokenGlass()
        SetWindSpeed(0.0)
        SetRainLevel(0.0)
        DisableVehicleDistantlights(true)
        -- No lobby não: o filtro sem luz direta e o ClearHdArea deixavam o topo da Maze Bank e as montanhas lisos,
        -- como se não tivessem texturas. O lobby é uma cena parada; o filtro entra ao sair (PVP.BoostSceneFilter).
        if not Lobby.open then PVP.BoostSceneFilter(true) end
        RopeDrawShadowEnabled(false)
        CascadeShadowsClearShadowSampleType()
        CascadeShadowsSetAircraftMode(false)
        CascadeShadowsEnableEntityTracker(true)
        CascadeShadowsSetDynamicDepthMode(false)
        CascadeShadowsSetEntityTrackerScale(0.0)
        CascadeShadowsSetDynamicDepthValue(0.0)
        CascadeShadowsSetCascadeBoundsScale(0.0)
        SetFlashLightFadeDistance(0.0)
        SetLightsCutoffDistanceTweak(0.0)
        CreateThread(function()
            while boost do
                if not Lobby.open then OverrideLodscaleThisFrame(0.8) end -- só vale para o frame em que é chamado; no lobby, detalhe normal
                Wait(0)
            end
        end)
    else
        PVP.BoostSceneFilter(false)
        DisableVehicleDistantlights(false)
        RopeDrawShadowEnabled(true)
        CascadeShadowsSetAircraftMode(true)
        CascadeShadowsEnableEntityTracker(false)
        CascadeShadowsSetDynamicDepthMode(true)
        CascadeShadowsSetEntityTrackerScale(5.0)
        CascadeShadowsSetDynamicDepthValue(5.0)
        CascadeShadowsSetCascadeBoundsScale(5.0)
        SetFlashLightFadeDistance(10.0)
        SetLightsCutoffDistanceTweak(10.0)
    end
end

--- Rádio (Definições): volume e bips do pma-voice (exports setRadioVolume e setVoiceProperty('micClicks') do pma-voice).
function PVP.ApplyRadio()
    if GetResourceState('pma-voice') ~= 'started' then return end
    exports['pma-voice']:setRadioVolume(PVP.Setting('radioVolume') + 0.0)
    exports['pma-voice']:setVoiceProperty('micClicks', PVP.Setting('radioClicks') == true)
end

RegisterNUICallback('settings:save', function(data, cb)
    local res = PVP.Localize(lib.callback.await('pvp:settings:save', false, data))
    if res.ok then PVP.settings = res.settings; PVP.ApplyBoostFps(res.settings.boostFps); PVP.ApplyRadio() end
    cb(res)
end)

RegisterNUICallback('settings:preview', function(data, cb)
    cb({})
    PVP.PlayKillSound(data and data.id)
end)

-- Teclas de jogo escolhidas nas Definições (PVP.settings.keys, validadas pelo servidor). O pvp lê-as ele próprio:
-- o FiveM não deixa um script mudar as teclas do menu do GTA.
local ACTIONS = {
    buy = function() Game.ToggleBuy() end,
    primary = function() Game.Equip('primary') end,
    pistol = function() Game.Equip('pistol') end,
    knife = function() Game.Equip('knife') end,
    adrenaline = function() Game.Use('adrenaline') end,
    vest = function() Game.Use('vest') end,
    medkit = function() Game.Use('medkit') end,
    scoreboard = function(down)
        -- Torneio: na preparação com escolha de arma a tecla da tabela (TAB) abre/fecha o menu de armas.
        if Game.TournamentPick() then
            if down then Game.ToggleBuy() end
            return
        end
        PVP.SendUI('game:scoreboard', down and Game.active)
    end,
    radio = function(down) ExecuteCommand(down and '+radiotalk' or '-radiotalk') end, -- comandos do pma-voice
    ping = function() Ping.Match() end, -- client/ping.lua
}

--- Tecla atual de cada ação: { buy = 'B', ... }.
function PVP.Keys()
    local keys = PVP.Setting('keys')
    local out = {}
    for _, b in ipairs(Config.Keys.Binds) do out[b.id] = type(keys) == 'table' and keys[b.id] or b.default end
    return out
end

CreateThread(function()
    while true do
        if not Game.active then
            Wait(250) -- agachar é o client/crouch.lua (Ctrl do GTA, INPUT_DUCK), dentro e fora de partida
        else
            for id, key in pairs(PVP.Keys()) do
                local control = Config.Keys.Options[key]
                if control then
                    DisableControlAction(0, control, true) -- a tecla passa a ser só desta ação (ex.: G não detona, Alt não abre a roda)
                    if IsDisabledControlJustPressed(0, control) then ACTIONS[id](true)
                    elseif IsDisabledControlJustReleased(0, control) and id ~= 'buy' then
                        local hold = false
                        for _, b in ipairs(Config.Keys.Binds) do if b.id == id then hold = b.hold end end
                        if hold then ACTIONS[id](false) end
                    end
                end
            end
            Wait(0)
        end
    end
end)
-- Definições → Gameplay: pré-visualização AO VIVO do clima e da hora das partidas. Enquanto a secção está aberta, a NUI
-- abre um recorte no fundo e o jogo mostra por ele a cidade vista do topo da Maze Bank com o clima e a hora escolhidos,
-- aplicados com os mesmos natives das partidas (client/game.lua: SetWeatherTypeNowPersist + SetOverrideWeather e
-- NetworkOverrideClockTime, este via Lobby.skyHour no ciclo do lobby). data = { weather, hour } ou {} para sair.
local validWeather, validHour = {}, {}
for _, w in ipairs(Config.Settings.Weathers) do validWeather[w.id] = true end
for _, h in ipairs(Config.Settings.Hours) do validHour[h.id] = true end
local skyCam

function Lobby.ClearSky()
    Lobby.skyHour = nil
    if not skyCam then return end
    SetCamActive(skyCam, false)
    DestroyCam(skyCam, false)
    skyCam = nil
    local base = Config.Lobby.Weather
    SetWeatherTypeNowPersist(base)
    SetOverrideWeather(base)
    Lobby.RestoreCamera() -- só se o lobby ainda estiver aberto
end

RegisterNUICallback('settings:sky', function(data, cb)
    cb({})
    local weather = type(data) == 'table' and data.weather
    local hour = type(data) == 'table' and tonumber(data.hour)
    if not Lobby.open or not validWeather[weather] or not validHour[hour] then return Lobby.ClearSky() end
    if not skyCam then
        -- Por cima do sítio da câmara do lobby (à frente dos PEDs), virada para o mesmo lado (norte: centro e
        -- Vinewood), alta o suficiente para os PEDs ficarem fora do enquadramento.
        local o = Config.Lobby.Origin
        local h = math.rad(o.w)
        local pos = vec3(o.x - math.sin(h) * 6.0, o.y + math.cos(h) * 6.0, o.z + 7.0)
        skyCam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', pos.x, pos.y, pos.z, -6.0, 0.0, o.w + 180.0, 55.0, false, 2)
        SetCamActive(skyCam, true)
        RenderScriptCams(true, false, 0, true, true)
    end
    SetWeatherTypeNowPersist(weather)
    SetOverrideWeather(weather)
    Lobby.skyHour = math.tointeger(hour)
end)
