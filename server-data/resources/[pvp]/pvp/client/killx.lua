-- X vermelho na mira no instante do abate (pedido do Antonio, 21/12).
-- O GTA só desenha o X dele quando a morte acontece no jogo de quem dispara. Com o antitank (Config.Game.AntiTank)
-- quem leva o headshot é que se mata no próprio jogo, por isso o X chegava tarde ou nem chegava. Aqui o jogo de
-- quem dispara repete as mesmas contas do antitank (arma, osso da cabeça, distância) e mostra o X logo no tiro.
-- Mortes normais ficam com o X do próprio GTA (não se desenha um segundo por cima).

local AT = Config.Game.AntiTank or {}
local DIST, HEAD = {}, {}
for name, dist in pairs(AT.HeadshotDistance or {}) do DIST[GetHashKey(name) & 0xFFFFFFFF] = dist end
for _, b in ipairs(AT.Bones or { 31086, 12844 }) do HEAD[b] = true end

--- "KILLED nome" por baixo da mira, em todos os modos (FFA, partidas e Ruína), se estiver ligado nas Definições.
--- update: o aviso já apareceu no momento do abate; só acerta o nome.
function PVP.KillName(victim, update)
    if type(victim) ~= 'string' or victim == '' or PVP.Setting('killName') == false then return end
    PVP.SendUI('killname', { victim = victim, update = update == true })
end

local shown = {} -- [ped da vítima] = GetGameTimer(): um X por abate, mesmo com vários tiros na mesma frame

local function inPlay()
    if Ffa and Ffa.active then return 'ffa' end
    if Game and Game.active and Game.state and Game.state.phase == 'live' and Game.state.myTeam then return 'game' end
    return nil
end

AddEventHandler('gameEventTriggered', function(name, args)
    if name ~= 'CEventNetworkEntityDamage' or not AT.Enabled then return end
    local mode = inPlay()
    if not mode then return end
    local me = PlayerPedId()
    local victim, attacker = args[1], args[2]
    if attacker ~= me or not victim or victim == me or not DoesEntityExist(victim) then return end
    if not IsEntityAPed(victim) or not IsPedAPlayer(victim) then return end
    if args[6] == 1 then return end -- o GTA já deu a morte neste jogo: ele próprio mostra o X
    local weapon = (tonumber(args[7]) or 0) & 0xFFFFFFFF
    local maxDist = DIST[weapon]
    if not maxDist then
        weapon = GetSelectedPedWeapon(me) & 0xFFFFFFFF
        maxDist = DIST[weapon]
        if not maxDist then return end
    end
    local hit, bone = GetPedLastDamageBone(victim)
    if not hit or not HEAD[bone] then return end
    if #(GetPedBoneCoords(victim, bone, 0.0, 0.0, 0.0) - GetEntityCoords(me)) > maxDist then return end
    local now = GetGameTimer()
    if shown[victim] and now - shown[victim] < 1500 then return end
    if mode == 'game' then
        local id = GetPlayerServerId(NetworkGetPlayerIndexFromPed(victim))
        if not id or id <= 0 or Game.TeammateIds()[id] then return end
    end
    shown[victim] = now
    PVP.SendUI('killx', true)
end)
