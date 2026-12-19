-- Noclip da staff, partilhado pelo menu da staff da Ruína (client/ruin_staff.lua) e por fora do lobby depois de
-- Admin > "Sair do lobby" (client/admin.lua). Aqui só o movimento e o esconder; quem chama decide quando liga.
-- WASD e a câmara, Espaço sobe, Ctrl desce, Shift mais rápido, Alt mais devagar.
Noclip = {}

Noclip.Controls = { 21, 22, 30, 31, 32, 33, 34, 35, 36, 19, 24, 25, 44, 37, 140, 141, 142, 143, 257, 263, 264 }

--- A staff fica invisível para os outros, sem colisões e invencível (noclip e spectate).
function Noclip.Hide(ped, on)
    SetEntityVisible(ped, not on, false)
    SetEntityCollision(ped, not on, not on)
    SetEntityInvincible(ped, on)
    FreezeEntityPosition(ped, on)
    SetEveryoneIgnorePlayer(PlayerId(), on)
    SetPlayerCanBeHassledByGangs(PlayerId(), not on)
    if not on then ResetEntityAlpha(ped) end
end

--- Um frame de noclip: desliga os controlos, mantém o ped escondido e move-o pela câmara.
function Noclip.Step(ped)
    for _, c in ipairs(Noclip.Controls) do DisableControlAction(0, c, true) end
    SetEntityLocallyVisible(ped) -- a staff vê-se a si própria; os outros não
    SetEntityVisible(ped, false, false)
    SetEntityCollision(ped, false, false)
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    local rot = GetGameplayCamRot(2)
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    local forward = vector3(-math.sin(rz) * math.cos(rx), math.cos(rz) * math.cos(rx), math.sin(rx))
    local right = vector3(math.cos(rz), math.sin(rz), 0.0)
    local move = vector3(0.0, 0.0, 0.0)
    if IsDisabledControlPressed(0, 32) then move = move + forward end -- W
    if IsDisabledControlPressed(0, 33) then move = move - forward end -- S
    if IsDisabledControlPressed(0, 34) then move = move - right end   -- A
    if IsDisabledControlPressed(0, 35) then move = move + right end   -- D
    if IsDisabledControlPressed(0, 22) then move = move + vector3(0.0, 0.0, 1.0) end -- Espaço
    if IsDisabledControlPressed(0, 36) then move = move - vector3(0.0, 0.0, 1.0) end -- Ctrl
    local speed = 12.0
    if IsDisabledControlPressed(0, 21) then speed = 60.0 elseif IsDisabledControlPressed(0, 19) then speed = 3.0 end
    local p = GetEntityCoords(ped)
    if #move > 0.0 then
        local n = p + move / #move * speed * GetFrameTime()
        SetEntityCoordsNoOffset(ped, n.x + 0.0, n.y + 0.0, n.z + 0.0, true, true, true)
    end
    SetEntityHeading(ped, rot.z + 0.0)
end

--- Sai do carro antes de ligar o noclip (fica um pouco acima de onde estava).
function Noclip.LeaveVehicle(ped)
    if GetVehiclePedIsIn(ped, false) == 0 then return end
    local p = GetEntityCoords(ped)
    ClearPedTasksImmediately(ped)
    SetEntityCoordsNoOffset(ped, p.x + 0.0, p.y + 0.0, p.z + 1.0, false, false, false)
end

--- Pousa no chão onde está (ao desligar o noclip).
function Noclip.Land(ped)
    local p = GetEntityCoords(ped)
    local found, gz = GetGroundZFor_3dCoord(p.x + 0.0, p.y + 0.0, p.z + 1.0, false)
    if found then SetEntityCoordsNoOffset(ped, p.x + 0.0, p.y + 0.0, gz + 0.0, false, false, false) end
end
