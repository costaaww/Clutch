-- Anti-batota do servidor (Config.Anticheat). Três camadas:
--  1. Eventos de rede que só menus de batota usam (explosões, dar/tirar armas, ClearPedTasks, fogo, projéteis,
--     partículas, ragdoll a outros): são SEMPRE cancelados aqui, por isso não chegam aos outros jogadores.
--  2. Verificação do estado de cada jogador em partida, lida no próprio servidor (OneSync): godmode, vida/colete,
--     velocidade, NoClip a subir, teletransporte e armas na mão (server/game.lua já tira as que não entregou).
--  3. Relatórios do client (client/anticheat.lua) para o que só o jogo vê (colisão desligada, invisível,
--     multiplicadores de dano, proofs) + sinal de vida (sem sinal = anti-batota parado) + recursos injetados.
-- Cada deteção soma strikes; ao chegar ao limite aplica o castigo (log/kick/ban). A staff nunca é castigada.
Anticheat = {}

local C = Config.Anticheat
if C.ReportOnly then print('^3[pvp] anti-batota: modo só report (sem kick nem ban) — temporário, 21/12^7') end
local L = C.Limits
local T = Config.Text

local function h32(v)
    local n = math.tointeger(tonumber(v))
    return n and (n & 0xFFFFFFFF)
end

local UNARMED = h32(GetHashKey('WEAPON_UNARMED'))
local KNOWN = { [UNARMED] = true } -- armas que existem neste servidor
for _, w in ipairs(Weapons.List) do KNOWN[h32(w.hashKey)] = w end

-- Explosões que o próprio mapa gera quando alguém dá tiros num carro, bomba de gasolina, botija, barril…
-- São canceladas na mesma (ninguém leva dano de explosões), mas não contam como batota.
local AMBIENT_EXPLOSION = {}
for _, t in ipairs({ 6, 7, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 24, 26, 27, 28, 31, 34 }) do AMBIENT_EXPLOSION[t] = true end
-- Só estas contam como batota (granadas, RPG, bombas, munições explosivas...). O resto (bombas de gasolina, barris,
-- botijas, carros, aviões, tipos novos do GTA) cancela-se sem report, porque nasce de tiros normais.
local WEAPON_EXPLOSION = {}
for _, t in ipairs({ 0, 1, 2, 3, 4, 5, 18, 19, 20, 21, 25, 32, 36, 38, 40, 43, 59 }) do WEAPON_EXPLOSION[t] = true end

local strikes = {}   -- [src] = { [kind] = { times = {}, details = {} } }
local punished = {}  -- [src] = true: já expulso/banido (não repete)
local lastLog = {}   -- [src..kind] = os.time() do último aviso só de registo
local heartbeat = {} -- [src] = GetGameTimer() do último sinal de vida
local restarted = {} -- [resource] = GetGameTimer() do último start/stop no servidor
local blasts = {}    -- explosões recentes { x, y, z, at }: quem estiver perto pode ser projetado (não é NoClip)
local BLAST_RADIUS, BLAST_GRACE, VEHICLE_GRACE = 40.0, 6000, 4000

--- Houve uma explosão perto desta posição nos últimos BLAST_GRACE ms?
local function nearBlast(pos, now)
    for i = #blasts, 1, -1 do
        local b = blasts[i]
        if now - b.at > BLAST_GRACE then
            table.remove(blasts, i)
        else
            local dx, dy, dz = pos.x - b.x, pos.y - b.y, pos.z - b.z
            if dx * dx + dy * dy + dz * dz < BLAST_RADIUS * BLAST_RADIUS then return true end
        end
    end
    return false
end

local function srcOf(v)
    local n = math.tointeger(tonumber(v))
    return n and n > 0 and n or nil
end

--- Jogador na Ruína (mundo aberto com RPG e lança-mísseis).
local function inRuin(sender)
    local src = srcOf(sender)
    return src ~= nil and Ruin ~= nil and Ruin.Has ~= nil and Ruin.Has(src)
end

--- Dentro de um veículo (na Ruína não se dispara de dentro de veículos, nem as armas deles).
local function inVehicle(sender)
    local src = srcOf(sender)
    local ped = src and GetPlayerPed(src) or 0
    return ped ~= 0 and GetVehiclePedIsIn(ped, false) ~= 0
end

local function matchInfo(src)
    local game = Game.PlayerState(src)
    if not game then return nil end
    return { mode = game.match.mode, map = game.map.label, id = game.dbId, round = game.round }
end

--- Regista uma deteção. Ao chegar aos strikes da deteção (dentro de Window segundos) aplica o castigo.
local requestClip -- definida na secção 4 (mira)

function Anticheat.Detect(src, kind, detail)
    src = srcOf(src)
    local d = C.Detections[kind]
    if not C.Enabled or not src or not d or punished[src] or not GetPlayerName(src) then return end
    -- Quem assiste uma partida (staff ou caster do torneio) está invisível, sem colisão, invencível e a mudar de sítio
    -- com a câmara: nada disso é batota, e não tem armas nem conta para a partida.
    if Game.IsSpectating and Game.IsSpectating(src) then return end

    local now = os.time()
    strikes[src] = strikes[src] or {}
    local s = strikes[src][kind] or { times = {}, details = {} }
    strikes[src][kind] = s
    local times, details = {}, {}
    for i, t in ipairs(s.times) do
        if now - t < C.Window then times[#times + 1], details[#details + 1] = t, s.details[i] end
    end
    times[#times + 1], details[#details + 1] = now, Reports.Clean(tostring(detail or d.label), 120)
    s.times, s.details = times, details

    local p = PVP.Players[src]
    local name = p and p.name or GetPlayerName(src)
    print(('^3[pvp] anti-batota: %s (#%d) %s: %s (%d/%d)^7'):format(name, src, kind, details[#details], #times, d.strikes))
    if #times < d.strikes then return end
    s.times, s.details = {}, {}

    local staff = Admin.IsMod(src)
    -- ReportOnly (temporário, 21/12, pedido do Antonio): tudo só reporta, sem kick nem ban.
    local action = (staff or C.ReportOnly) and 'log' or d.action
    if action == 'log' then -- só avisa, no máximo uma vez por minuto por deteção (não enche o Discord)
        local key = src .. ':' .. kind
        if lastLog[key] and now - lastLog[key] < 60 then return end
        lastLog[key] = now
    end
    if staff then table.insert(details, 1, '(staff: sem castigo)') end
    local info = {
        label = d.label, action = action, details = details, match = matchInfo(src),
        player = { name = name, pid = p and p.pid, identifier = p and p.identifier },
    }

    -- Expulso/banido a meio de uma partida: a partida é cancelada para todos (não conta para o rank) e cada
    -- jogador vê no ecrã que foi por haver um jogador com batota.
    if action ~= 'log' then
        local matchId = Game.MatchOf(src)
        if matchId then pcall(Game.Cancel, matchId, T.MatchCancelledCheater) end
    end

    if action == 'ban' then
        punished[src] = true
        info.banId = Admin.AutoBan(src, ('Anti-batota: %s'):format(d.label), C.BanHours)
        Reports.Detection(src, info)
        if not info.banId then DropPlayer(tostring(src), T.KickMessage:format('Anti-batota: ' .. d.label)) end
    elseif action == 'kick' then
        punished[src] = true
        Reports.Detection(src, info)
        print(('^1[pvp] anti-batota expulsou %s: %s^7'):format(name, d.label))
        DropPlayer(tostring(src), T.KickMessage:format('Anti-batota: ' .. d.label))
    else
        -- Mira (aimbot, silent aim, magic bullet): o report leva um clip dos últimos segundos do ecrã do jogador.
        local clip = C.Aim and C.Aim.ClipKinds and C.Aim.ClipKinds[kind] and requestClip
        Reports.Detection(src, info, clip and function(reportId) clip(src, reportId) end or nil)
    end
end

--- Dono (server id) da entidade de uma rede, ou nil.
local function ownerOfNet(netId)
    netId = math.tointeger(tonumber(netId))
    local ent = netId and NetworkGetEntityFromNetworkId(netId)
    if not ent or ent == 0 or not DoesEntityExist(ent) then return nil, nil end
    return NetworkGetEntityOwner(ent), ent
end

--- O evento mexe num jogador que não é o próprio? (dar/tirar armas, ClearPedTasks…)
local function targetsOtherPlayer(sender, pedNetId)
    local owner, ent = ownerOfNet(pedNetId)
    if not ent then return false end
    return owner ~= sender and GetEntityType(ent) == 1 and IsPedAPlayer(ent), owner
end

-- ------------------------------------------------------------------ 1. eventos de rede

-- Explosões: nenhuma arma do servidor explode. Todas são canceladas; as que não vêm do mapa (carro, bomba de
-- gasolina…) ou são invisíveis/silenciosas (o truque dos menus para matar ou dar ragdoll) contam como batota.
AddEventHandler('explosionEvent', function(sender, ev)
    -- Na Ruína as explosões passam (RPG e lança-mísseis), menos as invisíveis, que são dos menus, e as que saem de
    -- dentro de um veículo (mísseis da Oppressor e afins): essas cancelam-se sem contar como batota, a não ser as do
    -- próprio mapa (o carro a rebentar).
    local kind = type(ev) == 'table' and math.tointeger(tonumber(ev.explosionType)) or -1
    local ruin = type(ev) == 'table' and not ev.isInvisible and inRuin(sender)
    local allowed = ruin and (AMBIENT_EXPLOSION[kind] or not inVehicle(sender))
    if not allowed then CancelEvent() end
    if type(ev) ~= 'table' then return end
    local bx, by, bz = tonumber(ev.posX), tonumber(ev.posY), tonumber(ev.posZ)
    if bx and by and bz and #blasts < 200 then blasts[#blasts + 1] = { x = bx, y = by, z = bz, at = GetGameTimer() } end
    if ruin then return end
    if not WEAPON_EXPLOSION[kind] and not ev.isInvisible then return end
    Anticheat.Detect(sender, 'explosion', ('tipo %d%s%s, dano %.1f'):format(kind, ev.isInvisible and ', invisível' or '',
        ev.isAudible == false and ', sem som' or '', tonumber(ev.damageScale) or 0))
end)

-- Dar/tirar armas a outro ped: o servidor entrega as armas por si (GiveWeaponToPed no servidor não passa aqui).
AddEventHandler('giveWeaponEvent', function(sender, data)
    CancelEvent()
    local other, owner = targetsOtherPlayer(srcOf(sender), type(data) == 'table' and data.pedId)
    if other then
        Anticheat.Detect(sender, 'giveweapon', ('deu a arma %s ao jogador #%s'):format(tostring(data.weaponType), tostring(owner)))
    end
end)

AddEventHandler('removeWeaponEvent', function(sender, data)
    CancelEvent()
    local other, owner = targetsOtherPlayer(srcOf(sender), type(data) == 'table' and data.pedId)
    if other then Anticheat.Detect(sender, 'giveweapon', ('tirou a arma %s ao jogador #%s'):format(tostring(data.weaponType), tostring(owner))) end
end)

AddEventHandler('removeAllWeaponsEvent', function(sender, data)
    CancelEvent()
    local other, owner = targetsOtherPlayer(srcOf(sender), type(data) == 'table' and data.pedId)
    if other then Anticheat.Detect(sender, 'giveweapon', ('tirou todas as armas ao jogador #%s'):format(tostring(owner))) end
end)

-- ClearPedTasks noutro jogador: congela-o, tira-o do carro ou deita-o abaixo. O jogo só o faz no próprio ped.
AddEventHandler('clearPedTasksEvent', function(sender, data)
    local other, owner = targetsOtherPlayer(srcOf(sender), type(data) == 'table' and data.pedId)
    if not other then return end
    CancelEvent()
    Anticheat.Detect(sender, 'cleartasks', ('ClearPedTasks%s no jogador #%s'):format(data.immediately and 'Immediately' or '', tostring(owner)))
end)

-- Pedido de ragdoll a um ped de outro jogador (versões novas do servidor têm este evento; nas outras nunca dispara).
AddEventHandler('ragdollRequestEvent', function(sender, data)
    local other, owner = targetsOtherPlayer(srcOf(sender), type(data) == 'table' and (data.pedId or data.entityNetId))
    if not other then return end
    CancelEvent()
    Anticheat.Detect(sender, 'ragdoll', ('pediu ragdoll ao jogador #%s'):format(tostring(owner)))
end)

-- Projéteis (granadas, rockets, bombas…): nenhuma arma do servidor dispara projéteis.
AddEventHandler('startProjectileEvent', function(sender, data)
    if inRuin(sender) then -- RPG e lança-mísseis da Ruína; de dentro de um veículo nada dispara
        if inVehicle(sender) then CancelEvent() end
        return
    end
    CancelEvent()
    if type(data) ~= 'table' then return end
    Anticheat.Detect(sender, 'projectile', ('projétil %s da arma %s'):format(tostring(data.projectileHash), tostring(data.weaponHash)))
end)

-- Fogo e partículas também nascem de tiros em bombas de gasolina, barris e carros a arder: não contam como batota
-- (davam reports a quem disparava). Fora da Ruína cancelam-se; na Ruína passam, como as explosões.
AddEventHandler('fireEvent', function(sender)
    if not inRuin(sender) then CancelEvent() end
end)

-- Partículas em rede: o jogo não usa nenhuma; os menus enchem o ecrã dos outros com elas.
AddEventHandler('ptFxEvent', function(sender)
    if not inRuin(sender) then CancelEvent() end
end)

-- Eventos isco: nenhum recurso deste servidor os usa; só um menu de batota os dispara.
for _, name in ipairs(C.Honeypots or {}) do
    RegisterNetEvent(name, function()
        Anticheat.Detect(source, 'honeypot', name)
    end)
end

-- ------------------------------------------------------------------ 2. chamadas de server/game.lua

--- Arma na mão que o servidor não entregou (o game.lua já a tirou e devolveu as certas).
function Anticheat.WrongWeapon(src, hash)
    hash = h32(hash)
    if KNOWN[hash] then
        Anticheat.Detect(src, 'weapon', ('arma %s na mão sem a ter comprado'):format(KNOWN[hash].id or hash))
    else
        Anticheat.Detect(src, 'badweapon', ('arma %s na mão (não existe no servidor)'):format(tostring(hash)))
    end
end

--- Acerto com uma arma diferente da que está na mão.
function Anticheat.KillMenu(src, hash, held)
    if not KNOWN[h32(hash)] or not KNOWN[h32(held)] then
        return Anticheat.Detect(src, 'badweapon', ('acerto com a arma %s (na mão %s)'):format(tostring(hash), tostring(held)))
    end
    Anticheat.Detect(src, 'killmenu', ('acerto com %s mas na mão %s'):format(KNOWN[h32(hash)].id, KNOWN[h32(held)] == true and 'nada' or KNOWN[h32(held)].id))
end

-- ------------------------------------------------------------------ 3. verificação periódica no servidor

local function call(native, ...)
    local ok, v = pcall(native, ...)
    if ok then return v end
end

--- Verifica um jogador vivo numa ronda ao vivo (uma vez por segundo).
local function checkLive(src, pl, ped, now)
    local inv = call(GetPlayerInvincible, src)
    if inv == true or inv == 1 then
        Anticheat.Detect(src, 'godmodesrv', 'invencível (lido no servidor)')
    end

    local health, armour = GetEntityHealth(ped), GetPedArmour(ped)
    if health > L.MaxHealth or armour > L.MaxArmour then
        Anticheat.Detect(src, 'health', ('vida %d / colete %d'):format(health, armour))
    elseif pl.acHealth and health > 0 and health - pl.acHealth > L.HealthRegen and now - (pl.usedAt or 0) > 6000 then
        Anticheat.Detect(src, 'health', ('vida subiu sozinha de %d para %d'):format(pl.acHealth, health))
    end
    pl.acHealth = health

    local pos = GetEntityCoords(ped)
    local inVehicle = GetVehiclePedIsIn(ped, false) ~= 0
    if inVehicle then pl.acVehicleAt = now end
    local last = pl.acPos
    pl.acPos = { x = pos.x, y = pos.y, z = pos.z, at = now, vehicle = inVehicle }
    if not last then return end
    -- Projetado por uma explosão (bomba de gasolina, carro) ou por um carro/ao saltar de um: não é batota.
    if nearBlast(pos, now) or nearBlast(last, now) then return end
    local dt = (now - last.at) / 1000
    if dt < 0.5 or dt > 3.0 then return end
    local dx, dy, dz = pos.x - last.x, pos.y - last.y, pos.z - last.z
    local flat = math.sqrt(dx * dx + dy * dy)
    local dist = math.sqrt(flat * flat + dz * dz)

    local limit = L.Teleport * dt * ((inVehicle or last.vehicle) and L.VehicleFactor or 1.0)
    if dist > limit then
        return Anticheat.Detect(src, 'teleport', ('%.0f m em %.1f s'):format(dist, dt))
    end
    if inVehicle or last.vehicle or now - (pl.acVehicleAt or 0) < VEHICLE_GRACE then return end -- a pé há uns segundos
    if flat / dt > L.FootSpeed then
        Anticheat.Detect(src, 'speed', ('%.1f m/s a pé'):format(flat / dt))
    end
    if dz / dt > L.RiseSpeed then
        Anticheat.Detect(src, 'noclip', ('a subir %.1f m/s a pé'):format(dz / dt))
    end
end

--- Fora das partidas (lobby) ninguém tem armas: tira-as.
local function checkLobby(src, ped)
    local held = h32(GetSelectedPedWeapon(ped))
    if held and held ~= UNARMED then
        RemoveAllPedWeapons(ped, true)
        Anticheat.WrongWeapon(src, held)
    end
end

CreateThread(function()
    while true do
        Wait(1000)
        if C.Enabled then
            local now = GetGameTimer()
            for src in pairs(PVP.Players) do
                local ped = GetPlayerPed(src)
                if ped ~= 0 and DoesEntityExist(ped) and not punished[src] then
                    local game, pl = Game.PlayerState(src)
                    if pl and not pl.left then
                        if game.phase == 'live' and pl.alive then
                            checkLive(src, pl, ped, now)
                        else
                            pl.acHealth, pl.acPos = nil, nil -- a ronda seguinte começa do zero (o spawn teletransporta)
                        end
                    elseif not game and not Game.IsSpectating(src) and not Admin.IsMod(src) and not (Ruin.Has and Ruin.Has(src)) and not (Ffa and Ffa.Has(src)) then -- a Ruína e o FFA têm armas
                        checkLobby(src, ped)
                    end
                end
                -- Anti-batota do client parado (threads mortas por um executor): sem sinal há demasiado tempo.
                if heartbeat[src] and now - heartbeat[src] > C.HeartbeatTimeout * 1000 then
                    heartbeat[src] = nil
                    Anticheat.Detect(src, 'heartbeat', ('sem sinal há mais de %d s'):format(C.HeartbeatTimeout))
                end
            end
        end
    end
end)

-- ------------------------------------------------------------------ 4. mira e anti-ESP

local A = C.Aim or {}
local aimStats = {}  -- [src] = { match, hits, heads, flagged }: acertos em jogadores nesta partida
local lastHits = {}  -- [vítima] = { [atirador] = GetGameTimer() } (o servidor viu esse tiro)
local recordUntil = {} -- [src] = GetGameTimer() até quando o client está a gravar
local clipWanted = {}  -- [src] = { [reportId] = GetGameTimer() do pedido }
local culled = {}      -- [src] = raio de culling aplicado

--- Começa (ou prolonga) a gravação do ecrã de um suspeito: só grava quem já deu sinais, para não pesar a ninguém.
local function record(src)
    if not A.Clips or not A.ClipKinds then return end
    local now = GetGameTimer()
    if (recordUntil[src] or 0) - now > A.RecordSeconds * 500 then return end -- ainda tem mais de metade do tempo
    recordUntil[src] = now + A.RecordSeconds * 1000
    TriggerClientEvent('pvp:ac:record', src, A.RecordSeconds)
end

function requestClip(src, reportId)
    if not A.Clips then return end
    if not reportId or not GetPlayerName(src) then return end
    clipWanted[src] = clipWanted[src] or {}
    clipWanted[src][reportId] = GetGameTimer()
    TriggerClientEvent('pvp:ac:clip', src, reportId, A.ClipSeconds)
end

local lastHitBy = {} -- [atirador] = GetGameTimer() do último acerto num jogador
local snaps = {}     -- [atirador] = { at, angle } do último salto de mira (pvp:ac:snap)
local SNAP_MATCH = 600 -- ms entre o salto de mira e o acerto para contarem juntos

local function snapHit(attacker, angle)
    record(attacker)
    Anticheat.Detect(attacker, 'aimsnap', ('mira rodou %.0f° num instante e acertou'):format(angle))
end

--- Acerto de um jogador noutro, já validado em server/game.lua (weaponDamageEvent).
function Anticheat.Hit(attacker, victim, headshot, matchId)
    local now = GetGameTimer()
    lastHits[victim] = lastHits[victim] or {}
    lastHits[victim][attacker] = now
    lastHitBy[attacker] = now
    local snap = snaps[attacker]
    if snap and now - snap.at <= SNAP_MATCH then
        snaps[attacker] = nil
        snapHit(attacker, snap.angle)
    end
    local s = aimStats[attacker]
    if not s or s.match ~= matchId then
        s = { match = matchId, hits = 0, heads = 0 }
        aimStats[attacker] = s
    end
    s.hits = s.hits + 1
    if headshot then s.heads = s.heads + 1 end
    local ratio = s.heads / s.hits
    if s.hits >= A.RecordMinHits and ratio >= A.RecordRatio then record(attacker) end
    if not s.flagged and s.hits >= A.HeadshotMinHits and ratio >= A.HeadshotRatio then
        s.flagged = true -- uma vez por partida
        Anticheat.Detect(attacker, 'aimbot', ('%d%% dos acertos na cabeça (%d de %d)'):format(math.floor(ratio * 100 + 0.5), s.heads, s.hits))
    end
end

--- Pura: o que um relatório da vítima diz sobre o tiro. Devolve a deteção e o detalhe, ou nil.
function Anticheat.JudgeHit(los, angle)
    if los == false then return 'magicbullet', 'acertou sem linha de vista' end
    angle = tonumber(angle)
    if angle and angle >= A.SilentAngle and angle <= 180 then
        return 'silentaim', ('acertou a %.0f° de para onde estava virado'):format(angle)
    end
end

-- A vítima (cujo jogo o atirador não controla) diz se havia linha de vista e para onde o atirador estava virado.
-- Só conta se o servidor viu esse acerto há pouco: ninguém consegue incriminar outro jogador com isto.
RegisterNetEvent('pvp:ac:hit', function(attacker, los, angle)
    local src = source
    attacker = math.tointeger(tonumber(attacker))
    if not attacker or attacker == src or not Utils.Throttle(src, 'ac:hit', 150) then return end
    local t = lastHits[src] and lastHits[src][attacker]
    if not t or GetGameTimer() - t > 2500 then return end
    local game, pl = Game.PlayerState(attacker)
    if not pl or pl.left or Game.PlayerState(src) ~= game or game.phase ~= 'live' then return end
    local kind, detail = Anticheat.JudgeHit(los, angle)
    if not kind then return end
    record(attacker)
    local victim = PVP.Players[src]
    Anticheat.Detect(attacker, kind, ('%s em %s'):format(detail, victim and victim.name or ('#' .. src)))
end)

-- O jogo do atirador diz que a mira saltou muitos graus mesmo antes de disparar. Só conta se acertou num jogador
-- (agora ou nos ms seguintes): um salto de mira para o vazio não é aimbot.
RegisterNetEvent('pvp:ac:snap', function(angle)
    local src = source
    angle = tonumber(angle)
    if not angle or angle < A.SnapAngle or angle > 360 or not Utils.Throttle(src, 'ac:snap', 200) then return end
    local game, pl = Game.PlayerState(src)
    if not pl or pl.left or not pl.alive or game.phase ~= 'live' then return end
    if lastHitBy[src] and GetGameTimer() - lastHitBy[src] <= SNAP_MATCH then
        lastHitBy[src] = nil
        return snapHit(src, angle)
    end
    snaps[src] = { at = GetGameTimer(), angle = angle }
end)

-- Clip pedido depois de um report: frames { t = ms antes do pedido (negativo), img = data URI } → pvp_report_clips.
RegisterNetEvent('pvp:ac:clip', function(reportId, frames)
    local src = source
    reportId = math.tointeger(tonumber(reportId))
    local want = clipWanted[src]
    if not reportId or not want or not want[reportId] or GetGameTimer() - want[reportId] > 120000 then return end
    want[reportId] = nil
    local clean = Anticheat.CleanClip(frames)
    if not clean then return end
    MySQL.insert('INSERT IGNORE INTO pvp_report_clips (report_id, frames) VALUES (?, ?)', { reportId, json.encode(clean) })
end)

--- Pura: só frames válidos (imagens pequenas, até MaxFrames). nil se não houver nenhum.
function Anticheat.CleanClip(frames)
    if type(frames) ~= 'table' then return nil end
    local out, total = {}, 0
    for i = 1, math.min(#frames, A.MaxFrames) do
        local f = frames[i]
        local img = type(f) == 'table' and f.img
        local t = type(f) == 'table' and tonumber(f.t)
        if type(img) == 'string' and t and #img <= A.MaxFrameBytes and (img:match('^data:image/webp;base64,') or img:match('^data:image/jpeg;base64,'))
            and not img:find('[^%w%+/=:;,%-]') then
            total = total + #img
            if total > A.MaxClipBytes then break end
            out[#out + 1] = { t = math.floor(t), img = img }
        end
    end
    return #out > 0 and out or nil
end

-- Anti-ESP: numa ronda, um jogador vivo só recebe do servidor o que está a menos de CullRadius metros. Um menu
-- não consegue desenhar quem o jogo não conhece. Mortos (a ver colegas), staff e lobby ficam com o normal (0).
local function applyCulling(src, radius)
    if culled[src] == radius then return end
    culled[src] = radius
    pcall(SetPlayerCullingRadius, src, radius + 0.0)
end

CreateThread(function()
    while true do
        Wait(1000)
        local radius = A.CullRadius or 0
        for src in pairs(PVP.Players) do
            local game, pl = Game.PlayerState(src)
            local on = radius > 0 and pl and not pl.left and pl.alive and (game.phase == 'live' or game.phase == 'buy')
            applyCulling(src, on and radius or 0)
        end
    end
end)

-- ------------------------------------------------------------------ relatórios do client

-- O que só o próprio jogo consegue ver. O client é do jogador (pode mentir ou calar-se), por isso tudo o que dá
-- para ver no servidor é visto lá; isto apanha o resto dos menus comuns.
local CLIENT_KINDS = { godmode = true, health = true, invisible = true, noclip = true, damage = true, ragdoll = true }

RegisterNetEvent('pvp:ac:report', function(kind, detail)
    local src = source
    if type(kind) ~= 'string' or not CLIENT_KINDS[kind] then return end
    if not Utils.Throttle(src, 'ac:' .. kind, 400) then return end
    local game, pl = Game.PlayerState(src)
    if not pl or game.phase ~= 'live' or not pl.alive then return end -- só conta durante a ronda, vivo
    Anticheat.Detect(src, kind, ('%s (client)'):format(Reports.Clean(tostring(detail), 100)))
end)

RegisterNetEvent('pvp:ac:hb', function()
    local src = source
    if not Utils.Throttle(src, 'ac:hb', 3000) then return end
    heartbeat[src] = GetGameTimer()
end)

-- Recursos que o jogo do jogador diz ter: um que o servidor não tem foi injetado por um executor.
local function isInjected(name)
    if type(name) ~= 'string' or name == '' or name:sub(1, 5) == '_cfx_' then return false end
    return GetResourceState(name) == 'missing'
end

RegisterNetEvent('pvp:ac:resources', function(list)
    local src = source
    if type(list) ~= 'table' or not Utils.Throttle(src, 'ac:resources', 5000) then return end
    for i = 1, math.min(#list, 300) do
        if isInjected(list[i]) then return Anticheat.Detect(src, 'injection', ('recurso "%s"'):format(tostring(list[i]))) end
    end
end)

RegisterNetEvent('pvp:ac:resourceStart', function(name)
    local src = source
    if not Utils.Throttle(src, 'ac:resStart', 250) then return end
    if isInjected(name) then Anticheat.Detect(src, 'injection', ('recurso "%s"'):format(name)) end
end)

-- Um recurso do servidor parou só no jogo deste jogador (ex.: o pma-voice ou o próprio anti-batota de outro recurso).
-- Ignora recursos que o servidor parou/reiniciou há pouco (aí param em todos os clients, é normal).
RegisterNetEvent('pvp:ac:resourceStop', function(name)
    local src = source
    if type(name) ~= 'string' or not Utils.Throttle(src, 'ac:resStop', 250) then return end
    if GetResourceState(name) ~= 'started' then return end
    if restarted[name] and GetGameTimer() - restarted[name] < 60000 then return end
    Anticheat.Detect(src, 'resource', ('parou o recurso "%s"'):format(name))
end)

AddEventHandler('onResourceStop', function(name) restarted[name] = GetGameTimer() end)
AddEventHandler('onResourceStart', function(name) restarted[name] = GetGameTimer() end)

AddEventHandler('playerDropped', function()
    local src = source
    strikes[src], punished[src], heartbeat[src] = nil, nil, nil
    aimStats[src], lastHits[src], recordUntil[src], clipWanted[src], culled[src] = nil, nil, nil, nil, nil
    lastHitBy[src], snaps[src] = nil, nil
    for key in pairs(lastLog) do
        if key:match('^(%d+):') == tostring(src) then lastLog[key] = nil end
    end
end)

-- Testes puros (correm no arranque como os outros módulos).
assert(h32(-1) == 0xFFFFFFFF and h32('12') == 12 and h32(nil) == nil)
assert(AMBIENT_EXPLOSION[7] and not AMBIENT_EXPLOSION[2] and not AMBIENT_EXPLOSION[4])
assert(WEAPON_EXPLOSION[4] and not WEAPON_EXPLOSION[9] and not WEAPON_EXPLOSION[27] and not WEAPON_EXPLOSION[28])
assert(KNOWN[h32(GetHashKey('WEAPON_PISTOL'))] and not KNOWN[h32(GetHashKey('WEAPON_RPG'))])
assert(Anticheat.JudgeHit(false, 0) == 'magicbullet' and Anticheat.JudgeHit(true, 170) == 'silentaim' and Anticheat.JudgeHit(true, 20) == nil)
assert(Anticheat.CleanClip({ { t = -100, img = 'data:image/webp;base64,AAAA' }, { t = 1, img = '<script>' } })[2] == nil)
assert(isInjected(nil) == false and isInjected('_cfx_internal') == false)
