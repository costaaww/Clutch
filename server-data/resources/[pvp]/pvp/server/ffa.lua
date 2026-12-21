-- FFA durante a espera (Stab City): quem está à procura de partida joga até a partida arrancar.
-- Entra sozinho ao começar a procurar (estado "searching") e sai quando a procura acaba ou a partida passa da
-- aceitação. Numa proposta (fase de aceitação) continua no FFA: se alguém recusar, nem dá por ela.
-- Não conta para nada: sem MMR, estatísticas, XP de armas nem desafios (nada disto é chamado daqui).
Ffa = {}

local F = Config.Ffa
local players = {} -- [src] = { joinedAt }

function Ffa.Has(src) return players[src] ~= nil end

function Ffa.Count()
    local n = 0
    for _ in pairs(players) do n = n + 1 end
    return n
end

--- Raio da zona de spawn: quanto menos jogadores, mais perto do centro (e uns dos outros).
function Ffa.Radius(count)
    return math.max(F.MinRadius, math.min(F.MaxRadius, F.MinRadius + F.RadiusPerPlayer * math.max(0, (count or 1) - 2)))
end

--- Spawns definidos pela staff (/pvpffa), gravados em data/ffaspawns.json. Sem nenhum, usa o círculo à volta do centro.
local FILE = 'data/ffaspawns.json'
local points = {}

local function loadPoints()
    local raw = LoadResourceFile(GetCurrentResourceName(), FILE)
    local ok, data = pcall(json.decode, raw or '[]')
    points = {}
    for _, p in ipairs(ok and type(data) == 'table' and data or {}) do
        if tonumber(p.x) and tonumber(p.y) and tonumber(p.z) then
            points[#points + 1] = { x = p.x + 0.0, y = p.y + 0.0, z = p.z + 0.0, h = (tonumber(p.h) or 0) + 0.0, by = p.by }
        end
    end
end

local function savePoints()
    return SaveResourceFile(GetCurrentResourceName(), FILE, json.encode(points, { indent = true }), -1)
end

local function dist2(a, b) return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 end

--- Até onde se pode ir antes de renascer: o raio do config, alargado para cobrir todos os spawns definidos.
function Ffa.Bounds()
    local b = F.Bounds
    for _, p in ipairs(points) do b = math.max(b, math.sqrt(dist2(p, F.Center)) + 40.0) end
    return b
end

--- Posições dos outros jogadores vivos no FFA (para não nascer em cima de ninguém).
local function others(except)
    local out = {}
    for id in pairs(players) do
        if id ~= except then
            local ped = GetPlayerPed(id)
            if ped ~= 0 and GetEntityHealth(ped) > 0 then
                local c = GetEntityCoords(ped)
                out[#out + 1] = { x = c.x, y = c.y }
            end
        end
    end
    return out
end

--- Escolhe um spawn definido: com poucos jogadores só os mais perto do centro (ficam juntos); entre esses, um dos
--- mais afastados dos outros jogadores (com sorte à mistura, para não ser sempre o mesmo).
function Ffa.PickPoint(list, count, enemies)
    if #list == 0 then return nil end
    local sorted = {}
    for i, p in ipairs(list) do sorted[i] = p end
    table.sort(sorted, function(a, b) return dist2(a, F.Center) < dist2(b, F.Center) end)
    local k = math.min(#sorted, math.max(3, (count or 1) * 2))
    local pool = {}
    for i = 1, k do
        local p, near = sorted[i], math.huge
        for _, e in ipairs(enemies or {}) do near = math.min(near, dist2(p, e)) end
        pool[i] = { p = p, score = near + math.random() * 100.0 }
    end
    table.sort(pool, function(a, b) return a.score > b.score end)
    return pool[math.random(1, math.min(#pool, 2))].p
end

--- Ponto de spawn. Spawn definido: o client usa a posição exata. Senão, ponto aleatório (uniforme no círculo) e o
--- client procura o chão e um sítio seguro perto dele.
function Ffa.Spawn(count, src)
    local p = Ffa.PickPoint(points, count, others(src))
    if p then
        return { x = p.x, y = p.y, z = p.z, h = p.h, fixed = true, cx = F.Center.x, cy = F.Center.y, radius = Ffa.Radius(count) }
    end
    local r = Ffa.Radius(count)
    local a, d = math.random() * math.pi * 2, r * math.sqrt(math.random())
    return { x = F.Center.x + math.cos(a) * d, y = F.Center.y + math.sin(a) * d, z = F.Center.z, h = math.random(0, 359) + 0.0,
        cx = F.Center.x, cy = F.Center.y, radius = r }
end

--- Arma que o jogador escolheu na NUI do FFA (TAB): uma das armas das partidas, nunca a faca.
local function pickWeapon(id)
    local w = type(id) == 'string' and Weapons.ById[id]
    if w and w.category ~= 'melee' then return w end
    return Weapons.ById[F.DefaultWeapon] or Weapons.ById[Weapons.Default]
end

--- Entrega a arma escolhida (com os acessórios equipados no Loadout) e a faca, e põe-na na mão.
-- armour: só no spawn (trocar de arma a meio não enche o colete).
local function giveWeapons(src, armour)
    local ped = GetPlayerPed(src)
    local st = players[src]
    if ped == 0 or not st then return end
    local w, knife = pickWeapon(st.weapon), Weapons.ById[Weapons.Knife]
    RemoveAllPedWeapons(ped, true)
    if knife then GiveWeaponToPed(ped, knife.hashKey, 0, false, false) end
    GiveWeaponToPed(ped, w.hashKey, w.ammo or 0, false, true)
    for _, component in ipairs(PVP.WeaponComponents(src, w.id)) do GiveWeaponComponentToPed(ped, w.hashKey, component) end
    SetCurrentPedWeapon(ped, w.hashKey, true)
    if armour then SetPedArmour(ped, F.Armour or 0) end
end

local function pvpName(id) local p = PVP.Players[id] return p and p.name or GetPlayerName(id) or ('#' .. id) end

-- Nomes de quem está no FFA, para o client de quem mata mostrar logo o "Mataste X" (sem esperar pelo servidor).
local function shareNames(src, gone)
    local mine = { [src] = gone and false or pvpName(src) }
    for id in pairs(players) do if id ~= src then TriggerClientEvent('pvp:ffa:names', id, mine) end end
    if gone then return end
    local all = {}
    for id in pairs(players) do all[id] = pvpName(id) end
    TriggerClientEvent('pvp:ffa:names', src, all)
end

local function enter(src)
    local p = PVP.Players[src]
    players[src] = { joinedAt = os.time() }
    shareNames(src)
    SetPlayerRoutingBucket(src, F.Bucket)
    TriggerClientEvent('pvp:ffa:start', src, { spawn = Ffa.Spawn(Ffa.Count(), src), skin = PVP.WithDefaultClothes(p and p.skin),
        bounds = Ffa.Bounds(), center = F.Center, respawn = F.RespawnSeconds })
end

--- Sai do FFA. toLobby: volta ao bucket do lobby (não quando sai do jogo).
-- Rádio no FFA (pedido do Antonio, 20/12): o grupo (party) fala entre si pela rádio do pma-voice, como numa
-- partida. Canal = RadioBase + id do grupo; quem está sozinho fica numa rádio só sua. O canal só aceita quem está no FFA
-- nesse grupo (addChannelCheck), para ninguém entrar na rádio dos outros pedindo o canal no client.
local RADIO_BASE = F.RadioBase or 900000
local radioChecks = {} -- [canal] = true

local function voiceReady() return GetResourceState('pma-voice') == 'started' end

local SOLO_BASE = F.SoloRadioBase or 1900000

-- Sem grupo (pedido do Antonio, 21/12): cada um fica numa rádio só sua (SoloRadioBase + id do jogador), para poder
-- carregar na tecla da rádio e fazer a animação; ninguém o ouve.
function Ffa.RadioChannel(src)
    local party = Party and Party.Get and Party.Get(src)
    if not party or #(party.members or {}) < 2 then return SOLO_BASE + src end
    return RADIO_BASE + party.id
end

local function setRadio(src, channel)
    local st = players[src]
    if not st or st.radio == channel or not voiceReady() then return end
    if channel ~= 0 and not radioChecks[channel] then
        radioChecks[channel] = true
        exports['pma-voice']:addChannelCheck(channel, function(id)
            return players[id] ~= nil and players[id].radio == channel
        end)
    end
    st.radio = channel -- antes do setPlayerRadio: o check do canal já tem de o deixar entrar
    exports['pma-voice']:setPlayerRadio(src, channel)
end

local function leave(src, dropped)
    local st = players[src]
    if not st then return end
    players[src] = nil
    shareNames(src, true)
    if dropped then return end
    -- Sai da rádio do FFA (numa partida a seguir, o Game.Start põe a da equipa).
    if st.radio and st.radio ~= 0 and voiceReady() and not Game.PlayerState(src) then exports['pma-voice']:setPlayerRadio(src, 0) end
    local ped = GetPlayerPed(src)
    if ped ~= 0 then RemoveAllPedWeapons(ped, true); SetPedArmour(ped, 0) end
    -- Se já está numa partida, a partida trata do bucket (Game.Start).
    if not Game.PlayerState(src) then SetPlayerRoutingBucket(src, Config.Lobby.BucketOffset + src) end
    TriggerClientEvent('pvp:ffa:stop', src)
end
Ffa.Leave = leave

--- Quem deve estar no FFA: à procura de partida, ou numa proposta/partida ainda na fase de aceitação (só se já lá
--- estava). Nunca quem está numa partida, na Ruína ou sem perfil.
local function wants(src, p)
    if not F.Enabled or not p or Game.PlayerState(src) or (Ruin and Ruin.Has and Ruin.Has(src)) then return false end
    if p.status == PVP.Status.Searching then return true end
    return players[src] ~= nil and p.status == PVP.Status.InMatch and Matches.InAccept(src)
end
Ffa.Wants = wants

CreateThread(function()
    SetRoutingBucketPopulationEnabled(F.Bucket, false)
    SetRoutingBucketEntityLockdownMode(F.Bucket, 'relaxed')
    while true do
        Wait(1000)
        for src, p in pairs(PVP.Players) do
            local want = wants(src, p)
            if want and not players[src] then enter(src)
            elseif not want and players[src] then leave(src) end
            if players[src] then setRadio(src, Ffa.RadioChannel(src)) end -- o grupo pode mudar durante o FFA
        end
        for src in pairs(players) do
            if not PVP.Players[src] then players[src] = nil end
        end
    end
end)

-- O client nasceu (entrada ou respawn): entrega a arma escolhida.
RegisterNetEvent('pvp:ffa:spawned', function(weapon)
    local src = source
    if not players[src] or not Utils.Throttle(src, 'ffa:spawned', 1000) then return end
    players[src].weapon = pickWeapon(weapon).id
    giveWeapons(src, true)
end)

-- Escolha de arma na NUI (TAB): vivo troca já; morto fica para o próximo spawn.
RegisterNetEvent('pvp:ffa:weapon', function(weapon)
    local src = source
    local st = players[src]
    if not st or not Utils.Throttle(src, 'ffa:weapon', 500) then return end
    st.weapon = pickWeapon(weapon).id
    local ped = GetPlayerPed(src)
    if ped ~= 0 and GetEntityHealth(ped) > 0 then giveWeapons(src, false) end
end)

-- O client morreu (ou saiu da zona): novo ponto de spawn.
RegisterNetEvent('pvp:ffa:respawn', function()
    local src = source
    if not players[src] or not Utils.Throttle(src, 'ffa:respawn', math.max(1000, (F.RespawnSeconds - 1) * 1000)) then return end
    TriggerClientEvent('pvp:ffa:respawn', src, Ffa.Spawn(Ffa.Count(), src))
end)

-- Morte no FFA: o client diz quem o matou (ou que saiu da zona). Só serve para os avisos "Morreste para X" /
-- "Mataste X": nada disto conta para estatísticas. O assassino tem de estar no FFA agora.
RegisterNetEvent('pvp:ffa:died', function(killer, headshot, zone)
    local src = source
    if not players[src] or not Utils.Throttle(src, 'ffa:died', 1500) then return end
    local function name(id) local p = PVP.Players[id] return p and p.name or GetPlayerName(id) or ('#' .. id) end
    killer = math.tointeger(tonumber(killer)) or 0
    if zone == true then return TriggerClientEvent('pvp:ffa:killedBy', src, { cause = 'zone' }) end
    if killer == src or not players[killer] then return TriggerClientEvent('pvp:ffa:killedBy', src, { cause = 'other' }) end
    headshot = headshot == true
    TriggerClientEvent('pvp:ffa:killedBy', src, { cause = 'player', killer = name(killer), headshot = headshot })
    TriggerClientEvent('pvp:ffa:kill', killer, { id = src, victim = name(src), headshot = headshot })
end)

AddEventHandler('playerDropped', function() leave(source, true) end)

-- Spawns do FFA pela staff (Admin.Is): menu na NUI (/pvpffa sem nada, como o gestor de mapas) ou comandos.
-- As posições são sempre as do próprio admin no momento (posição e direção do boneco), lidas aqui no servidor.
--   /pvpffa                abre o gestor de spawns
--   adicionar              grava um spawn aqui
--   apagar [n]             apaga o spawn n (sem n: o mais perto de ti)
--   lista                  mostra os spawns gravados (número, distância a ti)
--   ir <n>                 teleporta-te para o spawn n
--   ver                    mostra/esconde os spawns no mapa e no chão (só para ti)
--   limpar confirmar       apaga todos (volta ao círculo à volta do centro)
local USAGE = 'Uso: /pvpffa (menu) | adicionar | apagar [n] | lista | ir <n> | ver | limpar confirmar'
local MAX_POINTS = 64

local function here(src)
    local ped = GetPlayerPed(src)
    local c = GetEntityCoords(ped)
    return { x = c.x, y = c.y, z = c.z }, ped
end

local function nearestTo(pos)
    local best, bd
    for i, p in ipairs(points) do
        local d = dist2(p, pos) + (p.z - pos.z) ^ 2
        if not bd or d < bd then best, bd = i, d end
    end
    return best, bd and math.sqrt(bd)
end

--- Estado para o menu: spawns (com a distância ao admin), centro, zona e quantos estão no FFA agora.
local function adminState(src)
    local pos = here(src)
    local list = {}
    for i, p in ipairs(points) do
        list[i] = { x = p.x, y = p.y, z = p.z, h = p.h, by = p.by,
            dist = math.floor(math.sqrt(dist2(p, pos) + (p.z - pos.z) ^ 2) + 0.5),
            center = math.floor(math.sqrt(dist2(p, F.Center)) + 0.5) }
    end
    return { spawns = list, max = MAX_POINTS, center = { x = F.Center.x, y = F.Center.y, z = F.Center.z },
        bounds = math.floor(Ffa.Bounds() + 0.5), radius = { min = F.MinRadius, max = F.MaxRadius },
        players = Ffa.Count(), enabled = F.Enabled == true }
end

--- Ações partilhadas pelo comando e pelo menu. Devolve ok, mensagem.
local Actions = {}

function Actions.add(src)
    local pos, ped = here(src)
    if GetVehiclePedIsIn(ped, false) ~= 0 then return false, 'Sai do carro primeiro (o spawn fica onde está o boneco).' end
    if #points >= MAX_POINTS then return false, ('Já há %d spawns (o máximo).'):format(MAX_POINTS) end
    points[#points + 1] = { x = pos.x, y = pos.y, z = pos.z - 0.95, h = GetEntityHeading(ped) + 0.0, by = GetPlayerName(src) }
    if not savePoints() then table.remove(points); return false, 'Não consegui gravar ' .. FILE end
    return true, ('Spawn %d gravado (%d no total).'):format(#points, #points)
end

function Actions.move(src, n)
    local pos, ped = here(src)
    if not points[n] then return false, 'Esse spawn não existe.' end
    if GetVehiclePedIsIn(ped, false) ~= 0 then return false, 'Sai do carro primeiro (o spawn fica onde está o boneco).' end
    local old = points[n]
    points[n] = { x = pos.x, y = pos.y, z = pos.z - 0.95, h = GetEntityHeading(ped) + 0.0, by = GetPlayerName(src) }
    if not savePoints() then points[n] = old; return false, 'Não consegui gravar ' .. FILE end
    return true, ('Spawn %d mudado para aqui.'):format(n)
end

function Actions.remove(src, n)
    local d
    if not n then n, d = nearestTo((here(src))) end
    if not n or not points[n] then return false, #points == 0 and 'Não há spawns gravados.' or 'Esse spawn não existe.' end
    local old = table.remove(points, n)
    if not savePoints() then table.insert(points, n, old); return false, 'Não consegui gravar ' .. FILE end
    return true, ('Spawn %d apagado%s. Ficam %d (os números a seguir desceram um).'):format(n,
        d and (' (a %.0f m de ti)'):format(d) or '', #points)
end

function Actions.go(src, n)
    local p = points[n]
    if not p then return false, 'Esse spawn não existe.' end
    local ped = GetPlayerPed(src)
    SetEntityCoords(ped, p.x, p.y, p.z + 0.5, false, false, false, false)
    SetEntityHeading(ped, p.h)
    return true, ('No spawn %d.'):format(n)
end

function Actions.clear()
    local old, n = points, #points
    points = {}
    if not savePoints() then points = old; return false, 'Não consegui gravar ' .. FILE end
    return true, ('%d spawns apagados. O FFA volta a usar o círculo à volta do centro.'):format(n)
end

local function sendPoints(src)
    TriggerClientEvent('pvp:ffa:staffPoints', src, points)
end

lib.callback.register('pvp:ffaadmin', function(src, data)
    if not Admin.Is(src) then return { ok = false, error = T.NoPermission } end
    if type(data) ~= 'table' then return { ok = false, error = 'Pedido inválido.' } end
    local action = data.action
    if action ~= 'list' and not Utils.Throttle(src, 'ffaadmin', 200) then return { ok = false, error = T.TooFast } end
    local n = math.tointeger(tonumber(data.index))
    local ok, msg = true, nil
    if action == 'add' then ok, msg = Actions.add(src)
    elseif action == 'move' then ok, msg = Actions.move(src, n)
    elseif action == 'remove' then
        if not n then return { ok = false, error = 'Falta o número do spawn.' } end
        ok, msg = Actions.remove(src, n)
    elseif action == 'goto' then ok, msg = Actions.go(src, n)
    elseif action == 'clear' then ok, msg = Actions.clear()
    elseif action ~= 'list' then return { ok = false, error = 'Ação desconhecida.' } end
    if ok and action ~= 'list' and action ~= 'goto' then sendPoints(src) end
    return { ok = ok, error = not ok and msg or nil, message = ok and msg or nil, state = adminState(src) }
end)

RegisterCommand('pvpffa', function(src, args)
    local function reply(text, kind)
        if src == 0 then print('[pvp] ' .. text) else PVP.Notify(src, kind or 'info', text) end
    end
    if src == 0 or not Admin.Is(src) then return reply(T.NoPermission, 'error') end
    local action = (args[1] or ''):lower()
    local n = math.tointeger(tonumber(args[2] or ''))
    local function done(ok, msg)
        if ok then sendPoints(src) end
        reply(msg, ok and 'success' or 'error')
    end

    if action == '' or action == 'menu' then
        return TriggerClientEvent('pvp:ffa:staffMenu', src)
    elseif action == 'adicionar' or action == 'add' then return done(Actions.add(src))
    elseif action == 'apagar' or action == 'remove' then return done(Actions.remove(src, n))
    elseif action == 'lista' or action == 'list' then
        if #points == 0 then return reply('Sem spawns gravados: o FFA usa o círculo à volta do centro de Stab City.') end
        local pos, parts = here(src), {}
        for i, p in ipairs(points) do
            parts[#parts + 1] = ('%d (%.0f m)'):format(i, math.sqrt(dist2(p, pos) + (p.z - pos.z) ^ 2))
        end
        return reply(('%d spawns: %s'):format(#points, table.concat(parts, ', ')))
    elseif action == 'ir' or action == 'tp' then
        local ok, msg = Actions.go(src, n or 0)
        return reply(ok and msg or 'Esse spawn não existe. Vê os números com /pvpffa lista.', ok and 'info' or 'error')
    elseif action == 'ver' or action == 'show' then
        return TriggerClientEvent('pvp:ffa:staffShow', src, points)
    elseif action == 'limpar' or action == 'clear' then
        if (args[2] or ''):lower() ~= 'confirmar' then return reply('Isto apaga todos os spawns. Para confirmar: /pvpffa limpar confirmar', 'error') end
        return done(Actions.clear())
    end
    reply(USAGE)
end, false)

loadPoints()

do -- autoverificação (só aviso)
    local ok, err = pcall(function()
        assert(Ffa.Radius(1) == F.MinRadius and Ffa.Radius(2) == F.MinRadius)
        assert(Ffa.Radius(4) > Ffa.Radius(3) and Ffa.Radius(1000) == F.MaxRadius)
        local s = Ffa.Spawn(10)
        if #points == 0 then assert(math.sqrt((s.x - F.Center.x) ^ 2 + (s.y - F.Center.y) ^ 2) <= Ffa.Radius(10) + 0.01) end
        -- Spawns definidos: com 1 jogador só os 3 mais perto do centro; foge de quem já lá está.
        local c = F.Center
        local list = { { x = c.x + 200, y = c.y, z = 0 }, { x = c.x + 5, y = c.y, z = 0 }, { x = c.x, y = c.y + 20, z = 0 },
            { x = c.x - 20, y = c.y, z = 0 }, { x = c.x + 150, y = c.y + 150, z = 0 } }
        for _ = 1, 20 do
            local p = Ffa.PickPoint(list, 1, { { x = c.x + 5, y = c.y } })
            assert(p ~= list[1] and p ~= list[5] and p ~= list[2], 'spawn perto do centro e longe do inimigo')
        end
        assert(Ffa.PickPoint({}, 3, {}) == nil)
    end)
    if not ok then print('^3[pvp] autoverificação do FFA falhou: ' .. tostring(err) .. '^7') end
end
