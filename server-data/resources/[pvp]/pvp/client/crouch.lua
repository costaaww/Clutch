-- Agachar (Ctrl esquerdo, configurável nas teclas do FiveM: "Crouch"). Só durante uma partida (Game.active).
-- Apontar, saltar, cair, morrer ou sair da partida voltam a pôr o jogador de pé.
local ANIM_SET = 'move_ped_crouched'
local COOLDOWN_MS = 125

local crouched = false -- clipset de agachado aplicado
local wanted = false   -- o jogador carregou na tecla para agachar
local cooldown = false

local function normalWalk(ped)
    SetPedMaxMoveBlendRatio(ped, 1.0)
    ResetPedMovementClipset(ped, 0.25)
    ResetPedStrafeClipset(ped)
    SetPedCanPlayAmbientAnims(ped, true)
    SetPedCanPlayAmbientBaseAnims(ped, true)
    ResetPedWeaponMovementClipset(ped)
    crouched = false
end

local function canCrouch(ped)
    return IsPedOnFoot(ped) and not IsPedInAnyVehicle(ped, false) and not IsPedJumping(ped)
        and not IsPedFalling(ped) and not IsPedDeadOrDying(ped, true)
end

local function isAiming()
    return IsPlayerFreeAiming(PlayerId()) or IsAimCamActive() or IsAimCamThirdPersonActive()
end

local function crouchLoop()
    RequestAnimSet(ANIM_SET)
    while not HasAnimSetLoaded(ANIM_SET) do Wait(5) end

    while wanted and Game.active do
        DisableFirstPersonCamThisFrame()
        local ped = PlayerPedId()
        local can = canCrouch(ped)
        if not can or (crouched and isAiming()) then
            wanted = false
        elseif not crouched then
            SetPedUsingActionMode(ped, false, -1, 'DEFAULT_ACTION')
            SetPedMovementClipset(ped, ANIM_SET, 0.25)
            SetPedStrafeClipset(ped, 'move_ped_crouched_strafing')
            crouched = true
        end
        Wait(5)
    end

    wanted = false
    normalWalk(PlayerPedId())
    RemoveAnimSet(ANIM_SET)
end

RegisterCommand('crouch', function()
    if cooldown or not Game.active then return end
    wanted = not wanted
    if wanted then CreateThread(crouchLoop) end
    cooldown = true
    SetTimeout(COOLDOWN_MS, function() cooldown = false end)
end, false)

RegisterKeyMapping('crouch', 'Crouch', 'keyboard', 'LCONTROL')
