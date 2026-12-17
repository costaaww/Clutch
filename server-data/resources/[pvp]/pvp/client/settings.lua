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
        ClearHdArea()
        DisableVehicleDistantlights(true)
        ClearExtraTimecycleModifier()
        SetTimecycleModifier('yell_tunnel_nodirect')
        SetTimecycleModifierStrength(1.0) -- a 0.0 o filtro não tinha efeito nenhum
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
                OverrideLodscaleThisFrame(0.8) -- só vale para o frame em que é chamado
                Wait(0)
            end
        end)
    else
        ClearTimecycleModifier()
        ClearExtraTimecycleModifier()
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
    scoreboard = function(down) PVP.SendUI('game:scoreboard', down and Game.active) end,
    radio = function(down) ExecuteCommand(down and '+radiotalk' or '-radiotalk') end, -- comandos do pma-voice
    crouch = function() Game.ToggleCrouch() end,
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
            -- Fora de partida, com o lobby fechado (staff a testar): só a tecla de agachar funciona.
            local key = Game.CrouchAllowed and Game.CrouchAllowed() and Config.Keys.Options[PVP.Keys().crouch]
            if key then
                DisableControlAction(0, key, true)
                DisableControlAction(0, 36, true) -- sem o modo stealth do GTA (em partida é o client/game.lua)
                if IsDisabledControlJustPressed(0, key) then ACTIONS.crouch(true) end
                Wait(0)
            else
                Wait(250)
            end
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