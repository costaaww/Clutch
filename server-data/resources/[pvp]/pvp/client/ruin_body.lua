-- Ruína (client): morrer fora de uma safe zone e revistar corpos. Quem morre fica no chão DownSeconds com um texto a
-- contar (sem câmara da morte) e depois carrega no E para renascer na safe zone mais perto. Os outros, a RobRange do
-- corpo, carregam no E, esperam RobSeconds e o servidor abre-lhes o inventário do morto no ox_inventory (o contentor
-- protegido nunca sai de lá). O servidor (server/ruin.lua e server/ruin_inv.lua) confirma tudo; aqui só se mostra e se pede.
local R = Config.Ruin

local downUntil   -- GetGameTimer() em que o E para renascer aparece (nil = não está no chão)
local asking = false
local robbing = false
local target      -- { sid, ped } corpo a menos de RobRange (calculado 4x por segundo)

local function T(text) return PVP.T(text) end

local function drawCenter(text)
    SetTextFont(4)
    SetTextScale(0.0, 0.5)
    SetTextColour(255, 255, 255, 230)
    SetTextOutline()
    SetTextCentre(true)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.5, 0.86)
end

RegisterNetEvent('pvp:ruin:down', function(seconds)
    if not Ruin.active then return end
    downUntil = GetGameTimer() + (tonumber(seconds) or R.DownSeconds) * 1000
    CreateThread(function()
        while Ruin.active and downUntil and Ruin.IsDead() do
            local left = math.ceil((downUntil - GetGameTimer()) / 1000)
            if left > 0 then
                drawCenter(T('Renasces dentro de %d s'):format(left))
            else
                drawCenter(T('Pressione ~r~E~s~ para renascer'))
                if not asking and (IsControlJustPressed(0, 38) or IsDisabledControlJustPressed(0, 38)) then
                    asking = true
                    CreateThread(function()
                        lib.callback.await('pvp:ruin:respawnNow', false)
                        asking = false
                    end)
                end
            end
            Wait(0)
        end
        downUntil = nil
    end)
end)

RegisterNetEvent('pvp:ruin:respawn', function() downUntil = nil end)

-- ------------------------------------------------------------------ revistar

local function scan()
    target = nil
    if not Ruin.active or Ruin.IsDead() or Ruin.Screen() or robbing then return end
    local me = PlayerPedId()
    if IsPedInAnyVehicle(me, false) then return end
    local pos = GetEntityCoords(me)
    if Ruin.SafeZoneAt(pos.x, pos.y) then return end
    local best = R.RobRange
    for _, p in ipairs(GetActivePlayers()) do
        if p ~= PlayerId() then
            local sid = GetPlayerServerId(p)
            if Player(sid).state.ruinDown then
                local ped = GetPlayerPed(p)
                local d = #(pos - GetEntityCoords(ped))
                if d <= best then target, best = { sid = sid, ped = ped }, d end
            end
        end
    end
end

--- Com o inventário do corpo aberto: afastar-se fecha-o (o servidor também já não deixa tirar nada).
local function watchBody(at)
    local timeout = GetGameTimer() + 2000
    while not LocalPlayer.state.invOpen and GetGameTimer() < timeout do Wait(50) end
    while Ruin.active and LocalPlayer.state.invOpen do
        local pos = GetEntityCoords(PlayerPedId())
        if (pos.x - at.x) ^ 2 + (pos.y - at.y) ^ 2 > (R.RobRange + 0.5) ^ 2 then
            exports.ox_inventory:closeInventory()
            break
        end
        Wait(200)
    end
end

local function rob(t)
    robbing = true
    local res = PVP.Localize(lib.callback.await('pvp:ruin:rob:start', false, { target = t.sid }))
    if not res.ok then
        robbing = false
        return Ruin.Feed(res.error, 'error')
    end
    local done = lib.progressCircle({
        label = T('A revistar...'), duration = (res.seconds or R.RobSeconds) * 1000, position = 'bottom',
        useWhileDead = false, allowRagdoll = false, allowFalling = false, canCancel = true,
        disable = { car = true, move = true, combat = true },
        anim = { dict = 'random@shop_robbery', clip = 'robbery_intro_loop_b' },
    })
    if done then
        local open = PVP.Localize(lib.callback.await('pvp:ruin:rob:open', false, { target = t.sid }))
        if open.ok then CreateThread(function() watchBody(open.at) end) else Ruin.Feed(open.error, 'error') end
    end
    robbing = false
end

CreateThread(function()
    while true do
        if Ruin.active then scan() else target = nil end
        Wait(250)
    end
end)

CreateThread(function()
    while true do
        local t = target
        if t and Ruin.active and not robbing and not Ruin.Screen() then
            AddTextEntry('ruinRob', T('Pressione ~INPUT_PICKUP~ para revistar'))
            DisplayHelpTextThisFrame('ruinRob', false)
            if IsControlJustReleased(0, 38) then CreateThread(function() rob(t) end) end
            Wait(0)
        else
            Wait(250)
        end
    end
end)
