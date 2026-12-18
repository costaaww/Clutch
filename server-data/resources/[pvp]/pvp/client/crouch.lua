-- Agachar (script do Antonio): Ctrl (INPUT_DUCK) alterna o andar agachado. Única mudança: o nosso ESX Legacy não tem
-- ESX.holdingHostage / ESX.beingHeldHostage, por isso só são chamadas se existirem (senão dava erro a cada frame).
local crouched = false

Citizen.CreateThread( function()
	RequestAnimSet("move_ped_crouched")

	while not HasAnimSetLoaded( "move_ped_crouched" ) do
		Citizen.Wait(0)
	end

    while true do
        local ped <const> = PlayerPedId()

        if DoesEntityExist(ped) and not IsEntityDead(ped) then
            DisableControlAction(0, 36, true) -- INPUT_DUCK

            if not IsPauseMenuActive() and not IsPedInAnyVehicle(ped, true) and not (ESX.holdingHostage and ESX.holdingHostage()) and not (ESX.beingHeldHostage and ESX.beingHeldHostage()) then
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
