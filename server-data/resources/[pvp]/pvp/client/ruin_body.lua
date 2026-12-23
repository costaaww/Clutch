-- Ruína (client): morrer fora de uma safe zone e o que se faz a quem está no chão (revistar, reviver e carregar).
-- Quem morre fica deitado, sem câmara da morte: o ped volta a ter vida 101 e fica invencível, para se poder carregar, mas
-- para o servidor continua morto. Ao fim de DownSeconds o E faz renascer na safe zone mais perto.
-- O servidor (server/ruin.lua, server/ruin_body.lua e server/ruin_inv.lua) confirma tudo; aqui só se mostra e se pede.
local R = Config.Ruin

local downUntil    -- GetGameTimer() em que o E para renascer aparece (nil = não está no chão)
local asking = false
local busy = false -- a revistar ou a reviver
local target       -- { sid, ped } corpo a menos de RobRange (calculado 4x por segundo)
local carry        -- { role = 'carrying' | 'carried', other = source }

local CARRYING = { 'missfinale_c2mcs_1', 'fin_c2_mcs_1_camman', 49 }
local CARRIED = { 'nm', 'firemans_carry', 33 }
local LYING = { 'dead', 'dead_a', 1 }
local X_CONTROL = 73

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

--- Mantém uma animação a correr ({ dicionário, clip, flag }).
local function keepAnim(ped, a)
    if IsEntityPlayingAnim(ped, a[1], a[2], 3) then return end
    if not HasAnimDictLoaded(a[1]) then RequestAnimDict(a[1]) return end
    TaskPlayAnim(ped, a[1], a[2], 8.0, -8.0, -1, a[3], 0.0, false, false, false)
end

-- ------------------------------------------------------------------ no chão

function Ruin.IsDown() return downUntil ~= nil end

--- Espera que o corpo pare e deita-o, vivo só para o jogo. Devolve false se entretanto já se levantou.
local function layDown(token)
    local limit = GetGameTimer() + 3500
    Wait(700)
    while GetEntitySpeed(PlayerPedId()) > 0.5 and GetGameTimer() < limit do Wait(50) end
    if downUntil ~= token or not Ruin.active then return false end
    local ped = PlayerPedId()
    local p, h = GetEntityCoords(ped), GetEntityHeading(ped)
    NetworkResurrectLocalPlayer(p.x, p.y, p.z + 0.3, h, 0, false)
    ped = PlayerPedId()
    SetEntityInvincible(ped, true)
    SetEntityHealth(ped, 101)
    SetPedArmour(ped, 0)
    RemoveAllPedWeapons(ped, true)
    return true
end

RegisterNetEvent('pvp:ruin:down', function(seconds)
    if not Ruin.active then return end
    downUntil = GetGameTimer() + (tonumber(seconds) or R.DownSeconds) * 1000
    local mine, laid = downUntil, false
    LocalPlayer.state:set('dead', true, false) -- o ox_inventory não abre nem usa itens com o jogador no chão
    CreateThread(function() laid = layDown(mine) end)
    while Ruin.active and downUntil == mine and Ruin.IsDead() do
        if laid then
            local ped = PlayerPedId()
            DisableAllControlActions(0)
            for _, c in ipairs({ 1, 2, 199, 200, 249 }) do EnableControlAction(0, c, true) end -- câmara, menu de pausa e voz
            DisablePlayerFiring(PlayerId(), true)
            if GetEntityHealth(ped) ~= 101 then SetEntityHealth(ped, 101) end
            keepAnim(ped, carry and CARRIED or LYING)
        end
        local left = math.ceil((mine - GetGameTimer()) / 1000)
        if left > 0 then
            drawCenter(T('Renasces dentro de %d s'):format(left))
        elseif not Ruin.Screen() then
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
    if downUntil == mine then Ruin.GetUp() end
end)

--- Já não está no chão (client/ruin.lua, antes de renascer e ao sair da Ruína).
function Ruin.GetUp()
    downUntil = nil
    LocalPlayer.state:set('dead', false, false)
    SetEntityInvincible(PlayerPedId(), false)
    if not carry then return end
    carry = nil
    DetachEntity(PlayerPedId(), true, false)
end

-- ------------------------------------------------------------------ carregar

RegisterNetEvent('pvp:ruin:carry', function(data)
    local ped = PlayerPedId()
    if type(data) ~= 'table' then
        if not carry then return end
        local was = carry.role
        carry = nil
        if was == 'carrying' then
            StopAnimTask(ped, CARRYING[1], CARRYING[2], 2.0)
        else
            DetachEntity(ped, true, false)
            ClearPedTasksImmediately(ped)
        end
        return
    end
    if not Ruin.active then return end
    local mine = data
    carry = mine
    if mine.role == 'carried' then
        local player = GetPlayerFromServerId(mine.other)
        local other = player ~= -1 and GetPlayerPed(player) or 0
        if other == 0 then return end
        AttachEntityToEntity(ped, other, 0, 0.27, 0.15, 0.63, 0.5, 0.5, 180.0, false, false, false, false, 2, false)
        return -- a animação é a do ciclo de quem está no chão
    end
    while carry == mine and Ruin.active do
        ped = PlayerPedId()
        keepAnim(ped, CARRYING)
        AddTextEntry('ruinCarry', T('Pressione ~INPUT_VEH_DUCK~ para largar'))
        DisplayHelpTextThisFrame('ruinCarry', false)
        if IsControlJustPressed(0, X_CONTROL) or IsPedShooting(ped) then
            TriggerServerEvent('pvp:ruin:carry:stop')
            Wait(300)
        end
        Wait(0)
    end
end)

-- ------------------------------------------------------------------ corpos ao pé

local function scan()
    target = nil
    if not Ruin.active or Ruin.IsDead() or Ruin.Screen() or busy or carry or Ruin.IsWorking() or Ruin.IsRepairing() then return end
    local me = PlayerPedId()
    if IsPedInAnyVehicle(me, false) then return end
    local pos = GetEntityCoords(me)
    if Ruin.SafeZoneAt(pos.x, pos.y, pos.z) then return end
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

--- Há um corpo ao alcance, ou estou a mexer num? O E e o G são para ele, e não para o sítio de trabalho ou o carro que lá
--- estiver (com busy: a tecla que começou a reviver não pode também reparar o carro no mesmo instante).
function Ruin.IsCarrying() return carry ~= nil end -- a carregar ou a ser carregado
function Ruin.BodyNear() return target ~= nil or busy or carry ~= nil end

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

local function ask(name, data)
    local res = PVP.Localize(lib.callback.await(name, false, data))
    if type(res) == 'table' and res.ok then return res end
    Ruin.Feed(type(res) == 'table' and res.error or Config.Text.ServerError, 'error')
    return nil
end

local function rob(t)
    local res = ask('pvp:ruin:rob:start', { target = t.sid })
    if not res then return end
    local done = lib.progressCircle({
        label = T('A revistar...'), duration = (res.seconds or R.RobSeconds) * 1000, position = 'bottom',
        useWhileDead = false, allowRagdoll = false, allowFalling = false, canCancel = true,
        disable = { car = true, move = true, combat = true },
        anim = { dict = 'random@shop_robbery', clip = 'robbery_intro_loop_b' },
    })
    if not done then return end
    local open = ask('pvp:ruin:rob:open', { target = t.sid })
    if open then CreateThread(function() watchBody(open.at) end) end
end

local function revive(t)
    local res = ask('pvp:ruin:revive', { target = t.sid })
    if not res then return end
    TaskTurnPedToFaceEntity(PlayerPedId(), t.ped, 800)
    local done = lib.progressCircle({
        label = T('A reviver...'), duration = (res.seconds or R.ReviveSeconds) * 1000, position = 'bottom',
        useWhileDead = false, allowRagdoll = false, allowFalling = false, canCancel = true,
        disable = { car = true, move = true, combat = true },
        anim = { dict = 'mini@cpr@char_a@cpr_str', clip = 'cpr_pumpchest', flag = 1 },
    })
    if not done then TriggerServerEvent('pvp:ruin:revive:stop') end
end

RegisterNetEvent('pvp:ruin:reviveStop', function()
    if lib.progressActive() then lib.cancelProgress() end
end)

local function lift(t) ask('pvp:ruin:carry', { target = t.sid }) end

local function act(fn)
    local t = target
    if busy or not Ruin.active then return end
    if not t then return Ruin.Feed('Não há ninguém no chão ao pé de ti.', 'error') end
    busy, target = true, nil
    CreateThread(function()
        pcall(fn, t)
        busy = false
    end)
end

for name, fn in pairs({ revistar = rob, reviver = revive, carregar = lift }) do
    RegisterCommand(name, function()
        if not Ruin.active then return end
        if name == 'carregar' and carry and carry.role == 'carrying' then return TriggerServerEvent('pvp:ruin:carry:stop') end
        act(fn)
    end, false)
end

CreateThread(function()
    while true do
        if Ruin.active then scan() else target = nil end
        Wait(250)
    end
end)

CreateThread(function()
    while true do
        if target and Ruin.active and not busy and not Ruin.Screen() then
            local blue = Ruin.ZoneKind() == 'blue' -- na zona azul só se revive
            AddTextEntry('ruinRob', T(blue and '~INPUT_DETONATE~ reviver' or '~INPUT_PICKUP~ revistar~n~~INPUT_DETONATE~ reviver~n~~INPUT_VEH_HEADLIGHT~ carregar'))
            DisplayHelpTextThisFrame('ruinRob', false)
            if IsControlJustReleased(0, 47) then act(revive)
            elseif blue then -- nada
            elseif IsControlJustReleased(0, 38) then act(rob)
            elseif IsControlJustReleased(0, 74) then act(lift) end
            Wait(0)
        else
            Wait(250)
        end
    end
end)

-- ------------------------------------------------------------------ killfeed e /mortes

RegisterNetEvent('pvp:ruin:kill', function(k)
    if Ruin.active and type(k) == 'table' then PVP.SendUI('ruin:kill', k) end
end)

RegisterCommand('mortes', function()
    if not Ruin.active then return end
    local res = ask('pvp:ruin:deaths')
    if not res then return end
    if #res.killers == 0 then return Ruin.Feed('Ainda não te mataram.') end
    Ruin.Feed('Os últimos que te mataram:')
    for _, k in ipairs(res.killers) do Ruin.Feed(('%s (#%s)'):format(k.name, tostring(k.pid or '?'))) end
end, false)
