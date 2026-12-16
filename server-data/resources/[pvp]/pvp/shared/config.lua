Config = {}

-- Temporada competitiva ativa (pvp_seasons.id). Lida da base de dados no arranque (server/seasons.lua).
Config.Season = 1

-- Temporadas: duração, reset parcial do MMR e Coins no fim por rank final (só quem jogou na temporada).
Config.Seasons = {
    Days = 60,
    Keep = 0.5, -- MMR novo = início + 50% da distância ao início
    Rewards = { bronze = 100, silver = 200, gold = 350, platinum = 500, diamond = 750, emerald = 1000, master = 1500 },
}

-- Ranking geral: todas as partidas competitivas (1v1, 2v2, 5v5) mexem no mesmo MMR.
-- É o valor gravado em pvp_ranking.mode (as linhas antigas por modo são juntadas nesta ao arrancar).
Config.RankingKey = 'geral'

-- Nome escolhido na primeira entrada (único; só letras, números e _).
Config.Names = { Min = 3, Max = 16 }

-- Modos de jogo. Adicionar um modo novo = adicionar uma entrada aqui.
-- maps = lista de mapas do modo (ids de shared/maps.lua); precisa de pelo menos Config.Veto.MapsOffered mapas.
Config.Modes = {
    {
        id = '1v1',
        label = '1v1',
        teamSize = 1,
        description = 'Duelo direto. Sem equipa, sem desculpas — só a tua mira.',
        maps = { 'stab', 'monte_stab', 'cacadores' },
    },
    {
        id = '2v2',
        label = '2v2',
        teamSize = 2,
        description = 'Dupla contra dupla. Comunicação e trocas rápidas decidem cada ronda.',
        maps = { 'stab', 'monte_stab', 'cacadores' },
    },
    {
        id = '5v5',
        label = '5v5',
        teamSize = 5,
        description = 'Atacantes contra defensores, escolha e banimento de mapas, primeira equipa a 10 rondas vence.',
        maps = { 'stab', 'monte_stab', 'cacadores' },
    },
}

Config.Matchmaking = {
    Tick = 2000,           -- ms entre tentativas de formar partidas
    StartCooldown = 3000,  -- ms entre pedidos de procura do mesmo líder
    -- Competitivo: diferença máxima de MMR aceite; alarga com o tempo de espera do grupo mais antigo.
    BaseMmrRange = 150,
    MmrRangeGrowth = 50,   -- por cada 10 s de espera
    MaxMmrRange = 1000,
    GoodBalance = 50,      -- diferença de MMR médio entre equipas considerada equilibrada (para a procura)
    MaxCandidates = 10,    -- grupos avaliados por tentativa (os mais antigos primeiro)
}

Config.Veto = {
    MapsOffered = 3,
    DrawTime = 5,          -- segundos a mostrar o sorteio da equipa que bane primeiro
    BanTime = 30,          -- segundos por banimento; ao expirar é banido um mapa aleatório
    ResultTime = 5,        -- segundos a mostrar o mapa escolhido
}

-- Economia da partida (dinheiro só existe dentro da partida e só o servidor o altera). Preços: shared/weapons.lua.
Config.Economy = {
    Start = 800,                -- dinheiro na 1.ª ronda e na 1.ª ronda depois da troca de lados
    Max = 9000,
    Kill = 200,                 -- por abate validado
    Win = 3500,                 -- por ronda ganha (cada jogador da equipa)
    Loss = { 2700, 2900, 3100 }, -- por ronda perdida: 1.ª, 2.ª, 3.ª derrota seguida ou mais
}

-- Gameplay (armas: shared/weapons.lua).
Config.Game = {
    BucketOffset = 1000000, -- cada partida corre no routing bucket BucketOffset + id (longe dos do lobby, que crescem com os ids dos jogadores)
    RoundsToWin = 5,       -- TESTES: voltar a 5 quando o servidor abrir
    -- Prolongamento: em (RoundsToWin-1) a (RoundsToWin-1) ganha quem tiver 2 rondas de vantagem. Money = dinheiro mínimo
    -- em cada ronda de prolongamento; ao fim de MaxRounds rondas de prolongamento, a ronda seguinte decide (morte súbita).
    Overtime = { Money = 5000, MaxRounds = 6 },
    BuyTime = 10,          -- segundos da fase de compra (tecla B, jogadores parados)
    BuyKey = 'B',

    RoundTime = 180,       -- segundos por ronda; no fim ganha quem tiver mais vivos (empate = defensores)
    RoundEndTime = 6,      -- segundos a mostrar o vencedor da ronda
    SpawnSpread = 2.5,     -- metros entre jogadores da mesma equipa no spawn
    ZoneDamage = 10,       -- vida perdida por segundo fora da zona
    SpawnArmour = 100,     -- colete já vestido (grátis) no início de cada ronda; quem mata sem colete no inventário ganha um
    MaxKillDistance = 350.0, -- anti-batota: distância máxima aceite entre quem mata e quem morre
    -- Validação de tiros (weaponDamageEvent): dano com arma não entregue, fora da ronda ou de longe é cancelado.
    MaxHitsPerSecond = 15,   -- acertos por segundo acima disto = cadência impossível (a arma mais rápida faz ~11/s)
    FlagsToReport = 5,       -- tiros rejeitados numa partida até enviar um alerta para o Discord (uma vez por partida)
    TradeWindow = 500,       -- ms: o tiro de quem acabou de morrer ainda conta (os dois morrem na troca)

    -- Consumíveis, comprados na fase de compra (menu B). key = tecla para usar (cada jogador pode mudar nas teclas do FiveM).
    -- price = custo; max = quantos se podem ter ao mesmo tempo. Quem morre perde-os; os que sobram passam à ronda seguinte.
    -- key = tecla da barra (1 = arma principal, 2 = secundária, 3 = faca; 4–6 = estes itens, por esta ordem).
    Items = {
        { id = 'adrenaline', label = 'Adrenalina', key = '4', price = 200, max = 2, duration = 1500, heal = 10, sprint = 1.2, sprintTime = 10000,
          anim = { dict = 'mp_player_intdrink', clip = 'loop_bottle' } },
        { id = 'vest', label = 'Colete', key = '5', price = 1000, max = 1, duration = 2500, armour = 100,
          anim = { dict = 'clothingtie', clip = 'try_tie_negative_a' } },
        { id = 'medkit', label = 'Medkit', key = '6', price = 400, max = 1, duration = 3500, heal = 1000, -- limitado à vida máxima: cura tudo
          anim = { dict = 'missheistdockssetup1clipboard@idle_a', clip = 'idle_a' } },
    },

    -- Dano das armas de fogo, calculado pelo servidor (server/game.lua, Game.Damage) em vez do dano do GTA.
    -- O servidor sabe a distância e se o tiro foi na cabeça, cancela o dano do jogo e manda a vítima aplicar este.
    -- Chave = id da arma (shared/weapons.lua). Arma sem entrada aqui (a faca) usa o dano do GTA.
    --   damage                   vida tirada por tiro no corpo (vida de 0 a 100; o colete absorve primeiro)
    --   range                    metros; mais longe que isto o tiro não faz dano
    --   headshotDistance         metros; um tiro na cabeça até esta distância...
    --   headshotInRangeInstaKill ...mata logo (true) ou só multiplica o dano (false)
    --   headshotDamageMultiplier dano na cabeça = damage × isto (fora da headshotDistance ou sem instakill); a cabeça ignora o colete
    --   damageFalloff            o dano cai a direito de 100% em minDistance até falloffFactor × dano em maxDistance (e fica assim)
    HeadComponent = 20, -- hitComponent do weaponDamageEvent que corresponde à cabeça
    Damage = {
        pistol             = { range = 80,  headshotDistance = 40.0,  headshotInRangeInstaKill = true, damage = 26, headshotDamageMultiplier = 1.5, damageFalloff = { minDistance = 60.0, maxDistance = 90.0, falloffFactor = 0.65 } },
        pistol50           = { range = 110, headshotDistance = 110.0, headshotInRangeInstaKill = true, damage = 51, headshotDamageMultiplier = 1.5, damageFalloff = { minDistance = 0.0,  maxDistance = 0.0,  falloffFactor = 1.0 } },
        microsmg           = { range = 70,  headshotDistance = 35.0,  headshotInRangeInstaKill = true, damage = 24, headshotDamageMultiplier = 1.5, damageFalloff = { minDistance = 60.0, maxDistance = 90.0, falloffFactor = 0.65 } },
        combatpdw          = { range = 85,  headshotDistance = 40.0,  headshotInRangeInstaKill = true, damage = 26, headshotDamageMultiplier = 1.5, damageFalloff = { minDistance = 60.0, maxDistance = 90.0, falloffFactor = 0.65 } },
        assaultsmg         = { range = 85,  headshotDistance = 43.0,  headshotInRangeInstaKill = true, damage = 29, headshotDamageMultiplier = 1.5, damageFalloff = { minDistance = 60.0, maxDistance = 90.0, falloffFactor = 0.69 } },
        bullpuprifle       = { range = 100, headshotDistance = 50.0,  headshotInRangeInstaKill = true, damage = 32, headshotDamageMultiplier = 1.5, damageFalloff = { minDistance = 60.0, maxDistance = 90.0, falloffFactor = 0.6 } },
        specialcarbine     = { range = 100, headshotDistance = 50.0,  headshotInRangeInstaKill = true, damage = 32, headshotDamageMultiplier = 1.5, damageFalloff = { minDistance = 60.0, maxDistance = 90.0, falloffFactor = 0.65 } },
        bullpuprifle_mk2   = { range = 100, headshotDistance = 60.0,  headshotInRangeInstaKill = true, damage = 36, headshotDamageMultiplier = 1.5, damageFalloff = { minDistance = 50.0, maxDistance = 90.0, falloffFactor = 0.8 } },
        advancedrifle      = { range = 100, headshotDistance = 60.0,  headshotInRangeInstaKill = true, damage = 42, headshotDamageMultiplier = 1.5, damageFalloff = { minDistance = 60.0, maxDistance = 90.0, falloffFactor = 0.65 } },
        specialcarbine_mk2 = { range = 100, headshotDistance = 60.0,  headshotInRangeInstaKill = true, damage = 36, headshotDamageMultiplier = 1.5, damageFalloff = { minDistance = 60.0, maxDistance = 90.0, falloffFactor = 0.65 } },
    },
}

-- Definições do jogador (guardadas em pvp_settings). Os sons de kill são sons nativos do GTA (PlaySoundFrontend).
-- Editor de personagem (Vestuário). Campos no formato do esx_skin; o limite real de cada campo é lido no client
-- a partir do modelo (kind). texture = campo de textura que volta a 0 quando este muda.
-- O servidor só aceita estes campos e o esx_skin valida os limites dele ao gravar.
Config.Wardrobe = {
    { id = 'base', label = 'Base', camera = 'body', fields = {
        { key = 'sex', label = 'Sexo', kind = 'range', min = 0, max = 1, names = { 'Masculino', 'Feminino' } },
        { key = 'dad', label = 'Pai', kind = 'range', min = 0, max = 44 },
        { key = 'mom', label = 'Mãe', kind = 'range', min = 0, max = 45 },
        { key = 'face_md_weight', label = 'Semelhança', kind = 'range', min = 0, max = 100, step = 10 },
        { key = 'skin_md_weight', label = 'Tom de pele', kind = 'range', min = 0, max = 100, step = 10 },
        { key = 'eye_color', label = 'Olhos', kind = 'range', min = 0, max = 31 },
    } },
    { id = 'face', label = 'Cara', camera = 'face', fields = {
        { key = 'nose_1', label = 'Largura do nariz', kind = 'range', min = -10, max = 10 },
        { key = 'nose_2', label = 'Altura do nariz', kind = 'range', min = -10, max = 10 },
        { key = 'nose_3', label = 'Comprimento do nariz', kind = 'range', min = -10, max = 10 },
        { key = 'nose_4', label = 'Ponte do nariz', kind = 'range', min = -10, max = 10 },
        { key = 'nose_5', label = 'Ponta do nariz', kind = 'range', min = -10, max = 10 },
        { key = 'nose_6', label = 'Desvio do nariz', kind = 'range', min = -10, max = 10 },
        { key = 'eyebrows_5', label = 'Altura das sobrancelhas', kind = 'range', min = -10, max = 10 },
        { key = 'eyebrows_6', label = 'Profundidade das sobrancelhas', kind = 'range', min = -10, max = 10 },
        { key = 'eye_squint', label = 'Abertura dos olhos', kind = 'range', min = -10, max = 10 },
        { key = 'cheeks_1', label = 'Altura das maçãs do rosto', kind = 'range', min = -10, max = 10 },
        { key = 'cheeks_2', label = 'Largura das maçãs do rosto', kind = 'range', min = -10, max = 10 },
        { key = 'cheeks_3', label = 'Bochechas', kind = 'range', min = -10, max = 10 },
        { key = 'lip_thickness', label = 'Lábios', kind = 'range', min = -10, max = 10 },
        { key = 'jaw_1', label = 'Largura do maxilar', kind = 'range', min = -10, max = 10 },
        { key = 'jaw_2', label = 'Forma do maxilar', kind = 'range', min = -10, max = 10 },
        { key = 'chin_1', label = 'Altura do queixo', kind = 'range', min = -10, max = 10 },
        { key = 'chin_2', label = 'Comprimento do queixo', kind = 'range', min = -10, max = 10 },
        { key = 'chin_3', label = 'Largura do queixo', kind = 'range', min = -10, max = 10 },
        { key = 'chin_4', label = 'Covinha do queixo', kind = 'range', min = -10, max = 10 },
        { key = 'neck_thickness', label = 'Pescoço', kind = 'range', min = -10, max = 10 },
    } },
    { id = 'hair', label = 'Cabelo', camera = 'face', fields = {
        { key = 'hair_1', label = 'Cabelo', kind = 'drawable', comp = 2, texture = 'hair_2' },
        { key = 'hair_2', label = 'Variante', kind = 'texture', comp = 2, of = 'hair_1' },
        { key = 'hair_color_1', label = 'Cor', kind = 'hairColor' },
        { key = 'hair_color_2', label = 'Madeixas', kind = 'hairColor' },
        { key = 'eyebrows_1', label = 'Sobrancelhas', kind = 'overlay', index = 2 },
        { key = 'eyebrows_3', label = 'Cor das sobrancelhas', kind = 'hairColor' },
        { key = 'beard_1', label = 'Barba', kind = 'overlay', index = 1 },
        { key = 'beard_2', label = 'Densidade da barba', kind = 'range', min = 0, max = 10 },
        { key = 'beard_3', label = 'Cor da barba', kind = 'hairColor' },
    } },
    { id = 'clothes', label = 'Roupa', camera = 'body', fields = {
        { key = 'torso_1', label = 'Casaco', kind = 'drawable', comp = 11, texture = 'torso_2' },
        { key = 'torso_2', label = 'Cor do casaco', kind = 'texture', comp = 11, of = 'torso_1' },
        { key = 'tshirt_1', label = 'T-shirt', kind = 'drawable', comp = 8, texture = 'tshirt_2' },
        { key = 'tshirt_2', label = 'Cor da t-shirt', kind = 'texture', comp = 8, of = 'tshirt_1' },
        { key = 'arms', label = 'Braços', kind = 'drawable', comp = 3, texture = 'arms_2' },
        { key = 'pants_1', label = 'Calças', kind = 'drawable', comp = 4, texture = 'pants_2' },
        { key = 'pants_2', label = 'Cor das calças', kind = 'texture', comp = 4, of = 'pants_1' },
        { key = 'shoes_1', label = 'Sapatos', kind = 'drawable', comp = 6, texture = 'shoes_2' },
        { key = 'shoes_2', label = 'Cor dos sapatos', kind = 'texture', comp = 6, of = 'shoes_1' },
        { key = 'mask_1', label = 'Máscara', kind = 'drawable', comp = 1, texture = 'mask_2' },
        { key = 'mask_2', label = 'Cor da máscara', kind = 'texture', comp = 1, of = 'mask_1' },
        { key = 'chain_1', label = 'Colar', kind = 'drawable', comp = 7, texture = 'chain_2' },
        { key = 'chain_2', label = 'Cor do colar', kind = 'texture', comp = 7, of = 'chain_1' },
    } },
    { id = 'props', label = 'Acessórios', camera = 'face', fields = {
        { key = 'helmet_1', label = 'Chapéu', kind = 'prop', prop = 0, texture = 'helmet_2' },
        { key = 'helmet_2', label = 'Cor do chapéu', kind = 'propTexture', prop = 0, of = 'helmet_1' },
        { key = 'glasses_1', label = 'Óculos', kind = 'prop', prop = 1, texture = 'glasses_2' },
        { key = 'glasses_2', label = 'Cor dos óculos', kind = 'propTexture', prop = 1, of = 'glasses_1' },
        { key = 'ears_1', label = 'Brincos', kind = 'prop', prop = 2, texture = 'ears_2' },
        { key = 'watches_1', label = 'Relógio', kind = 'prop', prop = 6, texture = 'watches_2' },
        { key = 'bracelets_1', label = 'Pulseira', kind = 'prop', prop = 7, texture = 'bracelets_2' },
    } },
}

-- Roupa: cada peça (componente/prop do GTA) tem de ser obtida, exceto a roupa por defeito (drawable 0 nos componentes,
-- nada nos acessórios) e os braços, que acompanham o casaco. Ter uma peça dá todas as cores dela.
-- Id de uma peça: 'cloth:<m|f>:<campo>:<drawable>' (ex.: 'cloth:m:torso_1:15'). Lógica em shared/clothing.lua.
Config.Clothing = {
    -- Raridades (por esta ordem). price = Coins na compra direta no Vestuário; weight = probabilidade na caixa de roupa.
    Rarities = {
        { id = 'Common',    label = 'Comum',    color = '#b9bec7', price = 50,   weight = 70 },
        { id = 'Rare',      label = 'Rara',     color = '#5b9dff', price = 150,  weight = 22 },
        { id = 'Epic',      label = 'Épica',    color = '#bd7bff', price = 400,  weight = 7 },
        { id = 'Legendary', label = 'Lendária', color = '#ffb938', price = 1000, weight = 1 },
    },
    -- Peças com raridade acima de Comum. Ex.: ['cloth:m:torso_1:178'] = 'Legendary'.
    Rarity = {},
    -- Caixa de roupa sem peças por obter (ou antes de haver data/clothing.json): dá estas Coins.
    CrateFallbackCoins = 100,
    -- /pvpfotos: roupa de base do boneco das fotos (o mínimo possível, para só se ver a peça fotografada).
    -- Valores do GTA base; ajusta se alguma peça aparecer tapada.
    PhotoBase = {
        m = { torso_1 = 15, tshirt_1 = 15, arms = 3, pants_1 = 61, shoes_1 = 34, mask_1 = 0, chain_1 = 0 },
        f = { torso_1 = 15, tshirt_1 = 14, arms = 3, pants_1 = 15, shoes_1 = 35, mask_1 = 0, chain_1 = 0 },
    },
}

Config.Settings = {
    Defaults = { hitmarker = true, killSound = true, killSoundId = 'perfect', language = 'pt', weather = 'EXTRASUNNY', hour = 12, friendRequests = true }, -- language: shared/lang.lua
    -- Clima que cada jogador vê nas partidas (só no seu ecrã: SetOverrideWeather). id = tipo de clima do GTA.
    Weathers = {
        { id = 'EXTRASUNNY', label = 'Sol' },
        { id = 'CLEAR',      label = 'Limpo' },
        { id = 'CLOUDS',     label = 'Nublado' },
        { id = 'OVERCAST',   label = 'Encoberto' },
        { id = 'RAIN',       label = 'Chuva' },
        { id = 'THUNDER',    label = 'Trovoada' },
        { id = 'FOGGY',      label = 'Nevoeiro' },
        { id = 'XMAS',       label = 'Neve' },
    },
    -- Hora do dia nas partidas (só no seu ecrã: NetworkOverrideClockTime). id = hora 0-23.
    Hours = {
        { id = 6,  label = 'Amanhecer' },
        { id = 9,  label = 'Manhã' },
        { id = 12, label = 'Meio-dia' },
        { id = 16, label = 'Tarde' },
        { id = 19, label = 'Pôr do sol' },
        { id = 22, label = 'Noite' },
        { id = 2,  label = 'Madrugada' },
    },
    KillSounds = {
        { id = 'perfect', label = 'Perfeito', name = 'CHECKPOINT_PERFECT', set = 'HUD_MINI_GAME_SOUNDSET' },
        { id = 'beep',    label = 'Bip',      name = 'Beep_Red',           set = 'DLC_HEIST_HACKING_SNAKE_SOUNDS' },
        { id = 'success', label = 'Sucesso',  name = 'Hack_Success',       set = 'DLC_HEIST_BIOLAB_PREP_HACKING_SOUNDS' },
        { id = 'bell',    label = 'Sino',     name = 'TIMER_STOP',         set = 'HUD_MINI_GAME_SOUNDSET' },
        { id = 'mission', label = 'Missão',   name = 'Mission_Pass_Notify', set = 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS' },
    },
}

-- Desafios: todos têm os mesmos (sorteados por dia/semana, UTC; a semana começa à segunda). Contam no fim de cada
-- partida terminada (quem abandona não conta). stat: kills, headshots, assists, matches, wins, mvps,
-- kills_pistol, kills_primary, kills_melee (categoria da arma em shared/weapons.lua). Recompensa: Coins + XP do passe.
-- crate = true: além das Coins e XP, dá uma caixa de roupa (peça aleatória por obter).
Config.Challenges = {
    Daily = 3,
    Weekly = 3,
    Pool = {
        daily = {
            { id = 'd_kills',   label = 'Faz 15 kills',                 stat = 'kills',        goal = 15, coins = 50, xp = 250 },
            { id = 'd_hs',      label = 'Faz 5 headshots',              stat = 'headshots',    goal = 5,  coins = 50, xp = 250 },
            { id = 'd_matches', label = 'Joga 2 partidas',              stat = 'matches',      goal = 2,  coins = 40, xp = 200 },
            { id = 'd_win',     label = 'Ganha 1 partida',              stat = 'wins',         goal = 1,  coins = 60, xp = 300 },
            { id = 'd_assists', label = 'Faz 6 assistências',           stat = 'assists',      goal = 6,  coins = 40, xp = 200 },
            { id = 'd_pistol',  label = 'Faz 5 kills com pistolas',     stat = 'kills_pistol', goal = 5,  coins = 50, xp = 250 },
        },
        weekly = {
            { id = 'w_kills',   label = 'Faz 120 kills',                       stat = 'kills',         goal = 120, coins = 200, xp = 1000, crate = true },
            { id = 'w_hs',      label = 'Faz 40 headshots',                    stat = 'headshots',     goal = 40,  coins = 200, xp = 1000, crate = true },
            { id = 'w_wins',    label = 'Ganha 8 partidas',                    stat = 'wins',          goal = 8,   coins = 250, xp = 1200, crate = true },
            { id = 'w_mvp',     label = 'Sê MVP 3 vezes',                      stat = 'mvps',          goal = 3,   coins = 250, xp = 1200, crate = true },
            { id = 'w_primary', label = 'Faz 80 kills com armas principais',   stat = 'kills_primary', goal = 80,  coins = 200, xp = 1000, crate = true },
            { id = 'w_matches', label = 'Joga 15 partidas',                    stat = 'matches',       goal = 15,  coins = 150, xp = 800, crate = true },
        },
    },
}

-- Passe de batalha (um por temporada). Nível = XP // XpPerLevel. Cada nível tem recompensa grátis e premium
-- (coins = Coins; item = skin da loja, id de shared/shop.lua; crate = caixa de roupa: uma peça aleatória por obter).
-- O premium compra-se com Coins.
Config.BattlePass = {
    XpPerLevel = 1000,
    MatchXp = 100,  -- por partida terminada
    WinXp = 150,    -- extra por vitória
    PremiumPrice = 1500,
    Levels = {},
}
do
    -- Skins premium (pacote Winter Gala, exclusivo do passe: nunca aparece na loja) nos níveis 5/15/20; nos restantes, Coins.
    local skins = { [5] = 'skin:pistol:gala', [15] = 'skin:combatpdw:gala', [20] = 'skin:advancedrifle:gala' }
    for level = 1, 20 do
        Config.BattlePass.Levels[level] = {
            free = level % 5 == 3 and { crate = true } or { coins = level % 5 == 0 and 150 or 50 }, -- caixas nos níveis 3, 8, 13, 18
            premium = skins[level] and { item = skins[level] } or { coins = 100 },
        }
    end
end

-- Reports de jogadores e alertas anti-batota: enviados para um webhook do Discord.
-- O URL NÃO fica aqui: põe no server.cfg  →  set pvp_reports_webhook "https://discord.com/api/webhooks/..."
Config.Reports = {
    Cooldown = 60,        -- segundos entre reports do mesmo jogador
    SameTarget = 600,     -- segundos até poder reportar outra vez o mesmo jogador
    MaxDetails = 300,     -- caracteres da descrição
    Reasons = {
        { id = 'cheating', label = 'Batota' },
        { id = 'toxic',    label = 'Comportamento tóxico' },
        { id = 'griefing', label = 'Antijogo / sabotagem' },
        { id = 'name',     label = 'Nome ofensivo' },
        { id = 'other',    label = 'Outro' },
    },
}

-- Lista de amigos.
Config.Friends = { Max = 100 } -- amigos + pedidos por jogador

Config.Party = {
    MaxSize = 5,           -- maior teamSize entre os modos
    InviteTimeout = 60,    -- segundos até um convite expirar
    InviteCooldown = 2000, -- ms entre convites do mesmo jogador
    ChatMax = 120,         -- caracteres por mensagem do chat de grupo
    ChatCooldown = 600,    -- ms entre mensagens
    VoiceChannelBase = 50000, -- canal de chamada do pma-voice de cada grupo = base + id do grupo
}

Config.Lobby = {

    BucketOffset = 1000,   -- cada jogador no lobby fica no routing bucket BucketOffset + id

    -- Centro da cena (chão) e heading para onde os PEDs olham. Topo da Maze Bank Tower.
    Origin = vec4(-75.0, -818.5, 326.18, 160.0),

    -- Posições relativas à Origin (x = direita, y = frente). Slot 1 é sempre o jogador local.
    Slots = {
        vec2(0.0, 0.0),
        vec2(-1.15, -0.55),
        vec2(1.15, -0.55),
        vec2(-2.3, -1.1),
        vec2(2.3, -1.1),
    },

    -- offset relativo ao ponto de ancoragem; lookAt = altura (m) do ponto para onde a câmara aponta.
    Camera = { offset = vec3(0.0, 5.2, 1.15), lookAt = 0.95, fov = 42.0 },
    FocusCamera = { offset = vec3(0.0, 1.9, 1.5), lookAt = 1.35, fov = 36.0 },
    FocusTransition = 700,

    -- Editor de personagem: câmaras (mesmo formato de Camera; o "camera" de cada secção do Vestuário
    -- escolhe a inicial). No editor o PED fica de pé, sem animação.
    EditCameras = {
        { id = 'body', label = 'Corpo', offset = vec3(0.0, 3.7, 1.0), lookAt = 0.95, fov = 40.0 },
        { id = 'face', label = 'Cara', offset = vec3(0.0, 0.95, 1.68), lookAt = 1.65, fov = 30.0 },
        { id = 'torso', label = 'Tronco', offset = vec3(0.0, 1.65, 1.35), lookAt = 1.25, fov = 36.0 },
        { id = 'legs', label = 'Pernas', offset = vec3(0.0, 1.9, 0.75), lookAt = 0.6, fov = 36.0 },
        { id = 'feet', label = 'Pés', offset = vec3(0.0, 1.4, 0.35), lookAt = 0.12, fov = 36.0 },
    },
    EditTransition = 450,
    EditTurnSpeed = 140.0, -- graus por segundo ao carregar em A / D

    Hour = 21,
    Weather = 'CLEAR',

    -- Animações por slot (ciclam se houver mais slots que animações).
    Animations = {
        { dict = 'anim@heists@heist_corona@single_team', clip = 'single_team_loop_boss' },
        { dict = 'anim@heists@heist_corona@team_idles@male_a', clip = 'idle' },
        { dict = 'anim@heists@heist_corona@team_idles@male_c', clip = 'idle' },
        { dict = 'anim@heists@heist_corona@team_idles@male_b', clip = 'idle' },
        { dict = 'anim@heists@heist_corona@team_idles@male_d', clip = 'idle' },
    },
}

Config.Text = {
    NotLoaded = 'O teu perfil ainda está a carregar.',
    ServerError = 'Sem resposta do servidor.',
    TooFast = 'Aguarda um momento antes de repetir.',
    PlayerNotFound = 'Jogador não encontrado ou ainda a carregar.',
    CannotInviteSelf = 'Não te podes convidar a ti próprio.',
    NotLeader = 'Apenas o líder do grupo pode fazer isso.',
    PartyFull = 'O grupo está cheio.',
    Busy = 'Não é possível alterar o grupo neste momento.',
    TargetBusy = 'Esse jogador está ocupado.',
    AlreadyInParty = 'Esse jogador já está no teu grupo.',
    InviteSent = 'Convite enviado a %s.',
    InviteExpired = 'O convite expirou ou já não é válido.',
    InviteDeclined = '%s recusou o convite.',
    InviteReceived = '%s convidou-te para o grupo.',
    MemberJoined = '%s entrou no grupo.',
    MemberLeft = '%s saiu do grupo.',
    NotInYourParty = 'Esse jogador não está no teu grupo.',
    NotInParty = 'Não estás num grupo.',
    Kicked = 'Foste expulso do grupo.',
    NewLeader = '%s é o novo líder do grupo.',
    VoiceUnavailable = 'O chat de voz não está disponível (pma-voice desligado).',

    InvalidMode = 'Modo de jogo inválido.',
    PartyTooBig = 'O teu grupo tem demasiados jogadores para este modo.',
    MembersBusy = 'Nem todos os membros do grupo estão disponíveis.',
    AlreadySearching = 'O grupo já está à procura de partida.',
    NotSearching = 'O grupo não está à procura de partida.',
    QueueCancelled = '%s cancelou a procura de partida.',
    QueueMemberLeft = 'Um membro do grupo saiu. Procura cancelada.',
    NotInMatch = 'Não estás numa fase de escolha de mapa.',
    NotYourTurn = 'Não é a vez da tua equipa.',
    InvalidMap = 'Mapa inválido.',
    MatchCancelledLeft = '%s saiu. Partida cancelada.',
    NotInGame = 'Não estás numa ronda ativa.',
    InvalidWeapon = 'Arma não disponível.',
    BuyClosed = 'Só podes comprar na fase de compra.',
    NotEnoughMoney = 'Não tens dinheiro suficiente.',
    AlreadyHaveWeapon = 'Já tens esta arma.',
    CannotSell = 'Só podes vender o que compraste nesta ronda.',
    ItemMax = 'Já tens o máximo de %s.',
    NameInvalid = 'O nome tem de ter entre 3 e 16 caracteres: letras, números e _.',
    NameTaken = 'Esse nome já está a ser usado.',
    NameAlreadySet = 'Já escolheste o teu nome.',
    NameRequired = 'Escolhe o teu nome antes de jogar.',
    NoItem = 'Não tens mais %s.',
    PlayerAbandoned = '%s abandonou a partida.',
    SidesSwapped = 'Intervalo: as equipas trocaram de lado.',
    Overtime = 'Prolongamento! Ganha quem tiver 2 rondas de vantagem.',
    ReportSent = 'Report enviado. Obrigado!',
    FriendSelf = 'Não te podes adicionar a ti próprio.',
    FriendAlready = 'Já são amigos ou o pedido já foi enviado.',
    FriendLimit = 'Chegaste ao limite de amigos.',
    FriendRequestSent = 'Pedido de amizade enviado a %s.',
    FriendRequestReceived = '%s quer ser teu amigo.',
    FriendAdded = '%s é agora teu amigo.',
    FriendRemoved = '%s foi removido dos amigos.',
    PlayerBlocked = 'Não é possível interagir com este jogador.',
    FriendRequestsOff = 'Este jogador não está a aceitar pedidos de amizade.',
    PlayerBlockedDone = '%s foi bloqueado.',
    PlayerUnblocked = '%s foi desbloqueado.',
    BlockFailed = 'Não foi possível bloquear. Tenta outra vez.',
    ChallengeDone = 'Desafio concluído: %s (+%d Coins)',
    PassLocked = 'Ainda não chegaste a este nível do passe.',
    PassNeedPremium = 'Esta recompensa é do passe premium.',
    PassClaimed = 'Já recebeste esta recompensa.',
    PassOwned = 'Já tens o passe premium.',
    PassBought = 'Passe premium ativado!',
    PassReward = 'Recompensa recebida!',
    SeasonStarted = 'Começou a %s! O MMR foi parcialmente reposto e as recompensas da temporada anterior foram entregues.',
    ReportInvalid = 'Report inválido.',
    ReportSelf = 'Não te podes reportar a ti próprio.',
    ReportAgain = 'Já reportaste este jogador há pouco.',

    ItemNotFound = 'Este item não existe.',
    AlreadyOwned = 'Já tens este item.',
    OfferExpired = 'Esta oferta já não está disponível. Abre a loja outra vez.',
    NotEnoughCoins = 'Não tens Coins suficientes.',
    Purchased = 'Compraste %s.',
    PurchaseFailed = 'A compra falhou. Não foram descontadas Coins.',
    CoinsReceived = 'Recebeste %d Coins.',
    NotOwned = 'Não tens este item.',
    Equipped = 'Skin equipada.',
    Unequipped = 'Skin removida.',
    WeaponLevelUp = '%s subiu para o nível %d.',
    AttachmentLocked = 'Desbloqueia no nível %d da arma.',
    SkinsReceived = 'Recebeste %d skin(s) de armas.',
    CrateReceived = 'Caixa de roupa: recebeste %s (%s).',
    ClothingNotOwned = 'Tens vestida uma peça que ainda não tens. Compra-a ou troca-a antes de guardar.',
    WeaponLevelSet = 'As tuas armas foram colocadas no nível %d.',
    EditUnavailable = 'Só podes editar o personagem quando estás disponível no lobby.',
    SkinSaved = 'Personagem guardado.',
    SkinSaveFailed = 'Não foi possível guardar o personagem. Tenta outra vez.',

    -- Admin
    NoPermission = 'Não tens permissão.',
    MatchCancelled = 'A partida foi terminada por um administrador. Não conta para o rank.',
    MatchNotFound = 'Essa partida já não está a decorrer.',
    AdminMatchEnded = 'Partida terminada.',
    AdminKicked = '%s foi expulso do servidor.',
    AdminBanned = '%s foi banido (Ban ID #%s).',
    AdminUnbanned = '%s foi desbanido.',
    AdminNotBanned = 'Esse jogador não está banido.',
    AdminNewReport = 'Novo report contra %s. Vê a aba Admin.',
    AdminReportClosed = 'Report marcado como resolvido.',
    ReportNotFound = 'Esse report já não existe ou já foi resolvido.',
    AdminCannotTarget = 'Não podes fazer isso a um administrador.',
    AdminNotOnline = 'Esse jogador não está ligado.',
    AdminBusy = 'Sai da fila e do grupo antes de fazeres isso.',
    KickMessage = 'Foste expulso do servidor. Motivo: %s',
    BanMessage = 'Estás banido do Clutch PVP (Ban ID #%s). Motivo: %s. %s Para recorrer, indica o Ban ID.',
    BanPermanent = 'Ban permanente.',
    BanUntil = 'Termina a %s.',
}
