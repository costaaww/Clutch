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

-- ------------------------------------------------------------------ mira (aimbot, silent aim, magic bullet)

local A = C.Aim or {}
local DAMAGE_BULLET = 3

--- Ângulo (graus, no plano) entre para onde o ped está virado e a direção até ao ponto.
local function facingAngle(ped, to)
    local from, f = GetEntityCoords(ped), GetEntityForwardVector(ped)
    local dx, dy = to.x - from.x, to.y - from.y
    local len, flen = math.sqrt(dx * dx + dy * dy), math.sqrt(f.x * f.x + f.y * f.y)
    if len < 3.0 or flen < 0.01 then return nil end -- muito perto: o ângulo não diz nada
    local cos = math.max(-1.0, math.min(1.0, (f.x * dx + f.y * dy) / (len * flen)))
    return math.deg(math.acos(cos))
end

-- Linha de vista a sério: o HasEntityClearLosToEntity só liga o centro de um ped ao do outro e contava objetos, por isso
-- um tiro na cabeça por cima de um muro baixo, numa esquina ou através de uma rede dava "magic bullet" (20/12).
-- Agora: raios só contra o mundo (paredes, chão), da cabeça e da mão da arma do atirador (e meio metro para cada lado,
-- para quem espreita), até à cabeça, ao peito e à anca da vítima. Basta um raio livre para haver linha de vista.
local HEAD, RIGHT_HAND, SPINE, PELVIS = 31086, 57005, 24818, 11816
local LOS_WORLD = 1

local function rayClear(a, b, ignore)
    local handle = StartExpensiveSynchronousShapeTestLosProbe(a.x, a.y, a.z, b.x, b.y, b.z, LOS_WORLD, ignore, 4)
    local _, hit = GetShapeTestResult(handle)
    return not (hit == true or hit == 1)
end

local function canSee(attacker, victim)
    local head, hand = GetPedBoneCoords(attacker, HEAD, 0.0, 0.0, 0.0), GetPedBoneCoords(attacker, RIGHT_HAND, 0.0, 0.0, 0.0)
    local targets = {
        GetPedBoneCoords(victim, HEAD, 0.0, 0.0, 0.0),
        GetPedBoneCoords(victim, SPINE, 0.0, 0.0, 0.0),
        GetPedBoneCoords(victim, PELVIS, 0.0, 0.0, 0.0),
    }
    local d = targets[1] - head
    local len = math.sqrt(d.x * d.x + d.y * d.y)
    local side = len > 0.01 and vector3(-d.y / len * 0.5, d.x / len * 0.5, 0.0) or vector3(0.0, 0.0, 0.0)
    for _, from in ipairs({ head, hand, head + side, head - side }) do
        for _, to in ipairs(targets) do
            if rayClear(from, to, attacker) then return true end
        end
    end
    return false
end

-- Quando levo um tiro de outro jogador: havia linha de vista? estava virado para mim? O servidor só aceita isto se
-- também viu o acerto, e decide (server/anticheat.lua). Só se manda quando há algo estranho.
AddEventHandler('gameEventTriggered', function(name, args)
    if name ~= 'CEventNetworkEntityDamage' or type(args) ~= 'table' or not C.Enabled then return end
    if not (Game and Game.state and Game.state.phase == 'live') then return end
    local me, attacker = PlayerPedId(), args[2]
    if args[1] ~= me or not attacker or attacker == 0 or attacker == me or not DoesEntityExist(attacker) or not IsPedAPlayer(attacker) then return end
    local weapon = math.tointeger(tonumber(args[7])) or 0
    if weapon == 0 or try(GetWeaponDamageType, weapon) ~= DAMAGE_BULLET or IsPedInAnyVehicle(attacker, false) then return end
    local player = NetworkGetPlayerIndexFromPed(attacker)
    if player == -1 then return end
    local sid = GetPlayerServerId(player)
    local angle = facingAngle(attacker, GetEntityCoords(me))
    local close = #(GetEntityCoords(attacker) - GetEntityCoords(me)) < 6.0 -- encostados: os ossos atravessam paredes
    local los = close or IsPedInAnyVehicle(me, false) or canSee(attacker, me)
    if los and (not angle or angle < A.SilentAngle) then return end
    CreateThread(function()
        -- O atirador que espreita uma esquina ainda aparece atrás da parede uns ms (rede): volta a ver duas vezes.
        -- Só é "sem linha de vista" se nunca o viu.
        for _, wait in ipairs({ 150, 350 }) do
            if los then break end
            Wait(wait)
            if not DoesEntityExist(attacker) then return end
            los = canSee(attacker, PlayerPedId())
        end
        TriggerServerEvent('pvp:ac:hit', sid, los == true, angle)
    end)
end)

-- Aimbot de câmara: a mira roda muitos graus nos ms antes de um tiro. Lê-se a câmara a cada frame durante a ronda e,
-- ao disparar, manda o maior salto dos últimos SnapWindow ms. O servidor só conta se o tiro acertou num jogador.
local function angleDiff(a, b)
    local d = (a - b) % 360.0
    return d > 180.0 and 360.0 - d or d
end

CreateThread(function()
    local hist, lastSent = {}, 0
    while true do
        if C.Enabled and live() then
            local now, rot = GetGameTimer(), GetGameplayCamRot(2)
            hist[#hist + 1] = { at = now, x = rot.x, z = rot.z }
            while hist[1] and now - hist[1].at > (A.SnapWindow or 80) do table.remove(hist, 1) end
            if IsPedShooting(PlayerPedId()) and now - lastSent > 250 then
                local worst = 0.0
                for _, h in ipairs(hist) do
                    local dz, dx = angleDiff(rot.z, h.z), angleDiff(rot.x, h.x)
                    worst = math.max(worst, math.sqrt(dz * dz + dx * dx))
                end
                if worst >= (A.SnapAngle or 35.0) then
                    lastSent = now
                    TriggerServerEvent('pvp:ac:snap', worst)
                end
            end
            Wait(0)
        else
            hist = {}
            Wait(500)
        end
    end
end)

-- Gravação do ecrã (só de quem o servidor marcou como suspeito): frames pequenos dos últimos segundos, em memória.
local recordUntil, frames, recording = 0, {}, false

RegisterNetEvent('pvp:ac:record', function(seconds)
    if not A.Clips then return end -- gravação desligada (Config.Anticheat.Aim.Clips)
    recordUntil = math.max(recordUntil, GetGameTimer() + (tonumber(seconds) or 60) * 1000)
    if recording then return end
    recording = true
    CreateThread(function()
        local every = math.floor(1000 / math.max(1, A.ClipFps or 3))
        local keep = ((A.ClipSeconds or 10) + 3) * 1000
        while GetGameTimer() < recordUntil do
            local started = GetGameTimer()
            local img = PVP.CaptureScreen and PVP.CaptureScreen(A.ClipWidth, A.ClipQuality)
            if img then frames[#frames + 1] = { at = started, img = img } end
            while frames[1] and started - frames[1].at > keep do table.remove(frames, 1) end
            Wait(math.max(0, every - (GetGameTimer() - started)))
        end
        recording, frames = false, {}
    end)
end)

-- Report feito: manda os últimos segundos (mais 2 s depois, para se ver o resultado do tiro).
RegisterNetEvent('pvp:ac:clip', function(reportId, seconds)
    CreateThread(function()
        Wait(2000)
        local now, out = GetGameTimer(), {}
        local span = ((tonumber(seconds) or 10) + 2) * 1000
        for _, f in ipairs(frames) do
            if now - f.at <= span then out[#out + 1] = { t = f.at - now, img = f.img } end
        end
        if #out > 0 then TriggerLatentServerEvent('pvp:ac:clip', 600000, reportId, out) end
    end)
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
