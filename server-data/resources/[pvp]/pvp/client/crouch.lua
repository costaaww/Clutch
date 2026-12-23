-- Agachar (script do Antonio): Ctrl (INPUT_DUCK) alterna o andar agachado. Sem as verificações de hostage
-- (ESX.holdingHostage / beingHeldHostage não existem no nosso ESX).
-- Na Ruína também: não se agacha caído, a carregar ou a ser carregado, nem em noclip, e com um ecrã aberto o Ctrl é do
-- ecrã (Ctrl + clique no inventário).
local crouched = false
local inRuin = false

--- Na Ruína: tem de ficar de pé?
local function mustStand()
	return Ruin.IsDead() or Ruin.IsDown() or Ruin.IsCarrying() or Ruin.StaffHidden()
end

Citizen.CreateThread( function()
	RequestAnimSet("move_ped_crouched")

	while not HasAnimSetLoaded( "move_ped_crouched" ) do
		Citizen.Wait(0)
	end

    while true do
        local ped <const> = PlayerPedId()

        local ruin <const> = Ruin and Ruin.active == true

        if ruin ~= inRuin or (ruin and mustStand()) then -- entra e sai da Ruína de pé
            inRuin = ruin
            if crouched then
                ResetPedMovementClipset(ped, 0.25)
                crouched = false
            end
        elseif DoesEntityExist(ped) and not IsEntityDead(ped) then
            DisableControlAction(0, 36, true) -- INPUT_DUCK

            if not IsPauseMenuActive() and not IsPedInAnyVehicle(ped, true) and not (ruin and IsNuiFocused()) then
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
