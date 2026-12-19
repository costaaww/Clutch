-- Hitmarker (Definições → Gameplay → Hitmarker, desligado por defeito): o dano que fazes aparece a flutuar onde acertas,
-- vermelho na vida e azul no colete, e desvanece (~2 s). Vale para todos os modos (partidas, tempestade, ruína...),
-- em jogadores e em NPCs/zombies. Copiado do hitmarker do LATINOS PVP (lobby/client/settings.lua): texto com os
-- natives do GTA (fonte 6, contorno, desvio aleatório), sem NUI nem sons.
local FADE = 2          -- alfa perdido por frame (255 → 0 em ~128 frames)
local RED = { 255, 0, 0 }
local BLUE = { 20, 174, 255 }

local known = {}   -- [ped] = { h = vida, a = colete } da última vez que o vimos
local texts = {}   -- números no ecrã: { pos, value, color, alpha, ox, oy }
local drawing = false

local function enabled() return PVP and PVP.Setting and PVP.Setting('hitmarker') == true end

local function snapshot(ped)
    known[ped] = { h = GetEntityHealth(ped), a = GetPedArmour(ped) }
end

-- Vida/colete dos peds por perto, para o primeiro tiro já ter com que comparar.
CreateThread(function()
    while true do
        if enabled() then
            local me = GetEntityCoords(PlayerPedId())
            local seen = {}
            for _, ped in ipairs(GetGamePool('CPed')) do
                if #(GetEntityCoords(ped) - me) < 200.0 then
                    seen[ped] = true
                    if not known[ped] then snapshot(ped) end
                end
            end
            for ped in pairs(known) do if not seen[ped] then known[ped] = nil end end
            Wait(500)
        else
            known = {}
            Wait(1000)
        end
    end
end)

local function drawLoop()
    if drawing then return end
    drawing = true
    CreateThread(function()
        while #texts > 0 do
            for i = #texts, 1, -1 do
                local t = texts[i]
                local onScreen, x, y = World3dToScreen2d(t.pos.x, t.pos.y, t.pos.z)
                if onScreen then
                    SetTextScale(0.0, 0.5)
                    SetTextFont(6)
                    SetTextProportional(true)
                    SetTextColour(t.color[1], t.color[2], t.color[3], t.alpha)
                    SetTextOutline()
                    SetTextCentre(true)
                    BeginTextCommandDisplayText('STRING')
                    AddTextComponentSubstringPlayerName(t.value)
                    EndTextCommandDisplayText(x + t.ox, y + t.oy)
                end
                t.alpha = t.alpha - FADE
                if t.alpha <= 0 then table.remove(texts, i) end
            end
            Wait(0)
        end
        drawing = false
    end)
end

local function addText(pos, value, color)
    local function jitter() return (math.random(2) == 1 and -1 or 1) * math.random() / 50 end
    texts[#texts + 1] = { pos = pos, value = tostring(value), color = color, alpha = 255, ox = jitter(), oy = jitter() }
    drawLoop()
end

local function rotationToDirection(rot)
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    return vector3(-math.sin(rz) * math.cos(rx), math.cos(rz) * math.cos(rx), math.sin(rx))
end

--- Onde mostrar o número: o ponto da mira se acertou na vítima, senão o osso atingido (ou o centro do ped).
local function hitPosition(victim)
    local cam = GetGameplayCamCoord()
    local ray = StartShapeTestRay(cam.x, cam.y, cam.z, cam + rotationToDirection(GetGameplayCamRot(0)) * 1000.0, -1, PlayerPedId(), 0)
    local _, hit, endCoords, _, entity = GetShapeTestResult(ray)
    if hit == 1 and entity == victim then return endCoords end
    local ok, bone = GetPedLastDamageBone(victim)
    if ok and bone then return GetPedBoneCoords(victim, bone, 0.0, 0.0, 0.0) end
    return GetEntityCoords(victim)
end

AddEventHandler('gameEventTriggered', function(name, data)
    if name ~= 'CEventNetworkEntityDamage' then return end
    local victim, attacker = data[1], data[2]
    if not victim or not DoesEntityExist(victim) or not IsEntityAPed(victim) then return end

    local before = known[victim]
    snapshot(victim) -- atualiza sempre (também com dano de outros), para o próximo tiro comparar bem
    if not before or attacker ~= PlayerPedId() or victim == attacker or not enabled() then return end

    local health, armour = GetEntityHealth(victim), GetPedArmour(victim)
    local dmgHealth = before.h - health
    if IsPedFatallyInjured(victim) and before.h > 100 and health < 100 then
        dmgHealth = before.h - 100 -- ao morrer a vida cai para 0: mostra só o que faltava até morrer (100)
    end
    local dmgArmour = before.a - armour
    if dmgHealth <= 0 and dmgArmour <= 0 then return end

    local pos = hitPosition(victim)
    if dmgHealth > 0 then addText(pos, math.floor(dmgHealth), RED) end
    if dmgArmour > 0 then addText(pos, math.floor(dmgArmour), BLUE) end
end)
