DB = {}

local function hasColumn(table, column)
    return (MySQL.scalar.await([[SELECT COUNT(*) FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?]], { table, column }) or 0) > 0
end

--- Atualiza bases de dados antigas (corre no arranque, antes de carregar jogadores):
---   pid      = ID permanente pela ordem de chegada ao servidor (as contas antigas por created_at);
---   nickname = nome escolhido pelo jogador na primeira entrada (único, sem distinguir maiúsculas).
function DB.Migrate()
    -- Loadout (tabelas novas; em bases novas já vêm de sql/install.sql)
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_weapon_xp` (
  `identifier` VARCHAR(60) NOT NULL,
  `weapon_id` VARCHAR(32) NOT NULL,
  `xp` INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (`identifier`, `weapon_id`),
  CONSTRAINT `fk_pvp_weapon_xp_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
     MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_weapon_attachments` (
  `identifier` VARCHAR(60) NOT NULL,
  `weapon_id` VARCHAR(32) NOT NULL,
  `slot` VARCHAR(16) NOT NULL,
  `attachment_id` VARCHAR(32) NOT NULL,
  PRIMARY KEY (`identifier`, `weapon_id`, `slot`),
  CONSTRAINT `fk_pvp_weapon_att_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_challenge_progress` (
  `identifier` VARCHAR(60) NOT NULL,
  `period` VARCHAR(16) NOT NULL,
  `challenge_id` VARCHAR(32) NOT NULL,
  `progress` INT UNSIGNED NOT NULL DEFAULT 0,
  `completed` TINYINT(1) NOT NULL DEFAULT 0,
  PRIMARY KEY (`identifier`, `period`, `challenge_id`),
  CONSTRAINT `fk_pvp_challenge_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_battlepass` (
  `identifier` VARCHAR(60) NOT NULL,
  `season_id` INT UNSIGNED NOT NULL,
  `xp` INT UNSIGNED NOT NULL DEFAULT 0,
  `premium` TINYINT(1) NOT NULL DEFAULT 0,
  PRIMARY KEY (`identifier`, `season_id`),
  CONSTRAINT `fk_pvp_battlepass_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_battlepass_claims` (
  `identifier` VARCHAR(60) NOT NULL,
  `season_id` INT UNSIGNED NOT NULL,
  `level` SMALLINT UNSIGNED NOT NULL,
  `track` ENUM('free', 'premium') NOT NULL,
  `claimed_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `season_id`, `level`, `track`),
  CONSTRAINT `fk_pvp_battlepass_claims_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_friends` (
  `identifier` VARCHAR(60) NOT NULL,
  `friend_identifier` VARCHAR(60) NOT NULL,
  `status` ENUM('pending', 'accepted') NOT NULL DEFAULT 'pending',
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `friend_identifier`),
  KEY `idx_friend` (`friend_identifier`),
  CONSTRAINT `fk_pvp_friends_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE,
  CONSTRAINT `fk_pvp_friends_friend` FOREIGN KEY (`friend_identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    -- Bans (aba Admin), com histórico: uma linha por ban. expires_at NULL = permanente; unbanned_at = desbanido.
    -- Ativo = unbanned_at IS NULL AND (expires_at IS NULL OR expires_at > NOW()). Verificado ao ligar (server/admin.lua).
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_bans` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `identifier` VARCHAR(60) NOT NULL,
  `reason` VARCHAR(120) NOT NULL,
  `banned_by` VARCHAR(60) NULL,
  `expires_at` TIMESTAMP NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `unbanned_by` VARCHAR(60) NULL,
  `unbanned_at` TIMESTAMP NULL,
  PRIMARY KEY (`id`),
  KEY `idx_identifier` (`identifier`),
  CONSTRAINT `fk_pvp_bans_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    if not hasColumn('pvp_bans', 'id') then -- primeira versão (um ban por jogador, sem histórico)
        MySQL.query.await('ALTER TABLE `pvp_bans` DROP FOREIGN KEY `fk_pvp_bans_player`')
        MySQL.query.await([[ALTER TABLE `pvp_bans` DROP PRIMARY KEY,
            ADD COLUMN `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY FIRST,
            ADD COLUMN `unbanned_by` VARCHAR(60) NULL, ADD COLUMN `unbanned_at` TIMESTAMP NULL,
            ADD KEY `idx_identifier` (`identifier`)]])
        MySQL.query.await([[ALTER TABLE `pvp_bans` ADD CONSTRAINT `fk_pvp_bans_player`
            FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE]])
    end
    -- Anti-evasão de bans: todos os identificadores e tokens (HWID) vistos por conta, e os que cada ban bloqueia.
    -- value = "license:…", "license2:…", "steam:…", "discord:…", "xbl:…", "live:…", "fivem:…", "ip:…" ou "token:<n>:…".
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_player_ids` (
  `identifier` VARCHAR(60) NOT NULL,
  `value` VARCHAR(128) NOT NULL,
  `last_seen` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `value`),
  KEY `idx_value` (`value`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_ban_ids` (
  `ban_id` BIGINT UNSIGNED NOT NULL,
  `value` VARCHAR(128) NOT NULL,
  PRIMARY KEY (`ban_id`, `value`),
  KEY `idx_value` (`value`),
  CONSTRAINT `fk_pvp_ban_ids_ban` FOREIGN KEY (`ban_id`) REFERENCES `pvp_bans` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])    -- Reports de jogadores e alertas anti-batota (aba Admin). reporter NULL = alerta automático.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_reports` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `kind` ENUM('player', 'anticheat') NOT NULL DEFAULT 'player',
  `reporter` VARCHAR(60) NULL,
  `target` VARCHAR(60) NOT NULL,
  `reason` VARCHAR(64) NOT NULL,
  `details` VARCHAR(600) NOT NULL DEFAULT '',
  `match_info` VARCHAR(120) NULL,
  `status` ENUM('open', 'closed') NOT NULL DEFAULT 'open',
  `handled_by` VARCHAR(60) NULL,
  `handled_at` TIMESTAMP NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_status` (`status`, `created_at`),
  KEY `idx_target` (`target`),
  CONSTRAINT `fk_pvp_reports_target` FOREIGN KEY (`target`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    -- Clips dos reports do anti-batota (mira): frames webp dos últimos segundos do ecrã do jogador, em JSON.
    -- Sem FK (na VPS as FKs novas davam errno 150); apagados ao fim de Config.Anticheat.Aim.ClipDays dias.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_report_clips` (
  `report_id` BIGINT UNSIGNED NOT NULL,
  `frames` MEDIUMTEXT NOT NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`report_id`),
  KEY `idx_created` (`created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await('DELETE FROM pvp_report_clips WHERE created_at < NOW() - INTERVAL ? DAY', { Config.Anticheat.Aim.ClipDays })
    -- VIPs da Loja (subscrições em Coins): uma linha por jogador e nível, com a data de fim.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_vip` (
  `identifier` VARCHAR(60) NOT NULL,
  `tier` VARCHAR(16) NOT NULL,
  `expires_at` TIMESTAMP NOT NULL,
  `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `tier`),
  CONSTRAINT `fk_pvp_vip_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_blocks` (
  `identifier` VARCHAR(60) NOT NULL,
  `blocked_identifier` VARCHAR(60) NOT NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `blocked_identifier`),
  KEY `idx_blocked` (`blocked_identifier`),
  CONSTRAINT `fk_pvp_blocks_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE,
  CONSTRAINT `fk_pvp_blocks_blocked` FOREIGN KEY (`blocked_identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    if not hasColumn('pvp_weapon_xp', 'kills') then
        MySQL.query.await([[ALTER TABLE pvp_weapon_xp ADD COLUMN kills INT UNSIGNED NOT NULL DEFAULT 0,
            ADD COLUMN headshots INT UNSIGNED NOT NULL DEFAULT 0, ADD COLUMN hits INT UNSIGNED NOT NULL DEFAULT 0]])
        print('^2[pvp] base de dados: estatísticas por arma (pvp_weapon_xp.kills/headshots/hits)^7')
    end
    if not hasColumn('pvp_players', 'pid') then
        MySQL.query.await('ALTER TABLE pvp_players ADD COLUMN pid INT UNSIGNED NULL, ADD UNIQUE KEY uk_pvp_players_pid (pid)')
        MySQL.query.await([[UPDATE pvp_players p
            JOIN (SELECT identifier, ROW_NUMBER() OVER (ORDER BY created_at, identifier) AS n FROM pvp_players) o
              ON o.identifier = p.identifier
            SET p.pid = o.n]])
        MySQL.query.await('ALTER TABLE pvp_players MODIFY pid INT UNSIGNED NOT NULL AUTO_INCREMENT')
        print('^2[pvp] base de dados: IDs permanentes atribuídos (pvp_players.pid)^7')
    end
    if not hasColumn('pvp_players', 'nickname') then
        MySQL.query.await('ALTER TABLE pvp_players ADD COLUMN nickname VARCHAR(16) NULL, ADD UNIQUE KEY uk_pvp_players_nickname (nickname)')
        print('^2[pvp] base de dados: coluna de nomes escolhidos criada (pvp_players.nickname)^7')
    end
    -- Quantidade de cada item (as caixas podem dar repetidos). Só acrescenta a coluna: os itens existentes ficam com 1.
    if not hasColumn('pvp_inventory', 'quantity') then
        MySQL.query.await('ALTER TABLE pvp_inventory ADD COLUMN quantity SMALLINT UNSIGNED NOT NULL DEFAULT 1')
        print('^2[pvp] base de dados: coluna de quantidade criada (pvp_inventory.quantity)^7')
    end
    if not hasColumn('pvp_players', 'avatar') then
        MySQL.query.await('ALTER TABLE pvp_players ADD COLUMN avatar VARCHAR(160) NULL')
    end
    -- Tempo de jogo em segundos (server/playtime.lua; lido pelo /playtime do bot do Discord). Só acrescenta a coluna.
    if not hasColumn('pvp_players', 'playtime') then
        MySQL.query.await('ALTER TABLE pvp_players ADD COLUMN playtime INT UNSIGNED NOT NULL DEFAULT 0')
        print('^2[pvp] base de dados: coluna de tempo de jogo criada (pvp_players.playtime)^7')
    end
    -- Skins incluídas no VIP não estão no inventário: a FK (equipada => comprada) impedia gravá-las e a escolha
    -- perdia-se. Sai só a regra (nenhum dado é apagado); o servidor já valida (Vip.CanUse) e Vip.Enforce tira, ao
    -- entrar, as que deixaram de poder ser usadas.
    if (MySQL.scalar.await([[SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS WHERE TABLE_SCHEMA = DATABASE()
        AND TABLE_NAME = 'pvp_equipped' AND CONSTRAINT_NAME = 'fk_pvp_equipped_owned']]) or 0) > 0 then
        MySQL.query.await('ALTER TABLE `pvp_equipped` DROP FOREIGN KEY `fk_pvp_equipped_owned`')
        print('^2[pvp] base de dados: skins do VIP já podem ficar equipadas (pvp_equipped sem a FK do inventário)^7')
    end
    -- Códigos promocionais (Config.Codes): a chave primária impede usar o mesmo código duas vezes, mesmo com cliques rápidos.
    -- Sem FK para pvp_players: na VPS (MariaDB 11.8) a collation por defeito difere da de pvp_players e a FK falhava (errno 150).
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_codes_used` (
  `identifier` VARCHAR(60) NOT NULL,
  `code` VARCHAR(32) NOT NULL,
  `used_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    -- Códigos criados na consola (pvpcodigo add): juntam-se a Config.Codes. Sem FK (MariaDB da VPS).
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_codes` (
  `code` VARCHAR(32) NOT NULL,
  `crate_id` VARCHAR(32) NOT NULL,
  `boxes` SMALLINT UNSIGNED NOT NULL,
  `free_keys` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  `ends` VARCHAR(19) NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    if not hasColumn('pvp_codes', 'items') then
        MySQL.query.await('ALTER TABLE pvp_codes ADD COLUMN items TEXT NULL') -- skins dadas pelo código (JSON: lista de ids)
    end
    -- Limite total de usos por código (pvpcodigo limite), para qualquer código, da config ou da consola.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_code_limits` (
  `code` VARCHAR(32) NOT NULL,
  `max_uses` INT UNSIGNED NOT NULL,
  PRIMARY KEY (`code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    -- Chaves grátis por caixa (dadas pelos códigos): abrir uma caixa dessas gasta uma chave antes de cobrar Coins.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_crate_keys` (
  `identifier` VARCHAR(60) NOT NULL,
  `crate_id` VARCHAR(32) NOT NULL,
  `amount` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (`identifier`, `crate_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    -- Compras Tebex (server/tebex.lua): as pendentes (conta cfx.re que ainda não entrou) ficam sem identifier.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_tebex_transactions` (
  `transaction_id` VARCHAR(64) NOT NULL,
  `identifier` VARCHAR(60) NULL,
  `fivem_id` VARCHAR(20) NULL,
  `package_id` VARCHAR(32) NULL,
  `coins` INT UNSIGNED NOT NULL,
  `price` DECIMAL(10, 2) NULL,
  `currency` CHAR(3) NULL,
  `status` ENUM('pending', 'completed', 'refunded', 'chargeback') NOT NULL DEFAULT 'pending',
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`transaction_id`),
  KEY `idx_player` (`identifier`, `created_at`),
  KEY `idx_fivem` (`fivem_id`, `status`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    if not hasColumn('pvp_tebex_transactions', 'fivem_id') then
        MySQL.query.await([[ALTER TABLE `pvp_tebex_transactions`
            MODIFY `identifier` VARCHAR(60) NULL,
            MODIFY `package_id` VARCHAR(32) NULL,
            MODIFY `status` ENUM('pending', 'completed', 'refunded', 'chargeback') NOT NULL DEFAULT 'pending',
            ADD COLUMN `fivem_id` VARCHAR(20) NULL AFTER `identifier`,
            ADD KEY `idx_fivem` (`fivem_id`, `status`)]])
        print('^2[pvp] base de dados: pvp_tebex_transactions pronta para a Tebex (pendentes e fivem_id)^7')
    end
    -- Ranking por modo → ranking geral. MMR = o do modo com mais partidas; vitórias/derrotas somadas.
    local key = Config.RankingKey
    if (MySQL.scalar.await('SELECT COUNT(*) FROM pvp_ranking WHERE mode <> ?', { key }) or 0) > 0 then
        MySQL.transaction.await({
            { query = [[INSERT IGNORE INTO pvp_ranking (identifier, season_id, mode, mmr, peak_mmr, wins, losses, win_streak, best_win_streak)
                SELECT r.identifier, r.season_id, ?,
                    (SELECT r2.mmr FROM pvp_ranking r2 WHERE r2.identifier = r.identifier AND r2.season_id = r.season_id AND r2.mode <> ?
                     ORDER BY r2.wins + r2.losses DESC, r2.mmr DESC LIMIT 1),
                    MAX(r.peak_mmr), SUM(r.wins), SUM(r.losses), 0, MAX(r.best_win_streak)
                FROM pvp_ranking r WHERE r.mode <> ? GROUP BY r.identifier, r.season_id]], values = { key, key, key } },
            { query = 'DELETE FROM pvp_ranking WHERE mode <> ?', values = { key } },
        })
        print('^2[pvp] base de dados: ranking por modo juntado no ranking geral^7')
    end
    -- Painel de administração (server/webadmin.lua): registo das ações da staff, amostras de 5 em 5 min e quem jogou em cada dia.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_admin_log` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `by_name` VARCHAR(64) NOT NULL,
  `action` VARCHAR(32) NOT NULL,
  `detail` VARCHAR(500) NULL,
  PRIMARY KEY (`id`),
  KEY `idx_at` (`at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_metrics` (
  `at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `players` SMALLINT UNSIGNED NOT NULL,
  `lobby` SMALLINT UNSIGNED NOT NULL,
  `queue` SMALLINT UNSIGNED NOT NULL,
  `in_match` SMALLINT UNSIGNED NOT NULL,
  `ruin` SMALLINT UNSIGNED NOT NULL,
  `matches` SMALLINT UNSIGNED NOT NULL,
  `lua_kb` INT UNSIGNED NOT NULL,
  PRIMARY KEY (`at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `pvp_daily_active` (
  `day` DATE NOT NULL,
  `identifier` VARCHAR(60) NOT NULL,
  PRIMARY KEY (`day`, `identifier`),
  KEY `idx_identifier` (`identifier`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
end

--- O nome já está em uso por outra conta? (comparação sem distinguir maiúsculas, como a chave única)
function DB.NicknameTaken(nickname)
    return (MySQL.scalar.await('SELECT COUNT(*) FROM pvp_players WHERE nickname = ?', { nickname }) or 0) > 0
end

--- Grava o nome escolhido, só se a conta ainda não tiver um. Devolve true se gravou.
function DB.SetNickname(identifier, nickname)
    local ok, affected = pcall(MySQL.update.await, 'UPDATE pvp_players SET nickname = ? WHERE identifier = ? AND nickname IS NULL',
        { nickname, identifier })
    return ok and affected == 1
end

--- Último avatar do Discord conhecido (URL do CDN do Discord, validada em PVP.AvatarUrl).
function DB.SetAvatar(identifier, url)
    MySQL.prepare.await('UPDATE pvp_players SET avatar = ? WHERE identifier = ?', { url, identifier })
end

--- Cria (se necessário) e carrega a conta PvP do jogador.
function DB.LoadPlayer(identifier, name)
    -- Sem "ON DUPLICATE KEY": esse INSERT gasta um valor do AUTO_INCREMENT em cada entrada e os IDs ficavam com buracos.
    if MySQL.scalar.await('SELECT pid FROM pvp_players WHERE identifier = ?', { identifier }) then
        MySQL.prepare.await('UPDATE pvp_players SET name = ?, last_seen = CURRENT_TIMESTAMP WHERE identifier = ?', { name, identifier })
    else
        -- Owners (cargo do Discord, server/whitelist.lua) ficam com o primeiro ID livre de 1 a 100; os outros vêm do AUTO_INCREMENT (101+).
        local ownerPid
        if Whitelist and Whitelist.IsOwner(identifier) then
            local used = {}
            for _, r in ipairs(MySQL.query.await('SELECT pid FROM pvp_players WHERE pid <= ?', { Whitelist.OwnerIds }) or {}) do used[tonumber(r.pid)] = true end
            for n = 1, Whitelist.OwnerIds do if not used[n] then ownerPid = n break end end
        end
        if ownerPid then
            MySQL.prepare.await('INSERT IGNORE INTO pvp_players (identifier, name, pid) VALUES (?, ?, ?)', { identifier, name, ownerPid })
        else
            MySQL.prepare.await('INSERT IGNORE INTO pvp_players (identifier, name) VALUES (?, ?)', { identifier, name })
        end
    end
    MySQL.prepare.await('INSERT IGNORE INTO pvp_stats (identifier) VALUES (?)', { identifier })
    MySQL.prepare.await(
        'INSERT IGNORE INTO pvp_ranking (identifier, season_id, mode, mmr, peak_mmr) VALUES (?, ?, ?, ?, ?)',
        { identifier, Config.Season, Config.RankingKey, Ranks.StartMMR, Ranks.StartMMR }
    )

    return MySQL.single.await([[
        SELECT p.pid, p.nickname, p.avatar, p.coins, r.mmr, r.peak_mmr, r.wins, r.losses, r.best_win_streak,
               s.kills, s.deaths, s.assists, s.matches_played
        FROM pvp_players p
        JOIN pvp_ranking r ON r.identifier = p.identifier AND r.season_id = ? AND r.mode = ?
        JOIN pvp_stats s ON s.identifier = p.identifier
        WHERE p.identifier = ?
    ]], { Config.Season, Config.RankingKey, identifier })
end

--- Regista o início de uma partida e devolve o id (pvp_matches.id).
function DB.CreateMatch(match)
    return MySQL.insert.await('INSERT INTO pvp_matches (season_id, mode, competitive, map) VALUES (?, ?, ?, ?)',
        { Config.Season, match.format or match.mode, 1, match.map })
end

--- Partida terminada por um admin: fica registada como cancelada, sem vencedor nem estatísticas.
function DB.CancelMatch(matchId)
    if matchId then MySQL.update("UPDATE pvp_matches SET status = 'cancelled', ended_at = NOW() WHERE id = ?", { matchId }) end
end

--- Grava o resultado numa única transação: partida, participação, estatísticas, ranking e penalizações.
--- players: [src] = { identifier, side, kills, deaths, assists, headshots, left, won, mvp, mmrBefore, mmrAfter }
function DB.SaveMatch(matchId, match, score, winner, players)
    local queries = {
        {
            query = "UPDATE pvp_matches SET status = 'finished', score_attackers = ?, score_defenders = ?, winner = ?, ended_at = NOW() WHERE id = ?",
            values = { score.attackers, score.defenders, winner, matchId },
        },
    }
    local function add(query, values) queries[#queries + 1] = { query = query, values = values } end

    -- A mesma conta ligada duas vezes (ex.: testes com dois clients) conta uma só vez; senão a transação falha inteira.
    local saved = {}
    for _, pl in pairs(players) do
        if pl.identifier and not saved[pl.identifier] then
            saved[pl.identifier] = true
            local win, loss = pl.won and 1 or 0, pl.won and 0 or 1
            add('INSERT INTO pvp_match_players (match_id, identifier, team, kills, deaths, assists, mvp, abandoned, mmr_before, mmr_after) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
                { matchId, pl.identifier, pl.side, pl.kills, pl.deaths, pl.assists, pl.mvp and 1 or 0, pl.left and 1 or 0, pl.mmrBefore, pl.mmrAfter })
            add([[UPDATE pvp_stats SET kills = kills + ?, deaths = deaths + ?, assists = assists + ?, headshots = headshots + ?,
                  matches_played = matches_played + 1, wins = wins + ?, losses = losses + ?, mvps = mvps + ? WHERE identifier = ?]],
                { pl.kills, pl.deaths, pl.assists, pl.headshots, win, loss, pl.mvp and 1 or 0, pl.identifier })

            -- As atribuições correm da esquerda para a direita: best_win_streak já vê o win_streak novo.
            add([[INSERT INTO pvp_ranking (identifier, season_id, mode, mmr, peak_mmr, wins, losses, win_streak, best_win_streak)
                  VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                  ON DUPLICATE KEY UPDATE mmr = VALUES(mmr), peak_mmr = GREATEST(peak_mmr, VALUES(mmr)),
                    wins = wins + VALUES(wins), losses = losses + VALUES(losses),
                    win_streak = IF(VALUES(wins) > 0, win_streak + 1, 0),
                    best_win_streak = GREATEST(best_win_streak, win_streak)]],
                { pl.identifier, Config.Season, Config.RankingKey, pl.mmrAfter, math.max(pl.mmrBefore, pl.mmrAfter), win, loss, win, win })

            if pl.left then
                add("INSERT INTO pvp_penalties (identifier, type, reason, mmr_delta, match_id) VALUES (?, 'abandon', ?, ?, ?)",
                    { pl.identifier, 'Abandonou a partida', pl.mmrAfter - pl.mmrBefore, matchId })
            end
        end
    end

    local ok = matchId and MySQL.transaction.await(queries)
    if not ok then print(('^1[pvp] falha ao gravar o resultado da partida %s^7'):format(tostring(matchId))) end
    return ok
end

--- Classificação geral da temporada: só quem já jogou partidas competitivas.
function DB.GetLeaderboard(limit)
    return MySQL.query.await([[
        SELECT r.identifier, COALESCE(p.nickname, CONCAT('Jogador #', p.pid)) AS name, p.avatar, r.mmr, r.wins, r.losses
        FROM pvp_ranking r
        JOIN pvp_players p ON p.identifier = r.identifier
        WHERE r.season_id = ? AND r.mode = ? AND r.wins + r.losses > 0
        ORDER BY r.mmr DESC, r.wins DESC
        LIMIT ?
    ]], { Config.Season, Config.RankingKey, limit }) or {}
end


--- Linha e posição de um jogador na classificação geral (nil se ainda não jogou).
function DB.GetLeaderboardEntry(identifier)
    local key = Config.RankingKey
    local row = MySQL.single.await(
        'SELECT mmr, wins, losses FROM pvp_ranking WHERE identifier = ? AND season_id = ? AND mode = ? AND wins + losses > 0',
        { identifier, Config.Season, key })
    if not row then return nil end
    row.position = MySQL.scalar.await(
        'SELECT COUNT(*) + 1 FROM pvp_ranking WHERE season_id = ? AND mode = ? AND wins + losses > 0 AND mmr > ?',
        { Config.Season, key, row.mmr })
    return row
end

--- Itens que o jogador possui: { [item_id] = timestamp unix da aquisição }.
function DB.GetInventory(identifier)
    local owned = {}
    for _, row in ipairs(MySQL.query.await('SELECT item_id, UNIX_TIMESTAMP(acquired_at) AS t FROM pvp_inventory WHERE identifier = ?', { identifier }) or {}) do
        owned[row.item_id] = math.tointeger(row.t) or 0
    end
    return Clothing.Unisex(owned) -- roupa: ter uma peça dá também a do outro sexo
end

--- VIPs do jogador: { [tier] = fim (unix) }, só os que ainda não acabaram.
function DB.GetVip(identifier)
    local vip = {}
    for _, row in ipairs(MySQL.query.await('SELECT tier, UNIX_TIMESTAMP(expires_at) AS t FROM pvp_vip WHERE identifier = ? AND expires_at > NOW()', { identifier }) or {}) do
        vip[row.tier] = math.tointeger(row.t)
    end
    return vip
end

--- Compra/prolonga um VIP: cobra as Coins e grava o novo fim, tudo na mesma transação.
function DB.BuyVip(identifier, tier, expiresAt, price, balanceAfter)
    return MySQL.transaction.await({
        { query = 'UPDATE pvp_players SET coins = coins - ? WHERE identifier = ?', values = { price, identifier } },
        { query = "INSERT INTO pvp_coin_log (identifier, delta, balance_after, reason, reference) VALUES (?, ?, ?, 'shop', ?)",
            values = { identifier, -price, balanceAfter, 'vip:' .. tier } },
        { query = 'INSERT INTO pvp_vip (identifier, tier, expires_at) VALUES (?, ?, FROM_UNIXTIME(?)) ON DUPLICATE KEY UPDATE expires_at = VALUES(expires_at)',
            values = { identifier, tier, expiresAt } },
    })
end

--- Admin (/pvp_givevip): grava o fim de um VIP; expiresAt nil apaga-o.
function DB.SetVip(identifier, tier, expiresAt)
    if not expiresAt then
        return MySQL.prepare.await('DELETE FROM pvp_vip WHERE identifier = ? AND tier = ?', { identifier, tier }) ~= nil
    end
    return MySQL.prepare.await('INSERT INTO pvp_vip (identifier, tier, expires_at) VALUES (?, ?, FROM_UNIXTIME(?)) ON DUPLICATE KEY UPDATE expires_at = VALUES(expires_at)',
        { identifier, tier, expiresAt }) ~= nil
end

--- Itens que o jogador tem repetidos: { [item_id] = quantidade } (só os que tem mais de uma vez).
function DB.GetCounts(identifier)
    local counts = {}
    for _, row in ipairs(MySQL.query.await('SELECT item_id, quantity FROM pvp_inventory WHERE identifier = ? AND quantity > 1', { identifier }) or {}) do
        counts[row.item_id] = math.tointeger(row.quantity)
    end
    return counts
end

--- Skins equipadas: { [weaponId] = item_id } (só itens que ainda existem no catálogo). Slot na BD: 'weapon:<weaponId>'.
function DB.GetEquipped(identifier)
    local equipped = {}
    for _, row in ipairs(MySQL.query.await("SELECT slot, item_id FROM pvp_equipped WHERE identifier = ? AND slot LIKE 'weapon:%'", { identifier }) or {}) do
        if Shop.ById[row.item_id] then equipped[row.slot:sub(8)] = row.item_id end
    end
    return equipped
end

--- Equipa (itemId) ou remove (nil) a pintura de uma arma. Quem chama valida a posse (comprada ou coberta pelo VIP).
function DB.SetEquipped(identifier, weaponId, itemId)
    local slot = 'weapon:' .. weaponId
    if itemId then
        return MySQL.prepare.await('INSERT INTO pvp_equipped (identifier, slot, item_id) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE item_id = VALUES(item_id)',
            { identifier, slot, itemId }) ~= nil
    end
    return MySQL.prepare.await('DELETE FROM pvp_equipped WHERE identifier = ? AND slot = ?', { identifier, slot }) ~= nil
end

--- Compra atómica: itens no inventário + desconto das Coins + registo. A chave primária do inventário
--- impede comprar o mesmo item duas vezes e coins UNSIGNED impede saldo negativo (a transação falha inteira).
function DB.Purchase(identifier, itemIds, price, balanceAfter, reference)
    local queries = {}
    for _, id in ipairs(itemIds) do
        queries[#queries + 1] = { query = "INSERT INTO pvp_inventory (identifier, item_id, source) VALUES (?, ?, 'shop')", values = { identifier, id } }
    end
    queries[#queries + 1] = { query = 'UPDATE pvp_players SET coins = coins - ? WHERE identifier = ?', values = { price, identifier } }
    queries[#queries + 1] = { query = "INSERT INTO pvp_coin_log (identifier, delta, balance_after, reason, reference) VALUES (?, ?, ?, 'shop', ?)",
        values = { identifier, -price, balanceAfter, reference } }
    return MySQL.transaction.await(queries)
end

--- Abre uma caixa: tira a caixa do inventário, dá a recompensa e cobra a chave, tudo na mesma transação.
--- keyCrate = id da caixa: gasta uma chave grátis (pvp_crate_keys) em vez de cobrar (price deve vir a 0).
function DB.OpenBox(identifier, boxId, rewardId, price, balanceAfter, reference, keyCrate)
    local queries = {
        { query = 'DELETE FROM pvp_inventory WHERE identifier = ? AND item_id = ?', values = { identifier, boxId } },
        -- Repetido: soma 1 à quantidade (as caixas podem dar o que o jogador já tem).
        { query = "INSERT INTO pvp_inventory (identifier, item_id, source) VALUES (?, ?, 'reward') ON DUPLICATE KEY UPDATE quantity = quantity + 1", values = { identifier, rewardId } },
    }
    if keyCrate then
        -- amount é UNSIGNED: sem chaves, o UPDATE falha e a transação inteira também.
        queries[#queries + 1] = { query = 'UPDATE pvp_crate_keys SET amount = amount - 1 WHERE identifier = ? AND crate_id = ?', values = { identifier, keyCrate } }
    end
    if price > 0 then
        queries[#queries + 1] = { query = 'UPDATE pvp_players SET coins = coins - ? WHERE identifier = ?', values = { price, identifier } }
        queries[#queries + 1] = { query = "INSERT INTO pvp_coin_log (identifier, delta, balance_after, reason, reference) VALUES (?, ?, ?, 'shop', ?)",
            values = { identifier, -price, balanceAfter, reference } }
    end
    return MySQL.transaction.await(queries)
end

--- Chaves grátis do jogador: { [caixa] = n } (só as que tem).
function DB.CrateKeys(identifier)
    local keys = {}
    for _, row in ipairs(MySQL.query.await('SELECT crate_id, amount FROM pvp_crate_keys WHERE identifier = ? AND amount > 0', { identifier }) or {}) do
        keys[row.crate_id] = math.tointeger(row.amount)
    end
    return keys
end

--- Usa um código: regista-o, dá as caixas e as chaves grátis, tudo na mesma transação. Se o jogador já o usou,
--- a chave primária de pvp_codes_used faz falhar a transação inteira (não dá nada). Devolve true se gravou.
function DB.RedeemCode(identifier, code, boxIds, crateId, keys, itemIds)
    local queries = { { query = 'INSERT INTO pvp_codes_used (identifier, code) VALUES (?, ?)', values = { identifier, code } } }
    for _, id in ipairs(boxIds) do
        queries[#queries + 1] = { query = "INSERT INTO pvp_inventory (identifier, item_id, source) VALUES (?, ?, 'reward')", values = { identifier, id } }
    end
    -- Skins: INSERT IGNORE (quem já a tem fica como está; não falha o resto).
    for _, id in ipairs(itemIds or {}) do
        queries[#queries + 1] = { query = "INSERT IGNORE INTO pvp_inventory (identifier, item_id, source) VALUES (?, ?, 'reward')", values = { identifier, id } }
    end
    if keys > 0 then
        queries[#queries + 1] = { query = 'INSERT INTO pvp_crate_keys (identifier, crate_id, amount) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE amount = amount + VALUES(amount)',
            values = { identifier, crateId, keys } }
    end
    return MySQL.transaction.await(queries)
end

--- Soma (ou subtrai) Coins com registo. Devolve o novo saldo ou nil em erro.
function DB.AddCoins(identifier, delta, reason, reference)
    local ok = MySQL.transaction.await({
        { query = 'UPDATE pvp_players SET coins = coins + ? WHERE identifier = ?', values = { delta, identifier } },
        { query = 'INSERT INTO pvp_coin_log (identifier, delta, balance_after, reason, reference) SELECT identifier, ?, coins, ?, ? FROM pvp_players WHERE identifier = ?',
          values = { delta, reason, reference, identifier } },
    })
    return ok and MySQL.scalar.await('SELECT coins FROM pvp_players WHERE identifier = ?', { identifier }) or nil
end

--- Loadout do jogador: xp = { [weaponId] = xp }, attachments = { [weaponId] = { [slot] = attachmentId } }
--- (só armas e acessórios que ainda existem em shared/loadout.lua).
function DB.GetLoadout(identifier)
    local xp, attachments, stats = {}, {}, {}
    for _, row in ipairs(MySQL.query.await('SELECT weapon_id, xp, kills, headshots, hits FROM pvp_weapon_xp WHERE identifier = ?', { identifier }) or {}) do
        if Weapons.ById[row.weapon_id] then
            xp[row.weapon_id] = row.xp
            stats[row.weapon_id] = { kills = row.kills, headshots = row.headshots, hits = row.hits }
        end
    end
    for _, row in ipairs(MySQL.query.await('SELECT weapon_id, slot, attachment_id FROM pvp_weapon_attachments WHERE identifier = ?', { identifier }) or {}) do
        local a = Loadout.ById[row.weapon_id] and Loadout.ById[row.weapon_id][row.attachment_id]
        if a and a.slot == row.slot then
            attachments[row.weapon_id] = attachments[row.weapon_id] or {}
            attachments[row.weapon_id][row.slot] = row.attachment_id
        end
    end
    return xp, attachments, stats
end

--- Soma estatísticas de uma arma no fim da partida (kills, headshots, acertos validados pelo servidor).
function DB.AddWeaponStats(identifier, weaponId, s)
    MySQL.prepare([[INSERT INTO pvp_weapon_xp (identifier, weapon_id, xp, kills, headshots, hits) VALUES (?, ?, 0, ?, ?, ?)
        ON DUPLICATE KEY UPDATE kills = kills + VALUES(kills), headshots = headshots + VALUES(headshots), hits = hits + VALUES(hits)]],
        { identifier, weaponId, s.kills, s.headshots, s.hits })
end

--- Dá itens ao jogador (os que já tem são ignorados). Devolve true se gravou.
function DB.GiveItems(identifier, itemIds, source)
    local queries = {}
    for _, id in ipairs(itemIds) do
        queries[#queries + 1] = { query = 'INSERT IGNORE INTO pvp_inventory (identifier, item_id, source) VALUES (?, ?, ?)', values = { identifier, id, source } }
    end
    return #queries > 0 and MySQL.transaction.await(queries)
end

--- Dá um item que pode repetir (drops): se já o tem, soma 1 à quantidade. Devolve a quantidade nova ou nil em erro.
function DB.GiveStackable(identifier, itemId, source)
    local ok = MySQL.prepare.await('INSERT INTO pvp_inventory (identifier, item_id, source) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE quantity = quantity + 1',
        { identifier, itemId, source })
    if not ok then return end
    return math.tointeger(MySQL.scalar.await('SELECT quantity FROM pvp_inventory WHERE identifier = ? AND item_id = ?', { identifier, itemId })) or 1
end

--- Define o XP total de uma arma (comando de admin).
function DB.SetWeaponXp(identifier, weaponId, xp)
    return MySQL.prepare.await('INSERT INTO pvp_weapon_xp (identifier, weapon_id, xp) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE xp = VALUES(xp)',
        { identifier, weaponId, xp }) ~= nil
end

--- Soma XP a uma arma (sem esperar pela resposta: corre a cada kill).
function DB.AddWeaponXp(identifier, weaponId, amount)
    MySQL.prepare('INSERT INTO pvp_weapon_xp (identifier, weapon_id, xp) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE xp = xp + VALUES(xp)',
        { identifier, weaponId, amount })
end

--- Equipa (attachmentId) ou tira (nil) o acessório de um slot.
function DB.SetAttachment(identifier, weaponId, slot, attachmentId)
    if attachmentId then
        return MySQL.prepare.await([[INSERT INTO pvp_weapon_attachments (identifier, weapon_id, slot, attachment_id) VALUES (?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE attachment_id = VALUES(attachment_id)]], { identifier, weaponId, slot, attachmentId }) ~= nil
    end
    return MySQL.prepare.await('DELETE FROM pvp_weapon_attachments WHERE identifier = ? AND weapon_id = ? AND slot = ?',
        { identifier, weaponId, slot }) ~= nil
end

--- Definições guardadas (tabela JSON) ou nil.
function DB.GetSettings(identifier)
    local raw = MySQL.scalar.await('SELECT settings FROM pvp_settings WHERE identifier = ?', { identifier })
    local ok, data = pcall(json.decode, raw or '')
    return ok and type(data) == 'table' and data or nil
end

function DB.SaveSettings(identifier, settings)
    MySQL.prepare.await('INSERT INTO pvp_settings (identifier, settings) VALUES (?, ?) ON DUPLICATE KEY UPDATE settings = VALUES(settings)',
        { identifier, json.encode(settings) })
end

--- Skin guardada pelo esx_skin (users.skin). Fonte de verdade para os PEDs do lobby.
function DB.GetSkin(identifier)
    local raw = MySQL.scalar.await('SELECT skin FROM users WHERE identifier = ?', { identifier })
    if type(raw) ~= 'string' then return nil end
    local ok, skin = pcall(json.decode, raw)
    return ok and type(skin) == 'table' and skin or nil
end
