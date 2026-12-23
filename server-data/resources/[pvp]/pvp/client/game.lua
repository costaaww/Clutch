-- Gameplay (client): spawn, zona, deteção da própria morte, consumíveis e HUD.
-- O servidor decide tudo (rondas, armas, quantidades); o client só executa e reporta a sua morte.
Game = { active = false, state = nil }

local cfg = Config.Game
local ITEMS = {}
for _, def in ipairs(cfg.Items) do ITEMS[def.id] = def end

local zone            -- { center, radius }
local storm           -- tempestade desta ronda: { zones, liveAt = GetGameTimer() do início da ronda ao vivo (ou nil) }
local SC = Config.Storm

--- Zona da tempestade agora (ou nil fora do modo tempestade). Na compra é a zona inicial, já com a seguinte marcada.
--- Parede da tempestade em quadriculado: linhas verticais a cada Cell metros ao longo do círculo e anéis horizontais
--- a cada Cell metros de altura. Só o arco perto da câmara; as linhas desvanecem com a distância.
-- Parede da tempestade: cópia da config que /pvpparede pode mudar em jogo (só no teu cliente).
local wallOpts = {}
local function resetWallOpts()
    local w = SC.Wall
    wallOpts = {
        color = { w.Color[1], w.Color[2], w.Color[3] }, alpha = w.Alpha or 200,
        fillColor = { (w.FillColor or w.Color)[1], (w.FillColor or w.Color)[2], (w.FillColor or w.Color)[3] }, fill = w.Fill or 0,
        glow = w.GlowColor and { w.GlowColor[1], w.GlowColor[2], w.GlowColor[3] } or nil,
    }
end
resetWallOpts()

--- Opacidade pela distância à câmara: total até 60 % do Range e depois cai até 0 no fim do Range.
local function wallFade(d, range)
    local k = d / range
    if k <= 0.6 then return 1.0 end
    return math.max(0.0, 1.0 - (k - 0.6) / 0.4)
end

local function drawStormWall(s, groundZ)
    local w, o = SC.Wall, wallOpts
    local cell, range, height = w.Cell or 10.0, w.Range or 180.0, w.Height or 150.0
    local cam = GetFinalRenderedCamCoord()
    local dx, dy = cam.x - s.x, cam.y - s.y
    local camDist = math.sqrt(dx * dx + dy * dy)
    if math.abs(camDist - s.r) > range then return end

    local base = groundZ - 30.0
    local top = groundZ + height
    local cr, cg, cb = o.color[1], o.color[2], o.color[3]
    local fr, fg, fb = o.fillColor[1], o.fillColor[2], o.fillColor[3]
    local steps = math.max(12, math.ceil(2 * math.pi * s.r / cell))
    local step = 2 * math.pi / steps
    local levels = math.floor((top - base) / cell)

    -- Pontos do círculo perto da câmara (com o desvanecimento de cada um, 0-1).
    local pts = {}
    for i = 0, steps - 1 do
        local a = i * step
        local px, py = s.x + math.cos(a) * s.r, s.y + math.sin(a) * s.r
        local ex, ey = px - cam.x, py - cam.y
        local d = math.sqrt(ex * ex + ey * ey)
        if d < range then pts[i] = { px, py, wallFade(d, range) } end
    end

    for i, p in pairs(pts) do
        local q = pts[(i + 1) % steps]
        if p[3] > 0 and q then
            local f = math.min(p[3], q[3])
            local la = math.floor(o.alpha * f)
            DrawLine(p[1], p[2], base, p[1], p[2], top, cr, cg, cb, la)
            for l = 0, levels do
                local z = base + l * cell
                DrawLine(p[1], p[2], z, q[1], q[2], z, cr, cg, cb, la)
            end
            if o.fill > 0 then
                -- Véu: nunca abaixo de 40 % da opacidade dele enquanto estiver dentro do Range.
                local fa = math.floor(o.fill * math.max(0.4, f))
                DrawPoly(p[1], p[2], base, q[1], q[2], base, q[1], q[2], top, fr, fg, fb, fa)
                DrawPoly(p[1], p[2], base, q[1], q[2], top, p[1], p[2], top, fr, fg, fb, fa)
                DrawPoly(q[1], q[2], top, q[1], q[2], base, p[1], p[2], base, fr, fg, fb, fa) -- verso (visto de fora)
                DrawPoly(p[1], p[2], top, q[1], q[2], top, p[1], p[2], base, fr, fg, fb, fa)
            end
            if o.glow then
                -- Faixa brilhante junto ao chão (até 3 m) e três linhas claras: marca bem onde a zona acaba.
                local gr, gg, gb = o.glow[1], o.glow[2], o.glow[3]
                local g0, g1 = groundZ - 2.0, groundZ + 3.0
                local ga = math.floor(170 * f)
                DrawPoly(p[1], p[2], g0, q[1], q[2], g0, q[1], q[2], g1, gr, gg, gb, ga)
                DrawPoly(p[1], p[2], g0, q[1], q[2], g1, p[1], p[2], g1, gr, gg, gb, ga)
                DrawPoly(q[1], q[2], g1, q[1], q[2], g0, p[1], p[2], g0, gr, gg, gb, ga)
                DrawPoly(p[1], p[2], g1, q[1], q[2], g1, p[1], p[2], g0, gr, gg, gb, ga)
                for _, z in ipairs({ groundZ + 0.5, groundZ + 1.5, groundZ + 3.0 }) do
                    DrawLine(p[1], p[2], z, q[1], q[2], z, 255, 255, 255, math.floor(230 * f))
                end
            end
        end
    end
end

-- Zona da partida para quem assiste (staff e casters, client/admin.lua): o mesmo desenho que os jogadores veem, a
-- partir do estado que o servidor manda no spectatorState. Só desenha: sem dano, sem minimapa, sem tinta no ecrã.
local specStorm -- { zones, liveAt, z }

function Game.SetSpectatorStorm(data, z)
    if type(data) == 'table' and type(data.zones) == 'table' and data.zones[1] then
        specStorm = { zones = data.zones, liveAt = data.elapsed and (GetGameTimer() - data.elapsed) or nil, z = tonumber(z) or 0.0 }
    else
        specStorm = nil
    end
end

--- Desenha a zona (chamar a cada frame) e devolve o estado dela (para o aviso "Zona a fechar"), ou nil.
function Game.DrawSpectatorStorm()
    if not specStorm then return nil end
    local s
    if specStorm.liveAt then
        s = Storm.At(specStorm.zones, SC.Phases, GetGameTimer() - specStorm.liveAt)
    else
        local z = specStorm.zones[1]
        s = { x = z.x, y = z.y, r = z.r, phase = 0, shrinking = false, next = specStorm.zones[2], damage = 0 }
    end
    if s and s.r and s.r > 0.5 then drawStormWall(s, specStorm.z + 0.0) end
    return s
end

function Game.StormNow()
    if not storm then return nil end
    if not storm.liveAt then
        local z = storm.zones[1]
        return { x = z.x, y = z.y, r = z.r, phase = 0, shrinking = false, next = storm.zones[2], damage = 0 }
    end
    return Storm.At(storm.zones, SC.Phases, GetGameTimer() - storm.liveAt)
end
local buyOpen = false -- menu de compra (tecla B) aberto
local alive = false
local damagers = {}   -- server ids que me acertaram nesta vida (assistências)
local headKill       -- antitank: { attacker, weapon, at } do headshot que me matou
local using = false

--- Para o anti-batota (client/anticheat.lua): vivo numa partida e a jogar (não a ver um colega).
function Game.IsAlive() return Game.active and alive end

local function isDead(ped)
    return IsEntityDead(ped) or IsPedFatallyInjured(ped)
end

-- Ossos que contam como cabeça (Config.Game.AntiTank.Bones): o antitank e o headshot do killfeed.
local HEAD_BONES = {}
for _, b in ipairs((Config.Game.AntiTank or {}).Bones or { 31086, 12844 }) do HEAD_BONES[b] = true end
local function isHeadBone(bone) return bone ~= nil and HEAD_BONES[bone] == true end

local function resurrect(pos)
    NetworkResurrectLocalPlayer(pos.x, pos.y, pos.z, 0.0, 0, false)
    TriggerEvent('esx:onPlayerSpawn') -- o ESX volta a marcar o jogador como vivo
    return PlayerPedId()
end

-- Modo espectador: depois de morrer segue um colega de equipa vivo (como no Valorant, só a própria equipa).
local spectating -- server id do colega observado

local function aliveTeammates()
    local s, list = Game.state, {}
    if not s then return list end
    local me = GetPlayerServerId(PlayerId())
    for _, p in ipairs(s.teams[s.myTeam] or {}) do
        if p.alive and not p.left and p.id ~= me then list[#list + 1] = p end
    end
    return list
end

local function spectate(target)
    local player = target and GetPlayerFromServerId(target.id) or -1
    local ped = player ~= -1 and GetPlayerPed(player) or 0
    if ped ~= 0 then
        NetworkSetInSpectatorMode(true, ped)
        spectating = target.id
        PVP.SendUI('game:spectate', { name = target.name })
    else
        if spectating then NetworkSetInSpectatorMode(false, PlayerPedId()) end
        spectating = nil
        PVP.SendUI('game:spectate', false)
    end
end

--- Passa ao colega seguinte (dir = 1) ou anterior (dir = -1); sem colegas vivos sai do modo espectador.
local function cycleSpectate(dir)
    local list = aliveTeammates()
    if #list == 0 then return spectate(nil) end
    local index = 0
    for i, p in ipairs(list) do
        if p.id == spectating then index = i end
    end
    if index == 0 then return spectate(list[1]) end
    spectate(list[(index - 1 + dir) % #list + 1])
end

local function reportDeath(ped)
    alive = false
    SetTimeout(2000, function()
        if Game.active and not alive and not spectating then cycleSpectate(1) end
    end)
    local killerId
    local source = GetPedSourceOfDeath(ped)
    if source ~= 0 and source ~= ped and IsEntityAPed(source) and IsPedAPlayer(source) then
        killerId = GetPlayerServerId(NetworkGetPlayerIndexFromPed(source))
    end
    local hit, bone = GetPedLastDamageBone(ped)
    local weapon, headshot = GetPedCauseOfDeath(ped), hit and isHeadBone(bone)
    -- Morte pelo antitank: o GTA pode não saber quem matou (foi o meu jogo a aplicar o dano).
    if headKill and GetGameTimer() - headKill.at < 3000 then
        killerId, weapon, headshot = killerId or headKill.attacker, headKill.weapon, true
    end
    headKill = nil
    local assists = {}
    for id in pairs(damagers) do
        if id ~= killerId then assists[#assists + 1] = id end
    end
    TriggerServerEvent('pvp:game:died', killerId, weapon, headshot, assists)
end

-- Controlos nativos de troca de arma (roda, teclas 1–9, roda do rato): a troca faz-se só pela barra 1/2.
local UNARMED = GetHashKey('WEAPON_UNARMED') & 0xFFFFFFFF
-- 140/141/142: ataques corpo a corpo (a coronhada com a arma na mão, tecla R)
local WEAPON_CONTROLS = { 37, 14, 15, 16, 17, 157, 158, 159, 160, 161, 162, 163, 164, 165, 140, 141, 142 }

local KNIFE = Weapons.ById[Weapons.Knife].hashKey
local MELEE_CONTROLS = { [140] = true, [141] = true, [142] = true }

--- Ranhura da arma na mão: 'primary', 'pistol', 'knife' ou nil (desarmado/outra).
local function heldSlot(ped)
    local s = Game.state
    local held = GetSelectedPedWeapon(ped) & 0xFFFFFFFF
    if not s then return nil end
    if held == KNIFE then return 'knife' end
    for _, slot in ipairs({ 'primary', 'pistol' }) do
        local w = s.economy[slot] and Weapons.ById[s.economy[slot]]
        if w and w.hashKey == held then return slot end
    end
end

--- Reserva extra de balas: o GTA corta a munição de cada arma no máximo dele (ex.: 250). O que a config dá acima disso
--- (shared/weapons.lua, ammo) fica guardado aqui e vai sendo reposto com AddAmmoToPed quando a munição baixa.
--- Recomeça em cada ronda (pvp:game:spawn); cada arma é contada na primeira vez que a pegas na ronda.
local AMMO_BY_HASH = {}
for _, w in ipairs(Weapons.List) do
    if (w.ammo or 0) > 0 then AMMO_BY_HASH[GetHashKey(w.hash) & 0xFFFFFFFF] = w.ammo end
end
local extraAmmo = {}

local function topUpAmmo(ped, hash, total)
    local key = hash & 0xFFFFFFFF
    if extraAmmo[key] == nil then
        local ok, max = GetMaxAmmo(ped, hash)
        extraAmmo[key] = (ok and AMMO_BY_HASH[key]) and math.max(0, AMMO_BY_HASH[key] - max) or 0
    end
    local extra = extraAmmo[key]
    if extra > 0 then
        local ok, max = GetMaxAmmo(ped, hash)
        if ok and total < max then
            local add = math.min(extra, max - total)
            AddAmmoToPed(ped, hash, add)
            extraAmmo[key] = extra - add
            total = total + add
        end
    end
    return total, extraAmmo[key]
end

--- Vida (0–100), colete e munição da arma na mão, para o HUD da NUI (a reserva inclui a reserva extra).
local function vitals(ped)
    local maxHealth = GetEntityMaxHealth(ped)
    local hp = math.max(0, math.floor((GetEntityHealth(ped) - 100) * 100 / math.max(1, maxHealth - 100) + 0.5))
    local data = { hp = alive and hp or 0, armour = GetPedArmour(ped) }
    local hash = GetSelectedPedWeapon(ped)
    if (hash & 0xFFFFFFFF) ~= UNARMED and (hash & 0xFFFFFFFF) ~= KNIFE then
        local _, clip = GetAmmoInClip(ped, hash)
        local total, extra = GetAmmoInPedWeapon(ped, hash), 0
        if alive then total, extra = topUpAmmo(ped, hash, total) end
        data.clip = clip
        data.reserve = math.max(0, total - clip) + extra
    end
    return data
end

--- O que este jogador publica para quem o está a observar (statebag pvpHud, replicado): munição, arma na mão, armas
--- compradas e consumíveis. Vida e colete não vão aqui: o OneSync já os sincroniza no ped.
local function publicHud(v, slot)
    local s = Game.state
    local items = {}
    for _, i in ipairs(s and s.items or {}) do items[i.id] = i.count end
    return { hp = v.hp, armour = v.armour, clip = v.clip, reserve = v.reserve, slot = slot,
        primary = s and s.economy.primary or nil, pistol = s and s.economy.pistol or nil, items = items }
end

local function hudKey(t)
    local parts = { t.hp, t.armour, tostring(t.clip), tostring(t.reserve), tostring(t.slot), tostring(t.primary), tostring(t.pistol) }
    for _, i in ipairs(Game.state and Game.state.items or {}) do parts[#parts + 1] = i.id .. '=' .. tostring(t.items[i.id]) end
    return table.concat(parts, ':')
end

--- HUD de outro jogador (modo espectador, também o dos admins): vida e colete lidos do ped dele, o resto do pvpHud.
function Game.RemoteHud(serverId)
    local player = GetPlayerFromServerId(serverId)
    local ped = player ~= -1 and GetPlayerPed(player) or 0
    local pub = Player(serverId).state.pvpHud or {}
    -- Sem ped (longe demais para o OneSync o enviar): usa a vida e o colete que o jogador publicou.
    local v = { hp = pub.hp or 0, armour = pub.armour or 0, clip = pub.clip, reserve = pub.reserve }
    if ped ~= 0 and DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) then
        local maxHealth = GetEntityMaxHealth(ped)
        v.hp = math.min(100, math.max(0, math.floor((GetEntityHealth(ped) - 100) * 100 / math.max(1, maxHealth - 100) + 0.5)))
        v.armour = GetPedArmour(ped)
    end
    return v, pub
end

--- Vida e colete dos colegas para o painel do canto superior esquerdo. Lidos do pvpHud que cada um publica (funciona a
--- qualquer distância, mesmo sem o ped do colega neste client). [server id] = { hp, armour }.
local function matesVitals()
    local s, out = Game.state, {}
    if not s then return out end
    local me = GetPlayerServerId(PlayerId())
    for _, p in ipairs(s.teams[s.myTeam] or {}) do
        if p.id ~= me then
            local pub = p.alive and not p.left and Player(p.id).state.pvpHud or nil
            out[tostring(p.id)] = { hp = pub and pub.hp or (p.alive and not p.left and 100 or 0), armour = pub and pub.armour or 0 }
        end
    end
    return out
end

--- Nome dos colegas de equipa vivos por cima da cabeça (chamada em todos os frames).
local function drawTeammateNames()
    local s = Game.state
    if not s then return end
    local me = GetPlayerServerId(PlayerId())
    for _, p in ipairs(s.teams[s.myTeam] or {}) do
        if p.alive and not p.left and p.id ~= me then
            local player = GetPlayerFromServerId(p.id)
            local ped = player ~= -1 and GetPlayerPed(player) or 0
            if ped ~= 0 and DoesEntityExist(ped) then
                local pos = GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.0) -- SKEL_Head
                SetDrawOrigin(pos.x, pos.y, pos.z + 0.4, 0)
                SetTextFont(4)
                SetTextScale(0.0, 0.38)
                SetTextColour(255, 255, 255, 235)
                SetTextOutline()
                SetTextCentre(true)
                BeginTextCommandDisplayText('STRING')
                AddTextComponentSubstringPlayerName(p.name or '')
                EndTextCommandDisplayText(0.0, 0.0)
                ClearDrawOrigin()
            end
        end
    end
end

--- Dano normal do GTA. NÃO usar NetworkSetFriendlyFireOption(false) / equipas do GTA: em FiveM isso corta o dano entre
--- TODOS os jogadores (o servidor nem recebe o weaponDamageEvent). O fogo amigo é rejeitado no servidor.
--- Colegas de equipa: neste client a cópia deles não leva dano nenhum, por isso um tiro num colega nunca o deita só no
--- ecrã de quem dispara. É local (não muda nada para os adversários nem no servidor).
local protectedMates = {} -- [ped] = true, para repor no fim da partida

local function teammateIds()
    local s, ids = Game.state, {}
    if not s or not s.myTeam then return ids end
    for _, p in ipairs(s.teams[s.myTeam] or {}) do ids[p.id] = true end
    return ids
end
Game.TeammateIds = teammateIds -- client/killx.lua: o X de abate nunca aparece num colega

-- Contorno dos colegas vivos (Config.Game.TeammateOutline): visível através de carros e paredes. Nunca em adversários
-- nem em mim; ao observar, o colega observado também fica sem contorno (é a câmara dele).
local outlined = {} -- [ped] = true
local mateBlips = {} -- [ped] = blip: colegas no minimapa (modo tempestade)
local farBlips = {}  -- [server id] = blip: colegas longe (sem ped aqui), pela posição que o servidor manda a cada 1 s

local function clearFarBlips(keep)
    for id, blip in pairs(farBlips) do
        if not (keep and keep[id]) then
            if DoesBlipExist(blip) then RemoveBlip(blip) end
            farBlips[id] = nil
        end
    end
end

RegisterNetEvent('pvp:game:matePos', function(list)
    if not Game.active or type(list) ~= 'table' then return clearFarBlips() end
    local me, keep = tostring(GetPlayerServerId(PlayerId())), {}
    for id, p in pairs(list) do
        local sid = math.tointeger(tonumber(id))
        local player = sid and GetPlayerFromServerId(sid) or -1
        local near = player ~= -1 and DoesEntityExist(GetPlayerPed(player))
        if id ~= me and not near and type(p) == 'table' and tonumber(p[1]) and tonumber(p[2]) then
            keep[id] = true
            local blip = farBlips[id]
            if not blip or not DoesBlipExist(blip) then
                blip = AddBlipForCoord(p[1] + 0.0, p[2] + 0.0, 0.0)
                SetBlipSprite(blip, 1)
                SetBlipColour(blip, Config.Storm.MateBlipColour)
                SetBlipScale(blip, 0.8)
                SetBlipAsShortRange(blip, false)
                farBlips[id] = blip
            else
                SetBlipCoords(blip, p[1] + 0.0, p[2] + 0.0, 0.0)
            end
        end
    end
    clearFarBlips(keep)
end)

local function clearOutlines()
    for ped in pairs(outlined) do
        if DoesEntityExist(ped) then SetEntityDrawOutline(ped, false) end
    end
    outlined = {}
    for _, blip in pairs(mateBlips) do
        if DoesBlipExist(blip) then RemoveBlip(blip) end
    end
    mateBlips = {}
end

--- Colegas vivos no minimapa (verdes, com a direção para onde olham). Só os que estão em alcance (com ped).
local function updateMateBlips(want)
    for ped, blip in pairs(mateBlips) do
        if not want[ped] then
            if DoesBlipExist(blip) then RemoveBlip(blip) end
            mateBlips[ped] = nil
        end
    end
    if not Storm.Enabled() then return end
    for ped in pairs(want) do
        if not mateBlips[ped] or not DoesBlipExist(mateBlips[ped]) then
            local blip = AddBlipForEntity(ped)
            SetBlipSprite(blip, 1)
            SetBlipColour(blip, Config.Storm.MateBlipColour)
            SetBlipScale(blip, 0.8)
            ShowHeadingIndicatorOnBlip(blip, true)
            SetBlipAsShortRange(blip, false)
            mateBlips[ped] = blip
        end
    end
end

local function updateOutlines()
    local oc = cfg.TeammateOutline
    local want, s = {}, Game.state
    if s then
        local me = GetPlayerServerId(PlayerId())
        for _, p in ipairs(s.teams[s.myTeam] or {}) do
            if p.id ~= me and p.id ~= spectating and p.alive and not p.left then
                local player = GetPlayerFromServerId(p.id)
                local ped = player ~= -1 and GetPlayerPed(player) or 0
                if ped ~= 0 and DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) then want[ped] = true end
            end
        end
    end
    updateMateBlips(want)
    if not oc then
        for ped in pairs(outlined) do
            if DoesEntityExist(ped) then SetEntityDrawOutline(ped, false) end
        end
        outlined = {}
        return
    end
    for ped in pairs(outlined) do
        if not want[ped] and DoesEntityExist(ped) then SetEntityDrawOutline(ped, false) end
    end
    local c = type(oc) == 'table' and oc or { 63, 196, 216, 255 }
    SetEntityDrawOutlineColor(c[1], c[2], c[3], c[4] or 255) -- cor única para todos os contornos deste client
    for ped in pairs(want) do
        if not outlined[ped] then SetEntityDrawOutline(ped, true) end
    end
    outlined = want
end

local function noLocalKills(ped)
    local mates = teammateIds()
    for _, player in ipairs(GetActivePlayers()) do
        local other = GetPlayerPed(player)
        if other ~= 0 and other ~= ped then
            if mates[GetPlayerServerId(player)] then
                SetEntityCanBeDamaged(other, false)
                SetEntityInvincible(other, true)
                protectedMates[other] = true
            end
        end
    end
end

--- Corpo "fantasma": um adversário morto no meu ecrã mas vivo na partida há mais de 2 s. Pede ao servidor para refazer
--- as cópias dos outros jogadores neste client (o servidor limita a 1 pedido a cada 5 s).
local ghostSince, ghostAsked = {}, 0
local function checkGhosts()
    local s = Game.state
    if not s or (s.phase ~= 'live' and s.phase ~= 'buy') then ghostSince = {} return end
    local now = GetGameTimer()
    for team, list in pairs(s.teams or {}) do
        if team ~= s.myTeam then
            for _, p in ipairs(list) do
                local player = p.alive and not p.left and GetPlayerFromServerId(p.id) or -1
                local ped = player ~= -1 and GetPlayerPed(player) or 0
                if ped ~= 0 and DoesEntityExist(ped) and isDead(ped) then
                    ghostSince[p.id] = ghostSince[p.id] or now
                    if now - ghostSince[p.id] > 2000 and now - ghostAsked > 5000 then
                        ghostAsked = now
                        ghostSince = {}
                        TriggerServerEvent('pvp:game:resync')
                        return
                    end
                else
                    ghostSince[p.id] = nil
                end
            end
        end
    end
end

local function unprotectMates()
    for other in pairs(protectedMates) do
        if DoesEntityExist(other) then
            SetEntityCanBeDamaged(other, true)
            SetEntityInvincible(other, false)
        end
    end
    protectedMates = {}
end

--- Veículos fixos do mapa (statebag pvp:fixedVehicle, criados pelo servidor): cobertura sólida, mas trancados,
--- imóveis e indestrutíveis. Estas proteções são locais, por isso cada client aplica-as e repete-as durante a partida.
local function protectFixedVehicle(veh)
    SetEntityInvincible(veh, true)
    SetEntityCanBeDamaged(veh, false)
    SetEntityProofs(veh, true, true, true, true, true, true, true, true)
    SetVehicleCanBeVisiblyDamaged(veh, false)
    SetVehicleExplodesOnHighExplosionDamage(veh, false)
    SetDisableVehiclePetrolTankDamage(veh, true)
    SetDisableVehiclePetrolTankFires(veh, true)
    SetVehicleTyresCanBurst(veh, false)
    SetVehicleWheelsCanBreak(veh, false)
    SetVehicleCanBreak(veh, false)
    SetVehicleStrong(veh, true)
    SetVehicleEngineCanDegrade(veh, false)
    SetVehicleEngineOn(veh, false, true, true)
    SetVehicleUndriveable(veh, true)
    if SetDontProcessVehicleGlass then SetDontProcessVehicleGlass(veh, true) end -- não existe em todas as versões do jogo
    SetVehicleDoorsLocked(veh, 2)
    SetVehicleDoorsLockedForAllPlayers(veh, true)
    FreezeEntityPosition(veh, true)
end

local function fixedVehiclesLoop()
    while Game.active do
        for _, veh in ipairs(GetGamePool('CVehicle')) do
            if Entity(veh).state['pvp:fixedVehicle'] then protectFixedVehicle(veh) end
        end
        -- Nunca entrar (nem pelas portas de trás): cancela a tentativa se o alvo for um veículo fixo.
        local ped = PlayerPedId()
        local trying = GetVehiclePedIsTryingToEnter(ped)
        if trying ~= 0 and Entity(trying).state['pvp:fixedVehicle'] then ClearPedTasksImmediately(ped) end
        Wait(250)
    end
end

-- Assim que um veículo fixo aparece neste client (entra no alcance), protege-o logo.
AddStateBagChangeHandler('pvp:fixedVehicle', nil, function(bagName, _, value)
    if not value then return end
    local veh = GetEntityFromStateBagName(bagName)
    local tries = 0
    while veh == 0 and tries < 20 do Wait(50); tries = tries + 1; veh = GetEntityFromStateBagName(bagName) end
    if veh ~= 0 and IsEntityAVehicle(veh) then protectFixedVehicle(veh) end
end)

-- Minimapa no canto superior direito (modo tempestade): zona atual e próxima como anéis brancos.
local minimapOn = false

function Game.MinimapOn() return minimapOn end

local radarSf = 0
local function hideRadarBars()
    -- As barras de vida/colete do GTA por baixo do minimapa ficam escondidas (o HUD é o da NUI). Em todos os frames:
    -- o GTA volta a mostrá-las (ao renascer, depois do mapa grande).
    if radarSf == 0 or not HasScaleformMovieLoaded(radarSf) then radarSf = RequestScaleformMovie('minimap') end
    local sf = radarSf
    if sf ~= 0 then
        BeginScaleformMovieMethod(sf, 'SETUP_HEALTH_ARMOUR')
        ScaleformMovieMethodAddParamInt(3)
        EndScaleformMovieMethod()
    end
end

Game.HideRadarBars = hideRadarBars -- também na Ruína (client/ruin.lua)

-- Radar nas partidas tempestade: o do GTA, no sítio normal (sem mexer na posição nem no mapa grande).
-- radarOpts começa com a config e /pvpradar muda-a em jogo para testar.
local radarOpts = { zoom = Config.Storm.Minimap.Zoom or 0, ring = Config.Storm.Minimap.Ring or 'edge',
    fill = (Config.Storm.Minimap.Fill or {}).Enabled == true }
local OV = {} -- 'overlay': cópia de Config.Storm.Minimap.Overlay que /pvpradar calib muda em jogo
for k, v in pairs(Config.Storm.Minimap.Overlay or {}) do OV[k] = v end
OV.Distance, OV.Scale, OV.X, OV.Y = OV.Distance or 200.0, OV.Scale or 1.0, OV.X or 0.0, OV.Y or 0.0
OV.Colour, OV.Alpha, OV.LineAlpha = OV.Colour or { 255, 55, 70 }, OV.Alpha or 85, OV.LineAlpha or { 255, 150 }

--- Retângulo do radar no ecrã (0-1), pela zona segura e proporção do ecrã (o radar normal do GTA, no sítio dele).
local function minimapRect()
    local safezone = GetSafeZoneSize()
    local aspect = GetAspectRatio(false)
    local rx, ry = GetActiveScreenResolution()
    local w, h = 1.0 / (4 * aspect), 1.0 / 5.674
    local left = (1.0 / 20.0) * (math.abs(safezone - 1.0) * 10)
    local bottom = 1.0 - (1.0 / 20.0) * (math.abs(safezone - 1.0) * 10)
    return left, bottom - h, w, h, rx, ry
end

--- Pinta de vermelho translúcido a parte do radar FORA do círculo z (a linha branca é o blip 'edge' do GTA, sempre
--- certo). Desenhado em todos os frames com retângulos: zonas acima/abaixo do círculo num retângulo só, e as linhas
--- que cruzam o círculo em faixas de 2 px (esquerda e direita do círculo). Pixéis inteiros: sem riscas entre faixas.
local function drawStormOverlay(z)
    if not z or IsRadarHidden() or IsPauseMenuActive() then return end
    local L, T, W, H, rx, ry = minimapRect()
    local Lp, Tp = math.floor(L * rx + 0.5), math.floor(T * ry + 0.5)
    local Wp, Hp = math.floor(W * rx + 0.5), math.floor(H * ry + 0.5)
    local pos = GetEntityCoords(PlayerPedId())
    local h = math.rad(GetGameplayCamRot(2).z)
    local dx, dy = z.x - pos.x, z.y - pos.y
    local right = dx * math.cos(h) + dy * math.sin(h)
    local fwd = -dx * math.sin(h) + dy * math.cos(h)
    local ppm = (Hp / 2) / (OV.Distance * OV.Scale)
    local cx = Lp + Wp * (0.5 + OV.X) + right * ppm
    local cy = Tp + Hp * (0.5 + OV.Y) - fwd * ppm
    local r = z.r * ppm
    local c, a = OV.Colour, OV.Alpha
    local function box(x0, y0, x1, y1) -- em píxeis, recortado ao radar
        x0, x1 = math.max(Lp, math.floor(x0 + 0.5)), math.min(Lp + Wp, math.floor(x1 + 0.5))
        y0, y1 = math.max(Tp, y0), math.min(Tp + Hp, y1)
        if x1 <= x0 or y1 <= y0 then return end
        DrawRect((x0 + x1) / 2 / rx, (y0 + y1) / 2 / ry, (x1 - x0) / rx, (y1 - y0) / ry, c[1], c[2], c[3], a)
    end
    local top, bottom = math.floor(cy - r), math.floor(cy + r)
    box(Lp, Tp, Lp + Wp, top)          -- acima do círculo
    box(Lp, bottom, Lp + Wp, Tp + Hp)  -- abaixo do círculo
    local y0 = math.max(Tp, top)
    local yEnd = math.min(Tp + Hp, bottom)
    while y0 < yEnd do
        local y1 = math.min(y0 + 2, yEnd) -- a última faixa acaba onde começa o retângulo de baixo (sem risco)
        local d = (y0 + y1) / 2 - cy
        if math.abs(d) >= r then
            box(Lp, y0, Lp + Wp, y1)
        else
            local half = math.sqrt(r * r - d * d)
            box(Lp, y0, cx - half, y1)
            box(cx + half, y0, Lp + Wp, y1)
        end
        y0 = y1
    end
end

--- Em cada frame com o radar ligado: zoom fixo (escala certa) e sem inclinação de carro; depois a pintura de fora.
function Game.StormOverlayFrame()
    if radarOpts.ring ~= 'overlay' then return end
    SetRadarZoomToDistance(OV.Distance)
    DontTiltMinimapThisFrame()
    local s = Game.StormNow()
    if s and s.r > 0.5 then drawStormOverlay(s) end
end

--- O radar ficava cinzento (preso no estado do lobby) até se abrir e fechar o mapa grande. Tira o estado de interior
--- do lobby e abre/fecha o mapa grande uma vez para o GTA refazer o radar (Config.Storm.Minimap.Refresh; /pvpradar refresh).
function Game.RefreshRadar(force)
    if not force and Config.Storm.Minimap.Refresh == false then return end
    CreateThread(function()
        ClearRoomForEntity(PlayerPedId())
        DisplayRadar(true)
        SetBigmapActive(true, false)
        Wait(0); Wait(0)
        SetBigmapActive(false, false)
    end)
end

local function setMinimap(on)
    if on == minimapOn then return end
    minimapOn = on
    if not on then
        DisplayRadar(false)
        if radarOpts.zoom > 0 then SetRadarZoom(0) end
        return
    end
    CreateThread(function()
        hideRadarBars()
        Game.RefreshRadar()
        while minimapOn do
            DisplayRadar(true)
            if radarOpts.zoom > 0 then SetRadarZoom(radarOpts.zoom) end
            Wait(1000)
        end
    end)
end

-- Anéis da zona no mapa (radar e mapa do ESC). Modo em Config.Storm.Minimap.Ring (ou /pvpradar anel):
--   'dots' = anel de pontos pequenos (nunca pinta o mapa por dentro); 'edge' = blip de raio só com o contorno;
--   'off' = sem anel. O blip de raio do GTA é um disco cheio: se o contorno falhar, o mapa fica cinzento por dentro.
local zoneBlips = { now = nil, next = nil, nowKey = nil, nextKey = nil }
local ringDots = { now = {}, next = {} }

local function makeZoneBlip(z, alpha)
    local blip = AddBlipForRadius(z.x, z.y, 0.0, z.r)
    pcall(Citizen.InvokeNative, 0x25615540D894B814, blip, true) -- SET_RADIUS_BLIP_EDGE: só o contorno
    SetBlipColour(blip, Config.Storm.ZoneBlipColour)
    SetBlipAlpha(blip, alpha)
    return blip
end

local function clearDots(k)
    for _, b in ipairs(ringDots[k]) do if DoesBlipExist(b) then RemoveBlip(b) end end
    ringDots[k] = {}
end

--- Põe os pontos do anel k no círculo z (cria-os uma vez e depois só os move).
local function placeDots(k, z, alpha)
    local n = SC.Minimap.RingDots or 56
    local list = ringDots[k]
    for i = 1, n do
        local a = (i - 1) / n * 2 * math.pi
        local x, y = z.x + math.cos(a) * z.r, z.y + math.sin(a) * z.r
        local b = list[i]
        if not b or not DoesBlipExist(b) then
            b = AddBlipForCoord(x, y, 0.0)
            SetBlipSprite(b, 1)
            SetBlipScale(b, 0.35)
            SetBlipColour(b, Config.Storm.ZoneBlipColour)
            SetBlipAlpha(b, alpha)
            SetBlipAsShortRange(b, false)
            SetBlipHighDetail(b, true)
            SetBlipDisplay(b, 2)
            SetBlipCategory(b, 1)
            list[i] = b
        else
            SetBlipCoords(b, x, y, 0.0)
        end
    end
end

-- Modo 'thick': o anel é uma linha grossa feita de discos opacos pequenos (opacos, por isso sobrepostos não ficam
-- manchados) e o lado de fora da zona atual é pintado com quadrados (blips de área, sem sobreposição) até Fill.Depth.
local thick = { now = {}, next = {} }   -- discos da linha de cada anel
local fillCells, fillKey = {}, nil      -- [chave do quadrado] = blip

local function clearThick(k)
    for _, b in ipairs(thick[k]) do if DoesBlipExist(b) then RemoveBlip(b) end end
    thick[k] = {}
end

local function clearFill()
    for _, b in pairs(fillCells) do if DoesBlipExist(b) then RemoveBlip(b) end end
    fillCells, fillKey = {}, nil
end

--- Linha grossa do anel k no círculo z: cria os discos uma vez (quantos o primeiro raio pede) e depois só os move.
local function placeThickRing(k, z, alpha)
    local M = SC.Minimap
    local w = M.RingWidth or 9.0
    local list = thick[k]
    if #list == 0 then
        local n = math.max(24, math.min(360, math.ceil(2 * math.pi * z.r / (w * 0.7))))
        for i = 1, n do
            local b = AddBlipForRadius(z.x, z.y, 0.0, w / 2)
            SetBlipColour(b, Config.Storm.ZoneBlipColour)
            SetBlipAlpha(b, alpha)
            list[i] = b
        end
    end
    local n = #list
    for i, b in ipairs(list) do
        local a = (i - 1) / n * 2 * math.pi
        SetBlipCoords(b, z.x + math.cos(a) * z.r, z.y + math.sin(a) * z.r, 0.0)
    end
end

--- Quadrados que pintam o anel exterior [r, r + Depth] do círculo z (quadtree: grandes longe do anel, pequenos junto
--- dele; os que cruzam o anel ficam escondidos debaixo da linha). Devolve { [chave] = { x, y, tamanho } }.
function Game.FillCells(z, F, lineWidth)
    local cells = {}
    local inner, outer = z.r + (lineWidth or 0) * 0.25, z.r + F.Depth
    local minCell, maxCell = F.Cell, F.MaxCell
    local function visit(x0, y0, size)
        local nx = math.max(x0, math.min(z.x, x0 + size)) - z.x
        local ny = math.max(y0, math.min(z.y, y0 + size)) - z.y
        local near = math.sqrt(nx * nx + ny * ny)
        local fx = math.max(math.abs(x0 - z.x), math.abs(x0 + size - z.x))
        local fy = math.max(math.abs(y0 - z.y), math.abs(y0 + size - z.y))
        local far = math.sqrt(fx * fx + fy * fy)
        if far <= inner or near >= outer then return end -- todo dentro da zona ou longe demais
        if near >= inner and size <= maxCell then
            cells[('%d:%d:%d'):format(math.floor(x0), math.floor(y0), math.floor(size))] = { x0 + size / 2, y0 + size / 2, size }
        elseif size <= minCell then -- cruza o anel: fica se o centro estiver fora
            local cx, cy = x0 + size / 2 - z.x, y0 + size / 2 - z.y
            if math.sqrt(cx * cx + cy * cy) >= inner then
                cells[('%d:%d:%d'):format(math.floor(x0), math.floor(y0), math.floor(size))] = { x0 + size / 2, y0 + size / 2, size }
            end
        else
            local h = size / 2
            visit(x0, y0, h); visit(x0 + h, y0, h); visit(x0, y0 + h, h); visit(x0 + h, y0 + h, h)
        end
    end
    -- Grelha alinhada ao mundo (múltiplos de minCell × 2^k): ao encolher, só mudam os quadrados junto ao anel.
    local top = minCell
    while top < maxCell do top = top * 2 end
    local x0 = math.floor((z.x - outer) / top) * top
    local y0 = math.floor((z.y - outer) / top) * top
    for x = x0, z.x + outer, top do
        for y = y0, z.y + outer, top do visit(x, y, top) end
    end
    return cells
end
do -- nada dentro da zona, nada longe demais, e há quadrados junto ao anel
    local F = { Depth = 100.0, Cell = 10.0, MaxCell = 80.0 }
    local cells, n = Game.FillCells({ x = 0.0, y = 0.0, r = 100.0 }, F, 8.0), 0
    for _, c in pairs(cells) do
        n = n + 1
        local d = math.sqrt(c[1] * c[1] + c[2] * c[2])
        assert(d + c[3] > 100.0 and d - c[3] * 0.75 < 200.0)
    end
    assert(n > 20 and n < 800)
end

--- Pinta o lado de fora da zona atual (só refaz quando o anel muda Step metros; só cria/apaga os quadrados que mudam).
local function placeFill(z)
    local F, M = SC.Minimap.Fill, SC.Minimap
    if not F or not radarOpts.fill then return end
    local step = F.Step or 8.0
    local key = ('%d:%d:%d'):format(math.floor(z.x / step), math.floor(z.y / step), math.floor(z.r / step))
    if key == fillKey then return end
    fillKey = key
    local wanted = Game.FillCells(z, F, M.RingWidth or 9.0)
    for k, b in pairs(fillCells) do
        if not wanted[k] then
            if DoesBlipExist(b) then RemoveBlip(b) end
            fillCells[k] = nil
        end
    end
    for k, c in pairs(wanted) do
        if not fillCells[k] then
            local b = AddBlipForArea(c[1], c[2], 0.0, c[3], c[3])
            SetBlipColour(b, F.Colour or 27)
            SetBlipAlpha(b, F.Alpha or 120)
            SetBlipAsShortRange(b, false)
            fillCells[k] = b
        end
    end
end

local function clearZoneBlips()
    for _, k in ipairs({ 'now', 'next' }) do
        if zoneBlips[k] and DoesBlipExist(zoneBlips[k]) then RemoveBlip(zoneBlips[k]) end
        zoneBlips[k], zoneBlips[k .. 'Key'] = nil, nil
        clearDots(k)
        clearThick(k)
    end
    clearFill()
end

--- O anel atual acompanha o fecho (atualizado quando muda ~2 m), o próximo fica fixo.
local function updateZoneBlips(s)
    local mode = radarOpts.ring
    local sets = { now = (s and s.r > 0.5) and s or nil, next = s and not s.closed and s.next and s.next.r > 0.5 and s.next or nil }
    for k, z in pairs(sets) do
        local key = z and ('%s:%d:%d:%d'):format(mode, math.floor(z.x / 2), math.floor(z.y / 2), math.floor(z.r / 2)) or nil
        if key ~= zoneBlips[k .. 'Key'] then
            zoneBlips[k .. 'Key'] = key
            if zoneBlips[k] and DoesBlipExist(zoneBlips[k]) then RemoveBlip(zoneBlips[k]) end
            zoneBlips[k] = nil
            local alpha = k == 'now' and SC.ZoneBlipAlpha[1] or SC.ZoneBlipAlpha[2]
            if z and mode == 'thick' then
                local a = SC.Minimap.RingAlpha or { 235, 150 }
                placeThickRing(k, z, k == 'now' and a[1] or a[2])
                if k == 'now' then placeFill(z) end
            elseif z and mode == 'dots' then
                placeDots(k, z, k == 'now' and 255 or 140)
            else
                clearDots(k)
                clearThick(k)
                if k == 'now' then clearFill() end
                if z and mode == 'edge' then zoneBlips[k] = makeZoneBlip(z, alpha) end
                if z and mode == 'overlay' then zoneBlips[k] = makeZoneBlip(z, k == 'now' and OV.LineAlpha[1] or OV.LineAlpha[2]) end
            end
        end
    end
end

--- Filtro vermelho do ecrã fora da zona da tempestade.
local tinted = false
local function setStormTint(on)
    if on == tinted then return end
    tinted = on
    if on then
        SetTimecycleModifier(SC.Tint[1])
        SetTimecycleModifierStrength(SC.Tint[2])
    else
        ClearTimecycleModifier()
    end
end

-- Recuo no drive-by (Config.Game.VehicleRecoil): cada tiro de dentro de um carro sobe a câmara uns graus, um pouco por
-- frame, e mexe-a para os lados. A pé fica o normal do GTA.
local VR = cfg.VehicleRecoil or {}
local RECOIL_GROUPS = {}
for name, kick in pairs(VR.Kick or {}) do RECOIL_GROUPS[GetHashKey('GROUP_' .. name:upper()) & 0xFFFFFFFF] = kick end
local recoilLeft = 0.0

local function vehicleRecoil(ped)
    if VR.Enabled == false then return end
    if IsPedShooting(ped) and IsPedInAnyVehicle(ped, false) then
        local group = GetWeapontypeGroup(GetSelectedPedWeapon(ped)) & 0xFFFFFFFF
        recoilLeft = recoilLeft + (RECOIL_GROUPS[group] or VR.Default or 1.0)
        local jitter = (VR.Jitter or 0.0) * (math.random() * 2.0 - 1.0)
        if jitter ~= 0.0 then SetGameplayCamRelativeHeading(GetGameplayCamRelativeHeading() + jitter) end
        if (VR.Shake or 0) > 0 then ShakeGameplayCam('SMALL_EXPLOSION_SHAKE', VR.Shake) end
    end
    if recoilLeft > 0.0 then
        local step = math.min(recoilLeft, 0.5)
        recoilLeft = recoilLeft - step
        SetGameplayCamRelativePitch(GetGameplayCamRelativePitch() + step, 0.2)
    end
end

local function gameLoop()
    local nextZoneCheck, outside, slot, lastVitals, nextVitals = 0, false, nil, nil, 0
    local lastPublished, lastSpecLoadout, specSlot -- pvpHud publicado; armas do observado enviadas à NUI; arma dele
    local lastMates, nextMates = nil, 0 -- painel dos colegas (só vai para a NUI quando muda)
    local closingPhase, nextStorm = nil, 0 -- última fase em que avisei "Zona a fechar" (uma vez por fase)
    local nextSafety = 0
    NetworkSetFriendlyFireOption(true)
    SetPlayerCanDoDriveBy(PlayerId(), true) -- pode-se usar e disparar a arma dentro do carro (drive-by)
    while Game.active do
        local ped = PlayerPedId()
        SetPedCanRagdoll(ped, false) -- sem ragdoll nas partidas (o ped muda ao renascer, por isso em todos os frames)
        if minimapOn then
            hideRadarBars()
            Game.StormOverlayFrame()
        end
        if GetGameTimer() >= nextSafety then
            nextSafety = GetGameTimer() + 500
            noLocalKills(ped)
            updateOutlines() -- os peds dos colegas entram e saem de alcance: refaz a cada 0,5 s
            checkGhosts()
        end
        NetworkOverrideClockTime(Game.hour or 12, 0, 0) -- hora das Definições (só neste ecrã)
        -- Com a faca na mão os ataques corpo a corpo ficam ativos; com armas de fogo não há coronhada.
        local knifeInHand = (GetSelectedPedWeapon(ped) & 0xFFFFFFFF) == KNIFE
        for _, control in ipairs(WEAPON_CONTROLS) do
            if not (knifeInHand and MELEE_CONTROLS[control]) then DisableControlAction(0, control, true) end
        end
        -- Sem modo stealth do GTA: o Ctrl (INPUT_DUCK) fica desligado aqui e o client/crouch.lua lê-o para agachar.
        DisableControlAction(0, 36, true)
        if GetPedStealthMovement(ped) then SetPedStealthMovement(ped, false, 'DEFAULT_ACTION') end
        -- O HUD da NUI mostra a arma e a munição; esconde os do GTA.
        HideHudComponentThisFrame(2)  -- ícone da arma
        HideHudComponentThisFrame(20) -- estatísticas da roda de armas
        -- Nomes de veículo/zona/rua do GTA (ficavam por baixo do HUD no canto inferior direito).
        HideHudComponentThisFrame(6)
        HideHudComponentThisFrame(7)
        HideHudComponentThisFrame(8)
        HideHudComponentThisFrame(9)
        DisplayAmmoThisFrame(false)

        if GetGameTimer() >= nextStorm then
            nextStorm = GetGameTimer() + 250
            local s = Game.StormNow()
            setMinimap(s ~= nil)
            updateZoneBlips(s)
            -- Aviso "Zona a fechar": quando uma fase passa a encolher (uma vez por fase; a ronda nova recomeça na fase 1).
            if not s or (closingPhase and s.phase < closingPhase) then closingPhase = nil end
            if s and s.shrinking and s.phase ~= closingPhase then
                closingPhase = s.phase
                PVP.SendUI('game:stormClosing', true)
                PlaySoundFrontend(-1, 'TIMER_STOP', 'HUD_MINI_GAME_SOUNDSET', true)
            end
        end

        if GetGameTimer() >= nextMates then
            nextMates = GetGameTimer() + 250
            local mates = matesVitals()
            local key = json.encode(mates)
            if key ~= lastMates then
                lastMates = key
                PVP.SendUI('game:mates', mates)
            end
        end

        if GetGameTimer() >= nextVitals then
            nextVitals = GetGameTimer() + 100
            local v
            if spectating then
                -- A observar: o HUD mostra a vida, o colete, a munição, as armas e os consumíveis do observado.
                local pub
                v, pub = Game.RemoteHud(spectating)
                specSlot = pub.slot
                local loadout = { primary = pub.primary, pistol = pub.pistol, items = pub.items }
                local lk = json.encode(loadout)
                if lk ~= lastSpecLoadout then
                    lastSpecLoadout = lk
                    PVP.SendUI('game:spectateHud', loadout)
                end
            else
                v = vitals(ped)
                specSlot, lastSpecLoadout = nil, nil
                -- Publica só quando muda (não há tráfego por frame): quem me observa lê o statebag.
                local pub = publicHud(v, heldSlot(ped))
                local pk = alive and hudKey(pub) or 'dead'
                if pk ~= lastPublished then
                    lastPublished = pk
                    LocalPlayer.state:set('pvpHud', alive and pub or nil, true)
                end
            end
            local key = ('%d:%d:%s:%s'):format(v.hp, v.armour, v.clip or '-', v.reserve or '-')
            if key ~= lastVitals then
                lastVitals = key
                PVP.SendUI('game:vitals', v)
            end
        end

        local current
        if spectating then current = specSlot else current = heldSlot(ped) end
        if current ~= slot then
            slot = current
            PVP.SendUI('game:slot', slot or false)
        end

        local sNow = Game.StormNow()
        if sNow then
            if sNow.r > 0.5 then drawStormWall(sNow, zone.center.z) end
        elseif zone then
            local c, r = zone.center, zone.radius
            DrawMarker(1, c.x, c.y, c.z - 40.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, r * 2.0, r * 2.0, 120.0,
                255, 79, 94, 35, false, false, 2, false, nil, nil, false)
        end

        drawTeammateNames()
        if alive then vehicleRecoil(ped) end

        if alive and isDead(ped) then reportDeath(ped) end
        if alive and (Config.Game.AntiTank or {}).Enabled then
            -- Capacetes da loja não protegem da bala na cabeça (flag 438 = DisableHelmetArmor) e há sempre críticos.
            SetPedConfigFlag(ped, 438, true)
            SetPedSuffersCriticalHits(ped, true)
        end

        if spectating then
            if IsControlJustPressed(0, 24) then cycleSpectate(1) -- clique esquerdo: seguinte
            elseif IsControlJustPressed(0, 25) then cycleSpectate(-1) end -- clique direito: anterior
        end

        if GetGameTimer() >= nextZoneCheck then
            nextZoneCheck = GetGameTimer() + 500
            local live = alive and Game.state and Game.state.phase == 'live'
            local out
            if sNow then
                -- Tempestade: o servidor decide o dano (pvp:game:stormHit); aqui só o aviso e o filtro do ecrã.
                local p = GetEntityCoords(ped)
                out = live and Storm.Outside(sNow, p.x, p.y) or false
                setStormTint(out)
            else
                out = live and zone and #(GetEntityCoords(ped).xy - zone.center.xy) > zone.radius or false
                if out then ApplyDamageToPed(ped, math.ceil(cfg.ZoneDamage / 2), false) end
            end
            if out ~= outside then
                outside = out
                PVP.SendUI('game:zone', out)
            end
        end
        Wait(0)
    end
    SetPedCanRagdoll(PlayerPedId(), true)
end

function Game.Use(id)
    local def = ITEMS[id]
    local s = Game.state
    if not def or using or not alive or not s or s.phase ~= 'live' then return end
    for _, item in ipairs(s.items) do
        if item.id == id and item.count <= 0 then return end
    end

    using = true
    local done = lib.progressBar({
        duration = def.duration,
        label = PVP.T(def.label),
        canCancel = true,
        useWhileDead = false,
        anim = def.anim,
    })
    if done and alive then
        local res = lib.callback.await('pvp:game:use', false, { item = id })
        if res and res.ok then
            local ped, player = PlayerPedId(), PlayerId()
            if def.heal then SetEntityHealth(ped, math.min(GetEntityMaxHealth(ped), GetEntityHealth(ped) + def.heal)) end
            if def.sprint then
                ResetPlayerStamina(player)
                SetRunSprintMultiplierForPlayer(player, def.sprint)
                SetTimeout(def.sprintTime, function() SetRunSprintMultiplierForPlayer(player, 1.0) end)
            end
        elseif res and res.error then
            PVP.SendUI('notify', { type = 'error', text = PVP.T(res.error) })
        end
    end
    using = false
end

--- Tecla 1/2/3: pega na arma principal/secundária/faca (só se o servidor a entregou e ela está no inventário do ped).
function Game.Equip(slot)
    local s = Game.state
    if not alive or using or not s or s.phase ~= 'live' then return end
    local w = slot == 'knife' and Weapons.ById[Weapons.Knife] or s.economy[slot] and Weapons.ById[s.economy[slot]]
    local ped = PlayerPedId()
    if w and HasPedGotWeapon(ped, w.hashKey, false) then SetCurrentPedWeapon(ped, w.hashKey, true) end
end

--- Abre/fecha o menu de compra. Só abre na fase de compra; a NUI fica com o foco enquanto está aberto.
local function setBuyMenu(open)
    local s = Game.state
    open = open and Game.active and s and s.economy.canBuy or false
    if open == buyOpen then return end
    buyOpen = open
    SetNuiFocus(open, open)
    PVP.SendUI('game:buy', open)
end

local function stop()
    setBuyMenu(false)
    spectate(nil)
    Game.active, Game.state, zone, alive, storm = false, nil, nil, false, nil
    setStormTint(false)
    setMinimap(false)
    clearZoneBlips()
    LocalPlayer.state:set('pvpHud', nil, true) -- fora da partida ninguém precisa do meu HUD
    ClearOverrideWeather()
    NetworkClearClockTimeOverride()
    SetNuiFocus(false, false)
    PVP.SendUI('game:end')

    local ped = PlayerPedId()
    if isDead(ped) then ped = resurrect(GetEntityCoords(ped)) end
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    FreezeEntityPosition(ped, false)
    SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
    unprotectMates() -- repõe os colegas protegidos em noLocalKills
    SetPlayerCanDoDriveBy(PlayerId(), true)
    SetPedSuffersCriticalHits(ped, true) -- versões antigas desligavam os críticos: fica o normal do GTA
    clearOutlines()
    clearFarBlips()
    Ping.Clear()
end

--- Veste o próprio PED com a skin do lobby (vinda do servidor). O ESX aplica a skin gravada ao entrar, mas num jogador
--- novo ela ainda não existia nesse momento e o PED ficava com a roupa base do GTA (tudo 0) durante a partida.
local function wearOwnSkin(skin)
    if type(skin) ~= 'table' then return end
    local model = Appearance.ModelFor(skin)
    if GetEntityModel(PlayerPedId()) ~= model then
        RequestModel(model)
        local untilT = GetGameTimer() + 5000
        while not HasModelLoaded(model) and GetGameTimer() < untilT do Wait(0) end
        if HasModelLoaded(model) then
            SetPlayerModel(PlayerId(), model)
            SetModelAsNoLongerNeeded(model)
        end
    end
    Appearance.Apply(PlayerPedId(), skin)
    -- Torneio: roupa por defeito com o casaco na cor da equipa (0/1). Se esse casaco não tiver a cor 1 neste modelo,
    -- avisa na consola (F8) para se escolher outro casaco em Config.Clothing.Default.
    if skin.tournamentOutfit then
        local ped = PlayerPedId()
        local n = GetNumberOfPedTextureVariations(ped, 11, math.tointeger(tonumber(skin.torso_1)) or 0)
        if n < 2 then print(('^3[pvp] torneio: o casaco %s só tem %d cor(es) neste modelo^7'):format(tostring(skin.torso_1), n)) end
    end
end

RegisterNetEvent('pvp:game:start', function(data)
    zone = { center = data.center, radius = data.radius }
    CreateThread(function() wearOwnSkin(data.skin) end)
    storm = nil
    Game.active = true
    PVP.match = nil
    PVP.SendUI('match:ended')
    PVP.CloseLobby()
    -- Clima escolhido nas Definições (só neste ecrã); stop() repõe o do jogo.
    local weather = PVP.Setting('weather') or Config.Settings.Defaults.weather
    SetWeatherTypeNowPersist(weather)
    SetOverrideWeather(weather)
    Game.hour = PVP.Setting('hour') or Config.Settings.Defaults.hour
    -- Dano normal do GTA: limpa o modificador de dano que versões antigas deixavam nas armas (e os críticos).
    for _, w in ipairs(Weapons.List) do
        if w.category ~= 'melee' then SetWeaponDamageModifier(w.hashKey, 1.0) end
    end
    SetPedSuffersCriticalHits(PlayerPedId(), true)
    CreateThread(gameLoop)
    CreateThread(fixedVehiclesLoop)
end)

-- Diagnóstico (consola F8, uma vez): o GTA limita as balas por tipo de munição; se o limite de uma arma for menor
-- que o ammo de shared/weapons.lua, a arma recebe menos balas do que a config diz.
local ammoChecked = false
local function checkMaxAmmo(ped)
    if ammoChecked then return end
    ammoChecked = true
    for _, w in ipairs(Weapons.List) do
        if (w.ammo or 0) > 0 then
            local ok, max = GetMaxAmmo(ped, GetHashKey(w.hash))
            if ok and max < w.ammo then
                print(('[pvp] info: %s tem limite de %d balas no GTA; as outras %d ficam na reserva extra'):format(w.hash, max, w.ammo - max))
            end
        end
    end
end

RegisterNetEvent('pvp:game:spawn', function(pos)
    if not Game.active then return end
    DoScreenFadeOut(250)
    while not IsScreenFadedOut() do Wait(0) end
    spectate(nil)
    checkMaxAmmo(PlayerPedId())
    extraAmmo = {} -- ronda nova: a reserva extra de cada arma volta a contar

    local ped = PlayerPedId()
    if isDead(ped) then ped = resurrect(pos) end
    if IsPedInAnyVehicle(ped, true) then ClearPedTasksImmediately(ped) end -- sai do carro da ronda anterior

    SetEntityCoordsNoOffset(ped, pos.x, pos.y, pos.z + 1.0, false, false, false)
    FreezeEntityPosition(ped, true)
    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    local timeout = GetGameTimer() + 3000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < timeout do Wait(0) end
    -- Z gravado (anca do ped). O chão só conta se estiver mesmo por baixo (até 1,5 m): num telhado não desce à rua.
    local found, groundZ = GetGroundZFor_3dCoord(pos.x, pos.y, pos.z + 1.0, false)
    local z = (found and math.abs(groundZ + 1.0 - pos.z) < 1.5) and groundZ + 1.0 or pos.z
    SetEntityCoordsNoOffset(ped, pos.x, pos.y, z, false, false, false)
    if type(pos) == 'vector4' then
        SetEntityHeading(ped, pos.w + 0.0) -- a direção gravada no spawn
    elseif zone then
        SetEntityHeading(ped, GetHeadingFromVector_2d(zone.center.x - pos.x, zone.center.y - pos.y))
    end

    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    SetPedArmour(ped, Config.Game.SpawnArmour) -- colete grátis vestido logo ao nascer
    ClearPedBloodDamage(ped)
    SetEntityVisible(ped, true, false)
    SetEntityInvincible(ped, false)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
    damagers, alive, headKill = {}, true, nil

    DoScreenFadeIn(300)
    if minimapOn then Game.RefreshRadar() end -- já no spawn, com a colisão carregada
end)

RegisterNetEvent('pvp:game:state', function(state)
    if not Game.active then return end
    local newRound = state.phase == 'buy' and not (Game.state and Game.state.phase == 'buy' and Game.state.round == state.round)
    -- Ronda nova ou fim de ronda: apaga todos os blips da tempestade (anel, pontos, pintura) e o radar recomeça limpo.
    if newRound or (state.phase == 'end' and not (Game.state and Game.state.phase == 'end')) then clearZoneBlips() end
    Game.state = state
    if state.storm then
        -- elapsed = ms de ronda ao vivo no servidor; converte para o relógio deste client.
        storm = { zones = state.storm.zones, liveAt = state.storm.elapsed and (GetGameTimer() - state.storm.elapsed) or nil }
    else
        storm = nil
    end
    PVP.SendUI('game:state', state)
    if newRound then
        setBuyMenu(true) -- a ronda começa com o menu de compra aberto (B/Esc fecha)
        -- O som de início ("LUTA!") toca na NUI, no mesmo relógio da contagem 3, 2, 1 (ver GameHud.tsx).
    end    if spectating then -- o colega observado morreu ou saiu: passa ao seguinte
        local still = false
        for _, p in ipairs(aliveTeammates()) do
            if p.id == spectating then still = true end
        end
        if not still then cycleSpectate(1) end
    end
    FreezeEntityPosition(PlayerPedId(), state.phase == 'buy')
    if state.phase ~= 'live' then clearFarBlips() end -- entre rondas não há posições novas
    if buyOpen and not state.economy.canBuy then setBuyMenu(false) end
end)

-- Tempestade: o servidor viu-me fora da zona neste segundo (o dano ignora o colete).
RegisterNetEvent('pvp:game:stormHit', function(damage)
    if not Game.active or not alive or type(damage) ~= 'number' then return end
    local ped = PlayerPedId()
    if not isDead(ped) then ApplyDamageToPed(ped, math.floor(math.max(0, math.min(damage, 200))), false) end
end)

--- Encaixa um ponto aproximado na estrada mais próxima: devolve o spawn (atrás dos carros, mais longe do centro) e
--- 'count' carros em nós de estrada diferentes, a pelo menos 'spacing' m uns dos outros, virados para o centro.
local function snapSide(point, req)
    local x1, y1, x2, y2 = point.x - req.radius, point.y - req.radius, point.x + req.radius, point.y + req.radius
    local timeout = GetGameTimer() + 2500
    while not AreNodesLoadedForArea(x1, y1, x2, y2) and GetGameTimer() < timeout do
        RequestPathNodesInAreaThisFrame(x1, y1, x2, y2)
        Wait(0)
    end
    local c = req.center
    local cars = {}
    for n = 1, 40 do
        if #cars >= req.count then break end
        local found, pos, heading = GetNthClosestVehicleNodeWithHeading(point.x, point.y, point.z, n, 1, 3.0, 0)
        if found and #(pos.xy - vector2(point.x, point.y)) <= req.radius then
            local ok = true
            for _, other in ipairs(cars) do
                if #(pos.xy - other.xy) < req.spacing then ok = false break end
            end
            if ok then
                -- O nó dá o sentido da estrada; vira o carro para o lado do centro.
                local toCenter = Storm.Heading(pos.x, pos.y, c.x, c.y)
                local diff = math.abs(((heading - toCenter) + 180.0) % 360.0 - 180.0)
                if diff > 90.0 then heading = (heading + 180.0) % 360.0 end
                cars[#cars + 1] = vec4(pos.x, pos.y, pos.z, heading)
            end
        end
    end
    if #cars == 0 then return nil end
    -- Os jogadores nascem 10 m atrás do primeiro carro (do lado de fora), virados para o centro.
    local first = cars[1]
    local dx, dy = first.x - c.x, first.y - c.y
    local len = math.max(0.001, math.sqrt(dx * dx + dy * dy))
    local sx, sy = first.x + dx / len * 10.0, first.y + dy / len * 10.0
    return { spawn = vec4(sx, sy, first.z, Storm.Heading(sx, sy, c.x, c.y)), cars = cars }
end

-- O servidor não conhece as estradas: pede a um jogador da partida para encaixar os spawns e os carros (validado lá).
RegisterNetEvent('pvp:game:resolveSides', function(token, req)
    if type(req) ~= 'table' or not req.a or not req.b then return end
    CreateThread(function()
        local out = {}
        for _, key in ipairs({ 'a', 'b' }) do
            local ok, side = pcall(snapSide, req[key], req)
            out[key] = ok and side or nil
        end
        TriggerServerEvent('pvp:game:sidesResolved', token, out)
    end)
end)

-- Relatório de combate (só o meu): ao morrer e no fim da ronda.
RegisterNetEvent('pvp:game:combat', function(report)
    PVP.SendUI('game:combat', report)
end)

RegisterNetEvent('pvp:game:kill', function(feed)
    local me = GetPlayerServerId(PlayerId())
    feed.mine = feed.killerId == me or feed.victimId == me -- destacado no feed
    PVP.SendUI('game:kill', feed)
    if feed.killerId and feed.killerId == GetPlayerServerId(PlayerId()) then
        if PVP.Setting('killSound') then PVP.PlayKillSound(PVP.Setting('killSoundId')) end
        if feed.victimId ~= me then PVP.KillName(feed.victim) end
    end
end)

--- Aviso grande no meio do ecrã (o mesmo estilo do "WASTED" do GTA Online) durante ms milissegundos.
local function bigMessage(title, text, ms)
    local sf = RequestScaleformMovie('MP_BIG_MESSAGE_FREEMODE')
    local timeout = GetGameTimer() + 2000
    while not HasScaleformMovieLoaded(sf) and GetGameTimer() < timeout do Wait(0) end
    if not HasScaleformMovieLoaded(sf) then return end
    BeginScaleformMovieMethod(sf, 'SHOW_SHARD_WASTED_MP_MESSAGE')
    ScaleformMovieMethodAddParamTextureNameString(title)
    ScaleformMovieMethodAddParamTextureNameString(text)
    ScaleformMovieMethodAddParamInt(5)
    EndScaleformMovieMethod()
    local untilAt = GetGameTimer() + ms
    while GetGameTimer() < untilAt do
        DrawScaleformMovieFullscreen(sf, 255, 255, 255, 255, 0)
        Wait(0)
    end
    SetScaleformMovieAsNoLongerNeeded(sf)
end

-- Partida cancelada (por um admin ou pelo anti-batota): sem ecrã de resultado; o motivo aparece em grande
-- no meio do ecrã antes de voltar ao lobby.
RegisterNetEvent('pvp:game:cancelled', function(text)
    if not Game.active then return end
    stop()
    if type(text) == 'string' and text ~= '' then
        bigMessage(PVP.T(Config.Text.MatchCancelledTitle), PVP.T(text), 6000)
    end
    PVP.OpenLobby()
end)

RegisterNetEvent('pvp:game:result', function(result)
    stop()
    PVP.SendUI('game:result', result)
    PVP.OpenLobby()
end)

-- Drop de teste (/pvpdrop): mostra só o ecrã do drop.
RegisterNetEvent('pvp:drops', function(drops)
    PVP.SendUI('game:drops', drops)
end)

-- Antitank (Config.Game.AntiTank): headshot de um adversário até HeadshotDistance mata logo e tira o colete.
-- Corre no jogo de quem leva o tiro; um colega de equipa nunca ativa isto.
local ANTITANK = {}
for name, dist in pairs((Config.Game.AntiTank or {}).HeadshotDistance or {}) do ANTITANK[GetHashKey(name) & 0xFFFFFFFF] = dist end

AddEventHandler('entityDamaged', function(victim, attacker, weapon)
    if not Game.active or not alive or not (Config.Game.AntiTank or {}).Enabled then return end
    if not Game.state or Game.state.phase ~= 'live' or not Game.state.myTeam then return end -- sem equipa conhecida: não arrisca
    local me = PlayerPedId()
    if victim ~= me or not attacker or attacker == me or not DoesEntityExist(attacker) then return end
    -- Quem dispara de dentro de um carro pode chegar como o veículo: usa quem vai ao volante.
    if IsEntityAVehicle(attacker) then attacker = GetPedInVehicleSeat(attacker, -1) end
    if not attacker or attacker == 0 or not IsEntityAPed(attacker) or not IsPedAPlayer(attacker) then return end
    local hash = (tonumber(weapon) or 0) & 0xFFFFFFFF
    local maxDist = ANTITANK[hash]
    if not maxDist then return end
    local attackerId = GetPlayerServerId(NetworkGetPlayerIndexFromPed(attacker))
    if not attackerId or attackerId <= 0 or teammateIds()[attackerId] then return end -- mesma equipa: não se aplica
    -- O osso já não se apaga (ClearPedLastDamageBone): o reportDeath também o lê para o headshot do killfeed,
    -- e cada tiro novo escreve o seu próprio osso.
    local hit, bone = GetPedLastDamageBone(victim)
    if not hit or not isHeadBone(bone) then return end
    if #(GetPedBoneCoords(me, bone, 0.0, 0.0, 0.0) - GetEntityCoords(attacker)) > maxDist then return end
    headKill = { attacker = attackerId, weapon = hash, at = GetGameTimer() }
    -- Morte garantida: tira o colete e põe a vida a 0 (o ApplyDamageToPed de 400 podia não chegar).
    -- Vida a descer não é sinalizada pelo anti-batota (só vida acima do máximo ou a subir sozinha).
    SetPedArmour(victim, 0)
    SetEntityHealth(victim, 0)
end)

-- Quem me acerta conta para as assistências (só a vítima precisa de saber).
AddEventHandler('gameEventTriggered', function(name, args)
    if not Game.active or name ~= 'CEventNetworkEntityDamage' then return end
    local victim, attacker = args[1], args[2]
    local me = PlayerPedId()
    if victim ~= me or not attacker or attacker == victim then return end
    if DoesEntityExist(attacker) and IsEntityAPed(attacker) and IsPedAPlayer(attacker) then
        damagers[GetPlayerServerId(NetworkGetPlayerIndexFromPed(attacker))] = true
    end
end)

PVP.Forward('game:buy', 'pvp:game:buy')
PVP.Forward('game:sell', 'pvp:game:sell')

RegisterNUICallback('game:buyClose', function(_, cb)
    cb({})
    setBuyMenu(false)
end)

-- Teclas (menu de compra, armas, itens, tabela…): client/settings.lua, com as escolhidas nas Definições.
function Game.ToggleBuy() setBuyMenu(not buyOpen) end

--- Partida do torneio na preparação com escolha de arma (o menu de armas abre e fecha também com a tecla da tabela).
function Game.TournamentPick()
    local s = Game.state
    return Game.active and s ~= nil and s.tournament ~= nil and s.economy.canBuy == true
end


AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() or not Game.active then return end
    FreezeEntityPosition(PlayerPedId(), false)
    SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
end)

-- Animação da rádio: o pma-voice só a mete ao carregar na tecla; aqui faz-se nós para a parar enquanto o jogador mira
-- e a retomar sozinha se ainda estiver a falar quando deixa de mirar.
local RADIO_DICT, RADIO_ANIM = 'random@arrests', 'generic_radio_enter' -- as mesmas do pma-voice (client/module/radio.lua)
local radioTalking = false
CreateThread(function()
    if GetResourceState('pma-voice') == 'started' then exports['pma-voice']:setDisableRadioAnim(true) end
end)
AddEventHandler('pma-voice:radioActive', function(on)
    radioTalking = on == true
    if not radioTalking then return end
    CreateThread(function()
        lib.requestAnimDict(RADIO_DICT)
        while radioTalking do
            local ped = PlayerPedId()
            local playing = IsEntityPlayingAnim(ped, RADIO_DICT, RADIO_ANIM, 3)
            if IsPlayerFreeAiming(PlayerId()) then
                if playing then StopAnimTask(ped, RADIO_DICT, RADIO_ANIM, -4.0) end
            elseif not playing then
                TaskPlayAnim(ped, RADIO_DICT, RADIO_ANIM, 8.0, 2.0, -1, 50, 2.0, false, false, false)
            end
            Wait(0)
        end
        StopAnimTask(PlayerPedId(), RADIO_DICT, RADIO_ANIM, -4.0)
        RemoveAnimDict(RADIO_DICT)
    end)
end)

-- /pvpradar anel thick|dots|edge|off | zoom <n> | reset: muda o anel da zona e o zoom do radar (só o teu, para testar).
RegisterCommand('pvpradar', function(_, args)
    local action = args[1]
    if action == 'fill' and (args[2] == 'on' or args[2] == 'off') then
        radarOpts.fill = args[2] == 'on'
        clearZoneBlips()
        print(('[pvp] radar: fora da zona pintado = %s'):format(args[2]))
    elseif action == 'calib' then
        local what, v = args[2], tonumber(args[3])
        if what == 'escala' and v and v > 0 then OV.Scale = v
        elseif what == 'x' and v then OV.X = v
        elseif what == 'y' and v then OV.Y = v
        elseif what == 'distancia' and v and v > 10 then OV.Distance = v
        elseif what then return print('[pvp] uso: /pvpradar calib escala|x|y|distancia <valor>') end
        print(('[pvp] radar overlay: Distance = %.1f, Scale = %.3f, X = %.3f, Y = %.3f  (põe em Config.Storm.Minimap.Overlay)')
            :format(OV.Distance, OV.Scale, OV.X, OV.Y))
    elseif (action == 'anel' or action == 'ring') and (args[2] == 'overlay' or args[2] == 'thick' or args[2] == 'dots' or args[2] == 'edge' or args[2] == 'off') then
        radarOpts.ring = args[2]
        clearZoneBlips()
        print(('[pvp] radar: anel da zona = %s'):format(radarOpts.ring))
    elseif action == 'zoom' and tonumber(args[2]) then
        radarOpts.zoom = math.max(0, math.min(1400, math.floor(tonumber(args[2]))))
        SetRadarZoom(radarOpts.zoom)
        print(('[pvp] radar: zoom %d'):format(radarOpts.zoom))
    elseif action == 'refresh' then
        Game.RefreshRadar(true)
        print('[pvp] radar: refeito')
    elseif action == 'reset' then
        radarOpts.zoom, radarOpts.ring = Config.Storm.Minimap.Zoom or 0, Config.Storm.Minimap.Ring or 'edge'
        radarOpts.fill = (Config.Storm.Minimap.Fill or {}).Enabled == true
        clearZoneBlips()
        SetRadarZoom(radarOpts.zoom)
        print('[pvp] radar: valores da config')
    else
        print('[pvp] uso: /pvpradar anel overlay|edge|thick|dots|off | calib escala|x|y|distancia <v> | fill on|off | zoom <0-1400> | refresh | reset')
    end
end, false)

-- /pvpparede fill <0-255> | cor <r> <g> <b> | linhas <0-255> | reset: afina a parede da tempestade em jogo (só no teu
-- cliente) e escreve na consola F8 a linha Wall pronta a copiar para Config.Storm.
local function printWall()
    local w, o = SC.Wall, wallOpts
    local glow = o.glow and ('{ %d, %d, %d }'):format(o.glow[1], o.glow[2], o.glow[3]) or 'nil'
    print(('[pvp] Wall = { Color = { %d, %d, %d }, Alpha = %d, FillColor = { %d, %d, %d }, Fill = %d, GlowColor = %s, Cell = %.1f, Height = %.1f, Range = %.1f },')
        :format(o.color[1], o.color[2], o.color[3], o.alpha, o.fillColor[1], o.fillColor[2], o.fillColor[3], o.fill, glow, w.Cell, w.Height, w.Range))
end

RegisterCommand('pvpparede', function(_, args)
    local n = function(i) local v = tonumber(args[i]); return v and math.max(0, math.min(255, math.floor(v))) end
    local action = args[1]
    if action == 'fill' and n(2) then
        wallOpts.fill = n(2)
    elseif action == 'cor' and n(2) and n(3) and n(4) then
        wallOpts.fillColor = { n(2), n(3), n(4) }
    elseif action == 'linhas' and n(2) then
        wallOpts.alpha = n(2)
    elseif action == 'reset' then
        resetWallOpts()
    else
        return print('[pvp] uso: /pvpparede fill <0-255> | cor <r> <g> <b> | linhas <0-255> | reset')
    end
    printWall()
end, false)

-- Sem cover do GTA: o Q (INPUT_COVER, 44) deixa de encostar às paredes, no lobby e nas partidas.
-- Quem lê o Q (admin, roupa, teclas das Definições) usa IsDisabledControl*, por isso continua a funcionar.
CreateThread(function()
    while true do
        DisableControlAction(0, 44, true)
        Wait(0)
    end
end)
