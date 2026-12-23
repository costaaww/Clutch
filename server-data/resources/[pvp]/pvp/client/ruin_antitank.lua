-- Ruína (client): anti tank. Um tiro na cabeça de outro jogador mata logo e tira o colete, com qualquer arma e a qualquer
-- distância (nas partidas depende da arma: Config.Game.AntiTank). Os socos e os atropelamentos não contam.
-- Corre no jogo de quem leva o tiro. O servidor já cancela antes os tiros nas safe zones, entre colegas da squad, na zona
-- azul e de dentro de carros; o que se confirma aqui é por cima disso. A morte segue o caminho normal (server/ruin.lua):
-- fica no chão, conta para as estatísticas e aparece no killfeed.
local HEAD = {}
for _, b in ipairs((Config.Game.AntiTank or {}).Bones or { 31086, 12844 }) do HEAD[b] = true end
local IGNORE = {}
for _, name in ipairs({ 'WEAPON_UNARMED', 'WEAPON_RUN_OVER_BY_CAR', 'WEAPON_RAMMED_BY_CAR', 'WEAPON_FALL' }) do
    IGNORE[GetHashKey(name) & 0xFFFFFFFF] = true
end

local tank -- { id, at }: quem me deu o tiro na cabeça que me matou

local function isDead(ped) return IsEntityDead(ped) or IsPedFatallyInjured(ped) end

local function hitHead(ped)
    local hit, bone = GetPedLastDamageBone(ped)
    return hit and HEAD[bone] == true
end

--- Id do servidor do jogador que é este ped, ou nil.
local function playerOf(ped)
    if not ped or ped == 0 or not DoesEntityExist(ped) or not IsEntityAPed(ped) or not IsPedAPlayer(ped) then return nil end
    local id = GetPlayerServerId(NetworkGetPlayerIndexFromPed(ped))
    return id and id > 0 and id or nil
end

--- Quem me matou com um tiro na cabeça, para o aviso ao servidor (o GTA não sabe: fui eu a pôr a vida a 0).
function Ruin.TankKiller()
    local t = tank
    tank = nil
    return t and GetGameTimer() - t.at < 3000 and t.id or nil
end

AddEventHandler('entityDamaged', function(victim, attacker, weapon)
    if not Ruin.active or not Config.Ruin.AntiTank then return end
    local me = PlayerPedId()
    if victim ~= me or attacker == me or Ruin.IsDead() or isDead(me) or Ruin.IsProtected() or Ruin.StaffHidden() then return end
    if IGNORE[(tonumber(weapon) or 0) & 0xFFFFFFFF] or not hitHead(me) then return end
    local id = playerOf(attacker)
    if not id or Ruin.IsSquadmate(id) then return end
    tank = { id = id, at = GetGameTimer() }
    SetPedArmour(me, 0)
    SetEntityHealth(me, 0)
    Ruin.Died()
end)

-- X de abate na mira. O GTA só o mostra quando a morte acontece no jogo de quem dispara; no anti tank acontece no jogo de
-- quem leva o tiro. Espera-se que ela chegue cá, para nunca mostrar um X de quem não morreu.
local watching = {}

AddEventHandler('gameEventTriggered', function(name, args)
    if not Ruin.active or not Config.Ruin.AntiTank or name ~= 'CEventNetworkEntityDamage' or type(args) ~= 'table' then return end
    local victim, attacker = args[1], args[2]
    local me = PlayerPedId()
    if attacker ~= me or victim == me or args[6] == 1 or watching[victim] then return end
    if not playerOf(victim) or isDead(victim) or not hitHead(victim) then return end
    watching[victim] = true
    CreateThread(function()
        local untilAt = GetGameTimer() + 800
        while Ruin.active and GetGameTimer() < untilAt and DoesEntityExist(victim) do
            if isDead(victim) then PVP.SendUI('killx', true) break end
            Wait(0)
        end
        watching[victim] = nil
    end)
end)
