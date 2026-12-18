-- PVP — estrutura completa da base de dados (MySQL 8 / MariaDB 10.5+).
-- Importar uma vez na base de dados do ESX. Todas as tabelas usam o identifier do ESX (users.identifier).
-- A etapa 1 usa pvp_players, pvp_stats e pvp_ranking; as restantes ficam prontas para as próximas etapas.

CREATE TABLE IF NOT EXISTS `pvp_seasons` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `name` VARCHAR(64) NOT NULL,
  `starts_at` DATETIME NOT NULL,
  `ends_at` DATETIME NULL,
  `active` TINYINT(1) NOT NULL DEFAULT 0,
  PRIMARY KEY (`id`),
  KEY `idx_active` (`active`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

INSERT IGNORE INTO `pvp_seasons` (`id`, `name`, `starts_at`, `active`) VALUES (1, 'Temporada 1', NOW(), 1);

-- Conta PvP do jogador + Coins (só alteradas pelo servidor).
-- pid = ID permanente pela ordem de chegada; nickname = nome escolhido na primeira entrada (name = nome do FiveM).
-- Bases de dados antigas recebem estas colunas automaticamente no arranque (DB.Migrate).
CREATE TABLE IF NOT EXISTS `pvp_players` (
  `identifier` VARCHAR(60) NOT NULL,
  `pid` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `name` VARCHAR(64) NOT NULL,
  `nickname` VARCHAR(16) NULL,
  `coins` INT UNSIGNED NOT NULL DEFAULT 0,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `last_seen` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`),
  UNIQUE KEY `uk_pvp_players_pid` (`pid`),
  UNIQUE KEY `uk_pvp_players_nickname` (`nickname`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Estatísticas globais (todas as partidas, competitivas ou não).
CREATE TABLE IF NOT EXISTS `pvp_stats` (
  `identifier` VARCHAR(60) NOT NULL,
  `kills` INT UNSIGNED NOT NULL DEFAULT 0,
  `deaths` INT UNSIGNED NOT NULL DEFAULT 0,
  `assists` INT UNSIGNED NOT NULL DEFAULT 0,
  `headshots` INT UNSIGNED NOT NULL DEFAULT 0,
  `matches_played` INT UNSIGNED NOT NULL DEFAULT 0,
  `wins` INT UNSIGNED NOT NULL DEFAULT 0,
  `losses` INT UNSIGNED NOT NULL DEFAULT 0,
  `mvps` INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (`identifier`),
  CONSTRAINT `fk_pvp_stats_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Ranking competitivo individual, por temporada e por modo.
CREATE TABLE IF NOT EXISTS `pvp_ranking` (
  `identifier` VARCHAR(60) NOT NULL,
  `season_id` INT UNSIGNED NOT NULL,
  `mode` VARCHAR(16) NOT NULL,
  `mmr` INT NOT NULL,
  `peak_mmr` INT NOT NULL,
  `wins` INT UNSIGNED NOT NULL DEFAULT 0,
  `losses` INT UNSIGNED NOT NULL DEFAULT 0,
  `win_streak` INT UNSIGNED NOT NULL DEFAULT 0,
  `best_win_streak` INT UNSIGNED NOT NULL DEFAULT 0,
  `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `season_id`, `mode`),
  KEY `idx_leaderboard` (`season_id`, `mode`, `mmr`),
  CONSTRAINT `fk_pvp_ranking_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE,
  CONSTRAINT `fk_pvp_ranking_season` FOREIGN KEY (`season_id`) REFERENCES `pvp_seasons` (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Snapshot final de cada temporada (histórico de temporadas / recompensas).
CREATE TABLE IF NOT EXISTS `pvp_season_history` (
  `identifier` VARCHAR(60) NOT NULL,
  `season_id` INT UNSIGNED NOT NULL,
  `mode` VARCHAR(16) NOT NULL,
  `final_mmr` INT NOT NULL,
  `peak_mmr` INT NOT NULL,
  `final_rank` VARCHAR(16) NOT NULL,
  `wins` INT UNSIGNED NOT NULL DEFAULT 0,
  `losses` INT UNSIGNED NOT NULL DEFAULT 0,
  `rewarded` TINYINT(1) NOT NULL DEFAULT 0,
  PRIMARY KEY (`identifier`, `season_id`, `mode`),
  CONSTRAINT `fk_pvp_season_history_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE,
  CONSTRAINT `fk_pvp_season_history_season` FOREIGN KEY (`season_id`) REFERENCES `pvp_seasons` (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Partidas.
CREATE TABLE IF NOT EXISTS `pvp_matches` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `season_id` INT UNSIGNED NOT NULL,
  `mode` VARCHAR(16) NOT NULL,
  `competitive` TINYINT(1) NOT NULL DEFAULT 1,
  `map` VARCHAR(32) NOT NULL,
  `status` ENUM('ongoing', 'finished', 'cancelled') NOT NULL DEFAULT 'ongoing',
  `score_attackers` TINYINT UNSIGNED NOT NULL DEFAULT 0,
  `score_defenders` TINYINT UNSIGNED NOT NULL DEFAULT 0,
  `winner` ENUM('attackers', 'defenders') NULL,
  `started_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `ended_at` TIMESTAMP NULL,
  PRIMARY KEY (`id`),
  KEY `idx_status` (`status`),
  KEY `idx_season_mode` (`season_id`, `mode`, `started_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Participação de cada jogador numa partida (histórico de partidas + auditoria de MMR).
CREATE TABLE IF NOT EXISTS `pvp_match_players` (
  `match_id` BIGINT UNSIGNED NOT NULL,
  `identifier` VARCHAR(60) NOT NULL,
  `team` ENUM('attackers', 'defenders') NOT NULL,
  `kills` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  `deaths` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  `assists` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  `damage` INT UNSIGNED NOT NULL DEFAULT 0,
  `mvp` TINYINT(1) NOT NULL DEFAULT 0,
  `abandoned` TINYINT(1) NOT NULL DEFAULT 0,
  `mmr_before` INT NULL,
  `mmr_after` INT NULL,
  PRIMARY KEY (`match_id`, `identifier`),
  KEY `idx_player_history` (`identifier`, `match_id`),
  CONSTRAINT `fk_pvp_match_players_match` FOREIGN KEY (`match_id`) REFERENCES `pvp_matches` (`id`) ON DELETE CASCADE,
  CONSTRAINT `fk_pvp_match_players_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Penalizações competitivas (abandono, AFK, batota, manual).
CREATE TABLE IF NOT EXISTS `pvp_penalties` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `identifier` VARCHAR(60) NOT NULL,
  `type` ENUM('abandon', 'afk', 'cheat', 'manual') NOT NULL,
  `reason` VARCHAR(255) NULL,
  `mmr_delta` INT NOT NULL DEFAULT 0,
  `match_id` BIGINT UNSIGNED NULL,
  `expires_at` DATETIME NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_player_active` (`identifier`, `expires_at`),
  CONSTRAINT `fk_pvp_penalties_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Inventário cosmético (skins de armas, skins de personagem, roupas, etc.). item_id referencia o catálogo da loja.
CREATE TABLE IF NOT EXISTS `pvp_inventory` (
  `identifier` VARCHAR(60) NOT NULL,
  `item_id` VARCHAR(64) NOT NULL,
  `source` ENUM('shop', 'tebex', 'reward', 'admin') NOT NULL,
  `quantity` SMALLINT UNSIGNED NOT NULL DEFAULT 1, -- repetidos (caixas)
  `acquired_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `item_id`),
  CONSTRAINT `fk_pvp_inventory_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Cosméticos equipados. slot ex.: 'weapon:WEAPON_PISTOL50', 'character'.
CREATE TABLE IF NOT EXISTS `pvp_equipped` (
  `identifier` VARCHAR(60) NOT NULL,
  `slot` VARCHAR(48) NOT NULL,
  `item_id` VARCHAR(64) NOT NULL,
  PRIMARY KEY (`identifier`, `slot`),
  CONSTRAINT `fk_pvp_equipped_owned` FOREIGN KEY (`identifier`, `item_id`) REFERENCES `pvp_inventory` (`identifier`, `item_id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Aparência do personagem (JSON: modelo, cara, cabelo, componentes, props).
CREATE TABLE IF NOT EXISTS `pvp_appearance` (
  `identifier` VARCHAR(60) NOT NULL,
  `appearance` LONGTEXT NOT NULL,
  `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`),
  CONSTRAINT `fk_pvp_appearance_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Definições do jogador (JSON: { "hitmarker": true, "kill_sound": true, "kill_sound_type": "..." }).
-- JSON permite adicionar novas definições sem migrações.
CREATE TABLE IF NOT EXISTS `pvp_settings` (
  `identifier` VARCHAR(60) NOT NULL,
  `settings` LONGTEXT NOT NULL,
  `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`),
  CONSTRAINT `fk_pvp_settings_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Compras Tebex (server/tebex.lua). transaction_id único impede crédito duplicado do mesmo pagamento.
-- pending = a conta cfx.re (fivem_id) ainda não entrou no servidor; é creditada quando entrar.
CREATE TABLE IF NOT EXISTS `pvp_tebex_transactions` (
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
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Livro de movimentos de Coins (compras Tebex, compras na loja, reembolsos, admin).
CREATE TABLE IF NOT EXISTS `pvp_coin_log` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `identifier` VARCHAR(60) NOT NULL,
  `delta` INT NOT NULL,
  `balance_after` INT UNSIGNED NOT NULL,
  `reason` ENUM('tebex', 'shop', 'refund', 'admin', 'reward') NOT NULL,
  `reference` VARCHAR(64) NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_player` (`identifier`, `created_at`),
  CONSTRAINT `fk_pvp_coin_log_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Loadout: XP de cada arma (nível calculado em shared/loadout.lua) e acessórios equipados por slot.
CREATE TABLE IF NOT EXISTS `pvp_weapon_xp` (
  `identifier` VARCHAR(60) NOT NULL,
  `weapon_id` VARCHAR(32) NOT NULL,
  `xp` INT UNSIGNED NOT NULL DEFAULT 0,
  `kills` INT UNSIGNED NOT NULL DEFAULT 0,
  `headshots` INT UNSIGNED NOT NULL DEFAULT 0,
  `hits` INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (`identifier`, `weapon_id`),
  CONSTRAINT `fk_pvp_weapon_xp_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `pvp_weapon_attachments` (
  `identifier` VARCHAR(60) NOT NULL,
  `weapon_id` VARCHAR(32) NOT NULL,
  `slot` VARCHAR(16) NOT NULL,
  `attachment_id` VARCHAR(32) NOT NULL,
  PRIMARY KEY (`identifier`, `weapon_id`, `slot`),
  CONSTRAINT `fk_pvp_weapon_att_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Desafios, passe de batalha e amigos (também criadas no arranque por DB.Migrate).
CREATE TABLE IF NOT EXISTS `pvp_challenge_progress` (
  `identifier` VARCHAR(60) NOT NULL,
  `period` VARCHAR(16) NOT NULL,
  `challenge_id` VARCHAR(32) NOT NULL,
  `progress` INT UNSIGNED NOT NULL DEFAULT 0,
  `completed` TINYINT(1) NOT NULL DEFAULT 0,
  PRIMARY KEY (`identifier`, `period`, `challenge_id`),
  CONSTRAINT `fk_pvp_challenge_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `pvp_battlepass` (
  `identifier` VARCHAR(60) NOT NULL,
  `season_id` INT UNSIGNED NOT NULL,
  `xp` INT UNSIGNED NOT NULL DEFAULT 0,
  `premium` TINYINT(1) NOT NULL DEFAULT 0,
  PRIMARY KEY (`identifier`, `season_id`),
  CONSTRAINT `fk_pvp_battlepass_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `pvp_battlepass_claims` (
  `identifier` VARCHAR(60) NOT NULL,
  `season_id` INT UNSIGNED NOT NULL,
  `level` SMALLINT UNSIGNED NOT NULL,
  `track` ENUM('free', 'premium') NOT NULL,
  `claimed_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `season_id`, `level`, `track`),
  CONSTRAINT `fk_pvp_battlepass_claims_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `pvp_friends` (
  `identifier` VARCHAR(60) NOT NULL,
  `friend_identifier` VARCHAR(60) NOT NULL,
  `status` ENUM('pending', 'accepted') NOT NULL DEFAULT 'pending',
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `friend_identifier`),
  KEY `idx_friend` (`friend_identifier`),
  CONSTRAINT `fk_pvp_friends_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE,
  CONSTRAINT `fk_pvp_friends_friend` FOREIGN KEY (`friend_identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `pvp_blocks` (
  `identifier` VARCHAR(60) NOT NULL,
  `blocked_identifier` VARCHAR(60) NOT NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `blocked_identifier`),
  KEY `idx_blocked` (`blocked_identifier`),
  CONSTRAINT `fk_pvp_blocks_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE,
  CONSTRAINT `fk_pvp_blocks_blocked` FOREIGN KEY (`blocked_identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- VIPs da Loja (subscrições em Coins): uma linha por jogador e nível, com a data de fim.
CREATE TABLE IF NOT EXISTS `pvp_vip` (
  `identifier` VARCHAR(60) NOT NULL,
  `tier` VARCHAR(16) NOT NULL,
  `expires_at` TIMESTAMP NOT NULL,
  `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`identifier`, `tier`),
  CONSTRAINT `fk_pvp_vip_player` FOREIGN KEY (`identifier`) REFERENCES `pvp_players` (`identifier`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
