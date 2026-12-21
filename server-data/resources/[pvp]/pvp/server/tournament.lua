-- Torneio oficial (2v2): equipas inscritas pela staff no Discord (/torneio, server/discord_bot.js), bracket de eliminação
-- simples com byes até à potência de 2 seguinte e jogo do 3.º lugar entre os vencidos das meias-finais.
-- A aba "Torneio" do lobby lê o estado com o callback pvp:tournament:get; quando muda, todos recebem pvp:tournament:changed.
-- Tabelas (sem chaves estrangeiras): pvp_tournaments, pvp_tournament_teams, pvp_tournament_matches.
-- Partida no jogo (/torneio partida iniciar): Matches.Create com as duas equipas (opts.tournament); o vencedor grava-se
-- sozinho no fim (Tournament.OnGameFinished, chamado em server/game.lua). Partidas de torneio não mexem no MMR.
Tournament = {}

local MODE_ID = '2v2'
local TEAM_SIZE = 2
--- Prémios mostrados no lobby e no Discord (entregues à mão pela staff).
Tournament.Prizes = {
    { place = 1, text = '50€' },
    { place = 2, text = 'VIP ACCESS ALL para os dois jogadores' },
    { place = 3, text = '1.500 Coins para cada jogador' },
}

local state = nil      -- vista do torneio atual (o mais recente; ver Tournament.Reload)
local loadedAt = 0
local live = {}        -- [id da partida do torneio] = match de server/matches.lua a decorrer
local testMatch = nil -- partida de TESTE do modo torneio (/torneio teste, /torneioteste): fora do bracket
local liveScore = {}  -- [id da partida do bracket] = { a, b, round, overtime, otRound }: placar da partida a decorrer

local function fail(message) return { ok = false, error = message } end
local function ok(message) return { ok = true, message = message } end

-- ------------------------------------------------------------------ bracket (funções puras)

--- Ordem das seeds no bracket (1 contra o último, 2 contra o penúltimo, nunca dois byes juntos).
function Tournament.SeedOrder(size)
    local order = { 1, 2 }
    while #order < size do
        local nxt, total = {}, #order * 2 + 1
        for _, s in ipairs(order) do
            nxt[#nxt + 1] = s
            nxt[#nxt + 1] = total - s
        end
        order = nxt
    end
    return order
end

--- Número de rondas para n equipas (2 → 1, 3-4 → 2, 5-8 → 3, ...).
function Tournament.Rounds(n)
    local size, rounds = 2, 1
    while size < n do size, rounds = size * 2, rounds + 1 end
    return rounds, size
end

--- Partidas de um bracket novo. teamIds já vem sorteado: a posição na lista é a seed.
--- Devolve { { ronda, posicao, terceiro, a, b } } (round 1 com as equipas; as outras vazias).
function Tournament.Build(teamIds)
    local rounds, size = Tournament.Rounds(#teamIds)
    local order = Tournament.SeedOrder(size)
    local list = {}
    for p = 1, size // 2 do
        list[#list + 1] = { ronda = 1, posicao = p, terceiro = false, a = teamIds[order[p * 2 - 1]], b = teamIds[order[p * 2]] }
    end
    for r = 2, rounds do
        for p = 1, size >> r do list[#list + 1] = { ronda = r, posicao = p, terceiro = false } end
    end
    if rounds >= 2 then list[#list + 1] = { ronda = rounds, posicao = 1, terceiro = true } end
    return list, rounds
end

local function key(r, p, third) return ('%d:%d:%d'):format(r, p, third and 1 or 0) end
local function done(m) return m ~= nil and (m.estado == 'terminado' or m.estado == 'bye') end
local function loserOf(m)
    if not m or m.estado ~= 'terminado' or not m.vencedor then return nil end
    return m.vencedor == m.a and m.b or m.a
end

--- Quem vem para cada lugar (vencedores e, no 3.º lugar, os vencidos das meias) e o estado de cada partida.
--- Partidas sem adversário (byes) passam sozinhas. Muda a lista e devolve-a.
function Tournament.Resolve(list, rounds)
    local idx = {}
    for _, m in ipairs(list) do idx[key(m.ronda, m.posicao, m.terceiro)] = m end
    table.sort(list, function(x, y)
        if x.ronda ~= y.ronda then return x.ronda < y.ronda end
        if x.terceiro ~= y.terceiro then return not x.terceiro end
        return x.posicao < y.posicao
    end)
    for _, m in ipairs(list) do
        local feedersDone = true
        if m.ronda > 1 then
            local fa, fb
            if m.terceiro then
                fa, fb = idx[key(rounds - 1, 1, false)], idx[key(rounds - 1, 2, false)]
                m.a, m.b = loserOf(fa), loserOf(fb)
            else
                fa, fb = idx[key(m.ronda - 1, m.posicao * 2 - 1, false)], idx[key(m.ronda - 1, m.posicao * 2, false)]
                m.a = done(fa) and fa.vencedor or nil
                m.b = done(fb) and fb.vencedor or nil
            end
            feedersDone = done(fa) and done(fb)
        end
        if m.estado ~= 'terminado' and m.estado ~= 'a_jogar' then
            if feedersDone and (m.a == nil or m.b == nil) then
                m.estado, m.vencedor, m.pa, m.pb = 'bye', m.a or m.b, nil, nil
            elseif m.a and m.b then
                m.estado, m.vencedor = 'pronto', nil
            else
                m.estado, m.vencedor = 'pendente', nil
            end
        end
    end
    return list
end

--- Partidas que dependem do resultado de m (a seguinte e, nas meias, o jogo do 3.º lugar).
function Tournament.Dependents(list, m, rounds)
    local out = {}
    for _, d in ipairs(list) do
        if not m.terceiro and d.ronda == m.ronda + 1 then
            if d.terceiro and m.ronda == rounds - 1 then out[#out + 1] = d
            elseif not d.terceiro and d.posicao == (m.posicao + 1) // 2 then out[#out + 1] = d end
        end
    end
    return out
end

--- { first, second, third } (ids das equipas) quando a final está decidida.
function Tournament.Podium(list, rounds)
    local final, third
    for _, m in ipairs(list) do
        if m.ronda == rounds and m.posicao == 1 then
            if m.terceiro then third = m else final = m end
        end
    end
    if not done(final) then return nil end
    return { first = final.vencedor, second = loserOf(final), third = third and done(third) and third.vencedor or nil }
end

--- Nome de cada ronda a contar do fim.
function Tournament.RoundLabel(r, rounds)
    local fromEnd = rounds - r
    if fromEnd == 0 then return 'Final' end
    if fromEnd == 1 then return 'Meias-finais' end
    if fromEnd == 2 then return 'Quartos de final' end
    if fromEnd == 3 then return 'Oitavos de final' end
    return ('Ronda %d'):format(r)
end

--- "21/12 18h", "21/12/2026 18:00", "2026-12-21 18:00" → 'AAAA-MM-DD HH:MM:00' (ou nil). Sem hora: 18:00.
function Tournament.ParseDate(text, now)
    text = tostring(text or ''):gsub('^%s+', ''):gsub('%s+$', ''):lower()
    now = now or os.time()
    local y, mo, d, rest, noYear
    local a, b, c, r = text:match('^(%d%d%d%d)%-(%d%d?)%-(%d%d?)(.*)$')
    if a then y, mo, d, rest = tonumber(a), tonumber(b), tonumber(c), r
    else
        a, b, c, r = text:match('^(%d%d?)[/%-.](%d%d?)[/%-.](%d%d%d%d)(.*)$')
        if a then d, mo, y, rest = tonumber(a), tonumber(b), tonumber(c), r
        else
            a, b, r = text:match('^(%d%d?)[/%-.](%d%d?)(.*)$')
            if not a then return nil end
            d, mo, rest = tonumber(a), tonumber(b), r
            y, noYear = tonumber(os.date('%Y', now)), true
        end
    end
    rest = rest:gsub('^[%s,]*', ''):gsub('^às%s*', ''):gsub('^as%s*', '')
    local h, mi = 18, 0
    if rest ~= '' then
        local hh, mm = rest:match('^(%d%d?)[h:](%d%d)$')
        if not hh then hh = rest:match('^(%d%d?)h?$') mm = '0' end
        if not hh then return nil end
        h, mi = tonumber(hh), tonumber(mm)
    end
    if mo < 1 or mo > 12 or d < 1 or d > 31 or h > 23 or mi > 59 then return nil end
    local ts = os.time({ year = y, month = mo, day = d, hour = h, min = mi, sec = 0 })
    local t = os.date('*t', ts)
    if t.day ~= d or t.month ~= mo then return nil end -- 31/02 e afins
    -- Sem ano e a data já passou há mais de um mês: é a do ano que vem.
    if noYear and ts < now - 30 * 86400 then ts = os.time({ year = y + 1, month = mo, day = d, hour = h, min = mi, sec = 0 }) end
    return os.date('%Y-%m-%d %H:%M:00', ts)
end

local function cleanName(text, min, max)
    text = tostring(text or ''):gsub('[%c<>@`*_~|\\]', ''):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
    local len = utf8.len(text) or #text
    if len < min or len > max then return nil end
    return text
end
Tournament.CleanName = cleanName

local function discordId(v)
    v = tostring(v or ''):match('^<?@?!?(%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d+)>?$')
    if v and #v <= 20 then return v end
end

-- ------------------------------------------------------------------ base de dados

local function migrate()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_tournaments` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `nome` VARCHAR(64) NOT NULL,
  `formato` VARCHAR(8) NOT NULL DEFAULT '2v2',
  `estado` VARCHAR(16) NOT NULL DEFAULT 'inscricoes',
  `data_inicio` DATETIME NULL,
  `rondas` TINYINT UNSIGNED NOT NULL DEFAULT 0,
  `mensagem_discord` VARCHAR(64) NULL,
  `criado_por` VARCHAR(64) NULL,
  `criado_em` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_tournament_teams` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `tournament_id` INT UNSIGNED NOT NULL,
  `nome` VARCHAR(32) NOT NULL,
  `discord1` VARCHAR(20) NOT NULL,
  `discord2` VARCHAR(20) NOT NULL,
  `nome1` VARCHAR(64) NULL,
  `nome2` VARCHAR(64) NULL,
  `seed` SMALLINT UNSIGNED NULL,
  `criado_por` VARCHAR(64) NULL,
  `criado_em` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_pvp_tteams_tournament` (`tournament_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_tournament_matches` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `tournament_id` INT UNSIGNED NOT NULL,
  `ronda` TINYINT UNSIGNED NOT NULL,
  `posicao` SMALLINT UNSIGNED NOT NULL,
  `terceiro_lugar` TINYINT(1) NOT NULL DEFAULT 0,
  `equipa_a` INT UNSIGNED NULL,
  `equipa_b` INT UNSIGNED NULL,
  `vencedor` INT UNSIGNED NULL,
  `pontos_a` SMALLINT UNSIGNED NULL,
  `pontos_b` SMALLINT UNSIGNED NULL,
  `estado` VARCHAR(16) NOT NULL DEFAULT 'pendente',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_pvp_tmatch` (`tournament_id`, `ronda`, `posicao`, `terceiro_lugar`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    -- Estatísticas por jogador em cada partida do bracket (só staff vê; sem FKs). Rejogar substitui (UNIQUE).
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_tournament_stats` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `torneio_id` INT UNSIGNED NOT NULL,
  `partida_id` INT UNSIGNED NOT NULL,
  `identifier` VARCHAR(64) NOT NULL,
  `nome` VARCHAR(64) NULL,
  `equipa_id` INT UNSIGNED NULL,
  `kills` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  `deaths` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  `assists` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  `headshots` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  `damage` INT UNSIGNED NOT NULL DEFAULT 0,
  `mvp` TINYINT(1) NOT NULL DEFAULT 0,
  `ganhou` TINYINT(1) NOT NULL DEFAULT 0,
  `criado_em` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_pvp_tstats` (`partida_id`, `identifier`),
  KEY `idx_pvp_tstats_torneio` (`torneio_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    -- Fila "Torneio": quem faltou (a, b ou ab) e quando a partida ficou pronta (segundos; conta os 15 min das faltas).
    MySQL.query.await('ALTER TABLE `pvp_tournament_matches` ADD COLUMN IF NOT EXISTS `desclassificado` VARCHAR(4) NULL')
    MySQL.query.await('ALTER TABLE `pvp_tournament_matches` ADD COLUMN IF NOT EXISTS `pronto_em` INT UNSIGNED NULL')
    -- Quem gerou o bracket (para se saber no Discord; volta a NULL ao reabrir as inscrições).
    MySQL.query.await('ALTER TABLE `pvp_tournaments` ADD COLUMN IF NOT EXISTS `gerado_por` VARCHAR(64) NULL AFTER `criado_por`')
    -- Casters (quem faz a live): assistem às partidas do torneio. Valem para todos os torneios.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_tournament_casters` (
  `discord` VARCHAR(20) NOT NULL,
  `nome` VARCHAR(64) NULL,
  `criado_por` VARCHAR(64) NULL,
  `criado_em` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`discord`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
end

local MAX_CASTERS = 5
local casters = {} -- { { discord, nome } } (pvp_tournament_casters)
local casterSet = {} -- [discord] = true

local function loadCasters()
    local list, set = {}, {}
    for _, r in ipairs(MySQL.query.await('SELECT discord, nome FROM pvp_tournament_casters ORDER BY criado_em') or {}) do
        list[#list + 1] = { discord = r.discord, nome = r.nome }
        set[r.discord] = true
    end
    casters, casterSet = list, set
end

local function discordOf(src)
    local d = GetPlayerIdentifierByType(src, 'discord')
    return d and d:gsub('^discord:', '') or nil
end

--- É caster do torneio (pelo Discord ligado à FiveM)?
function Tournament.IsCaster(src)
    local d = discordOf(src)
    return d ~= nil and casterSet[d] == true
end

local function rowMatch(r)
    return { id = r.id, ronda = r.ronda, posicao = r.posicao, terceiro = r.terceiro_lugar == 1 or r.terceiro_lugar == true,
        a = r.equipa_a, b = r.equipa_b, vencedor = r.vencedor, pa = r.pontos_a, pb = r.pontos_b, estado = r.estado,
        dq = r.desclassificado, readyAt = r.pronto_em }
end

--- Lê o torneio mais recente (o que ainda não terminou, se houver) e os nomes dos jogadores no jogo.
function Tournament.Reload()
    local t = MySQL.single.await([[SELECT id, nome, formato, estado, rondas, mensagem_discord, gerado_por,
        DATE_FORMAT(data_inicio, '%Y-%m-%d %H:%i') AS data_txt FROM pvp_tournaments
        ORDER BY (estado <> 'terminado') DESC, id DESC LIMIT 1]])
    loadedAt = os.time()
    if not t then state = nil return end
    local teams = MySQL.query.await('SELECT * FROM pvp_tournament_teams WHERE tournament_id = ? ORDER BY COALESCE(seed, 999), id', { t.id }) or {}
    local matches = {}
    for _, r in ipairs(MySQL.query.await('SELECT * FROM pvp_tournament_matches WHERE tournament_id = ?', { t.id }) or {}) do
        matches[#matches + 1] = rowMatch(r)
    end
    -- Nome no jogo de quem tem o Discord ligado à FiveM (pvp_player_ids guarda "discord:<id>").
    local values, players = {}, {}
    for _, tm in ipairs(teams) do
        values[#values + 1] = 'discord:' .. tm.discord1
        values[#values + 1] = 'discord:' .. tm.discord2
    end
    if #values > 0 then
        local rows = MySQL.query.await(([[SELECT i.value, p.pid, p.nickname, p.avatar FROM pvp_player_ids i
            JOIN pvp_players p ON p.identifier = i.identifier WHERE i.value IN (%s) ORDER BY i.last_seen ASC]])
            :format(('?,'):rep(#values):sub(1, -2)), values) or {}
        for _, r in ipairs(rows) do -- o mais recente fica por último e ganha
            players[r.value:sub(9)] = { pid = r.pid, nickname = r.nickname, avatar = r.avatar }
        end
    end
    state = { id = t.id, nome = t.nome, formato = t.formato, estado = t.estado, rondas = t.rondas, data = t.data_txt,
        mensagem = t.mensagem_discord, geradoPor = t.gerado_por, teams = teams, matches = matches, players = players }
    if #matches > 0 then Tournament.Resolve(matches, t.rondas) end
end

local function changed()
    Tournament.Reload()
    TriggerClientEvent('pvp:tournament:changed', -1)
end

local function active()
    if state and state.estado ~= 'terminado' then return state end
end

local function teamById(id)
    for _, tm in ipairs(state and state.teams or {}) do
        if tm.id == id then return tm end
    end
end

local function matchById(id)
    for _, m in ipairs(state and state.matches or {}) do
        if m.id == id then return m end
    end
end

local function saveMatches(list)
    local queries = {}
    for _, m in ipairs(list) do
        queries[#queries + 1] = { query = [[UPDATE pvp_tournament_matches SET equipa_a = ?, equipa_b = ?, vencedor = ?,
            pontos_a = ?, pontos_b = ?, estado = ?, desclassificado = ?, pronto_em = ? WHERE id = ?]],
            values = { m.a, m.b, m.vencedor, m.pa, m.pb, m.estado, m.dq, m.readyAt, m.id } }
    end
    return #queries == 0 or MySQL.transaction.await(queries)
end

local function teamLabel(id)
    local tm = teamById(id)
    return tm and tm.nome or '?'
end

local function playerName(discord, fallback)
    local p = state and state.players[discord]
    if p and p.nickname then return p.nickname end
    if p then return ('Jogador #%d'):format(p.pid) end
    return fallback or 'Por entrar'
end

-- ------------------------------------------------------------------ ações da staff (Discord)

local ACTIONS = {}

function ACTIONS.create(data, by)
    if active() then return fail(('Já há um torneio a decorrer: %s. Termina-o primeiro (/torneio terminar).'):format(state.nome)) end
    local nome = cleanName(data.nome, 3, 48)
    if not nome then return fail('O nome do torneio tem de ter entre 3 e 48 caracteres.') end
    local date = Tournament.ParseDate(data.data)
    if not date then return fail('Não percebi a data. Exemplos: `21/12 18h`, `21/12/2026 18:00`.') end
    MySQL.insert.await('INSERT INTO pvp_tournaments (nome, formato, estado, data_inicio, criado_por) VALUES (?, ?, ?, ?, ?)',
        { nome, MODE_ID, 'inscricoes', date, by })
    changed()
    return ok(('Torneio **%s** criado (%s, %s). Inscrições abertas: regista as equipas com `/torneio equipa registar`.')
        :format(nome, MODE_ID, date:sub(1, 16)))
end

local function playerTeam(t, discord, except)
    for _, tm in ipairs(t.teams) do
        if tm.id ~= except and (tm.discord1 == discord or tm.discord2 == discord) then return tm end
    end
end

local function nameTaken(t, nome, except)
    for _, tm in ipairs(t.teams) do
        if tm.id ~= except and tm.nome:lower() == nome:lower() then return true end
    end
end

function ACTIONS.teamAdd(data, by)
    local t = active()
    if not t then return fail('Não há nenhum torneio aberto. Cria um com `/torneio criar`.') end
    if t.estado ~= 'inscricoes' then return fail('As inscrições já fecharam (o bracket foi gerado).') end
    local nome = cleanName(data.nome, 2, 24)
    if not nome then return fail('O nome da equipa tem de ter entre 2 e 24 caracteres.') end
    local p1, p2 = discordId(data.p1), discordId(data.p2)
    if not p1 or not p2 then return fail('Escolhe os dois jogadores (membros do Discord).') end
    if p1 == p2 then return fail('Os dois jogadores têm de ser pessoas diferentes.') end
    if nameTaken(t, nome) then return fail(('Já há uma equipa chamada **%s**.'):format(nome)) end
    for _, d in ipairs({ p1, p2 }) do
        local other = playerTeam(t, d)
        if other then return fail(('<@%s> já está na equipa **%s**.'):format(d, other.nome)) end
    end
    MySQL.insert.await([[INSERT INTO pvp_tournament_teams (tournament_id, nome, discord1, discord2, nome1, nome2, criado_por)
        VALUES (?, ?, ?, ?, ?, ?, ?)]], { t.id, nome, p1, p2, cleanName(data.n1, 1, 64), cleanName(data.n2, 1, 64), by })
    changed()
    return ok(('Equipa **%s** inscrita: <@%s> e <@%s>. (%d equipas)'):format(nome, p1, p2, #state.teams))
end

function ACTIONS.teamRemove(data)
    local t = active()
    if not t then return fail('Não há nenhum torneio aberto.') end
    local tm = teamById(math.tointeger(tonumber(data.equipa)))
    if not tm then return fail('Essa equipa não existe neste torneio.') end
    if t.estado ~= 'inscricoes' then return fail('O bracket já foi gerado: já não se podem tirar equipas (troca um jogador com `/torneio equipa editar`).') end
    MySQL.query.await('DELETE FROM pvp_tournament_teams WHERE id = ? AND tournament_id = ?', { tm.id, t.id })
    changed()
    return ok(('Equipa **%s** removida.'):format(tm.nome))
end

function ACTIONS.teamEdit(data)
    local t = active()
    if not t then return fail('Não há nenhum torneio aberto.') end
    local tm = teamById(math.tointeger(tonumber(data.equipa)))
    if not tm then return fail('Essa equipa não existe neste torneio.') end
    local nome, d1, d2, n1, n2 = tm.nome, tm.discord1, tm.discord2, tm.nome1, tm.nome2
    local changes = {}
    if data.nome and data.nome ~= '' then
        nome = cleanName(data.nome, 2, 24)
        if not nome then return fail('O nome da equipa tem de ter entre 2 e 24 caracteres.') end
        if nameTaken(t, nome, tm.id) then return fail(('Já há uma equipa chamada **%s**.'):format(nome)) end
        changes[#changes + 1] = ('nome: **%s**'):format(nome)
    end
    if data.sair or data.entrar then
        local out, inn = discordId(data.sair), discordId(data.entrar)
        if not out or not inn then return fail('Para trocar um jogador indica quem sai e quem entra.') end
        if out ~= d1 and out ~= d2 then return fail(('<@%s> não está na equipa **%s**.'):format(out, tm.nome)) end
        if inn == d1 or inn == d2 then return fail(('<@%s> já está na equipa.'):format(inn)) end
        local other = playerTeam(t, inn, tm.id)
        if other then return fail(('<@%s> já está na equipa **%s**.'):format(inn, other.nome)) end
        if out == d1 then d1, n1 = inn, cleanName(data.nentrar, 1, 64) else d2, n2 = inn, cleanName(data.nentrar, 1, 64) end
        changes[#changes + 1] = ('<@%s> sai, <@%s> entra'):format(out, inn)
    end
    if #changes == 0 then return fail('Nada para mudar: indica um nome novo ou quem sai e quem entra.') end
    MySQL.update.await('UPDATE pvp_tournament_teams SET nome = ?, discord1 = ?, discord2 = ?, nome1 = ?, nome2 = ? WHERE id = ?',
        { nome, d1, d2, n1, n2, tm.id })
    changed()
    return ok(('Equipa **%s** atualizada (%s).'):format(nome, table.concat(changes, '; ')))
end

function ACTIONS.generate(data, by)
    local t = active()
    if not t then return fail('Não há nenhum torneio aberto.') end
    if t.estado ~= 'inscricoes' then return fail('O bracket já foi gerado.') end
    if #t.teams < 2 then return fail('São precisas pelo menos 2 equipas.') end
    if data.confirmar ~= true then
        return fail(('Gerar o bracket **fecha as inscrições** (%d equipas inscritas; depois já não se inscreve mais ninguém). '
            .. 'Se é mesmo para gerar, usa `confirmar:True`.'):format(#t.teams))
    end
    local ids = {}
    for _, tm in ipairs(t.teams) do ids[#ids + 1] = tm.id end
    for i = #ids, 2, -1 do
        local j = math.random(i)
        ids[i], ids[j] = ids[j], ids[i]
    end
    local list, rounds = Tournament.Build(ids)
    local queries = {
        { query = "UPDATE pvp_tournaments SET estado = 'a_decorrer', rondas = ?, gerado_por = ? WHERE id = ? AND estado = 'inscricoes'",
            values = { rounds, by, t.id } },
    }
    for seed, id in ipairs(ids) do
        queries[#queries + 1] = { query = 'UPDATE pvp_tournament_teams SET seed = ? WHERE id = ?', values = { seed, id } }
    end
    for _, m in ipairs(list) do
        queries[#queries + 1] = { query = [[INSERT INTO pvp_tournament_matches (tournament_id, ronda, posicao, terceiro_lugar, equipa_a, equipa_b)
            VALUES (?, ?, ?, ?, ?, ?)]], values = { t.id, m.ronda, m.posicao, m.terceiro and 1 or 0, m.a, m.b } }
    end
    if not MySQL.transaction.await(queries) then return fail('Não consegui gravar o bracket.') end
    Tournament.Reload()
    saveMatches(state.matches) -- byes da 1.ª ronda já passam
    changed()
    local _, size = Tournament.Rounds(#ids)
    return ok(('Bracket gerado: %d equipas, %d rondas%s. Inscrições fechadas.'):format(#ids, rounds,
        size > #ids and (', %d bye(s) na 1.ª ronda'):format(size - #ids) or ''))
end

--- O que impede apagar o bracket: { live = partidas a decorrer, played = partidas com vencedor (sem contar byes) }.
function Tournament.ReopenBlockers(list)
    local out = { live = 0, played = 0 }
    for _, m in ipairs(list) do
        if m.estado == 'a_jogar' then out.live = out.live + 1
        elseif m.estado == 'terminado' then out.played = out.played + 1 end
    end
    return out
end

--- Apaga o bracket e volta às inscrições. As equipas ficam todas (só perdem a seed). forcar: mesmo com jogos já jogados.
function ACTIONS.reopen(data)
    local t = active()
    if not t then return fail('Não há nenhum torneio aberto.') end
    if t.estado ~= 'a_decorrer' then return fail('O bracket ainda não foi gerado: as inscrições já estão abertas.') end
    local block = Tournament.ReopenBlockers(t.matches)
    for id in pairs(live) do
        if matchById(id) then block.live = block.live + 1 end
    end
    if block.live > 0 then return fail('Há uma partida deste torneio a decorrer no servidor. Espera que acabe.') end
    if block.played > 0 and data.forcar ~= true then
        return fail(('Já há %d partida(s) com resultado. Reabrir apaga esses resultados; se é mesmo isso, usa `forcar:True`.')
            :format(block.played))
    end
    local nTeams = #t.teams
    local queries = {
        { query = "UPDATE pvp_tournaments SET estado = 'inscricoes', rondas = 0, gerado_por = NULL WHERE id = ? AND estado = 'a_decorrer'", values = { t.id } },
        { query = 'DELETE FROM pvp_tournament_matches WHERE tournament_id = ?', values = { t.id } },
        { query = 'UPDATE pvp_tournament_teams SET seed = NULL WHERE tournament_id = ?', values = { t.id } },
    }
    if not MySQL.transaction.await(queries) then return fail('Não consegui reabrir as inscrições.') end
    changed()
    return ok(('Bracket apagado e inscrições reabertas. As %d equipas continuam inscritas; quando estiverem todas, '
        .. '`/torneio brackets gerar confirmar:True`.'):format(nTeams))
end

--- Grava o vencedor de uma partida e faz avançar o bracket. points = { winner, loser } ou nil.
--- dq = 'a' | 'b' | 'ab' quando é por falta (winnerId nil se faltaram as duas). Um resultado normal apaga a falta.
local function record(m, winnerId, points, dq)
    local list = state.matches
    for _, d in ipairs(Tournament.Dependents(list, m, state.rondas)) do
        if d.estado == 'terminado' or d.estado == 'a_jogar' then
            return fail(('Já se jogou (ou está a jogar-se) a partida seguinte (%s #%d): não dá para mudar este resultado.')
                :format(Tournament.RoundLabel(d.ronda, state.rondas), d.posicao))
        end
    end
    m.vencedor, m.estado, m.dq = winnerId, 'terminado', dq
    if points then
        if winnerId == m.a then m.pa, m.pb = points[1], points[2] else m.pa, m.pb = points[2], points[1] end
    else
        m.pa, m.pb = nil, nil
    end
    local before = {}
    for _, x in ipairs(list) do before[x] = tostring(x.a) .. ':' .. tostring(x.b) end
    Tournament.Resolve(list, state.rondas)
    -- Partida seguinte com outras equipas (resultado corrigido): o relógio das faltas recomeça.
    for _, x in ipairs(list) do
        if before[x] ~= tostring(x.a) .. ':' .. tostring(x.b) then x.readyAt = nil end
    end
    if not saveMatches(list) then return fail('Não consegui gravar o resultado.') end
    changed()
    if dq then
        local who = dq == 'ab' and ('**%s** e **%s**'):format(teamLabel(m.a), teamLabel(m.b))
            or ('**%s**'):format(teamLabel(dq == 'a' and m.a or m.b))
        return ok(('%s #%d: %s desclassificada%s por falta.%s'):format(Tournament.RoundLabel(m.ronda, state.rondas)
            .. (m.terceiro and ' (3.º lugar)' or ''), m.posicao, who, dq == 'ab' and 's' or '',
            winnerId and (' Passa **%s**.'):format(teamLabel(winnerId)) or ' Ninguém passa (o jogo seguinte fica sem adversário).'))
    end
    local podium = Tournament.Podium(state.matches, state.rondas)
    local tail = ''
    if podium and (state.rondas < 2 or podium.third) then
        tail = '\nO bracket está completo: fecha o torneio com `/torneio terminar` para mostrar o pódio.'
    end
    return ok(('%s #%d: venceu **%s**%s.%s'):format(Tournament.RoundLabel(m.ronda, state.rondas) .. (m.terceiro and ' (3.º lugar)' or ''),
        m.posicao, teamLabel(winnerId), points and (' (%d-%d)'):format(points[1], points[2]) or '', tail))
end

function ACTIONS.result(data)
    local t = active()
    if not t or t.estado ~= 'a_decorrer' then return fail('Não há nenhum torneio com o bracket gerado.') end
    local m = matchById(math.tointeger(tonumber(data.partida)))
    if not m then return fail('Essa partida não existe neste torneio.') end
    if not m.a or not m.b or m.estado == 'bye' then return fail('Essa partida ainda não tem as duas equipas.') end
    if m.estado == 'a_jogar' then return fail('Essa partida está a decorrer no servidor: o resultado grava-se sozinho no fim.') end
    local winner = math.tointeger(tonumber(data.vencedor))
    if winner ~= m.a and winner ~= m.b then return fail('O vencedor tem de ser uma das duas equipas desta partida.') end
    local points
    if data.pontos and data.pontos ~= '' then
        local x, y = tostring(data.pontos):match('^%s*(%d+)%s*[-x:/]%s*(%d+)%s*$')
        x, y = tonumber(x), tonumber(y)
        if not x or x > 99 or y > 99 then return fail('Os pontos escrevem-se assim: `13-7` (o do vencedor primeiro).') end
        if x <= y then return fail('O vencedor tem de ter mais pontos (o do vencedor primeiro, ex.: `13-7`).') end
        points = { x, y }
    end
    return record(m, winner, points)
end

function ACTIONS.finish(data)
    local t = active()
    if not t then return fail('Não há nenhum torneio aberto.') end
    local podium = #t.matches > 0 and Tournament.Podium(t.matches, t.rondas)
    if not podium and not data.forcar then
        return fail('A final ainda não tem vencedor. Para fechar o torneio na mesma (sem pódio), usa `forcar:True`.')
    end
    for id in pairs(live) do
        if matchById(id) then return fail('Há uma partida deste torneio a decorrer no servidor. Espera que acabe.') end
    end
    MySQL.update.await("UPDATE pvp_tournaments SET estado = 'terminado' WHERE id = ?", { t.id })
    changed()
    if not podium then return ok(('Torneio **%s** fechado sem pódio.'):format(t.nome)) end
    return ok(('Torneio **%s** terminado. 🥇 %s · 🥈 %s%s'):format(t.nome, teamLabel(podium.first), teamLabel(podium.second),
        podium.third and (' · 🥉 %s'):format(teamLabel(podium.third)) or ''))
end

-- ------------------------------------------------------------------ partida no servidor

local function sourceOfDiscord(discord)
    local want = 'discord:' .. discord
    for src in pairs(PVP.Players) do
        if GetPlayerIdentifierByType(src, 'discord') == want then return src end
    end
end

local function modeDef()
    for _, mode in ipairs(Config.Modes) do
        if mode.id == MODE_ID then return mode end
    end
end

--- A partida do torneio que está a decorrer no servidor (a aceitar, a escolher o mapa ou a jogar), ou nil.
--- Devolve a partida do bracket e o match de server/matches.lua.
local function liveMatch()
    for id, match in pairs(live) do
        local m = matchById(id)
        if m then return m, match end
    end
    for _, m in ipairs(state and state.matches or {}) do
        if m.estado == 'a_jogar' then return m, nil end
    end
end

function ACTIONS.start(data)
    local t = active()
    if not t or t.estado ~= 'a_decorrer' then return fail('Não há nenhum torneio com o bracket gerado.') end
    local m = matchById(math.tointeger(tonumber(data.partida)))
    if not m then return fail('Essa partida não existe neste torneio.') end
    -- Várias partidas do torneio podem decorrer ao mesmo tempo (Antonio, 21/12): sem a regra "uma de cada vez".
    if m.estado ~= 'pronto' then
        return fail(m.estado == 'a_jogar' and 'Essa partida já está a decorrer.' or m.estado == 'terminado' and 'Essa partida já tem resultado.'
            or 'Essa partida ainda não tem as duas equipas.')
    end
    local mode = modeDef()
    if not mode then return fail('O modo 2v2 não existe na config.') end
    local entries, teamOf = {}, {}
    for i, teamId in ipairs({ m.a, m.b }) do
        local tm = teamById(teamId)
        local members = {}
        for _, d in ipairs({ tm.discord1, tm.discord2 }) do
            local src = sourceOfDiscord(d)
            local p = src and PVP.Players[src]
            if not p then return fail(('<@%s> (%s) não está ligado ao servidor (ou não tem o Discord ligado à FiveM).'):format(d, tm.nome)) end
            if p.status ~= PVP.Status.Available or Game.PlayerState(src) or (Ruin and Ruin.Has and Ruin.Has(src)) then
                return fail(('%s (%s) não está livre no lobby (está na fila, numa partida ou na Ruína).'):format(p.name, tm.nome))
            end
            members[#members + 1] = src
            teamOf[src] = teamId
        end
        entries[i] = { { partyId = -m.id, members = members } }
    end
    assert(#entries[1][1].members == TEAM_SIZE and #entries[2][1].members == TEAM_SIZE)
    local names = { [m.a] = teamLabel(m.a), [m.b] = teamLabel(m.b) }
    local match = Matches.Create(mode, entries[1], entries[2], { tournament = { matchId = m.id, teamOf = teamOf, names = names } })
    live[m.id] = match
    Tournament.AutoWatch(match)
    m.estado = 'a_jogar'
    saveMatches({ m })
    changed()
    return ok(('Partida lançada: **%s** contra **%s**. Os 4 jogadores têm de aceitar; o vencedor grava-se sozinho no fim. '
        .. 'Os casters ligados e no lobby entram a assistir quando a partida começar.'):format(teamLabel(m.a), teamLabel(m.b)))
end

-- ------------------------------------------------------------------ partida de TESTE do modo torneio
-- 1v1 com todas as regras do modo torneio (shared/tournament_rules.lua; rondas:n encurta para n de cada lado), mas fora
-- do torneio real: não grava nada em pvp_tournament_matches, não bloqueia nem é bloqueada pela regra "uma partida de
-- cada vez" do torneio, não aparece no "Ao vivo" e não mexe no MMR (como as partidas do torneio). Uma de cada vez.

--- Lança o teste entre dois jogadores (server ids). by = quem pediu (para o log). Devolve ok/fail.
function Tournament.StartTest(a, b, half, by)
    if testMatch then return fail('Já há uma partida de teste do torneio a decorrer. Espera que acabe.') end
    if not a or not b or a == b then return fail('Escolhe dois jogadores diferentes.') end
    local mode
    for _, m in ipairs(Config.Modes) do if m.id == '1v1' then mode = m end end
    if not mode then return fail('O modo 1v1 não existe na config.') end
    for _, src in ipairs({ a, b }) do
        local p = PVP.Players[src]
        if not p then return fail(('O jogador #%s não está ligado ao servidor.'):format(tostring(src))) end
        if p.status ~= PVP.Status.Available or Game.PlayerState(src) or Game.IsSpectating(src)
            or (Ruin and Ruin.Has and Ruin.Has(src)) or (Ffa and Ffa.Has and Ffa.Has(src)) then
            return fail(('%s não está livre no lobby (está na fila, numa partida, a assistir, na Ruína ou no FFA).'):format(p.name))
        end
    end
    local rules = TournamentRules.New(half)
    local names = { [1] = PVP.Players[a].name, [2] = PVP.Players[b].name }
    testMatch = Matches.Create(mode, { { partyId = -900000, members = { a } } }, { { partyId = -900001, members = { b } } },
        { tournament = { test = true, teamOf = { [a] = 1, [b] = 2 }, names = names, rules = rules } })
    print(('[pvp] torneio: partida de TESTE (%s): %s contra %s, %d rondas de cada lado'):format(tostring(by or '?'), names[1], names[2], rules.Half))
    return ok(('Partida de teste do modo torneio lançada: **%s** contra **%s** (1v1, %d rondas de cada lado, ganha a %d; '
        .. 'empate → prolongamento com 2 seguidas). Os dois têm de aceitar. Não conta para o bracket nem para o MMR. '
        .. 'Casters e staff podem usar `/assistir`.'):format(names[1], names[2], rules.Half, rules.ToWin))
end

--- /torneio teste jogador1:@a jogador2:@b [rondas:n] (Discord, só staff).
function ACTIONS.test(data, by)
    local d1, d2 = discordId(data.p1), discordId(data.p2)
    if not d1 or not d2 then return fail('Escolhe os dois jogadores.') end
    local a, b = sourceOfDiscord(d1), sourceOfDiscord(d2)
    if not a then return fail(('<@%s> não está ligado ao servidor (ou não tem o Discord ligado à FiveM).'):format(d1)) end
    if not b then return fail(('<@%s> não está ligado ao servidor (ou não tem o Discord ligado à FiveM).'):format(d2)) end
    return Tournament.StartTest(a, b, data.rondas, by)
end

-- /torneioteste <ID fixo 1> <ID fixo 2> [rondas de cada lado, 1-5] (no jogo, só staff).
RegisterCommand('torneioteste', function(src, args)
    local function reply(text)
        if src == 0 then print(text) else PVP.Notify(src, 'info', text) end
    end
    if src ~= 0 and not (Admin and Admin.IsMod and Admin.IsMod(src)) then return reply('Só a staff pode lançar testes do torneio.') end
    local a, b = PVP.SourceFromPid(tonumber(args[1])), PVP.SourceFromPid(tonumber(args[2]))
    if not a or not b then return reply('Uso: /torneioteste <ID fixo 1> <ID fixo 2> [rondas de cada lado, 1-5]') end
    CreateThread(function()
        local res = Tournament.StartTest(a, b, args[3], src == 0 and 'consola' or GetPlayerName(src))
        reply((res.ok and res.message or res.error):gsub('%*%*', ''):gsub('`', ''))
    end)
end, false)

-- ------------------------------------------------------------------ casters (quem faz a live)

function ACTIONS.casterAdd(data, by)
    local d = discordId(data.membro)
    if not d then return fail('Escolhe um membro do Discord.') end
    if casterSet[d] then return fail(('<@%s> já é caster.'):format(d)) end
    if #casters >= MAX_CASTERS then return fail(('Já há %d casters (o máximo). Tira um com `/torneio caster remover`.'):format(MAX_CASTERS)) end
    MySQL.insert.await('INSERT IGNORE INTO pvp_tournament_casters (discord, nome, criado_por) VALUES (?, ?, ?)',
        { d, cleanName(data.nome, 1, 64), by })
    loadCasters()
    changed()
    return ok(('<@%s> é agora caster: entra sozinho a assistir cada partida do torneio que começa (se estiver ligado e no lobby, '
        .. 'com o Discord ligado à FiveM). Também pode usar `/assistir` no jogo ou o botão "Assistir" na aba Torneio.'):format(d))
end

function ACTIONS.casterRemove(data)
    local d = discordId(data.membro)
    if not d then return fail('Escolhe um membro do Discord.') end
    if not casterSet[d] then return fail(('<@%s> não é caster.'):format(d)) end
    MySQL.query.await('DELETE FROM pvp_tournament_casters WHERE discord = ?', { d })
    loadCasters()
    changed()
    return ok(('<@%s> deixou de ser caster.'):format(d))
end

local function inLobby(src)
    local p = PVP.Players[src]
    return p ~= nil and p.status == PVP.Status.Available and not Game.PlayerState(src) and not Game.IsSpectating(src)
        and not (Ruin and Ruin.Has and Ruin.Has(src)) and not (Ffa and Ffa.Has and Ffa.Has(src))
end

--- A partida do torneio começou no servidor (server/game.lua, Game.Start): os casters livres no lobby passam a assistir.
--- Um caster que joga nesta partida (ou está na fila, noutra partida, na Ruína ou no FFA) fica de fora.
function Tournament.OnGameStarted(matchId)
    local m
    for id, match in pairs(live) do
        if match.id == matchId then m = matchById(id) end
    end
    if not m then return end
    TriggerClientEvent('pvp:tournament:changed', -1) -- a aba mostra "Ao vivo" e o botão Assistir
    for src in pairs(PVP.Players) do
        if Tournament.IsCaster(src) and inLobby(src) then
            local err = Game.Spectate(src, matchId)
            if err then
                print(('[pvp] torneio: caster #%d não entrou a assistir (%s)'):format(src, err))
            else
                print(('[pvp] torneio: caster %s (#%d) a assistir a P%d'):format(PVP.Players[src].name, src, m.id))
            end
        end
    end
end

--- Partida do torneio acabada de criar: os casters ligados e livres no lobby passam logo a ver a aceitação e o
--- banimento de mapas (Matches.Watch) e entram no jogo sozinhos quando ele começar (Matches.Start).
function Tournament.AutoWatch(match)
    for src in pairs(PVP.Players) do
        if Tournament.IsCaster(src) and inLobby(src) and not Matches.IsWatching(src) then
            local err = Matches.Watch(src, match)
            if err then print(('[pvp] torneio: caster #%d não ficou a ver o veto (%s)'):format(src, err)) end
        end
    end
end

--- Pode assistir às partidas do torneio: casters e staff (aba Admin).
local function canWatch(src)
    return Tournament.IsCaster(src) or (Admin and Admin.IsMod and Admin.IsMod(src)) == true
end

--- Caster ou staff pede para assistir a uma partida do torneio (/assistir, botão Assistir ou clique no jogo do
--- bracket). bracketId = a partida do bracket escolhida; sem ela, a primeira que já começou.
function Tournament.Watch(src, bracketId)
    if not canWatch(src) then return fail('Só os casters do torneio e a staff podem assistir às partidas.') end
    local m, match
    if bracketId and live[bracketId] then
        m, match = matchById(bracketId), live[bracketId]
    else
        for id, x in pairs(live) do
            if matchById(id) and (not match or Game.IsRunning(x.id)) then m, match = matchById(id), x end
        end
    end
    if (not m or not match) and testMatch then -- teste do modo torneio
        if Game.PlayerState(src) then return fail('Estás a jogar uma partida.') end
        local n = testMatch.tournament.names
        local err
        if Game.IsRunning(testMatch.id) then err = Game.Spectate(src, testMatch.id) else err = Matches.Watch(src, testMatch) end
        if err then return fail(err) end
        return ok(('A assistir ao teste: %s contra %s.'):format(n[1], n[2]))
    end
    if not m or not match then return fail('Não há nenhuma partida do torneio a decorrer.') end
    if Game.PlayerState(src) then return fail('Estás a jogar uma partida.') end
    if not Game.IsRunning(match.id) then
        -- Ainda a aceitar / no banimento de mapas: vê o veto (só a ver) e passa sozinho para o jogo quando começar.
        local werr = Matches.Watch(src, match)
        if werr then return fail(werr) end
        return ok(('A ver o banimento de mapas: %s contra %s. Entras no jogo sozinho quando começar.'):format(teamLabel(m.a), teamLabel(m.b)))
    end
    local err = Game.Spectate(src, match.id)
    if err then return fail(err) end
    return ok(('A assistir: %s contra %s.'):format(teamLabel(m.a), teamLabel(m.b)))
end

--- Fim de uma partida de torneio no servidor (server/game.lua, finishGame). winnerSide = 'attackers' | 'defenders'.
function Tournament.OnGameFinished(info, winnerSide, score, players)
    if info.test then -- teste do modo torneio: nada no bracket
        testMatch = nil
        local sideOf = {}
        for src, pl in pairs(players) do sideOf[info.teamOf[src] or 0] = pl.side end
        print(('[pvp] torneio: teste terminado, %s %d - %d %s'):format(info.names[1], score[sideOf[1]] or 0, score[sideOf[2]] or 0, info.names[2]))
        return
    end
    live[info.matchId] = nil
    liveScore[info.matchId] = nil
    if not state then return end
    local okStats, errStats = pcall(Tournament.SaveStats, info, players, winnerSide) -- estatísticas da staff
    if not okStats then print('^3[pvp] torneio: estatísticas falharam: ' .. tostring(errStats) .. '^7') end
    local m = matchById(info.matchId)
    if not m or m.estado ~= 'a_jogar' then return end
    local sideOf = {}
    for src, pl in pairs(players) do
        local team = info.teamOf[src]
        if team then sideOf[team] = pl.side end
    end
    local winner = sideOf[m.a] == winnerSide and m.a or sideOf[m.b] == winnerSide and m.b or nil
    m.estado = 'pronto'
    if not winner then return saveMatches({ m }) and changed() end
    local loser = winner == m.a and m.b or m.a
    local res = record(m, winner, { score[sideOf[winner]] or 0, score[sideOf[loser]] or 0 })
    print(('[pvp] torneio: %s'):format(res.ok and res.message or res.error))
    TriggerEvent('pvp:tournament:channel') -- resultado final na mensagem do bracket no Discord
    if res.ok and Tournament.TeamStatus(state.matches, winner) ~= 'out' then
        Tournament.NotifyTeam(winner, 'success', 'Ganharam! Voltem à fila Torneio (os dois no mesmo grupo) para o próximo jogo.')
    end
end

--- A partida de torneio fechou (server/matches.lua, Matches.Finish). Se não houve resultado, volta a "pronto".
function Tournament.OnMatchClosed(match)
    local info = match.tournament
    if info and info.test then -- teste do modo torneio (cancelado ou acabado)
        if testMatch == match then testMatch = nil end
        return
    end
    if not info or live[info.matchId] ~= match then return end
    live[info.matchId] = nil
    liveScore[info.matchId] = nil
    if info.finished then return end -- acabou no jogo: o resultado grava-se em Tournament.OnGameFinished
    if info.auto then Tournament.Grace(info.matchId) end -- veio da fila: mais uns minutos para voltarem à fila
    CreateThread(function()
        local m = state and matchById(info.matchId)
        if m and m.estado == 'a_jogar' then
            m.estado = 'pronto'
            saveMatches({ m })
            changed()
        end
    end)
end

-- ------------------------------------------------------------------ vistas

-- Fuso da hora do torneio (data_inicio é escrita pela staff na hora de Portugal). A VPS está noutro fuso (Berlim):
-- sem isto, "18:00" era lido como 18:00 de Berlim = 17:00 de Lisboa (21/12). Convar pvp_torneio_utc = diferença para
-- UTC em horas da hora escrita no torneio (Lisboa: 0 no inverno, 1 no verão). Vazio = hora local da VPS (como antes).
--- Segundos (os.time) do instante 'AAAA-MM-DD HH:MM' lido no fuso do torneio, ou nil.
function Tournament.StartTs(txt, utcHours)
    local y, mo, d, h, mi = tostring(txt or ''):match('^(%d+)-(%d+)-(%d+) (%d+):(%d+)')
    if not y then return nil end
    local ts = os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = 0 })
    if utcHours == nil then
        local raw = GetConvar and GetConvar('pvp_torneio_utc', '') or ''
        utcHours = tonumber(raw)
    end
    if not utcHours then return ts end
    -- os.time leu os campos como hora local da VPS: corrige pela diferença entre o fuso local (nesse dia) e o do torneio.
    local localOffset = os.difftime(ts, os.time(os.date('!*t', ts)))
    if os.date('*t', ts).isdst then localOffset = localOffset + 3600 end
    return math.floor(ts + localOffset - utcHours * 3600)
end
do local okTz, errTz = pcall(function() -- autoverificação: só avisa, nunca para o carregamento
    local base = Tournament.StartTs('2026-12-21 18:00', nil)
    local lisbon = Tournament.StartTs('2026-12-21 18:00', 0)
    local utc = os.time({ year = 2026, month = 12, day = 21, hour = 18, min = 0, sec = 0 })
    utc = utc + os.difftime(utc, os.time(os.date('!*t', utc))) -- 18:00 UTC em segundos
    assert(lisbon == utc, 'a hora escrita lê-se no fuso do torneio (UTC+0 = Lisboa no inverno)')
    assert(Tournament.StartTs('2026-12-21 18:00', 1) == utc - 3600 and base ~= nil and Tournament.StartTs('lixo', 0) == nil)
end) if not okTz then print('^3[pvp] aviso: autoverificação da hora do torneio falhou: ' .. tostring(errTz) .. '^7') end end

local function dateParts(txt)
    local y, mo, d, h, mi = tostring(txt or ''):match('^(%d+)-(%d+)-(%d+) (%d+):(%d+)')
    if not y then return nil end
    local ts = Tournament.StartTs(txt)
    return { year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi),
        wday = tonumber(os.date('%w', ts)), startsIn = ts - os.time() }
end

--- Partida do torneio ao vivo, para a aba (botão Assistir, placar no bracket) e o Discord:
--- { id, a, b, playing, scoreA, scoreB, round, overtime, otRound } (o placar só depois da 1.ª ronda começar).
local function liveViewOf(m, match)
    local s = liveScore[m.id]
    return { id = m.id, a = teamLabel(m.a), b = teamLabel(m.b), playing = match ~= nil and Game.IsRunning(match.id),
        scoreA = s and s.a or nil, scoreB = s and s.b or nil, round = s and s.round or nil,
        overtime = s and s.overtime or nil, otRound = s and s.otRound or nil }
end

--- Todas as partidas do torneio a decorrer (várias ao mesmo tempo), pela ordem do bracket.
local function liveViews()
    local out = {}
    for id, match in pairs(live) do
        local m = matchById(id)
        if m then out[#out + 1] = liveViewOf(m, match) end
    end
    table.sort(out, function(x, y) return x.id < y.id end)
    return out
end

--- Compatível com quem só mostra uma: a primeira.
local function liveView() return liveViews()[1] end

--- Rondas ganhas por cada equipa do bracket (a, b) a partir do score por lado (o score acompanha a equipa nas trocas).
function Tournament.TeamScore(teamOf, players, score, teamA, teamB)
    local sideOf = {}
    for src, pl in pairs(players) do
        local team = teamOf[src]
        if team then sideOf[team] = pl.side end
    end
    return score[sideOf[teamA]] or 0, score[sideOf[teamB]] or 0
end
do local okScore, errScore = pcall(function() -- autoverificação: só avisa
    local a, b = Tournament.TeamScore({ [1] = 10, [2] = 20 }, { [1] = { side = 'defenders' }, [2] = { side = 'attackers' } },
        { attackers = 4, defenders = 2 }, 10, 20)
    assert(a == 2 and b == 4)
end) if not okScore then print('^3[pvp] aviso: autoverificação do placar falhou: ' .. tostring(errScore) .. '^7') end end

--- Partida do torneio no jogo: começou uma ronda ou acabou uma (server/game.lua). Atualiza o placar ao vivo na aba
--- Torneio de quem a tem aberta (evento leve, sem recarregar o bracket) e, com limite, a mensagem do bracket no Discord.
function Tournament.OnRoundUpdate(info, score, players, round, rules)
    if not info or info.test or not info.matchId or not state then return end
    local m = matchById(info.matchId)
    if not m or live[m.id] == nil then return end
    local a, b = Tournament.TeamScore(info.teamOf, players, score, m.a, m.b)
    liveScore[m.id] = { a = a, b = b, round = round, overtime = rules and rules.overtime or false, otRound = rules and rules.otRound or false }
    TriggerClientEvent('pvp:tournament:live', -1, liveViewOf(m, live[m.id]))
    TriggerEvent('pvp:tournament:channel') -- server/discord_bot.js edita a mensagem do bracket (no máximo 1 vez a cada 20 s)
end

--- Estado para a NUI (sem IDs do Discord). selfDiscord: o Discord de quem pede, para destacar a equipa dele.
--- src (opcional): quem pede, para saber se pode assistir (caster ou staff).
function Tournament.View(selfDiscord, src)
    if not state then return { ok = true, tournament = false } end
    local teams, mine = {}, nil
    for _, tm in ipairs(state.teams) do
        local players = {}
        for i, d in ipairs({ tm.discord1, tm.discord2 }) do
            local p = state.players[d]
            players[i] = { name = playerName(d, tm['nome' .. i]), pid = p and p.pid or nil, avatar = p and p.avatar or nil, linked = p ~= nil }
        end
        local self = selfDiscord ~= nil and (tm.discord1 == selfDiscord or tm.discord2 == selfDiscord)
        if self then mine = tm.id end
        teams[#teams + 1] = { id = tm.id, name = tm.nome, seed = tm.seed, players = players, self = self }
    end
    local rounds, third, nextMatch, out = {}, false, nil, nil
    for r = 1, state.rondas do rounds[r] = { round = r, label = Tournament.RoundLabel(r, state.rondas), matches = {} } end
    for _, m in ipairs(state.matches) do
        local v = { id = m.id, round = m.ronda, position = m.posicao, a = m.a, b = m.b, winner = m.vencedor,
            scoreA = m.pa, scoreB = m.pb, state = m.estado, third = m.terceiro, dq = m.dq }
        if m.terceiro then third = v else rounds[m.ronda].matches[#rounds[m.ronda].matches + 1] = v end
        if mine and (m.a == mine or m.b == mine) and (m.estado == 'pronto' or m.estado == 'a_jogar' or m.estado == 'pendente') then
            if not nextMatch or m.ronda < nextMatch.round then nextMatch = v end
        end
        if mine and m.estado == 'terminado' and (m.a == mine or m.b == mine) and m.vencedor ~= mine and not m.terceiro then out = true end
    end
    local podium = #state.matches > 0 and Tournament.Podium(state.matches, state.rondas) or nil
    local prizes = {}
    for i, p in ipairs(Tournament.Prizes) do prizes[i] = { place = p.place, text = p.text } end
    return { ok = true, tournament = {
        id = state.id, name = state.nome, format = state.formato, state = state.estado, date = dateParts(state.data) or false,
        prizes = prizes, teams = teams, rounds = rounds, third = third, podium = podium or false,
        mine = mine or false, next = nextMatch or false, eliminated = out == true,
        live = liveView() or false, lives = liveViews(), canWatch = src ~= nil and canWatch(src) or false,
        canStats = src ~= nil and Admin ~= nil and Admin.IsMod ~= nil and Admin.IsMod(src) == true,
        queue = Tournament.QueueView(mine, src),
    } }
end

local function castersView()
    local out = {}
    for i, c in ipairs(casters) do out[i] = { discord = c.discord, name = playerName(c.discord, c.nome) } end
    return out
end

--- Estado para o bot (com os IDs do Discord, só no servidor).
function Tournament.DiscordView()
    if not state then return false end
    local teams = {}
    for _, tm in ipairs(state.teams) do
        teams[#teams + 1] = { id = tm.id, name = tm.nome, seed = tm.seed, discord1 = tm.discord1, discord2 = tm.discord2,
            name1 = playerName(tm.discord1, tm.nome1), name2 = playerName(tm.discord2, tm.nome2) }
    end
    local matches = {}
    for _, m in ipairs(state.matches) do
        matches[#matches + 1] = { id = m.id, round = m.ronda, position = m.posicao, third = m.terceiro, a = m.a or false, b = m.b or false,
            winner = m.vencedor or false, scoreA = m.pa or false, scoreB = m.pb or false, state = m.estado, dq = m.dq or false,
            label = Tournament.RoundLabel(m.ronda, state.rondas) }
    end
    local podium = #state.matches > 0 and Tournament.Podium(state.matches, state.rondas) or nil
    return { id = state.id, name = state.nome, format = state.formato, state = state.estado, date = state.data or false,
        rounds = state.rondas, teams = teams, matches = matches, podium = podium or false, message = state.mensagem or false,
        generatedBy = state.geradoPor or false, live = liveView() or false, lives = liveViews(), casters = castersView(),
        prizes = Tournament.Prizes }
end

-- ------------------------------------------------------------------ fila "Torneio" (aba Jogar)
-- Os jogadores inscritos entram na fila "Torneio" com o colega de equipa no mesmo grupo (server/matchmaking.lua guarda
-- a entrada com entry.team). Antes da hora (data_inicio) ficam à espera. A partir da hora, com o bracket gerado, uma
-- partida "pronto" arranca sozinha quando as duas equipas estão na fila (aceitar → veto → regras do torneio →
-- resultado no bracket). Várias partidas podem decorrer ao mesmo tempo.
-- Faltas: uma equipa que não esteja na fila até DQ_MINUTES depois de a partida poder começar é desclassificada.
-- "Poder começar" = a hora do torneio (1.ª ronda) ou o momento em que a partida ficou "pronto" (rondas seguintes:
-- pronto_em), o que for mais tarde. Sair da fila não reinicia o relógio. Se uma partida automática não arrancar
-- (alguém recusou / não aceitou), as equipas têm mais GRACE_SECONDS para voltar à fila.
local DQ_MINUTES = 15
local GRACE_SECONDS = 300
local grace = {}      -- [id da partida do bracket] = os.time() até onde vai o prazo extra
local lastWarn = {}   -- [id da partida do bracket] = os.time() do último aviso de falta
local warnedNoBracket = false

--- Hora de início do torneio (segundos) a partir de state.data ('AAAA-MM-DD HH:MM'), ou nil.
local function startTime(t)
    return Tournament.StartTs(t and t.data)
end

--- O que fazer com as partidas "pronto" (pura, testada no fim). present[teamId] = algo (a equipa está na fila).
--- Devolve { start = { m }, dq = { { m, absent = { teamId } } }, waiting = { { m, deadline, absent } } }.
function Tournament.Plan(matches, present, now, start, limitSeconds, extra)
    local out = { start = {}, dq = {}, waiting = {} }
    if not start or now < start then return out end
    for _, m in ipairs(matches) do
        if m.estado == 'pronto' and m.a and m.b then
            local pa, pb = present[m.a] ~= nil, present[m.b] ~= nil
            if pa and pb then
                out.start[#out.start + 1] = m
            else
                local deadline = math.max(start, m.readyAt or start) + limitSeconds
                if extra and extra[m.id] and extra[m.id] > deadline then deadline = extra[m.id] end
                local absent = {}
                if not pa then absent[#absent + 1] = m.a end
                if not pb then absent[#absent + 1] = m.b end
                if now >= deadline then out.dq[#out.dq + 1] = { m = m, absent = absent }
                else out.waiting[#out.waiting + 1] = { m = m, deadline = deadline, absent = absent } end
            end
        end
    end
    return out
end

--- Situação de uma equipa no bracket: 'playing' (tem uma partida por jogar), 'waiting' (ganhou e espera o adversário
--- seguinte), 'out' (eliminada/desclassificada ou já acabou) ou 'none' (bracket ainda não gerado).
function Tournament.TeamStatus(matches, teamId)
    if #matches == 0 then return 'none' end
    for _, m in ipairs(matches) do
        if (m.a == teamId or m.b == teamId) and (m.estado == 'pronto' or m.estado == 'a_jogar' or m.estado == 'pendente') then
            return 'playing'
        end
    end
    -- Ganhou o último jogo e o seguinte ainda não tem as duas equipas (está "pendente" sem ela): espera.
    local lastWin
    for _, m in ipairs(matches) do
        if (m.estado == 'terminado' or m.estado == 'bye') and m.vencedor == teamId and (not lastWin or m.ronda > lastWin.ronda) then lastWin = m end
    end
    if lastWin then
        for _, m in ipairs(matches) do
            if m.ronda == lastWin.ronda + 1 and m.estado == 'pendente' and not m.terceiro
                and m.posicao == (lastWin.posicao + 1) // 2 and not lastWin.terceiro then
                return 'waiting'
            end
        end
    end
    return 'out'
end

--- Equipa do jogador (pelo Discord ligado à FiveM) no torneio aberto, ou nil.
local function teamOfSource(src)
    local d = GetPlayerIdentifierByType(src, 'discord')
    d = d and d:gsub('^discord:', '')
    if not d or not state then return nil end
    for _, tm in ipairs(state.teams) do
        if tm.discord1 == d or tm.discord2 == d then return tm end
    end
end

--- Pode este grupo entrar na fila "Torneio"? Devolve teamId ou nil, erro. Só os 2 da equipa, juntos no mesmo grupo.
function Tournament.QueueCheck(party)
    local t = active()
    if not t then return nil, 'Não há nenhum torneio aberto.' end
    local tm = teamOfSource(party.leader)
    if not tm then return nil, 'Só os jogadores inscritos no torneio podem entrar nesta fila (inscrição por ticket no Discord).' end
    local mates = {}
    for i, d in ipairs({ tm.discord1, tm.discord2 }) do mates[i] = { discord = d, src = sourceOfDiscord(d), name = playerName(d, tm['nome' .. i]) } end
    local other
    for _, m in ipairs(mates) do if m.src ~= party.leader then other = m end end
    if not other or not other.src then
        return nil, ('O teu colega %s não está ligado ao servidor (ou não tem o Discord ligado à FiveM).'):format(other and other.name or '?')
    end
    local inParty = {}
    for _, src in ipairs(party.members) do inParty[src] = true end
    if not inParty[other.src] then return nil, ('Junta-te ao teu colega %s no mesmo grupo para entrar na fila do torneio.'):format(other.name) end
    if #party.members ~= TEAM_SIZE then return nil, ('No grupo só podem estar tu e o teu colega %s.'):format(other.name) end
    if t.estado == 'a_decorrer' and Tournament.TeamStatus(t.matches, tm.id) == 'out' then
        return nil, 'A tua equipa já não tem jogos neste torneio.'
    end
    return tm.id
end

--- Na fila e no grupo: a fila mostra isto por baixo do botão (aba Jogar). mine = id da equipa de quem pede.
function Tournament.QueueView(mine, src)
    local t = active()
    if not t then return false end
    local start = startTime(t)
    local now = os.time()
    local view = { startsIn = start and math.max(0, start - now) or false, bracket = t.estado == 'a_decorrer', registered = mine ~= nil }
    if not mine or t.estado ~= 'a_decorrer' then return view end
    view.status = Tournament.TeamStatus(t.matches, mine)
    local present = {}
    for _, e in ipairs(Matchmaking.TournamentEntries()) do present[e.team] = e end
    for _, m in ipairs(t.matches) do
        if (m.a == mine or m.b == mine) and (m.estado == 'pronto' or m.estado == 'a_jogar') then
            local rival = m.a == mine and m.b or m.a
            view.match = m.id
            view.rival = teamLabel(rival)
            view.rivalReady = present[rival] ~= nil
            view.playing = m.estado == 'a_jogar'
            if m.estado == 'pronto' and start and now >= start then
                local deadline = math.max(start, m.readyAt or start) + DQ_MINUTES * 60
                if grace[m.id] and grace[m.id] > deadline then deadline = grace[m.id] end
                view.deadlineIn = math.max(0, deadline - now)
            end
        end
    end
    return view
end

function Tournament.NotifyTeam(teamId, kind, text)
    local tm = teamById(teamId)
    if not tm then return end
    for _, d in ipairs({ tm.discord1, tm.discord2 }) do
        local src = sourceOfDiscord(d)
        if src then PVP.Notify(src, kind, text) end
    end
end

--- Arranca uma partida do bracket com as duas equipas que estão na fila "Torneio".
local function startFromQueue(m, ea, eb)
    local mode = modeDef()
    if not mode then return end
    Matchmaking.TakeEntries({ ea, eb })
    local teamOf = {}
    for _, src in ipairs(ea.members) do teamOf[src] = m.a end
    for _, src in ipairs(eb.members) do teamOf[src] = m.b end
    local names = { [m.a] = teamLabel(m.a), [m.b] = teamLabel(m.b) }
    local match = Matches.Create(mode, { ea }, { eb }, { tournament = { matchId = m.id, teamOf = teamOf, names = names, auto = true } })
    live[m.id] = match
    Tournament.AutoWatch(match)
    m.estado = 'a_jogar'
    grace[m.id], lastWarn[m.id] = nil, nil
    saveMatches({ m })
    print(('[pvp] torneio: P%d arrancou pela fila (%s contra %s)'):format(m.id, names[m.a], names[m.b]))
end

local function notice(text)
    print('[pvp] torneio: ' .. text:gsub('%*%*', ''))
    TriggerEvent('pvp:tournament:notice', text) -- server/discord_bot.js: mensagem no canal do torneio (se houver)
end

--- Ciclo da fila do torneio (a cada 3 s).
function Tournament.QueueTick(now)
    local t = active()
    if not t then return end
    local start = startTime(t)
    if not start or now < start then return end
    if t.estado ~= 'a_decorrer' then
        if not warnedNoBracket then
            warnedNoBracket = true
            notice(('⚠️ O torneio **%s** já devia ter começado, mas o bracket ainda não foi gerado. A fila Torneio fica à espera '
                .. 'até alguém usar `/torneio brackets gerar confirmar:True`.'):format(t.nome))
        end
        return
    end
    warnedNoBracket = false

    -- Quando ficou pronta (rondas seguintes): grava-se uma vez; um restart não reinicia o relógio.
    local stamp = {}
    for _, m in ipairs(t.matches) do
        if m.estado == 'pronto' and not m.readyAt then m.readyAt = m.ronda == 1 and start or now stamp[#stamp + 1] = m end
    end
    if #stamp > 0 then saveMatches(stamp) end

    local present = {}
    for _, e in ipairs(Matchmaking.TournamentEntries()) do
        if e.team and not present[e.team] then present[e.team] = e end
    end
    local plan = Tournament.Plan(t.matches, present, now, start, DQ_MINUTES * 60, grace)
    local touched = false
    for _, m in ipairs(plan.start) do
        startFromQueue(m, present[m.a], present[m.b])
        touched = true
    end
    for _, d in ipairs(plan.dq) do
        local m = d.m
        local dq = #d.absent == 2 and 'ab' or (d.absent[1] == m.a and 'a' or 'b')
        local winner = dq == 'a' and m.b or dq == 'b' and m.a or nil
        local res = record(m, winner, nil, dq)
        grace[m.id], lastWarn[m.id] = nil, nil
        if res.ok then
            notice(res.message)
            for _, teamId in ipairs(d.absent) do
                Tournament.NotifyTeam(teamId, 'error', ('A tua equipa foi desclassificada do torneio: não entrou na fila Torneio a tempo (%d min).'):format(DQ_MINUTES))
            end
            if winner then
                Tournament.NotifyTeam(winner, 'success', ('%s não apareceu: passas à fase seguinte. Volta à fila Torneio para o próximo jogo.'):format(teamLabel(dq == 'a' and m.a or m.b)))
            end
        else
            print('[pvp] torneio: desclassificação falhou: ' .. tostring(res.error))
        end
        touched = true
    end
    -- Avisos de 60 em 60 s enquanto se espera por uma equipa.
    for _, w in ipairs(plan.waiting) do
        local m = w.m
        if now - (lastWarn[m.id] or 0) >= 60 then
            lastWarn[m.id] = now
            local mins = math.max(1, math.ceil((w.deadline - now) / 60))
            local missing = {}
            for _, teamId in ipairs(w.absent) do missing[teamId] = true end
            for _, teamId in ipairs({ m.a, m.b }) do
                local rival = teamId == m.a and m.b or m.a
                if missing[teamId] then
                    Tournament.NotifyTeam(teamId, 'error', ('Torneio: a tua equipa tem %d min para entrar na fila Torneio (com o colega no grupo) ou é desclassificada.'):format(mins))
                else
                    Tournament.NotifyTeam(teamId, 'info', ('Torneio: à espera de %s. Tem %d min para aparecer.'):format(teamLabel(rival), mins))
                end
            end
        end
    end
    if touched then
        changed()
        TriggerEvent('pvp:tournament:channel')
    end
end

CreateThread(function()
    while true do
        Wait(3000)
        local ok, err = pcall(Tournament.QueueTick, os.time())
        if not ok then print('^1[pvp] torneio: erro na fila: ' .. tostring(err) .. '^7') end
    end
end)

--- Partida automática que não arrancou (Tournament.OnMatchClosed): mais uns minutos para as equipas voltarem à fila.
function Tournament.Grace(bracketId)
    grace[bracketId] = os.time() + GRACE_SECONDS
end

--- /torneio desclassificar partida:<Pn> equipa:<equipa | ambas> (staff). Anular: /torneio resultado (antes do jogo seguinte).
function ACTIONS.disqualify(data)
    local t = active()
    if not t or t.estado ~= 'a_decorrer' then return fail('Não há nenhum torneio com o bracket gerado.') end
    local m = matchById(math.tointeger(tonumber(tostring(data.partida or ''):gsub('^[pP]', ''), 10)))
    if not m then return fail('Essa partida não existe neste torneio.') end
    if not m.a or not m.b then return fail('Essa partida ainda não tem as duas equipas.') end
    if m.estado == 'a_jogar' then return fail('Essa partida está a decorrer no servidor.') end
    local which = tostring(data.equipa or '')
    local dq
    if which == 'ambas' then dq = 'ab'
    elseif math.tointeger(tonumber(which)) == m.a then dq = 'a'
    elseif math.tointeger(tonumber(which)) == m.b then dq = 'b'
    else return fail('Escolhe uma das duas equipas desta partida (ou "ambas").') end
    local res = record(m, dq == 'a' and m.b or dq == 'b' and m.a or nil, nil, dq)
    if res.ok then TriggerEvent('pvp:tournament:channel') end
    return res
end

-- Autoverificações: emparelhamento só pelo bracket, faltas aos 15 min (uma ou as duas), várias partidas ao mesmo tempo.
do local okPlan, errPlan = pcall(function() -- autoverificação: só avisa, nunca para o carregamento
    local L = 15 * 60
    local ms = {
        { id = 1, ronda = 1, posicao = 1, a = 11, b = 12, estado = 'pronto' },
        { id = 2, ronda = 1, posicao = 2, a = 13, b = 14, estado = 'pronto' },
        { id = 3, ronda = 1, posicao = 3, a = 15, b = 16, estado = 'pronto' },
        { id = 4, ronda = 2, posicao = 1, estado = 'pendente' },
    }
    -- antes da hora: nada
    local p = Tournament.Plan(ms, { [11] = 1, [12] = 1 }, 999, 1000, L)
    assert(#p.start == 0 and #p.dq == 0)
    -- à hora: só arranca quem está emparelhado no bracket (11 com 12; 13 e 15 estão na fila mas não jogam um contra o outro)
    p = Tournament.Plan(ms, { [11] = 1, [12] = 1, [13] = 1, [15] = 1 }, 1000, 1000, L)
    assert(#p.start == 1 and p.start[1].id == 1 and #p.waiting == 2 and #p.dq == 0)
    -- várias ao mesmo tempo
    p = Tournament.Plan(ms, { [11] = 1, [12] = 1, [13] = 1, [14] = 1 }, 1000, 1000, L)
    assert(#p.start == 2)
    -- 15 min depois: falta de uma (14) e das duas (15 e 16)
    p = Tournament.Plan(ms, { [11] = 1, [13] = 1 }, 1000 + L, 1000, L)
    assert(#p.dq == 3)
    local by = {}
    for _, d in ipairs(p.dq) do by[d.m.id] = d.absent end
    assert(#by[1] == 1 and by[1][1] == 12 and #by[2] == 1 and by[2][1] == 14 and #by[3] == 2)
    -- ronda seguinte: o prazo conta de quando ficou pronta; o prazo extra (partida que não arrancou) estende-o
    local m2 = { id = 9, ronda = 2, posicao = 1, a = 11, b = 13, estado = 'pronto', readyAt = 5000 }
    p = Tournament.Plan({ m2 }, { [11] = 1 }, 5000 + L - 1, 1000, L)
    assert(#p.dq == 0 and p.waiting[1].deadline == 5000 + L)
    p = Tournament.Plan({ m2 }, { [11] = 1 }, 5000 + L, 1000, L, { [9] = 5000 + L + 300 })
    assert(#p.dq == 0)
    -- dupla falta → o jogo seguinte fica com bye para a outra equipa (Tournament.Resolve)
    local list = {
        { id = 1, ronda = 1, posicao = 1, terceiro = false, a = 1, b = 2, estado = 'terminado', vencedor = nil, dq = 'ab' },
        { id = 2, ronda = 1, posicao = 2, terceiro = false, a = 3, b = 4, estado = 'terminado', vencedor = 3 },
        { id = 3, ronda = 2, posicao = 1, terceiro = false, estado = 'pendente' },
    }
    Tournament.Resolve(list, 2)
    local final
    for _, x in ipairs(list) do if x.id == 3 then final = x end end
    assert(final.estado == 'bye' and final.vencedor == 3, 'dupla falta: o adversário seguinte passa sem jogar')
    -- situação de cada equipa
    assert(Tournament.TeamStatus({}, 1) == 'none')
    assert(Tournament.TeamStatus(ms, 11) == 'playing')
    local done = {
        { id = 1, ronda = 1, posicao = 1, a = 1, b = 2, estado = 'terminado', vencedor = 1 },
        { id = 2, ronda = 1, posicao = 2, a = 3, b = 4, estado = 'pronto' },
        { id = 3, ronda = 2, posicao = 1, a = 1, estado = 'pendente' },
    }
    assert(Tournament.TeamStatus(done, 1) == 'playing' and Tournament.TeamStatus(done, 2) == 'out')
end) if not okPlan then print('^3[pvp] aviso: autoverificação da fila do torneio falhou: ' .. tostring(errPlan) .. '^7') end end

-- ------------------------------------------------------------------ mudar o nome da equipa (os próprios membros)
-- Aba Torneio → "A tua equipa" → lápis. Só os 2 da equipa (pelo Discord ligado à FiveM), no torneio aberto; 3 a 24
-- caracteres (Tournament.CleanName), sem repetir o nome de outra equipa (sem contar maiúsculas nem espaços), uma vez
-- a cada 60 s por equipa e nunca com uma partida dela a decorrer. A staff continua com /torneio equipa editar.
local RENAME_COOLDOWN = 60
local lastRename = {} -- [id da equipa] = os.time()

--- Nome normalizado para comparar (minúsculas, sem espaços).
function Tournament.NameKey(name) return (tostring(name or ''):lower():gsub('%s+', '')) end

--- Valida o pedido (pura): devolve o nome limpo ou nil, erro. teams = equipas do torneio; now/last para o cooldown.
function Tournament.CheckRename(teams, teamId, raw, playing, now, last)
    local nome = cleanName(raw, 3, 24)
    if not nome then return nil, 'O nome tem de ter entre 3 e 24 caracteres.' end
    if playing then return nil, 'A tua equipa está a jogar: muda o nome depois da partida.' end
    if last and now - last < RENAME_COOLDOWN then
        return nil, ('Espera %d s para voltar a mudar o nome.'):format(RENAME_COOLDOWN - (now - last))
    end
    local key = Tournament.NameKey(nome)
    for _, tm in ipairs(teams) do
        if tm.id ~= teamId and Tournament.NameKey(tm.nome) == key then return nil, 'Já há uma equipa com esse nome.' end
    end
    return nome
end
do local okRn, errRn = pcall(function() -- autoverificação: só avisa
    local teams = { { id = 1, nome = 'Clutch Kings' }, { id = 2, nome = 'Flick Masters' } }
    assert(Tournament.CheckRename(teams, 1, '  Os  Novos  ', false, 100, nil) == 'Os Novos')
    assert(select(2, Tournament.CheckRename(teams, 1, 'ab', false, 100, nil)) ~= nil, 'curto demais')
    assert(select(2, Tournament.CheckRename(teams, 1, 'flickmasters', false, 100, nil)) ~= nil, 'repetido sem espaços/maiúsculas')
    assert(Tournament.CheckRename(teams, 2, 'Flick Masters', false, 100, nil) == 'Flick Masters', 'o próprio nome pode ficar')
    assert(select(2, Tournament.CheckRename(teams, 1, 'Outro Nome', true, 100, nil)) ~= nil, 'a jogar')
    assert(select(2, Tournament.CheckRename(teams, 1, 'Outro Nome', false, 130, 100)) ~= nil, 'cooldown')
    assert(Tournament.CheckRename(teams, 1, 'Outro <b>Nome</b>', false, 200, 100) == 'Outro bNome/b', 'tira caracteres estranhos')
end) if not okRn then print('^3[pvp] aviso: autoverificação do nome da equipa falhou: ' .. tostring(errRn) .. '^7') end end

lib.callback.register('pvp:tournament:rename', function(src, data)
    if not Utils.Throttle(src, 'tournament:rename', 2000) then return fail(Config.Text.TooFast) end
    local t = active()
    if not t then return fail('Não há nenhum torneio aberto.') end
    local tm = teamOfSource(src)
    if not tm then return fail('Só os jogadores da equipa podem mudar o nome dela.') end
    local playing = false
    for _, m in ipairs(t.matches) do
        if m.estado == 'a_jogar' and (m.a == tm.id or m.b == tm.id) then playing = true end
    end
    local now = os.time()
    local nome, err = Tournament.CheckRename(t.teams, tm.id, type(data) == 'table' and data.nome, playing, now, lastRename[tm.id])
    if not nome then return fail(err) end
    if nome == tm.nome then return ok('O nome ficou igual.') end
    if not MySQL.update.await('UPDATE pvp_tournament_teams SET nome = ? WHERE id = ?', { nome, tm.id }) then
        return fail('Não consegui gravar o nome.')
    end
    lastRename[tm.id] = now
    local old = tm.nome
    -- Partidas a aceitar/no veto desta equipa (placar e espectador): o nome novo já aparece.
    for _, match in pairs(live) do
        if match.tournament and match.tournament.names and match.tournament.names[tm.id] then match.tournament.names[tm.id] = nome end
    end
    print(('[pvp] torneio: %s (#%d) mudou o nome da equipa "%s" para "%s"'):format(GetPlayerName(src) or '?', src, old, nome))
    changed()
    TriggerEvent('pvp:tournament:channel') -- bracket no Discord
    return ok(('A tua equipa chama-se agora %s.'):format(nome))
end)

-- ------------------------------------------------------------------ estatísticas do torneio (só staff)
-- Cada partida do bracket que acaba no jogo grava uma linha por jogador em pvp_tournament_stats (os testes não).
-- Rejogar a mesma partida substitui as linhas (UNIQUE partida_id + identifier). Tournament.StatsSummary é pura.

--- Agregados e tops. rows = { { identifier, nome, equipa_id, kills, deaths, assists, headshots, damage, mvp, ganhou } }.
--- teamNames = { [equipa_id] = nome }. Devolve { players, teams, tops, kdMin }.
function Tournament.StatsSummary(rows, teamNames)
    local byId, list = {}, {}
    for _, r in ipairs(rows or {}) do
        local id = r.identifier
        if id then
            local p = byId[id]
            if not p then
                p = { identifier = id, name = r.nome or '?', team = r.equipa_id, teamName = teamNames and teamNames[r.equipa_id] or nil,
                    matches = 0, wins = 0, kills = 0, deaths = 0, assists = 0, headshots = 0, damage = 0, mvps = 0 }
                byId[id] = p
                list[#list + 1] = p
            end
            p.name = r.nome or p.name -- o nome mais recente
            p.matches = p.matches + 1
            p.wins = p.wins + ((r.ganhou == 1 or r.ganhou == true) and 1 or 0)
            p.kills = p.kills + (tonumber(r.kills) or 0)
            p.deaths = p.deaths + (tonumber(r.deaths) or 0)
            p.assists = p.assists + (tonumber(r.assists) or 0)
            p.headshots = p.headshots + (tonumber(r.headshots) or 0)
            p.damage = p.damage + (tonumber(r.damage) or 0)
            p.mvps = p.mvps + ((r.mvp == 1 or r.mvp == true) and 1 or 0)
        end
    end
    local function round2(x) return math.floor(x * 100 + 0.5) / 100 end
    local teams, teamById = {}, {}
    for _, p in ipairs(list) do
        p.kd = round2(p.kills / math.max(1, p.deaths))
        p.hsPct = p.kills > 0 and math.floor(p.headshots / p.kills * 100 + 0.5) or 0
        p.avgDamage = p.matches > 0 and math.floor(p.damage / p.matches + 0.5) or 0
        if p.team then
            local t = teamById[p.team]
            if not t then
                t = { id = p.team, name = p.teamName or '?', kills = 0, deaths = 0 }
                teamById[p.team] = t
                teams[#teams + 1] = t
            end
            t.kills, t.deaths = t.kills + p.kills, t.deaths + p.deaths
        end
    end
    for _, t in ipairs(teams) do t.kd = round2(t.kills / math.max(1, t.deaths)) end
    table.sort(teams, function(a, b) if a.kills ~= b.kills then return a.kills > b.kills end return a.kd > b.kd end)

    -- K/D: mínimo de 2 partidas (1 se ninguém tem 2). % HS: mínimo de 10 kills.
    local kdMin = 1
    for _, p in ipairs(list) do if p.matches >= 2 then kdMin = 2 break end end
    local function top(field, filter, tie)
        local out = {}
        for _, p in ipairs(list) do if not filter or filter(p) then out[#out + 1] = p end end
        table.sort(out, function(a, b)
            if a[field] ~= b[field] then return a[field] > b[field] end
            if tie and a[tie] ~= b[tie] then return a[tie] > b[tie] end
            return a.name < b.name
        end)
        local five = {}
        for i = 1, math.min(5, #out) do five[i] = out[i] end
        return five
    end
    local tops = {
        kills = top('kills', nil, 'kd'),
        kd = top('kd', function(p) return p.matches >= kdMin end, 'kills'),
        headshots = top('headshots', nil, 'kills'),
        hsPct = top('hsPct', function(p) return p.kills >= 10 end, 'kills'),
        damage = top('damage', nil, 'kills'),
        mvps = top('mvps', function(p) return p.mvps > 0 end, 'kills'),
    }
    table.sort(list, function(a, b) if a.kills ~= b.kills then return a.kills > b.kills end return a.kd > b.kd end)
    return { players = list, teams = teams, tops = tops, kdMin = kdMin, hsMin = 10 }
end

-- Autoverificação das estatísticas: NUNCA pode parar o carregamento do ficheiro (21/12: um assert falhou no servidor
-- e tudo o que vem depois — leitura do torneio, callbacks, Discord, consola — deixou de carregar). Só avisa no log.
local okStatsCheck, errStatsCheck = pcall(function()
    local rows = {
        { identifier = 'a', nome = 'Nyx', equipa_id = 1, kills = 12, deaths = 4, assists = 2, headshots = 6, damage = 1500, mvp = 1, ganhou = 1 },
        { identifier = 'a', nome = 'Nyx', equipa_id = 1, kills = 8, deaths = 6, assists = 1, headshots = 5, damage = 1100, mvp = 0, ganhou = 0 },
        { identifier = 'b', nome = 'Leo', equipa_id = 2, kills = 10, deaths = 0, assists = 0, headshots = 1, damage = 900, mvp = 0, ganhou = 1 },
        { identifier = 'c', nome = 'Kaze', equipa_id = 1, kills = 3, deaths = 9, assists = 4, headshots = 0, damage = 400, mvp = 0, ganhou = 1 },
        { nome = 'sem identifier', kills = 99 },
    }
    local s = Tournament.StatsSummary(rows, { [1] = 'Clutch Kings', [2] = 'Flick Masters' })
    assert(#s.players == 3 and s.players[1].name == 'Nyx' and s.players[1].kills == 20 and s.players[1].matches == 2)
    assert(math.abs(s.players[1].kd - 2.0) < 0.001 and s.players[1].hsPct == 55 and s.players[1].avgDamage == 1300 and s.players[1].mvps == 1)
    assert(s.kdMin == 2 and #s.tops.kd == 1 and s.tops.kd[1].name == 'Nyx', 'K/D com mínimo de 2 partidas')
    assert(s.tops.kills[1].name == 'Nyx' and s.tops.headshots[1].name == 'Nyx' and s.tops.damage[1].name == 'Nyx')
    assert(#s.tops.hsPct == 2 and #s.tops.mvps == 1)
    local leo
    for _, p in ipairs(s.players) do if p.name == 'Leo' then leo = p end end
    assert(math.abs(leo.kd - 10.0) < 0.001 and leo.teamName == 'Flick Masters', 'K/D sem mortes = kills')
    assert(s.teams[1].name == 'Clutch Kings' and s.teams[1].kills == 23 and math.abs(s.teams[1].kd - 1.21) < 0.001)
    local one = Tournament.StatsSummary({ { identifier = 'x', nome = 'X', kills = 2, deaths = 1 } })
    assert(one.kdMin == 1 and #one.tops.kd == 1 and #one.teams == 0)
    assert(#Tournament.StatsSummary({}).players == 0)
end)
if not okStatsCheck then print('^3[pvp] torneio: autoverificação das estatísticas falhou (só aviso): ' .. tostring(errStatsCheck) .. '^7') end

--- Grava as estatísticas de uma partida do bracket (Tournament.OnGameFinished). players = game.players.
local function saveStats(info, players, winnerSide)
    if not state then return end
    local queries = {}
    for src, pl in pairs(players) do
        if pl.identifier then
            queries[#queries + 1] = { query = [[INSERT INTO pvp_tournament_stats (torneio_id, partida_id, identifier, nome, equipa_id,
                kills, deaths, assists, headshots, damage, mvp, ganhou) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON DUPLICATE KEY UPDATE torneio_id = VALUES(torneio_id), nome = VALUES(nome), equipa_id = VALUES(equipa_id),
                kills = VALUES(kills), deaths = VALUES(deaths), assists = VALUES(assists), headshots = VALUES(headshots),
                damage = VALUES(damage), mvp = VALUES(mvp), ganhou = VALUES(ganhou), criado_em = CURRENT_TIMESTAMP]],
                values = { state.id, info.matchId, pl.identifier, tostring(pl.name or '?'):sub(1, 64), info.teamOf and info.teamOf[src] or nil,
                    pl.kills or 0, pl.deaths or 0, pl.assists or 0, pl.headshots or 0, math.floor(pl.damage or 0),
                    pl.mvp and 1 or 0, (pl.side == winnerSide and not pl.left) and 1 or 0 } }
        end
    end
    if #queries > 0 and not MySQL.transaction.await(queries) then print('^3[pvp] torneio: não consegui gravar as estatísticas^7') end
end
Tournament.SaveStats = saveStats

--- Estatísticas do torneio aberto (o mais recente), já agregadas.
function Tournament.Stats()
    if not state then return nil end
    local rows = MySQL.query.await('SELECT * FROM pvp_tournament_stats WHERE torneio_id = ?', { state.id }) or {}
    local names = {}
    for _, tm in ipairs(state.teams) do names[tm.id] = tm.nome end
    local s = Tournament.StatsSummary(rows, names)
    s.tournament = state.nome
    for _, p in ipairs(s.players) do p.identifier = nil end -- não sai do servidor
    return s
end

--- /torneio estatisticas [jogador] (Discord, staff). jogador = nome (ou parte) no jogo.
function ACTIONS.stats(data)
    local s = Tournament.Stats()
    if not s then return fail('Não há nenhum torneio.') end
    local q = tostring(data.jogador or ''):lower()
    local d = discordId(data.membro)
    if d then -- membro do Discord: o nome dele no jogo (pvp_player_ids)
        local info = state and state.players[d]
        if not info or not info.nickname then return fail(('<@%s> ainda não tem conta no jogo ligada ao Discord.'):format(d)) end
        q = info.nickname:lower()
    end
    local player
    if q ~= '' then
        for _, p in ipairs(s.players) do
            if p.name:lower() == q then player = p break end
        end
        if not player then
            for _, p in ipairs(s.players) do if p.name:lower():find(q, 1, true) then player = p break end end
        end
        if not player then return fail(('Não encontrei estatísticas de "%s" neste torneio.'):format(data.jogador)) end
    end
    return { ok = true, stats = s, player = player or false }
end

lib.callback.register('pvp:tournament:stats', function(src)
    if not (Admin and Admin.IsMod and Admin.IsMod(src)) then return fail('Só a staff pode ver as estatísticas do torneio.') end
    if not Utils.Throttle(src, 'tournament:stats', 1000) then return fail(Config.Text.TooFast) end
    local s = Tournament.Stats()
    if not s then return fail('Não há nenhum torneio.') end
    return { ok = true, stats = s }
end)

-- ------------------------------------------------------------------ ligações

lib.callback.register('pvp:tournament:get', function(src)
    if not Utils.Throttle(src, 'tournament', 500) then return fail(Config.Text.TooFast) end
    if os.time() - loadedAt > 60 then Tournament.Reload() end -- nomes de quem entrou entretanto
    local d = GetPlayerIdentifierByType(src, 'discord')
    return Tournament.View(d and d:gsub('^discord:', '') or nil, src)
end)

-- Caster ou staff: assistir à partida do torneio a decorrer (botão "Assistir" na aba Torneio e /assistir no jogo).
lib.callback.register('pvp:tournament:watch', function(src, data)
    if not Utils.Throttle(src, 'tournament:watch', 1000) then return fail(Config.Text.TooFast) end
    return Tournament.Watch(src, type(data) == 'table' and math.tointeger(tonumber(data.match)) or nil)
end)

exports('tournamentState', function() return Tournament.DiscordView() end)

--- Ação pedida no Discord: create, teamAdd, teamRemove, teamEdit, generate, reopen, result, finish, start, casterAdd, casterRemove. Responde por cb(res).
exports('tournamentCmd', function(action, data, by, cb)
    CreateThread(function()
        local fn = ACTIONS[action]
        local okCall, res = pcall(function()
            if not fn then return fail('Ação desconhecida.') end
            local r = fn(type(data) == 'table' and data or {}, tostring(by or '?'):sub(1, 64))
            if r.ok then print(('[pvp] torneio (%s, Discord): %s'):format(tostring(by or '?'), action)) end
            return r
        end)
        if not okCall then print('[pvp] erro no /torneio: ' .. tostring(res)) end
        cb(okCall and res or fail('Algo de errado aconteceu.'))
    end)
end)

--- Guarda o ID da mensagem do bracket no canal (convar pvp_torneio_canal), para a editar depois.
exports('tournamentSetMessage', function(id, message)
    CreateThread(function()
        MySQL.update.await('UPDATE pvp_tournaments SET mensagem_discord = ? WHERE id = ?', { message, id })
        if state and state.id == id then state.mensagem = message end
    end)
end)

--- Consola do servidor (só consola): pvptorneio reabrir [forcar] | pvptorneio recarregar
RegisterCommand('pvptorneio', function(src, args)
    if src ~= 0 then return end
    local sub = tostring(args[1] or ''):lower()
    CreateThread(function()
        if sub == 'recarregar' then
            Tournament.Reload()
            TriggerClientEvent('pvp:tournament:changed', -1)
            if not state then return print('[pvp] torneio: recarregado (não há nenhum torneio)') end
            return print(('[pvp] torneio: recarregado — %s, estado %s, %d equipas, %d partidas'):format(state.nome, state.estado,
                #state.teams, #state.matches))
        elseif sub == 'stats' then
            local s = Tournament.Stats()
            if not s then return print('[pvp] torneio: não há nenhum torneio') end
            print(('[pvp] torneio: estatísticas de %s (%d jogadores)'):format(s.tournament, #s.players))
            local function line(title, list, fmt)
                local parts = {}
                for i, p in ipairs(list) do parts[i] = ('%d. %s (%s)'):format(i, p.name, fmt(p)) end
                print(('  %s: %s'):format(title, #parts > 0 and table.concat(parts, ' | ') or '—'))
            end
            line('Mais kills', s.tops.kills, function(p) return p.kills end)
            line(('Melhor K/D (mín. %d partidas)'):format(s.kdMin), s.tops.kd, function(p) return ('%.2f'):format(p.kd) end)
            line('Mais headshots', s.tops.headshots, function(p) return p.headshots end)
            line('Melhor % HS (mín. 10 kills)', s.tops.hsPct, function(p) return p.hsPct .. '%' end)
            line('Mais dano', s.tops.damage, function(p) return p.damage end)
            line('Mais MVPs', s.tops.mvps, function(p) return p.mvps end)
            return
        elseif sub == 'reabrir' then
            local okCall, res = pcall(ACTIONS.reopen, { forcar = tostring(args[2] or ''):lower() == 'forcar' })
            if not okCall then return print('[pvp] erro no pvptorneio reabrir: ' .. tostring(res)) end
            if res.ok then print('[pvp] torneio (consola): reopen') end
            return print('[pvp] torneio: ' .. (res.ok and res.message or res.error))
        end
        print('[pvp] uso: pvptorneio reabrir [forcar] | pvptorneio recarregar | pvptorneio stats')
    end)
end, true)

CreateThread(function()
    while not PVP.dbReady do Wait(200) end
    migrate()
    loadCasters()
    Tournament.Reload()
    -- Ao arrancar não há partidas no servidor: uma que ficou "a jogar" (restart a meio) volta a "pronto",
    -- senão bloqueava as outras (só pode haver uma partida do torneio de cada vez).
    local stuck = {}
    for _, m in ipairs(state and state.matches or {}) do
        if m.estado == 'a_jogar' then m.estado = 'pronto' stuck[#stuck + 1] = m end
    end
    if #stuck > 0 then
        saveMatches(stuck)
        Tournament.Reload()
        print(('[pvp] torneio: %d partida(s) que estavam a jogar voltaram a "pronto" (o pvp reiniciou)'):format(#stuck))
    end
end)

-- Autoverificação
do
    assert(table.concat(Tournament.SeedOrder(8), ',') == '1,8,4,5,2,7,3,6')
    assert(select(1, Tournament.Rounds(2)) == 1 and select(1, Tournament.Rounds(3)) == 2 and select(1, Tournament.Rounds(8)) == 3)
    assert(select(1, Tournament.Rounds(9)) == 4)

    --- Joga um bracket inteiro (ganha sempre a equipa com id mais baixo) e devolve o pódio.
    local function play(n)
        local ids = {}
        for i = 1, n do ids[i] = i end
        local list, rounds = Tournament.Build(ids)
        for i, m in ipairs(list) do m.id = i end
        for _ = 1, #list do
            Tournament.Resolve(list, rounds)
            for _, m in ipairs(list) do
                if m.estado == 'pronto' then m.vencedor, m.estado = math.min(m.a, m.b), 'terminado' end
            end
        end
        Tournament.Resolve(list, rounds)
        return Tournament.Podium(list, rounds), list, rounds
    end
    local p8, l8 = play(8)
    assert(#l8 == 8 and p8.first == 1 and p8.second == 2 and p8.third == 3)
    local p5, l5 = play(5) -- 3 byes na 1.ª ronda
    assert(#l5 == 8 and p5.first == 1 and p5.second and p5.third)
    local byes = 0
    for _, m in ipairs(l5) do if m.estado == 'bye' then byes = byes + 1 end end
    assert(byes == 3)
    local p3 = play(3) -- meia-final com bye: o 3.º lugar fica para quem perdeu a outra meia
    assert(p3.first == 1 and p3.second == 2 and p3.third == 3)
    local p2, l2 = play(2)
    assert(#l2 == 1 and p2.first == 1 and p2.second == 2 and p2.third == nil)

    -- Dependentes: a meia-final 1 alimenta a final e o 3.º lugar.
    local _, l4, r4 = play(4)
    local semi
    for _, m in ipairs(l4) do if m.ronda == 1 and m.posicao == 1 then semi = m end end
    assert(#Tournament.Dependents(l4, semi, r4) == 2)

    -- Reabrir: os byes não contam; partidas com resultado e a decorrer contam.
    local fresh, fr = Tournament.Build({ 1, 2, 3, 4, 5, 6, 7 })
    Tournament.Resolve(fresh, fr)
    local b0 = Tournament.ReopenBlockers(fresh)
    assert(b0.played == 0 and b0.live == 0)
    assert(Tournament.ReopenBlockers(l8).played == #l8)
    assert(Tournament.ReopenBlockers({ { estado = 'a_jogar' }, { estado = 'bye' }, { estado = 'pronto' } }).live == 1)

    local now = os.time({ year = 2026, month = 12, day = 19, hour = 12 })
    assert(Tournament.ParseDate('21/12 18h', now) == '2026-12-21 18:00:00')
    assert(Tournament.ParseDate('21/12/2026 18:30', now) == '2026-12-21 18:30:00')
    assert(Tournament.ParseDate('2026-12-21 18:00', now) == '2026-12-21 18:00:00')
    assert(Tournament.ParseDate('05/01', now) == '2027-01-05 18:00:00')
    assert(Tournament.ParseDate('21/12 às 18:00', now) == '2026-12-21 18:00:00')
    assert(Tournament.ParseDate('31/02 18h', now) == nil and Tournament.ParseDate('amanhã', now) == nil)
    assert(cleanName('  Os <b>Brabos  ', 2, 24) == 'Os bBrabos' and cleanName('x', 2, 24) == nil)
    assert(discordId('<@123456789012345678>') == '123456789012345678' and discordId('12') == nil)
end
