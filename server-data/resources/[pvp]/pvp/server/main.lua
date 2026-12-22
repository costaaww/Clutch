-- Núcleo do servidor (pvp_core): registo de jogadores carregados, perfil e ciclo de vida.
PVP = {
    Players = {}, -- [source] = { source, identifier, name, status, coins, mmr, stats..., skin, skinRev }
}

PVP.Status = { Available = 'available', Searching = 'searching', InMatch = 'in_match' }
PVP.dbReady = false -- DB.Migrate terminou (colunas pid/nickname existem)

--- Nome mostrado a todos: o escolhido pelo jogador ou, até escolher, "Jogador #<ID>".
local function displayName(row)
    return row.nickname or ('Jogador #%d'):format(row.pid)
end

--- Regras do nome escolhido. Devolve o nome limpo ou nil + mensagem de erro.
function PVP.ValidateName(value)
    if type(value) ~= 'string' then return nil, Config.Text.NameInvalid end
    local name = value:match('^%s*(.-)%s*$')
    if #name < Config.Names.Min or #name > Config.Names.Max or not name:match('^[%w_]+$') then
        return nil, Config.Text.NameInvalid
    end
    return name
end

--- Procura um jogador ligado pelo ID permanente. Devolve o source ou nil.
function PVP.SourceFromPid(pid)
    for src, p in pairs(PVP.Players) do
        if p.pid == pid then return src end
    end
end

-- Para os comandos do ox_inventory (/giveitem, /viewinv...), que também recebem o ID permanente.
exports('sourceFromPid', PVP.SourceFromPid)

--- Registo das ações da staff (lido no painel de administração, server/webadmin.lua). Não espera pela base de dados.
function PVP.Audit(by, action, detail)
    if not PVP.dbReady then return end
    MySQL.insert('INSERT INTO pvp_admin_log (by_name, action, detail) VALUES (?, ?, ?)',
        { tostring(by or '?'):sub(1, 64), tostring(action):sub(1, 32), detail ~= nil and tostring(detail):sub(1, 500) or nil })
end

function PVP.Notify(src, kind, text)
    TriggerClientEvent('pvp:notify', src, kind, text)
end

--- /id: o ID fixo do jogador, em qualquer sítio (lobby, partidas e Ruína).
RegisterCommand('id', function(src)
    local p = PVP.Players[src]
    if p and p.pid and Utils.Throttle(src, 'cmd:id', 1000) then PVP.Notify(src, 'info', ('O teu ID: #%d'):format(p.pid)) end
end, false)

--- Perfil enviado para a NUI (nunca inclui o identifier).
function PVP.Profile(p)
    local played = p.wins + p.losses
    return {
        id = p.pid,
        name = p.name,
        needsName = not p.named,
        coins = p.coins,
        mmr = p.mmr,
        rank = Ranks.FromMMR(p.mmr),
        stats = {
            wins = p.wins,
            losses = p.losses,
            kills = p.kills,
            deaths = p.deaths,
            assists = p.assists,
            matches = p.matches,
            bestStreak = p.bestStreak,
            peakMmr = p.peakMmr,
            winRate = played > 0 and Utils.Ratio(p.wins * 100, played, 1) or 0,
            kd = Utils.Ratio(p.kills, p.deaths, 2),
        },
    }
end

--- Relê da base de dados as estatísticas e o MMR de um jogador ligado (ex.: depois de uma partida).
function PVP.Refresh(src)
    local p = PVP.Players[src]
    if not p then return end
    local row = DB.LoadPlayer(p.identifier, p.name)
    if not row or PVP.Players[src] ~= p then return end
    p.coins, p.mmr, p.peakMmr = row.coins, row.mmr, row.peak_mmr
    p.wins, p.losses, p.bestStreak = row.wins, row.losses, row.best_win_streak
    p.kills, p.deaths, p.assists, p.matches = row.kills, row.deaths, row.assists, row.matches_played

end

-- Avatar do Discord. A API só o dá com o token de um bot: convar só do servidor "discord:botToken" (já está no server.cfg).
-- Sem token, ou sem o Discord ligado ao FiveM, fica o último avatar gravado (ou nenhum: a NUI mostra a inicial do nome).

--- URL do avatar no CDN do Discord. Só aceita o formato do Discord, para nunca mostrar um URL vindo de fora.
--- Sem avatar próprio (hash nil), devolve o avatar padrão que o Discord mostra a essa conta.
function PVP.AvatarUrl(id, hash)
    if type(id) ~= 'string' or #id > 20 or not id:match('^%d+$') then return nil end
    -- (id >> 22) % 6 sem inteiros de 64 bits: dividir por 2^22 é exato em vírgula flutuante.
    if hash == nil then return ('https://cdn.discordapp.com/embed/avatars/%d.png'):format(math.floor(tonumber(id) / 4194304) % 6) end
    if type(hash) ~= 'string' or #hash > 40 or not (hash:match('^%x+$') or hash:match('^a_%x+$')) then return nil end
    return ('https://cdn.discordapp.com/avatars/%s/%s.png?size=128'):format(id, hash)
end
assert(PVP.AvatarUrl('80351110224678912', 'a_1f2e') == 'https://cdn.discordapp.com/avatars/80351110224678912/a_1f2e.png?size=128')
assert(PVP.AvatarUrl('80351110224678912', nil) == 'https://cdn.discordapp.com/embed/avatars/5.png')assert(PVP.AvatarUrl('123', '../x') == nil and PVP.AvatarUrl('12a', 'ff') == nil and PVP.AvatarUrl('123', 5) == nil)

local avatarWarned = {} -- cada aviso aparece uma vez na consola (o token nunca é escrito)
local function avatarWarn(key, text)
    if avatarWarned[key] then return end
    avatarWarned[key] = true
    print('^3[pvp] Fotos do Discord: ' .. text .. '^7')
end

function PVP.FetchAvatar(src)
    local p = PVP.Players[src]
    local token = GetConvar('discord:botToken', '')
    local id = (GetPlayerIdentifierByType(src, 'discord') or ''):match('^discord:(%d+)$')
    if not p or not id then return end -- sem o Discord aberto ao entrar no FiveM, não há id
    if token == '' then
        return avatarWarn('token', 'falta o token do bot. Põe-no em server.cfg: set discord:botToken "<token>"')
    end
    PerformHttpRequest(('https://discord.com/api/v10/users/%s'):format(id), function(status, body)
        if status == 401 then return avatarWarn('401', 'o Discord recusou o token do bot (401). Gera um token novo no portal de developers.') end
        if status ~= 200 then return avatarWarn('s' .. tostring(status), 'o Discord respondeu ' .. tostring(status) .. ' ao pedir o avatar.') end
        if PVP.Players[src] ~= p then return end
        local ok, user = pcall(json.decode, body or '')
        local url = ok and type(user) == 'table' and PVP.AvatarUrl(id, user.avatar)
        if not url or url == p.avatar then return end
        p.avatar = url
        DB.SetAvatar(p.identifier, url)
        Party.Push(Party.Get(src))
    end, 'GET', '', { Authorization = 'Bot ' .. token })
end

-- Quem ainda não tem aparência recebe uma por defeito (gravada pelo servidor, via export do esx_skin) e muda-a no
-- Vestuário. O editor do esx_skin não é usado: só abre com o esx_identity/esx_multicharacter, que não existem aqui.
local DEFAULT_SKIN = { sex = 0 }
for key, n in pairs(Config.Clothing.Default.m) do DEFAULT_SKIN[key] = n end -- roupa inicial masculina

local function ensureSkin(src, identifier)
    local skin = DB.GetSkin(identifier)
    if skin then return skin end
    local done = promise.new()
    exports.esx_skin:SaveSkin(src, DEFAULT_SKIN, function(success, reason) done:resolve({ success, reason }) end)
    local result = Citizen.Await(done)
    if not result[1] then print(('[pvp] Aparência por defeito falhou (%s): %s'):format(src, tostring(result[2]))) end
    return DB.GetSkin(identifier) or PVP.WithDefaultClothes({ sex = 0 })
end

--- Skin com a roupa inicial (Config.Clothing.Default) nas peças que faltam. Sem isto um jogador novo cuja skin ainda
--- não estava gravada quando o ESX o carregou ficava em partida com a roupa base do GTA (tudo 0).
function PVP.WithDefaultClothes(skin)
    local out = {}
    for k, v in pairs(type(skin) == 'table' and skin or {}) do out[k] = v end
    if out.sex ~= 0 and out.sex ~= 1 then out.sex = 0 end
    for key, n in pairs(Config.Clothing.Default[out.sex == 1 and 'f' or 'm'] or {}) do
        if out[key] == nil then out[key] = n end
    end
    return out
end

local function loadPlayer(src, xPlayer)
    while not PVP.dbReady do Wait(100) end
    local fivemName = GetPlayerName(src) -- só fica registado na base de dados; nunca é mostrado
    if not fivemName then return end

    local row = DB.LoadPlayer(xPlayer.identifier, fivemName)
    if not row or not GetPlayerName(src) then return end -- saiu durante o carregamento

    local previous = PVP.Players[src]
    PVP.Players[src] = {
        source = src,
        identifier = xPlayer.identifier,
        pid = row.pid,
        name = displayName(row),
        named = row.nickname ~= nil,
        avatar = row.avatar,
        status = previous and previous.status or PVP.Status.Available,
        coins = row.coins,
        mmr = row.mmr,

        peakMmr = row.peak_mmr,
        wins = row.wins,
        losses = row.losses,
        bestStreak = row.best_win_streak,
        kills = row.kills,
        deaths = row.deaths,
        assists = row.assists,
        matches = row.matches_played,
        settings = Settings.Sanitize(DB.GetSettings(xPlayer.identifier)),
        inventory = DB.GetInventory(xPlayer.identifier),
        counts = DB.GetCounts(xPlayer.identifier), -- [item] = quantidade, só os repetidos
        equipped = DB.GetEquipped(xPlayer.identifier),
        vip = DB.GetVip(xPlayer.identifier), -- { [tier] = fim }: server/vip.lua
        skin = ensureSkin(src, xPlayer.identifier),
        skinRev = (previous and previous.skinRev or 0) + 1,
    }

    PVP.Players[src].weaponXp, PVP.Players[src].attachments, PVP.Players[src].weaponStats = DB.GetLoadout(xPlayer.identifier)
    PVP.Players[src].settings = Settings.Sanitize(PVP.Players[src].settings, PVP.Players[src].inventory) -- som de kill que não tem volta ao grátis

    -- Cada jogador no lobby tem o seu próprio routing bucket: ninguém de fora interfere com a cena.
    local bucket = Config.Lobby.BucketOffset + src
    SetRoutingBucketPopulationEnabled(bucket, false)
    SetPlayerRoutingBucket(src, bucket)

    PVP.ShareSkins(src, PVP.Players[src].equipped)
    Clothing.Migrate(PVP.Players[src])
    Vip.Enforce(src) -- VIP que acabou enquanto estava fora: tira o que já não pode usar
    Party.OnPlayerLoaded(src)
    PVP.FetchAvatar(src)
    Tebex.OnPlayerLoaded(src) -- compras Tebex feitas antes de a conta existir (ou com o jogador fora)
    Playtime.Start(src, xPlayer.identifier) -- tempo de jogo (server/playtime.lua)
    if WebAdmin then WebAdmin.Seen(xPlayer.identifier) end -- jogadores ativos por dia (retenção no painel)
    TriggerClientEvent('pvp:client:ready', src, true)
end

AddEventHandler('esx:playerLoaded', function(playerId, xPlayer)
    loadPlayer(playerId, xPlayer)
end)

AddEventHandler('playerDropped', function()
    local src = source
    if not PVP.Players[src] then return end
    -- Ordem: sair da fila e da partida antes de sair do grupo (os outros membros voltam a "Disponível").
    Matchmaking.OnPlayerDropped(src)
    Matches.OnPlayerDropped(src)
    Game.OnPlayerDropped(src)
    Party.OnPlayerDropped(src)
    Playtime.Stop(src)
    PVP.Players[src] = nil
    Utils.ClearThrottle(src)
end)

--- Relê a skin da base de dados (nunca a do client) e atualiza os PEDs do lobby do grupo.
function PVP.ReloadSkin(src)
    local p = PVP.Players[src]
    if not p then return end

    SetTimeout(1000, function() -- o esx_skin grava de forma assíncrona
        if PVP.Players[src] ~= p then return end
        p.skin = DB.GetSkin(p.identifier)
        p.skinRev = p.skinRev + 1
        Party.Push(Party.Get(src))
    end)
end

lib.callback.register('pvp:getLobbyData', function(src)
    local p = PVP.Players[src]
    if p then CreateThread(function() Vip.Enforce(src) end) end -- ao abrir o lobby
    local party = Party.Get(src) -- ainda sem grupo: loadPlayer está a meio (à espera da BD); o client volta a pedir
    if not p or not party then return end
    return {
        profile = PVP.Profile(p),
        party = Party.Payload(party),
        counts = Matchmaking.Counts(),
        match = Matches.PayloadFor(src),
        settings = p.settings,
        equipped = p.equipped,
        admin = Admin.Is(src) or nil, -- só mostra a aba Admin; cada ação volta a verificar no servidor
        staff = Admin.IsMod(src) or nil, -- moderador: aba Admin só com a Moderação
    }
end)

-- Escolha do nome (só uma vez por conta). O servidor valida as regras e a chave única impede nomes repetidos.
lib.callback.register('pvp:profile:setName', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = Config.Text.NotLoaded } end
    if p.named then return { ok = false, error = Config.Text.NameAlreadySet } end
    if not Utils.Throttle(src, 'setName', 1000) then return { ok = false, error = Config.Text.TooFast } end

    local name, err = PVP.ValidateName(type(data) == 'table' and data.name)
    if not name then return { ok = false, error = err } end
    if DB.NicknameTaken(name) or not DB.SetNickname(p.identifier, name) then
        return { ok = false, error = Config.Text.NameTaken }
    end
    if PVP.Players[src] ~= p then return { ok = false } end

    p.name, p.named = name, true
    Party.Push(Party.Get(src))
    return { ok = true, profile = PVP.Profile(p) }
end)

-- Arranque: atualiza a base de dados e só depois carrega jogadores (inclui restart com jogadores ligados).
AddEventHandler('onResourceStart', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    DB.Migrate()
    Seasons.Load()
    PVP.dbReady = true
    for _, xPlayer in pairs(ESX.GetExtendedPlayers()) do
        CreateThread(function() loadPlayer(xPlayer.source, xPlayer) end)
    end
end)
