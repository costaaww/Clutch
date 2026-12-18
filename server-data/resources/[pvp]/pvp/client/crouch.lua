-- Agachar (script do Antonio, adaptado ao pvp). A tecla é a das Definições (por defeito Ctrl esquerdo), lida em
-- client/settings.lua, que chama Game.ToggleCrouch. Funciona em partida e fora dela com o lobby fechado (staff a testar):
-- Game.CrouchAllowed(). Apontar, disparar, morrer, entrar num veículo ou abrir o lobby voltam a pôr de pé.
-- A correr/sprintar também se agacha: o sprint pára e o ped entra agachado. Continuar a segurar Shift mantém-no
-- agachado (anda depressa agachado); carregar outra vez em Shift (toque novo) põe de pé.
local CROUCH_TRANSITION_SPEED = 0.25
local UNCROUCH_TRANSITION_SPEED = 0.0 -- levantar é imediato: sem o segundo a andar devagar
local isCrouched = false
local inCooldown = false
local cooldownTime = 100

--- Pode agachar agora? Em partida, ou com o lobby fechado e visível (staff fora do lobby; a assistir fica invisível).
function Game.CrouchAllowed()
    return Game.active or (not Lobby.open and IsEntityVisible(PlayerPedId()))
end

local function canCrouch(ped)
    return Game.CrouchAllowed() and not IsPedInAnyVehicle(ped, false) and not IsPedJumping(ped)
        and not IsPedFalling(ped) and not IsPedDeadOrDying(ped, true)
end

local function setupCrouch(ped)
    RequestAnimSet('move_ped_crouched')
    RequestAnimSet('move_ped_crouched_strafing')

    while not HasAnimSetLoaded('move_ped_crouched') or not HasAnimSetLoaded('move_ped_crouched_strafing') do
        Wait(10)
    end

    SetPedMovementClipset(ped, 'move_ped_crouched', CROUCH_TRANSITION_SPEED)
    SetPedStrafeClipset(ped, 'move_ped_crouched_strafing')
    -- O ped mantém os clipsets enquanto os usa; largar o pedido deixa o jogo descarregá-los quando se levanta.
    RemoveAnimSet('move_ped_crouched')
    RemoveAnimSet('move_ped_crouched_strafing')
    SetPedCanPlayAmbientAnims(ped, false)
    SetPedCanPlayAmbientBaseAnims(ped, false)
end

local function uncrouch(ped)
    SetPedMaxMoveBlendRatio(ped, 3.0) -- sem limite: pode sprintar logo
    ResetPedMovementClipset(ped, UNCROUCH_TRANSITION_SPEED)
    ResetPedStrafeClipset(ped)
    -- A segurar Shift (ou a levantar pelo Shift): entra logo em sprint, sem a fase de andar.
    if IsControlPressed(0, 21) and not IsPedStill(ped) then ForcePedMotionState(ped, -1115154469, false, 0, false) end -- MotionState_Sprint
    SetPedCanPlayAmbientAnims(ped, true)
    SetPedCanPlayAmbientBaseAnims(ped, true)
    ResetPedWeaponMovementClipset(ped)
    isCrouched = false
end

local function crouchedLoop(ped)
    while isCrouched do
        DisableControlAction(0, 36, true) -- sem o modo stealth do GTA
        if IsControlPressed(0, 25) or IsControlPressed(0, 24) or IsControlJustPressed(0, 21)
            or ped ~= PlayerPedId() or not canCrouch(ped) then
            uncrouch(ped)
            break
        end
        Wait(0)
    end
end

local function handleCrouch()
    DisableControlAction(0, 36, true)

    if cache.vehicle then
        return
    end

    if inCooldown then
        return
    end

    if IsControlPressed(0, 24) or IsControlPressed(0, 25) then
        return
    end

    local ped = cache.ped

    -- Em vez de invOpen/phoneOpen: as regras do pvp (partida ou staff fora do lobby; vivo, a pé, no chão).
    if not isCrouched and not canCrouch(ped) then
        return
    end

    inCooldown = true
    SetTimeout(cooldownTime, function()
        inCooldown = false
    end)

    if isCrouched then
        uncrouch(ped)
        return
    end

    isCrouched = true -- marcado já, para um segundo toque durante o carregamento do clipset não agachar duas vezes
    setupCrouch(ped)
    if not isCrouched then return end -- levantou-se enquanto carregava
    crouchedLoop(ped)
end

--- Chamado pela tecla de agachar (client/settings.lua). Corre numa thread própria: o ciclo agachado não bloqueia as teclas.
function Game.ToggleCrouch()
    CreateThread(handleCrouch)
end
