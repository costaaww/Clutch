-- Anti-batota (client): o que só o próprio jogo vê. Só verifica durante uma ronda ao vivo, vivo e a pé
-- (no lobby, na compra, a ver um colega ou com a staff a assistir há invencibilidade/invisibilidade legítimas).
-- O servidor decide o castigo (server/anticheat.lua); daqui só saem relatórios, o sinal de vida e a lista de recursos.
local C = Config.Anticheat
local L = C.Limits

local sent = {}
local function report(kind, detail)
    local now = GetGameTimer()
    if sent[kind] and now - sent[kind] < 1500 then return end
    sent[kind] = now
    TriggerServerEvent('pvp:ac:report', kind, detail)
end

--- Chama um native sem rebentar se ele não existir nesta versão do jogo.
local function try(native, ...)
    if type(native) ~= 'function' then return nil end
    local ok, a, b, c, d, e, f, g, h, i = pcall(native, ...)
    if ok then return a, b, c, d, e, f, g, h, i end
end

local function live()
    return Game and Game.IsAlive and Game.IsAlive() and Game.state and Game.state.phase == 'live'
end

local floatSince -- GetGameTimer() desde que está parado no ar

local function check()
    local ped, player = PlayerPedId(), PlayerId()
    if IsEntityDead(ped) or IsPedFatallyInjured(ped) then floatSince = nil return end

    -- Godmode: invencível, sem poder levar dano ou com proofs (o jogo só põe proofs nos carros fixos).
    if try(GetPlayerInvincible, player) == true or try(GetPlayerInvincible_2, player) == true then
        report('godmode', 'SetPlayerInvincible')
    elseif try(GetEntityCanBeDamaged, ped) == false then
        report('godmode', 'SetEntityCanBeDamaged(false)')
    else
        local _, bullet, fire, explosion, collision, melee = try(GetEntityProofs, ped)
        if bullet == true or explosion == true or melee == true then
            report('godmode', ('proofs bala=%s explosão=%s corpo=%s'):format(tostring(bullet), tostring(explosion), tostring(melee)))
        end
    end
    local defense = try(GetPlayerWeaponDefenseModifier, player)
    if defense and math.abs(defense - 1.0) > 0.05 then report('godmode', ('defesa a armas %.2f'):format(defense)) end

    -- Vida/colete acima do máximo (SetEntityMaxHealth/SetEntityHealth dos menus).
    local health, maxHealth, armour = GetEntityHealth(ped), GetEntityMaxHealth(ped), GetPedArmour(ped)
    if health > L.MaxHealth or maxHealth > L.MaxHealth or armour > L.MaxArmour then
        report('health', ('vida %d/%d, colete %d'):format(health, maxHealth, armour))
    end

    -- Multiplicadores de dano (o jogo põe tudo a 1,0 no início da partida).
    local dmg = try(GetPlayerWeaponDamageModifier, player)
    local melee = try(GetPlayerMeleeWeaponDamageModifier, player)
    local weapon = GetSelectedPedWeapon(ped)
    local wdmg = try(GetWeaponDamageModifier, weapon)
    if (dmg and dmg > L.DamageModifier) or (melee and melee > L.DamageModifier) or (wdmg and wdmg > L.DamageModifier) then
        report('damage', ('jogador %.2f, corpo a corpo %.2f, arma %.2f'):format(dmg or 1, melee or 1, wdmg or 1))
    end

    -- Invisível.
    if not IsEntityVisible(ped) or GetEntityAlpha(ped) < 100 then
        report('invisible', ('visível=%s alpha=%d'):format(tostring(IsEntityVisible(ped)), GetEntityAlpha(ped)))
    end

    -- Ninguém deita o jogador abaixo por o empurrar.
    SetPedCanRagdollFromPlayerImpact(ped, false)

    -- NoClip: colisão desligada, ou parado no ar sem estar a cair/saltar/trepar (a voar).
    if IsPedInAnyVehicle(ped, true) then floatSince = nil return end
    if try(GetEntityCollisionDisabled, ped) == true then report('noclip', 'colisão desligada') end
    local vz = GetEntityVelocity(ped).z
    local floating = IsEntityInAir(ped) and not IsPedFalling(ped) and not IsPedRagdoll(ped) and not IsPedJumping(ped)
        and not IsPedClimbing(ped) and not IsPedVaulting(ped) and not IsPedInParachuteFreeFall(ped)
        and GetPedParachuteState(ped) == -1 and math.abs(vz) < 0.6 and GetEntityHeightAboveGround(ped) > 2.5
    if not floating then floatSince = nil return end
    local now = GetGameTimer()
    floatSince = floatSince or now
    if now - floatSince > L.FloatTime then
        report('noclip', ('parado no ar a %.1f m do chão'):format(GetEntityHeightAboveGround(ped)))
        floatSince = now
    end
end

CreateThread(function()
    while true do
        Wait(250)
        if C.Enabled and live() then check() else floatSince = nil end
    end
end)

-- Sinal de vida: se as threads deste ficheiro forem mortas (executor), o servidor deixa de o receber.
-- Primeiro também manda a lista de recursos do jogo (um que o servidor não tem foi injetado).
CreateThread(function()
    while not NetworkIsPlayerActive(PlayerId()) do Wait(500) end
    Wait(5000)
    local list = {}
    for i = 0, GetNumResources() - 1 do
        local name = GetResourceByFindIndex(i)
        if name then list[#list + 1] = name end
    end
    TriggerServerEvent('pvp:ac:resources', list)
    while true do
        TriggerServerEvent('pvp:ac:hb')
        Wait(C.Heartbeat * 1000)
    end
end)

AddEventHandler('onClientResourceStart', function(name)
    if name ~= GetCurrentResourceName() then TriggerServerEvent('pvp:ac:resourceStart', name) end
end)

AddEventHandler('onClientResourceStop', function(name)
    if name ~= GetCurrentResourceName() then TriggerServerEvent('pvp:ac:resourceStop', name) end
end)
