-- Agachar (script do Antonio): Ctrl (INPUT_DUCK) alterna o andar agachado. Sem as verificações de hostage
-- (ESX.holdingHostage / beingHeldHostage não existem no nosso ESX).
-- Na Ruína não há agachar: o Ctrl fica para o modo furtivo do GTA.
local crouched = false

Citizen.CreateThread( function()
	RequestAnimSet("move_ped_crouched")

	while not HasAnimSetLoaded( "move_ped_crouched" ) do
		Citizen.Wait(0)
	end

    while true do
        local ped <const> = PlayerPedId()

        if Ruin and Ruin.active then
            if crouched then
                ResetPedMovementClipset(ped, 0.25)
                crouched = false
            end
        elseif DoesEntityExist(ped) and not IsEntityDead(ped) then
            DisableControlAction(0, 36, true) -- INPUT_DUCK

            if not IsPauseMenuActive() and not IsPedInAnyVehicle(ped, true) then
                if IsDisabledControlJustPressed(0, 36) then
                    if crouched then
                        ResetPedMovementClipset(ped, 0.25)
                        crouched = false
                    elseif not crouched then
                        SetPedMovementClipset(ped, "move_ped_crouched", 0.25)
                        crouched = true
                    end
                end
            end
        end

        Citizen.Wait(0)
    end
end)
