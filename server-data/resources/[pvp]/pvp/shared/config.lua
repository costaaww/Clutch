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
        maps = { 'centro', 'vinewood', 'del_perro', 'mirror_park', 'sul_ls', 'sandy' },
    },
    {
        id = '2v2',
        label = '2v2',
        teamSize = 2,
        description = 'Dupla contra dupla. Comunicação e trocas rápidas decidem cada ronda.',
        maps = { 'centro', 'vinewood', 'del_perro', 'mirror_park', 'sul_ls', 'sandy' },
    },
    {
        id = '5v5',
        label = '5v5',
        teamSize = 5,
        description = 'Atacantes contra defensores, escolha e banimento de mapas, primeira equipa a 4 rondas vence.',
        maps = { 'centro', 'vinewood', 'del_perro', 'mirror_park', 'sul_ls', 'sandy' },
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
    -- Sem combinação exata (ex.: grupos 5, 4 e 4 no 5v5), ao fim de SplitAfter s de espera do grupo mais antigo
    -- partem-se grupos para fechar a partida (só o necessário; quem sobra fica na fila à frente, com o grupo).
    SplitAfter = 0,
    AcceptSeconds = 12,    -- segundos para todos aceitarem a partida encontrada; quem aceitou volta à fila se alguém falhar
    -- Partidas alternativas: sem jogadores para a partida normal, primeiro pede-se a quem está sozinho (ou em dupla)
    -- noutras filas para completar um 5v5 (Fill) e, ao fim de After s, junta-se quem espera em TODAS as filas (Queues) e
    -- propõe-se a maior combinação possível: 5v5, 5v4, 4v4, 4v3, 3v3, 3v2, 2v2, 2v1, 1v1 (equipas iguais primeiro,
    -- grupos inteiros primeiro). A partida joga-se no modo mais pequeno onde a equipa maior cabe (2v1 → mapas do 2v2).
    -- Todas as propostas precisam que todos aceitem; quem recusa continua na fila no mesmo lugar e pode receber outra
    -- proposta passados AltDeclineCooldown s. A partida normal tem sempre prioridade (se aparecer gente, a proposta cai).
    Alternatives = {
        After = 45,                    -- s de espera do grupo mais antigo antes de propor (antes disso: FFA)
        MaxDiff = 1,                   -- diferença máxima de jogadores entre equipas (5v4 sim, 5v3 não)
        Queues = { '1v1', '2v2', '5v5' },
        Fill = {                       -- por modo: pedir jogadores às outras filas quando faltam poucos
            ['5v5'] = {
                After = 45,            -- s de espera antes de pedir (junto com as propostas alternativas)
                MaxMissing = 2,        -- só se faltarem no máximo 2 jogadores
                From = { '1v1', '2v2' },
                Invites = 3,           -- pedidos em simultâneo (o primeiro a aceitar entra)
                Time = 10,             -- s para responder
            },
        },
    },
    AltDeclineCooldown = 15, -- s até quem recusou (ou não respondeu) poder receber nova proposta (antes, se entrar alguém novo)
    SmallTeamEdge = 100,     -- na alternativa, a equipa mais pequena fica com ~100 de MMR médio acima da outra
    ShortTeamLoss = 0.5,     -- a equipa com menos jogadores perde só metade dos pontos de MMR se perder
}

-- FFA durante a espera: quem está à procura de partida joga um todos-contra-todos em Stab City até a partida
-- arrancar. Não conta para nada (MMR, estatísticas, XP de armas, desafios). Armas: as do Loadout (com os acessórios
-- equipados): o jogador escolhe UMA no menu do TAB (NUI, em vez da roda do GTA) e recebe-a com a faca a cada spawn.
Config.Ffa = {
    Enabled = true,
    Bucket = 7700,                                  -- routing bucket (longe do lobby, das partidas e da Ruína)
    Center = { x = 65.0, y = 3705.0, z = 39.8 },    -- Stab City (Grand Senora)
    MinRadius = 18.0,                               -- com 2 jogadores nascem até 18 m do centro
    RadiusPerPlayer = 9.0,                          -- cada jogador a mais alarga a zona de spawn
    MaxRadius = 110.0,
    Bounds = 170.0,                                 -- quem se afasta mais do que isto do centro volta a nascer
    RespawnSeconds = 3,
    Armour = 100,
    DefaultWeapon = 'specialcarbine',               -- arma de quem ainda não escolheu nenhuma no TAB
    RadioBase = 900000,                             -- rádio do grupo no FFA = base + id do grupo (as partidas usam 60000+)
    SoloRadioBase = 1900000,                        -- sem grupo: rádio só tua = base + id do jogador (só para a animação)
}

Config.Veto = {
    MapsOffered = 5,       -- mapas sorteados para o veto; no fim sobra 1
    Turns = 2,             -- rondas de banimento: uma por equipa (a sorteada e depois a outra)
    VotesPerPlayer = 2,    -- cada jogador da equipa da vez vota em até 2 mapas; os mais votados são banidos (empate = sorteio)
                           -- com 5 mapas e 2 rondas, cada equipa bane 2 mapas e sobra 1
    DrawTime = 5,          -- segundos a mostrar o sorteio da equipa que bane primeiro
    BanTime = 20,          -- segundos por ronda de banimento; ao expirar são banidos os mais votados (sem votos: aleatório)
    ResultTime = 5,        -- segundos a mostrar o mapa escolhido
}

-- Economia da partida (dinheiro só existe dentro da partida e só o servidor o altera). Preços: shared/weapons.lua.
Config.Economy = {
    Start = 800,                -- dinheiro na 1.ª ronda e outra vez na troca de lados (a economia recomeça)
    Max = 9000,
    Kill = 200,                 -- por abate validado
    Win = 3500,                 -- por ronda ganha (cada jogador da equipa)
    Loss = { 2700, 2900, 3100 }, -- por ronda perdida: 1.ª, 2.ª, 3.ª derrota seguida ou mais
}

-- Gameplay (armas: shared/weapons.lua).
-- Modo de jogo das partidas:
--   'storm' = tempestade: mapas grandes, cada equipa nasce num lado da zona com carros à frente e a zona fecha por fases
--             (Config.Storm). Ganha a ronda quem eliminar a outra equipa.
--   'arena' = modo antigo: mapas pequenos e zona fixa (Config.Game.ZoneDamage), ronda com tempo (RoundTime).
Config.Storm = {
    -- Raio inicial da zona (metros) por modo; um mapa pode ter o seu (Maps: storm = { radius = ... }).
    -- RAIOS da zona inicial (metade da distância de ponta a ponta): 1v1 = 200 m, 2v2 = 360 m, 5v5 = 650 m de ponta a ponta.
    -- Todos os mapas usam estes valores (um mapa só tem storm.radius próprio se precisar de ser diferente).
    -- O auto-teste (shared/storm.lua) aceita até 100 / 180 / 325 m.
    Radius = { ['1v1'] = 100.0, ['2v2'] = 180.0, ['5v5'] = 325.0, default = 180.0 },
    SpawnDistance = 0.85, -- cada equipa nasce a 85% do raio inicial, em lados opostos
    -- Fases (segundos): a zona fica parada 'wait' s (o minimapa já mostra a próxima) e depois fecha durante 'shrink' s
    -- até ao tamanho 'size' (fração do raio inicial). damage = vida por segundo fora da zona nessa fase (ignora o colete).
    -- A última fase fecha a zona por completo, por isso a ronda acaba sempre (~4 min com estes valores; a maioria
    -- acaba antes por eliminação). Fecha devagar: no 5v5 (325 m) a parede anda no máximo ~2,3 m/s.
    Phases = {
        { wait = 20, shrink = 40, size = 0.72, damage = 1 },
        { wait = 15, shrink = 35, size = 0.50, damage = 3 },
        { wait = 15, shrink = 30, size = 0.32, damage = 6 },
        { wait = 10, shrink = 25, size = 0.18, damage = 10 },
        { wait = 10, shrink = 20, size = 0.07, damage = 15 },
        { wait = 10, shrink = 15, size = 0.0,  damage = 25 },
    },
    -- Carros de cada equipa, à frente do spawn e virados para o centro. PerPlayers = 1 → 1 carro por jogador
    -- (2 → 1 carro por cada 2). Qualquer jogador os pode usar ou destruir; são apagados no fim da ronda.
    -- Models = modelo de cada carro, pela ordem (1.º carro → Models[1], 2.º → Models[2]...; volta ao início se houver
    -- mais carros do que modelos): 1v1 → 1 Brioso; 2v2 → Brioso + Kuruma; 5v5 → 2 Brioso + 3 Kuruma.
    -- Model = só o modelo de recurso dos carros fixos de defesa gravados sem modelo (não mexe nos já gravados).
    Cars = { Models = { 'brioso', 'kuruma', 'kuruma', 'brioso', 'kuruma' }, Model = 'sultan', PerPlayers = 1,
        Spacing = 6.0, SearchRadius = 40.0 },
    -- Parede da tempestade em quadriculado: linhas finas (cor r, g, b e opacidade 0-255) a formar quadrados de Cell metros,
    -- com Height metros de altura. Só se desenha o arco a menos de Range metros da câmara (para não pesar).
    -- Color/Alpha = linhas do quadriculado; FillColor/Fill = véu por trás (0-255); GlowColor = faixa clara junto ao chão
    -- (nil desliga). Para afinar em jogo: /pvpparede fill <n> | cor <r> <g> <b> | linhas <n> | reset (imprime a linha na F8).
    Wall = { Color = { 150, 110, 255 }, Alpha = 200, FillColor = { 95, 45, 180 }, Fill = 130, GlowColor = nil,
        Cell = 10.0, Height = 150.0, Range = 260.0 },
    -- Minimapa (só nas partidas em modo tempestade): o radar normal do GTA, no sítio dele (canto inferior esquerdo).
    -- Para testar em jogo: /pvpradar anel edge|thick|dots|off | fill on|off | zoom <n> | reset (só muda o teu radar).
    Minimap = {
        Zoom = 0,        -- zoom do radar (0-1400; maior = vê-se mais longe); 0 = o do GTA
        Ring = 'overlay', -- anel da zona: 'overlay' (linha branca do GTA + fora da zona tingido de vermelho, desenhado por
                          -- cima do radar), 'edge' (só a linha fina do GTA), 'thick' (testes), 'dots' (pontos) ou 'off'
        -- 'overlay': o radar fica com zoom fixo (Distance) para a escala ser sempre a mesma, a pé ou de carro. Se o
        -- vermelho não bater certo com a linha branca, afina em jogo com /pvpradar calib escala|x|y <valor> (imprime a
        -- linha para pôr aqui). Scale = metros que cabem em meia altura do radar ÷ Distance; X/Y = desvio do centro
        -- (fração da largura/altura do radar, + = direita/baixo). Colour/Alpha = cor do lado de fora; LineAlpha = linha.
        Overlay = { Distance = 90.0, Scale = 1.0, X = 0.0, Y = 0.0, Colour = { 255, 55, 70 }, Alpha = 85, LineAlpha = { 255, 150 } },
        RingWidth = 9.0, -- 'thick': grossura da linha do anel, em metros do mapa
        RingAlpha = { 235, 150 }, -- 'thick': opacidade da linha da zona atual e da seguinte
        -- 'thick': fora da zona atual fica pintado até Depth metros para lá do anel (o que se vê no radar). Colour é
        -- uma cor de blip do GTA (27 = roxo); Cell/MaxCell = tamanho dos quadrados que pintam (menor = borda mais lisa,
        -- mas mais blips); Step = de quantos em quantos metros de fecho a pintura é refeita.
        -- Enabled = false: fora da zona não é pintado (radar limpo); /pvpradar fill on liga-o só no teu cliente para testar.
        Fill = { Enabled = false, Depth = 220.0, Colour = 27, Alpha = 120, Cell = 12.0, MaxCell = 96.0, Step = 8.0 },
        RingDots = 56,   -- nº de pontos de cada anel
        Refresh = true,  -- no início da partida e em cada ronda refaz o radar (senão podia ficar cinzento até abrir o mapa)
    },
    ZoneBlipColour = 0,               -- cor dos anéis da zona no minimapa (0 = branco)
    -- Opacidade (0-255) da zona atual e da seguinte no mapa. O GTA pinta o círculo por dentro: com valores altos o mapa
    -- inteiro fica cinzento dentro da zona, por isso ficam baixos.
    ZoneBlipAlpha = { 70, 45 },
    MateBlipColour = 2,               -- cor dos colegas no minimapa (2 = verde); os adversários nunca aparecem
    Tint = { 'damage', 0.6 },         -- filtro do ecrã fora da zona (timecycle do GTA, força 0–1)
}

Config.Game = {
    Mode = 'storm',        -- 'storm' ou 'arena' (ver Config.Storm)
    InfiniteStamina = true, -- stamina infinita para todos (lobby e partida): client/stamina.lua repõe-na a cada 250 ms
    RadioChannelBase = 60000, -- rádio do pma-voice de cada equipa = base + id da partida * 2 + (1 atacantes / 2 defensores)
    BucketOffset = 1000000, -- cada partida corre no routing bucket BucketOffset + id (longe dos do lobby, que crescem com os ids dos jogadores)
    RoundsToWin = 4,       -- a primeira equipa a chegar a 4 rondas ganha (sem prolongamento; no máximo 7 rondas)
    BuyTime = 10,          -- segundos da fase de compra (tecla B, jogadores parados)

    RoundTime = 180,       -- segundos por ronda; no fim ganha quem tiver mais vivos (empate = defensores)
    RoundEndTime = 6,      -- segundos a mostrar o vencedor da ronda
    SpawnSpread = 2.5,     -- metros entre jogadores da mesma equipa no spawn
    ZoneDamage = 10,       -- vida perdida por segundo fora da zona
    -- Contorno dos colegas vivos, visível através de paredes e carros: true (azul-esverdeado), false (desligado)
    -- ou uma cor { r, g, b, a }.
    TeammateOutline = { 63, 196, 216, 255 },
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

    ResyncOnRound = true, -- no início de cada ronda refaz as cópias dos outros jogadores (tira corpos "fantasma")
    -- Recuo ao disparar de dentro de um carro (drive-by): a câmara sobe estes graus por tiro, conforme o tipo de arma,
    -- e mexe um pouco para os lados (Jitter). Shake = abanão da câmara em cada tiro (0 = sem). 19/12: pedido do Antonio.
    VehicleRecoil = {
        Enabled = true,
        Kick = { pistol = 1.6, smg = 1.1, rifle = 1.3, mg = 1.2, shotgun = 3.0, sniper = 4.0, heavy = 3.0 },
        Default = 1.2,
        Jitter = 0.5,
        Shake = 0.08,
    },
    -- Antitank: um tiro de um adversário na cabeça até esta distância (metros) mata logo e tira o colete.
    -- Aplicado no jogo de quem leva o tiro; nunca entre colegas de equipa. Arma sem entrada = dano normal do GTA.
    AntiTank = {
        Enabled = true,
        -- Ossos que contam como cabeça: 31086 = SKEL_Head, 12844 = IK_Head (o GTA às vezes dá este num tiro na cara).
        -- O pescoço (39317) fica de fora de propósito: um tiro no pescoço não é headshot.
        Bones = { 31086, 12844 },
        -- 18/12: todas as distâncias dobradas (pedido do Antonio).
        HeadshotDistance = {
            WEAPON_SNSPISTOL_MK2 = 40.0,
            WEAPON_PISTOL_MK2 = 40.0,
            WEAPON_PISTOL50 = math.huge, -- infinito (pedido do Antonio 18/12)
            WEAPON_COMBATPDW = 70.0,
            WEAPON_APPISTOL = 50.0,
            WEAPON_MACHINEPISTOL = 60.0,
            WEAPON_ASSAULTSMG = 70.0,
            WEAPON_MICROSMG = 130.0,
            WEAPON_HEAVYRIFLE = 80.0,
            WEAPON_ADVANCEDRIFLE = 80.0,
            WEAPON_SPECIALCARBINE_MK2 = 80.0,
            WEAPON_BULLPUPRIFLE = 80.0,
            WEAPON_BULLPUPRIFLE_MK2 = 80.0,
            WEAPON_IAR = 80.0,
            WEAPON_COMPACTRIFLE = 70.0,
            WEAPON_SMG = 70.0,
            -- Estas duas não vinham na lista original; pus valores parecidos aos das armas do mesmo tipo (podes mudar).
            WEAPON_PISTOL = 40.0,
            WEAPON_SPECIALCARBINE = 80.0,
        },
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
        -- hidden: não aparece no Vestuário. A t-shirt é a do casaco (ajuste do admin ou Undershirt), não se escolhe.
        { key = 'tshirt_1', label = 'T-shirt', kind = 'drawable', comp = 8, texture = 'tshirt_2', hidden = true },
        { key = 'tshirt_2', label = 'Cor da t-shirt', kind = 'texture', comp = 8, of = 'tshirt_1', hidden = true },
        -- Braços: escondidos, vêm do casaco (ajuste do admin). O jogador só escolhe as luvas (Config.Clothing.Gloves).
        { key = 'arms', label = 'Braços', kind = 'drawable', comp = 3, texture = 'arms_2', hidden = true },
        { key = 'gloves', label = 'Luvas', kind = 'gloves', camera = 'wrist' },
        { key = 'pants_1', label = 'Calças', kind = 'drawable', comp = 4, texture = 'pants_2' },
        { key = 'pants_2', label = 'Cor das calças', kind = 'texture', comp = 4, of = 'pants_1' },
        { key = 'shoes_1', label = 'Sapatos', kind = 'drawable', comp = 6, texture = 'shoes_2' },
        { key = 'shoes_2', label = 'Cor dos sapatos', kind = 'texture', comp = 6, of = 'shoes_1' },
        { key = 'chain_1', label = 'Colar', kind = 'drawable', comp = 7, texture = 'chain_2' },
        { key = 'chain_2', label = 'Cor do colar', kind = 'texture', comp = 7, of = 'chain_1' },
    } },
    { id = 'props', label = 'Acessórios', camera = 'face', fields = {
        { key = 'helmet_1', label = 'Chapéu', kind = 'prop', prop = 0, texture = 'helmet_2' },
        { key = 'helmet_2', label = 'Cor do chapéu', kind = 'propTexture', prop = 0, of = 'helmet_1' },
        { key = 'glasses_1', label = 'Óculos', kind = 'prop', prop = 1, texture = 'glasses_2' },
        { key = 'glasses_2', label = 'Cor dos óculos', kind = 'propTexture', prop = 1, of = 'glasses_1' },
        { key = 'mask_1', label = 'Máscara', kind = 'drawable', comp = 1, texture = 'mask_2' },
        { key = 'mask_2', label = 'Cor da máscara', kind = 'texture', comp = 1, of = 'mask_1' },
        -- Brincos, relógios e pulseiras foram retirados do servidor (Clothing.Removed tira-os de quem os tinha vestidos).
    } },
}

-- Roupa: cada peça (componente/prop do GTA) tem de ser obtida, exceto a roupa por defeito (drawable 0 nos componentes,
-- nada nos acessórios) e os braços, que acompanham o casaco. Ter uma peça dá todas as cores dela.
-- Id de uma peça: 'cloth:<m|f>:<campo>:<drawable>' (ex.: 'cloth:m:torso_1:15'). Lógica em shared/clothing.lua.
-- Caixas (aba Caixas do lobby). Abrir é grátis (server/admin.lua, pvp:inventory:openBox). OpenCost só serve de valor por defeito do price das caixas, que já não se cobra.
-- HowToEarn = linhas do quadro "Como ganhar" da aba Caixas.
Config.Crates = {
    OpenCost = 60, -- ≈ 0,50 €
    HowToEarn = { -- de onde vêm as caixas
        'Desafios diários e semanais',
        'Passe de batalha (grátis e premium)',
        'Oferecidas pela staff em eventos',
    },
}

-- Códigos promocionais (campo "Código" no Inventário). Chave = o código em minúsculas (o jogador escreve como
-- quiser). Cada jogador só o usa uma vez (tabela pvp_codes_used). starts/ends = 'AAAA-MM-DD HH:MM:SS' na hora do
-- servidor (Lisboa). crate/boxes = caixas dadas; keys = chaves grátis dessa caixa (abrem-na sem pagar Coins).
Config.Codes = {
    abertura = { starts = '2026-12-18 00:00:00', ends = '2026-12-18 23:59:59', crate = 'amberforge', boxes = 5, keys = 5 },
    samurai = { crate = 'candyrush', boxes = 3, keys = 0 }, -- sem datas = sempre ativo (uma vez por jogador)
    justino = { crate = 'amberforge', boxes = 3, keys = 0 },
    -- items = skins (ids de shared/shop.lua) dadas ao inventário; quem já as tem fica como está. maxuses = limite total opcional.
    torneio = { ends = '2026-12-21 23:59:59', items = { 'skin:specialcarbine:field', 'skin:bullpuprifle:rally' } },
    -- Sem restart: na consola do servidor, pvpcodigo add <codigo> <caixa> <qtd> [chaves] [AAAA-MM-DD fim] / del / list
    -- (ficam na tabela pvp_codes e juntam-se a esta lista ao arrancar).
}

Config.Clothing = {
    -- Raridades (por esta ordem). price = Coins na compra direta no Vestuário; weight = probabilidade nas caixas
    -- (também para as skins de armas que estejam numa caixa, pela raridade da skin).
    Rarities = {
        -- price em Coins (120 Coins ≈ 1 €): Comum 1 € · Rara 2 € · Épica 3 € · Lendária 5 €
        { id = 'Common',    label = 'Comum',    color = '#b9bec7', price = 120,  weight = 70 },
        { id = 'Uncommon',  label = 'Incomum',  color = '#58d878', price = 180,  weight = 35 },
        { id = 'Rare',      label = 'Rara',     color = '#5b9dff', price = 240,  weight = 22 },
        { id = 'Epic',      label = 'Épica',    color = '#bd7bff', price = 360,  weight = 7 },
        { id = 'Legendary', label = 'Lendária', color = '#ffb938', price = 600,  weight = 1 },
    },
    -- Peças com raridade acima de Comum. Ex.: ['cloth:m:torso_1:178'] = 'Legendary'.
    Rarity = {
        -- Caixas Amberforge e Candy Rush (as restantes peças dessas caixas são Comuns)
        -- Amberforge
        ['cloth:m:torso_1:306'] = 'Epic', ['cloth:f:torso_1:316'] = 'Epic',
        ['cloth:m:torso_1:264'] = 'Rare', ['cloth:m:torso_1:27'] = 'Rare', ['cloth:m:chain_1:88'] = 'Rare', ['cloth:f:torso_1:24'] = 'Rare', ['cloth:f:pants_1:53'] = 'Rare',
        -- Candy Rush
        ['cloth:m:mask_1:36'] = 'Epic', ['cloth:f:mask_1:36'] = 'Epic', ['cloth:m:torso_1:9'] = 'Epic',
        ['cloth:m:shoes_1:7'] = 'Rare',
        -- Passe de batalha (roupa dos níveis; Config.BattlePass)
        ['cloth:m:chain_1:129'] = 'Rare', ['cloth:f:chain_1:99'] = 'Rare',
        ['cloth:m:torso_1:361'] = 'Epic', ['cloth:f:torso_1:380'] = 'Epic',
        ['cloth:m:mask_1:177'] = 'Legendary', ['cloth:f:mask_1:177'] = 'Legendary',
    },
    -- Caixas: ganham-se (desafios, passe) e abrem-se no Inventário pagando a chave (Coins). Definem-se no Admin → Loja.
    -- Sem nenhuma caixa definida, a recompensa dá estas Coins.
    CrateFallbackCoins = 100,
    -- Drops no fim da partida (como no CS2): quem acaba a partida pode receber uma peça de roupa aleatória do seu sexo
    -- (qualquer peça paga; repetidos somam à quantidade). A raridade sai pelos weight de Rarities (Lendária muito rara).
    Drops = {
        Enabled = true,
        -- Quantas peças cada jogador recebe por partida (percentagem de cada quantidade; soma 100).
        Counts = { [1] = 70, [2] = 22, [3] = 7, [4] = 1 },
        MinMatchSeconds = 100, -- partidas mais curtas (desistências rápidas) não dão drop
        Exclude = {},          -- peças que nunca saem, ex.: { 'cloth:m:torso_1:178' }
    },
    -- Chave da caixa por defeito (antes de a staff definir caixas) e das caixas que a staff entretanto apagou.
    CratePrice = Config.Crates.OpenCost, -- definido em Config.Crates
    -- Loja diária de roupa (Loja → Roupas): peças por jogador e por dia. Nunca entram peças de pacotes, de caixas
    -- (as escolhidas no Admin → Loja), do passe atual nem as de ShopExclude (põe aqui as peças de passes anteriores).
    DailyCount = 8,
    ShopExclude = {}, -- ex.: { 'cloth:m:torso_1:178', 'cloth:f:torso_1:180' }
    -- Pacotes de roupa (Loja → Roupas). Cada pacote tem peças para cada sexo ({ campo, número }, só peças de List).
    -- Quem já tem algumas peças paga menos: o preço desce na proporção do valor (raridade) das peças que já tem.
    Packs = {
        -- Preço ≈ 20 % abaixo da soma das peças (todas Comuns, 120 cada)
        { id = 'urbano', label = 'Pacote Urbano', price = 290,
          m = { { 'torso_1', 57 }, { 'pants_1', 14 }, { 'shoes_1', 12 } },
          f = { { 'torso_1', 89 }, { 'pants_1', 23 }, { 'shoes_1', 14 } } },
        { id = 'tatico', label = 'Pacote Tático', price = 380,
          m = { { 'torso_1', 111 }, { 'pants_1', 33 }, { 'mask_1', 52 }, { 'helmet_1', 39 } },
          f = { { 'torso_1', 104 }, { 'pants_1', 30 }, { 'mask_1', 52 }, { 'helmet_1', 38 } } },
        { id = 'estilo', label = 'Pacote Estilo', price = 190,
          m = { { 'glasses_1', 5 }, { 'chain_1', 18 } },
          f = { { 'glasses_1', 6 }, { 'chain_1', 12 } } },
    },
    -- Luvas. No GTA cada luva é um bloco seguido de valores de "arms", um por cada tipo de braço base, sempre pela
    -- mesma ordem (Order). Starts = primeiro valor de cada luva (o do braço 0), tirados das fotos m_arms_/f_arms_ do
    -- /pvpfotos. Same: braços base sem variante de luva -> o tipo parecido que a tem. Com luva, os braços do casaco
    -- (ajuste do admin) passam para a variante dessa luva; sem variante para esse braço, fica sem luva.
    -- shortcut: só as luvas em blocos completos; as peças soltas (ex.: m 16-18, 96-98) ficam de fora.
    Gloves = {
        m = { Order = { 0, 1, 2, 4, 5, 6, 8, 11, 12, 14, 15 }, Starts = { 19, 30, 41, 52, 63, 74, 85, 99, 138, 151, 171 },
              Same = { [3] = 4, [7] = 4, [9] = 4, [10] = 4, [13] = 4 } },
        f = { Order = { 0, 1, 2, 3, 4, 5, 6, 7, 9, 11, 12, 14, 15 }, Starts = { 20, 33, 46, 59, 72, 85, 98, 114, 171, 187, 212 },
              Same = { [8] = 3, [10] = 3, [13] = 3 } },
    },
    -- Campos com lista fechada: só existem estas peças (nos dois sexos) e são todas grátis.
    Only = {
        tshirt_1 = { 0, 3, 15 },
    },
    -- Lista fechada por sexo (peças pagas): só estas existem no servidor. Escolhidas a partir das fotos do /pvpfotos,
    -- uma por cada grupo de peças parecidas; o resto não aparece, não se compra, não sai em caixas e não se pode vestir.
    List = {
        m = {
            torso_1 = { 0, 1, 3, 4, 5, 6, 7, 9, 11, 12, 15, 23, 26, 27, 37, 38, 57, 72, 76, 77, 79, 84, 85, 86, 96, 101, 111, 113, 123,
                124, 125, 127, 130, 144, 167, 185, 186, 191, 217, 228, 233, 251, 264, 289, 306, 320, 357, 361, 370, 405, 409, 426,
                436, 455, 481, 536 },
            pants_1 = { 0, 1, 4, 5, 6, 9, 14, 17, 20, 21, 23, 24, 25, 33, 42, 43, 46, 47, 64, 66, 84, 86, 87, 90, 121, 132, 153, 168 },
            shoes_1 = { 0, 1, 3, 4, 5, 6, 7, 12, 14, 15, 24, 28, 31, 32, 42, 52, 53, 56, 62, 75, 81, 114, 148, 149 },
            mask_1 = { 0, 14, 15, 16, 29, 36, 46, 51, 52, 57, 90, 102, 104, 107, 111, 115, 118, 134, 177, 185, 208, 220, 230 },
            chain_1 = { 0, 10, 18, 30, 42, 43, 74, 88, 112, 113, 119, 129, 133, 147, 151, 166, 179, 186 },
            helmet_1 = { 0, 2, 4, 12, 13, 14, 18, 39, 47, 55, 59, 60, 104, 107, 112, 116, 118, 120, 124, 166, 205, 217 },
            glasses_1 = { 2, 5, 8, 12, 13, 16, 19, 25, 40, 52, 58 },
            gloves = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }, -- luva n de Config.Clothing.Gloves (0 = sem luvas, grátis)
        },
        f = {
            torso_1 = { 0, 1, 2, 3, 5, 6, 7, 9, 15, 24, 27, 34, 35, 41, 45, 65, 70, 72, 74, 75, 77, 86, 87, 89, 97, 104, 106, 120,
                122, 125, 156, 164, 169, 186, 187, 188, 194, 239, 248, 259, 266, 302, 316, 353, 380, 456, 458, 467, 580 },
            pants_1 = { 0, 1, 3, 4, 10, 23, 30, 37, 45, 53, 64, 66, 68, 86, 89, 90, 109, 124, 127, 137, 139, 168 },
            shoes_1 = { 0, 1, 2, 3, 9, 10, 11, 13, 14, 25, 33, 37, 47, 49, 53, 54, 60, 65, 77, 78, 79, 156, 157 },
            mask_1 = { 0, 14, 15, 16, 29, 36, 46, 51, 52, 57, 90, 102, 104, 107, 111, 115, 118, 134, 177, 185 },
            chain_1 = { 0, 9, 12, 21, 34, 36, 83, 84, 99, 102, 116, 135 },
            helmet_1 = { 0, 4, 5, 6, 14, 18, 20, 28, 38, 46, 56, 103, 106, 111, 115, 117, 119, 123, 149, 204, 216 },
            glasses_1 = { 1, 6, 9, 11, 21, 24, 27, 42, 54, 60 },
            gloves = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 },
        },
    },    -- Roupa unissexo: quem tem uma peça tem também a equivalente do outro sexo (comparadas pelas fotos). { campo = { [homem] = mulher } }.
    -- SameNumber: campos em que a peça é a mesma nos dois sexos (mesmo número). Peças sem par só existem num sexo.
    SameNumber = { mask_1 = true, gloves = true },
    -- Peças de DLC pelo nome do ficheiro do GTA (coleção + número local, ex. mp_m_freemode_01_mp_m_heist4^lowr_001_r →
    -- { 'mp_m_heist4', 1 }). O número global de cada uma só se sabe no jogo: o "/pvpfotos contar" (admin) converte-as
    -- e grava-as em data/clothing.json (extra). Ficam à venda como as outras; a n.º i de homem e de mulher são o mesmo par.
    -- Mulher: a peça com o mesmo número na coleção equivalente do mesmo DLC.
    -- Exemplo: Collections = { pants_1 = { m = { { 'mp_m_heist4', 1 } }, f = { { 'mp_f_heist4', 1 } } } }. Depois de convertidas,
    -- passa os números para List/Twins/Names (como as calças valentines/business2/gunrunning/heist4, 17/12/2026) e esvazia isto.
    Collections = {},
    Twins = {
        torso_1 = { [0] = 0, [1] = 2, [4] = 7, [5] = 5, [7] = 3, [11] = 156, [12] = 27, [15] = 15, [38] = 75, [57] = 89, [72] = 104, [76] = 70,
            [77] = 194, [79] = 72, [85] = 77, [86] = 9, [96] = 87, [113] = 106, [124] = 239, [125] = 122, [127] = 120, [144] = 86, [167] = 164,
            [185] = 187, [186] = 188, [191] = 34, [217] = 186, [228] = 41, [251] = 259, [264] = 353, [289] = 302, [306] = 316, [361] = 380,
            [426] = 456, [436] = 467, [536] = 580 },
        pants_1 = { [0] = 0, [43] = 1, [1] = 3, [4] = 109, [33] = 30, [5] = 168, [6] = 10, [9] = 45, [42] = 137, [20] = 23, [47] = 64, [64] = 66,
            [66] = 68, [84] = 86, [86] = 89, [87] = 90, [121] = 127, [168] = 53, [25] = 37, [132] = 139 },
        shoes_1 = { [1] = 3, [4] = 47, [114] = 49, [42] = 1, [6] = 14, [14] = 60, [62] = 65, [53] = 54, [81] = 25, [31] = 33, [32] = 157,
            [52] = 53, [56] = 37, [75] = 79, [148] = 156 },
        helmet_1 = { [0] = 0, [2] = 5, [120] = 119, [217] = 216, [4] = 4, [12] = 28, [13] = 20, [18] = 18, [39] = 38, [47] = 46, [55] = 56,
            [104] = 103, [107] = 106, [112] = 111, [116] = 115, [118] = 117, [124] = 123, [205] = 204 },
        chain_1 = { [0] = 0, [10] = 21, [42] = 36, [112] = 83, [113] = 84, [119] = 34, [129] = 99, [133] = 102, [147] = 116, [166] = 135 },
        glasses_1 = { [2] = 6, [5] = 11, [13] = 1, [16] = 24, [19] = 21, [25] = 27, [40] = 42, [52] = 54, [58] = 60 },
    },
    -- Casacos abertos que precisam de uma t-shirt própria: ao vestir o casaco, a t-shirt muda sozinha para esta
    -- (mesmo que não esteja em Only). Com qualquer outro casaco, uma t-shirt fora de Only volta a NoUndershirt.
    Undershirt = {
        m = { [3] = 0, [4] = 10, [7] = 0, [23] = 10, [77] = 10, [101] = 10, [127] = 0, [130] = 0, [167] = 0, [185] = 0 }, -- 10 = camisa (blazer/sobretudo), 0 = t-shirt
        f = { [1] = 72, [7] = 38, [35] = 72, [97] = 72, [120] = 72, [164] = 72, [187] = 72, [194] = 38, [353] = 72 }, -- 38 = blusa (blazer), 72 = t-shirt branca
    },
    NoUndershirt = 15,
    -- Roupa inicial de cada sexo: quem entra pela primeira vez (ou troca de sexo no Vestuário) fica com ela, e é grátis.
    -- A feminina é a equivalente da masculina (comparada pelas fotos): casaco raglan, sapatilhas baixas, sem t-shirt.
    Default = {
        m = { torso_1 = 38, tshirt_1 = 15, pants_1 = 1, shoes_1 = 1 }, -- Sweat Raglan, Calças Justas, Ténis Clássicos
        f = { torso_1 = 75, tshirt_1 = 15, pants_1 = 3, shoes_1 = 3 },  -- as equivalentes de mulher
    },
    -- Peças grátis além da por defeito (nos dois sexos). Casaco 15 = sem casaco.
    Free = { torso_1 = { 15 } },
    -- Nomes à mão (têm prioridade sobre os do GTA).
    Names = { ['cloth:m:torso_1:15'] = 'Sem casaco', ['cloth:f:torso_1:15'] = 'Sem casaco' },
    -- /pvpfotos: roupa de base do boneco das fotos (o mínimo possível, para só se ver a peça fotografada).
    -- Valores do GTA base; ajusta se alguma peça aparecer tapada.
    PhotoBase = {
        m = { torso_1 = 15, tshirt_1 = 15, arms = 3, pants_1 = 61, shoes_1 = 34, mask_1 = 0, chain_1 = 0 },
        f = { torso_1 = 15, tshirt_1 = 14, arms = 3, pants_1 = 15, shoes_1 = 35, mask_1 = 0, chain_1 = 0 },
    },
}

-- Nomes das peças (sem cores: muitas trocam de cor). Os pares de Config.Clothing.Twins recebem o mesmo nome
-- (shared/clothing.lua copia o da peça de homem para a de mulher). As peças só de mulher têm nome próprio em f.
do
    local N = {
        m = {
            torso_1 = { [0] = 'T-shirt Raglan', [1] = 'T-shirt Básica', [3] = 'Bomber Aberto', [4] = 'Blazer Clássico', [5] = 'Camisola de Alças',
                [6] = 'Casaco de Motard', [7] = 'Hoodie de Fecho', [9] = 'T-shirt às Riscas', [11] = 'Colete de Fato', [12] = 'Camisa de Botões',
                [23] = 'Blazer Casual', [26] = 'Camisa de Trabalho', [27] = 'Sobretudo Trespassado', [37] = 'Casaco Desportivo', [38] = 'Sweat Raglan',
                [57] = 'Camisola Raglan', [72] = 'Sobretudo Comprido', [76] = 'Gabardina', [77] = 'Casaco Comprido Aberto', [79] = 'Casaco Varsity',
                [84] = 'Sweat com Letras', [85] = 'Casaco de Botões', [86] = 'Hoodie', [96] = 'Hoodie Estampado', [101] = 'Blazer de Gala',
                [111] = 'Camisola de Manga Comprida', [113] = 'Casaco de Treino', [123] = 'Polo', [124] = 'Casaco de Campo', [125] = 'Casaco de Trabalho',
                [127] = 'Camisa de Flanela Aberta', [130] = 'Bomber com Logótipo', [144] = 'Camisa Social', [167] = 'Casaco Acolchoado',
                [185] = 'Parka Aberta', [186] = 'Colete Balístico', [191] = 'Casaco Militar Aberto', [217] = 'Parka', [228] = 'Casaco Tático',
                [233] = 'Casaco Militar', [251] = 'Casaco Utilitário', [264] = 'Casaco de Cabedal', [289] = 'Colete de Combate',
                [306] = 'Hoodie com Logótipo', [320] = 'Colete Acolchoado', [357] = 'Camisola de Basquetebol', [361] = 'Casaco Souvenir',
                [370] = 'Corta-Vento', [405] = 'Camisa Havaiana', [409] = 'Varsity com Logótipo', [426] = 'Casaco de Treino com Logótipo',
                [436] = 'Camisa de Manga Curta', [455] = 'Camisola Térmica', [481] = 'Casaco Simples', [536] = 'Casaco de Malha' },
            pants_1 = { [0] = 'Calças de Ganga', [1] = 'Calças Justas', [4] = 'Calças com Cinto', [5] = 'Calças de Fato de Treino', [6] = 'Calções',
                [9] = 'Calças Cargo', [14] = 'Boxers', [17] = 'Calções Cargo', [20] = 'Calças de Linho', [23] = 'Calças de Treino Clássicas',
                [33] = 'Joggers', [42] = 'Calções Largos', [43] = 'Calças de Ganga Largas', [46] = 'Calças Cargo com Joelheiras', [47] = 'Chinos',
                [64] = 'Calças de Treino Largas', [66] = 'Calças de Treino com Risca', [84] = 'Calças com Joelheiras', [87] = 'Calças Camufladas', [86] = 'Calças Cargo Camufladas Retas',
                [21] = 'Boxers de Corações', [24] = 'Calças de Fato Justas', [25] = 'Calças de Fato Clássicas', [132] = 'Calções de Basquetebol',
                [90] = 'Calças de Ganga Direitas', [121] = 'Calças Táticas', [153] = 'Calças de Fato', [168] = 'Calças Cargo Camufladas' },
            -- (corrigidos foto a foto: entre o 4 e o 24 os nomes estavam desfasados uma peça das fotos)
            shoes_1 = { [0] = 'Ténis Xadrez', [1] = 'Ténis Clássicos', [3] = 'Ténis Baixos', [4] = 'Ténis de Lona', [5] = 'Chinelos',
                [6] = 'Sandálias', [7] = 'Ténis de Cano Alto', [12] = 'Botas de Trabalho', [14] = 'Ténis Urbanos', [15] = 'Sapatos de Atacadores',
                [24] = 'Botas de Combate', [28] = 'Ténis com Picos', [31] = 'Ténis Desportivos', [32] = 'Ténis de Skate',
                [42] = 'Ténis Minimalistas', [52] = 'Botas de Cabedal', [53] = 'Botas Militares', [56] = 'Mocassins', [62] = 'Botas do Deserto',
                [75] = 'Ténis Grossos', [81] = 'Botas Curtas', [114] = 'Ténis Retro', [148] = 'Botas de Neve', [149] = 'Ténis de Basquetebol' },
            mask_1 = { [14] = 'Máscara de Hóquei', [15] = 'Máscara de Caveira', [16] = 'Máscara de Ferro', [29] = 'Máscara de Esqueleto',
                [36] = 'Respirador', [46] = 'Máscara de Gás', [51] = 'Lenço de Cara', [52] = 'Balaclava', [57] = 'Passa-Montanhas',
                [90] = 'Máscara de Tecido', [102] = 'Máscara Néon', [104] = 'Balaclava Estampada', [107] = 'Máscara Estampada',
                [111] = 'Bandana de Cara', [115] = 'Lenço do Deserto', [118] = 'Lenço Enrolado', [134] = 'Máscara Integral',
                [177] = 'Máscara de Gás Tática', [185] = 'Balaclava Aberta', [208] = 'Máscara de Demónio', [220] = 'Caveira Mexicana',
                [230] = 'Gola Térmica' },
            chain_1 = { [10] = 'Gravata', [18] = 'Gravata Fina', [30] = 'Cachecol de Malha', [42] = 'Fio com Pendente', [43] = 'Fio com Caveira',
                [74] = 'Fio Fino', [88] = 'Fio Grosso', [112] = 'Lenço Shemagh', [113] = 'Fio de Corda', [119] = 'Fio com Medalhão',
                [129] = 'Colar de Contas', [133] = 'Bolsas Táticas', [147] = 'Bolsas de Ombro', [151] = 'Lenço ao Pescoço', [166] = 'Cachecol',
                [179] = 'Fio Duplo', [186] = 'Fio com Chapa' },
            helmet_1 = { [0] = 'Protetores Auriculares', [2] = 'Gorro', [4] = 'Boné', [12] = 'Fedora', [13] = 'Chapéu de Cowboy', [14] = 'Bandana',
                [18] = 'Capacete de Mota', [39] = 'Capacete Militar', [47] = 'Capacete de Piloto', [55] = 'Boné de Aba Reta',
                [59] = 'Capacete de Soldado', [60] = 'Bandana Militar', [104] = 'Chapéu de Pescador', [107] = 'Boné Militar',
                [112] = 'Capacete de Combate', [116] = 'Capacete com Visão Noturna', [118] = 'Capacete com Visão Noturna Quádrupla',
                [120] = 'Gorro Justo', [124] = 'Capacete Tático', [166] = 'Boné Clássico', [205] = 'Capacete Tático com Rádio', [217] = 'Gorro de Malha' },
            glasses_1 = { [2] = 'Óculos de Sol', [5] = 'Óculos sem Aros', [8] = 'Óculos Desportivos', [12] = 'Óculos Aviador', [13] = 'Óculos Redondos',
                [16] = 'Óculos de Sol Retangulares', [19] = 'Óculos de Massa', [25] = 'Óculos de Esqui', [40] = 'Óculos de Proteção',
                [52] = 'Óculos de Neve', [58] = 'Óculos de Tiro' },
        },
        f = {
            torso_1 = { [1] = 'Casaco de Ganga Aberto', [6] = 'Blazer de Lapelas', [24] = 'Blazer Abotoado', [35] = 'Casaco Curto',
                [45] = 'Camisola Justa', [65] = 'Casaco com Gola de Pelo', [74] = 'Top Curto', [97] = 'Casaco Matelassê', [125] = 'T-shirt Larga',
                [169] = 'T-shirt Curta', [248] = 'Casaco com Pelo', [266] = 'Sweat Estampada', [458] = 'Casaco de Bolsos' },
            pants_1 = { [4] = 'Calças Arregaçadas', [124] = 'Calças de Trabalho' },
            shoes_1 = { [0] = 'Sabrinas', [2] = 'Botas de Pelo', [9] = 'Botas Altas', [10] = 'Ténis de Plataforma', [11] = 'Ténis Altos',
                [13] = 'Sapatos Rasos', [77] = 'Botas de Salto', [78] = 'Ténis Leves' },
            chain_1 = { [9] = 'Lenço Shemagh Largo', [12] = 'Colar de Pérolas' },
            helmet_1 = { [6] = 'Boina de Pala', [14] = 'Boina', [149] = 'Capacete com Auscultadores' },
            glasses_1 = { [9] = 'Óculos Finos' },
        },
    }
    for sex, slots in pairs(N) do
        for key, names in pairs(slots) do
            for n, name in pairs(names) do
                local id = ('cloth:%s:%s:%d'):format(sex, key, n)
                Config.Clothing.Names[id] = Config.Clothing.Names[id] or name
            end
        end
    end
end

Config.Settings = {
    Defaults = { killSound = true, killSoundId = 'perfect', language = 'pt', weather = 'EXTRASUNNY', hour = 12, friendRequests = true, boostFps = false, hitmarker = true, killName = true, radioVolume = 60, radioClicks = true, keys = {} }, -- radio*: pma-voice -- hitmarker: números de dano (client/hitmarker.lua) -- killName: "KILLED nome" ao matar (client/killx.lua) -- keys: Config.Keys (servidor completa e valida) -- language: shared/lang.lua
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
    -- Sons de kill: são itens ('sound:<id>' no inventário), obtidos no passe. free = todos têm (o som por defeito).
    KillSounds = {
        { id = 'perfect', label = 'Perfeito', name = 'CHECKPOINT_PERFECT', set = 'HUD_MINI_GAME_SOUNDSET', free = true },
        { id = 'beep',    label = 'Bip',      name = 'Beep_Red',           set = 'DLC_HEIST_HACKING_SNAKE_SOUNDS' },
        { id = 'success', label = 'Sucesso',  name = 'Hack_Success',       set = 'DLC_HEIST_BIOLAB_PREP_HACKING_SOUNDS' },
        { id = 'bell',    label = 'Sino',     name = 'TIMER_STOP',         set = 'HUD_MINI_GAME_SOUNDSET' },
        { id = 'mission', label = 'Missão',   name = 'Mission_Pass_Notify', set = 'DLC_HEISTS_GENERAL_FRONTEND_SOUNDS' },
    },
}

-- Desafios: todos têm os mesmos (sorteados por dia/semana, UTC; a semana começa à segunda). Contam no fim de cada
-- partida terminada (quem abandona não conta). stat: kills, headshots, assists, matches, wins, mvps,
-- kills_pistol, kills_primary, kills_melee (categoria da arma em shared/weapons.lua). Recompensa: XP do passe.
-- crate = true: além do XP, dá uma caixa (a primeira de Store.Crates, server/admin.lua: a Amberforge).
-- PremiumDaily/PremiumWeekly: desafios extra (do mesmo sorteio) que só quem tem o passe premium pode resgatar.
-- Teclas de jogo, mudadas pelo jogador nas Definições (o FiveM não deixa um script mudar as do menu do GTA, por isso
-- o pvp lê as teclas ele próprio). Options: tecla → controlo do GTA (grupo 0) que essa tecla carrega por defeito.
-- De fora: movimento (WASD, Espaço, Shift), R (recarregar), T (chat), N (voz), F8 (consola), Esc/Enter.
-- Comprar Coins (janela que abre ao carregar nas Coins no topo do lobby). Cada botão abre o link na Tebex,
-- onde o pagamento é feito; as Coins só entram pelo comando da Tebex no servidor, nunca pela NUI.
-- tebexId: id do pacote na Tebex (também usado no resgate de códigos). bonus: Coins extra (só para mostrar). tag: etiqueta opcional.
-- Na Tebex, cada pacote corre na consola "clutch_coins {id} <coins + bonus> {transaction}" ao comprar e
-- "clutch_coins_revoke {id} <coins + bonus> {transaction}" em refund/chargeback (server/tebex.lua).
Config.TebexStore = 'https://a-tua-loja.tebex.io' -- URL base da loja Tebex
Config.CoinPackages = {
    { id = 'c500',   tebexId = 7887734, coins = 500,   bonus = 0,    price = '4,99 €' },
    { id = 'c1100',  tebexId = 7887743, coins = 1000,  bonus = 100,  price = '9,99 €' },
    { id = 'c2400',  tebexId = 7887747, coins = 2000,  bonus = 400,  price = '19,99 €', tag = 'Popular' },
    { id = 'c6500',  tebexId = 7887748, coins = 5000,  bonus = 1500, price = '49,99 €' },
    { id = 'c14000', tebexId = 7887749, coins = 10000, bonus = 4000, price = '99,99 €', tag = 'Melhor valor' },
}
-- Link de cada pacote: <loja>/package/<tebexId> (pode pôr-se url = '...' à mão num pacote).
for _, pack in ipairs(Config.CoinPackages) do
    pack.url = pack.url or ('%s/package/%d'):format(Config.TebexStore, pack.tebexId)
end

Config.Keys = {
    Options = {
        ['1'] = 157, ['2'] = 158, ['3'] = 160, ['4'] = 164, ['5'] = 165, ['6'] = 159, ['7'] = 161, ['8'] = 162, ['9'] = 163,
        B = 29, G = 47, H = 74, K = 311, L = 182, Y = 246, U = 303, X = 73, Z = 20, M = 244, Q = 44, E = 38, C = 26, F = 23,
        TAB = 37, CAPS = 137, LEFTALT = 19, LEFTCTRL = 36,
        F1 = 288, F2 = 289, F3 = 170, F5 = 166, F6 = 167, F7 = 168, F9 = 56, F10 = 57,
    },
    Binds = {
        { id = 'buy', label = 'Menu de compra', default = 'B' },
        { id = 'primary', label = 'Arma principal', default = '1' },
        { id = 'pistol', label = 'Arma secundária', default = '2' },
        { id = 'knife', label = 'Faca', default = '3' },
        { id = 'adrenaline', label = 'Adrenalina', default = '4' },
        { id = 'vest', label = 'Colete', default = '5' },
        { id = 'medkit', label = 'Medkit', default = '6' },
        { id = 'scoreboard', label = 'Tabela da partida', default = 'TAB', hold = true },
        { id = 'radio', label = 'Falar na rádio', default = 'LEFTALT', hold = true },
        { id = 'ping', label = 'Marcar (ping)', default = 'Z' }, -- marca para onde se aponta; aparece aos colegas da equipa
    },
}

Config.Challenges = {
    Daily = 3,
    Weekly = 3,
    PremiumDaily = 2,
    PremiumWeekly = 2,
    Pool = {
        daily = {
            { id = 'd_kills',   label = 'Faz 15 kills',                 stat = 'kills',        goal = 15, xp = 250 },
            { id = 'd_hs',      label = 'Faz 5 headshots',              stat = 'headshots',    goal = 5,  xp = 250 },
            { id = 'd_matches', label = 'Joga 2 partidas',              stat = 'matches',      goal = 2,  xp = 200 },
            { id = 'd_win',     label = 'Ganha 1 partida',              stat = 'wins',         goal = 1,  xp = 300 },
            { id = 'd_assists', label = 'Faz 6 assistências',           stat = 'assists',      goal = 6,  xp = 200 },
            { id = 'd_pistol',  label = 'Faz 5 kills com pistolas',     stat = 'kills_pistol', goal = 5,  xp = 250 },
        },
        weekly = {
            { id = 'w_kills',   label = 'Faz 120 kills',                       stat = 'kills',         goal = 120, xp = 1000, crate = true },
            { id = 'w_hs',      label = 'Faz 40 headshots',                    stat = 'headshots',     goal = 40,  xp = 1000, crate = true },
            { id = 'w_wins',    label = 'Ganha 8 partidas',                    stat = 'wins',          goal = 8,   xp = 1200, crate = true },
            { id = 'w_mvp',     label = 'Sê MVP 3 vezes',                      stat = 'mvps',          goal = 3,   xp = 1200, crate = true },
            { id = 'w_primary', label = 'Faz 80 kills com armas principais',   stat = 'kills_primary', goal = 80,  xp = 1000, crate = true },
            { id = 'w_matches', label = 'Joga 15 partidas',                    stat = 'matches',       goal = 15,  xp = 800, crate = true },
        },
    },
}

-- Passe de batalha (um por temporada). Nível = XP // XpPerLevel. Cada nível tem recompensa grátis e premium
-- (coins = Coins; item = skin da loja (shared/shop.lua), som de kill ou peça de roupa 'cloth:m:...'; crate = caixa: a primeira de Store.Crates, a Amberforge).
-- O premium compra-se com Coins.
Config.BattlePass = {
    XpPerLevel = 1000,
    MatchXp = 100,  -- por partida terminada
    WinXp = 150,    -- extra por vitória
    PremiumPrice = 1200, -- ≈ 10 €
    PremiumWeaponXp = 1.5, -- com o premium, as armas ganham XP x1.5
    Levels = {},
}
do
    -- Skins premium (pacote Winter Gala, exclusivo do passe: nunca aparece na loja) nos níveis 5/15/20.
    -- Premium: caixas nos níveis 3/7/11/13/18 (alternadas), roupa nos 2/10/14/19 e 120 Coins nos outros 6 níveis (720 Coins).
    local crates = { [3] = 'amberforge', [7] = 'candyrush', [11] = 'amberforge', [13] = 'candyrush', [18] = 'amberforge' }
    local skins = { [5] = 'skin:pistol:gala', [15] = 'skin:combatpdw:gala', [20] = 'skin:advancedrifle:gala' }
    -- Grátis: 25 Coins nos níveis 1/2/7/9/14/17/19, 75 nos 5/10/15 e 100 no 20 = 500 Coins no total.
    -- Sons de kill (Config.Settings.KillSounds): grátis nos níveis 6 e 12, premium nos 9 e 17.
    local sounds = { free = { [6] = 'sound:beep', [12] = 'sound:bell' }, premium = { [9] = 'sound:success', [17] = 'sound:mission' } }
    -- Roupa (unissexo: a peça de homem dá também a equivalente de mulher, Config.Clothing.Twins / SameNumber).
    -- Grátis: Calças Cargo (4), Ténis Retro (11), Parka Urbana (16). Premium: Chapéu Boonie (2), Medalhão (10, Rara),
    -- Casaco Panther (14, Épica), Máscara Cerberus (19, Lendária).
    local clothes = {
        free = { [4] = 'cloth:m:pants_1:87', [11] = 'cloth:m:shoes_1:75', [16] = 'cloth:m:torso_1:185' },
        premium = { [2] = 'cloth:m:helmet_1:104', [10] = 'cloth:m:chain_1:129', [14] = 'cloth:m:torso_1:361', [19] = 'cloth:m:mask_1:177' },
    }
    for level = 1, 20 do
        Config.BattlePass.Levels[level] = {
            free = sounds.free[level] and { item = sounds.free[level] } or clothes.free[level] and { item = clothes.free[level] } or level % 5 == 3 and { crate = true } or { coins = level == 20 and 100 or level % 5 == 0 and 75 or 25 }, -- caixas nos níveis 3, 8, 13, 18
            premium = sounds.premium[level] and { item = sounds.premium[level] } or clothes.premium[level] and { item = clothes.premium[level] } or skins[level] and { item = skins[level] } or crates[level] and { crate = crates[level] } or { coins = 120 },
        }
    end
    local premiumCoins, freeCoins = 0, 0
    for _, l in ipairs(Config.BattlePass.Levels) do
        premiumCoins = premiumCoins + (l.premium.coins or 0)
        freeCoins = freeCoins + (l.free.coins or 0)
    end
    assert(premiumCoins <= 1200, 'BattlePass: o premium dá mais de 1200 Coins')
    assert(freeCoins == 500, 'BattlePass: a linha grátis tem de dar 500 Coins (dá ' .. freeCoins .. ')')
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

    -- Barra de topo do lobby: 'nova' (ícones + botão JOGAR ao centro) ou 'classica' (abas com texto, a de antes).
    NavStyle = 'nova',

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
    -- escolhe a inicial; um campo com "camera" usa a sua). No editor o PED fica de pé, sem animação.
    -- lookX: metros para o lado do ponto para onde a câmara olha (negativo = lado esquerdo do PED).
    EditCameras = {
        { id = 'body', label = 'Corpo', offset = vec3(0.0, 3.7, 1.0), lookAt = 0.95, fov = 40.0 },
        { id = 'face', label = 'Cara', offset = vec3(0.0, 0.95, 1.68), lookAt = 1.65, fov = 30.0 },
        { id = 'torso', label = 'Tronco', offset = vec3(0.0, 1.65, 1.35), lookAt = 1.25, fov = 36.0 },
        { id = 'legs', label = 'Pernas', offset = vec3(0.0, 1.9, 0.75), lookAt = 0.6, fov = 36.0 },
        { id = 'wrist', label = 'Pulso', offset = vec3(-0.45, 0.9, 0.95), lookAt = 0.85, lookX = -0.25, fov = 30.0 },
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
    PartySplit = 'A tua party foi separada para a partida começar. No fim voltam a estar juntos no lobby.',
    NotInMatch = 'Não estás numa fase de escolha de mapa.',
    NotYourTurn = 'Não é a vez da tua equipa.',
    VetoVotesUsed = 'Já usaste os teus 2 votos. Clica num mapa votado para tirar o voto.',
    InvalidMap = 'Mapa inválido.',
    MatchCancelledLeft = '%s saiu. Partida cancelada.',
    MatchRequeued = 'Nem todos aceitaram a partida. Voltaste à fila.',
    MatchNotAccepted = 'Não aceitaste a partida. Saíste da fila.',
    MatchNotAccepting = 'Esta partida já não está à espera de aceitação.',
    AltWaiting = 'Continuas na fila à espera de uma partida normal.',
    AltCancelled = 'A partida alternativa não arrancou. Continuas na fila no mesmo lugar.',
    AltUpgraded = 'Apareceram jogadores suficientes: a formar a partida normal.',
    FillExpired = 'Este pedido já não está disponível.',
    FillTaken = 'A vaga já foi preenchida. Continuas na tua fila.',
    FillMoved = 'Entraste na fila do %s para completar uma partida.',
    FillLeaderMoved = 'O líder aceitou completar uma partida de %s. O grupo mudou de fila.',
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
    SidesSwapped = 'Intervalo: as equipas trocaram de lado e o dinheiro voltou ao inicial.',
    TournamentSwapped = 'As equipas trocaram de lado.', -- torneio (shared/tournament_rules.lua): sem dinheiro
    TournamentPistolOnly = 'Nesta ronda só há Pistola .50.',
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
    ChallengeDone = 'Recompensa resgatada: %s (+%d XP)',
    ChallengeReady = 'Desafio concluído: %s. Resgata a recompensa no lobby.',
    ChallengeNotReady = 'Este desafio ainda não está concluído ou já foi resgatado.',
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
    VipBought = '%s ativo até %s.',
    VipEnded = 'O teu VIP acabou: o que não tens voltou ao padrão.',
    VipMax = 'Já tens o máximo de tempo acumulado neste VIP.',
    Purchased = 'Compraste %s.',
    PurchaseFailed = 'A compra falhou. Não foram descontadas Coins.',
    CoinsReceived = 'Recebeste %d Coins.',
    TebexThanks = 'Recebeste %d Coins, obrigado pelo apoio!',
    TebexRedeemed = 'Código resgatado: recebeste %d Coins.',
    TebexBadCode = 'Código inválido. Copia o ID da transação (tbx-…) do email da Tebex.',
    TebexNotPaid = 'Este pagamento ainda não está concluído na Tebex. Tenta daqui a uns minutos.',
    TebexRefunded = 'Esta compra foi reembolsada ou cancelada.',
    TebexAlready = 'Este código já foi entregue.',
    TebexNoCoins = 'Esta compra não tem pacotes de Coins.',
    TebexUnavailable = 'O resgate não está disponível de momento. Tenta mais tarde.',
    NotOwned = 'Não tens este item.',
    Equipped = 'Skin equipada.',
    Unequipped = 'Skin removida.',
    WeaponLevelUp = '%s subiu para o nível %d.',
    AttachmentLocked = 'Desbloqueia no nível %d da arma.',
    SkinsReceived = 'Recebeste %d skin(s) de armas.',
    CrateReceived = 'Caixa aberta: recebeste %s (%s).',
    PackOwned = 'Já tens todas as peças deste pacote.',
    StoreSaved = 'Loja atualizada.',
    BoxReceived = 'Recebeste uma caixa: %s. Abre-a no Inventário.',
    BoxesReceived = 'Recebeste %d caixas: %s. Abre-as no Inventário.',
    CrateUnknown = 'Essa caixa não existe.',
    GiveBoxUsage = 'Usa: /darcaixa <id único do jogador> <%s> [quantidade 1-100]',
    GiveBoxCount = 'A quantidade tem de ser de 1 a 100.',
    GiveBoxDone = 'Deste %d× %s a %s.',
    DropUsage = 'Usa: /pvpdrop <id único do jogador> [1-4]',
    DropDone = 'Drop de teste dado a %s: %s.',
    ClothNotToday = 'Esta peça não está na tua loja de hoje.',
    BoxNone = 'Não tens nenhuma caixa destas.',
    CodeInvalid = 'Código inválido.',
    CodeNotStarted = 'Este código ainda não está ativo.',
    CodeExpired = 'Este código já expirou.',
    CodeUsed = 'Já usaste este código.',
    CodeSoldOut = 'Este código já esgotou.',
    CodeRedeemedList = 'Código ativado: %s.',
    CodeRedeemed = 'Código ativado: recebeste %d caixas (%s) e %d chaves grátis.',
    CodeRedeemedBoxes = 'Código ativado: recebeste %d caixas (%s).',
    StoreInvalid = 'Dados inválidos: verifica o id (letras, números, _ ou -), o nome, o preço, a data e as peças.',
    StoreLastBundle = 'Tem de ficar pelo menos um pacote de skins.',
    StoreSaveFailed = 'Não foi possível gravar data/shop.json.',
    CrateEmpty = 'Já tens tudo o que esta caixa pode dar.',
    ClothingNotOwned = 'Tens vestida uma peça que ainda não tens. Compra-a ou troca-a antes de guardar.',
    WeaponLevelSet = 'As tuas armas foram colocadas no nível %d.',
    EditUnavailable = 'Só podes editar o personagem quando estás disponível no lobby.',
    SkinSaved = 'Personagem guardado.',
    SkinSaveFailed = 'Não foi possível guardar o personagem. Tenta outra vez.',

    -- Admin
    NoPermission = 'Não tens permissão.',
    MatchCancelled = 'A partida foi terminada por um administrador. Não conta para o rank.',
    MatchCancelledCheater = 'Havia um jogador com batota nesta partida. Foi cancelada e não conta para o rank.',
    MatchCancelledTitle = 'PARTIDA CANCELADA',
    MatchNotFound = 'Essa partida já não está a decorrer.',
    AdminMatchEnded = 'Partida terminada.',
    AdminKicked = '%s foi expulso do servidor.',
    AdminBanned = '%s foi banido (Ban ID #%s).',
    AdminUnbanned = '%s foi desbanido.',
    AdminNotBanned = 'Esse jogador não está banido.',
    AdminNewReport = 'Novo report contra %s. Vê a aba Admin.',
    ClipMissing = 'Este report não tem clip.',
    AdminReportClosed = 'Report marcado como resolvido.',
    WarningUsage = 'Uso: /aviso <mensagem>',
    WarningEmpty = 'Escreve a mensagem do aviso.',
    WarningSent = 'Aviso enviado a todos os jogadores.',
    ReportNotFound = 'Esse report já não existe ou já foi resolvido.',
    AdminCannotTarget = 'Não podes fazer isso a um administrador.',
    -- Restart agendado (server/restart.lua)
    RestartTitle = 'RESTART DO SERVIDOR',
    RestartInMinutes = 'O servidor vai reiniciar daqui a %d minutos.',
    RestartInOne = 'O servidor vai reiniciar daqui a 1 minuto. Termina o que estás a fazer.',
    RestartAnnounced = 'Foi agendado um restart do servidor daqui a %d minutos.',
    RestartCancelledAll = 'O restart do servidor foi cancelado.',
    RestartKick = 'O servidor está a reiniciar. Volta a entrar daqui a 1 ou 2 minutos.',
    RestartScheduled = 'Restart agendado. Os jogadores vão ser avisados 30, 15, 5 e 1 minuto antes.',
    RestartCancelled = 'Restart cancelado.',
    RestartNone = 'Não há nenhum restart agendado.',
    RestartInvalid = 'Escolhe uma hora entre 1 minuto e 7 dias a partir de agora.',
    RestartRunning = 'O servidor já está a reiniciar.',
    AdminNotOnline = 'Esse jogador não está ligado.',
    AdminBusy = 'Sai da fila e do grupo antes de fazeres isso.',
    KickMessage = 'Foste expulso do servidor. Motivo: %s',
    BanMessage = 'Estás banido do Clutch PVP (Ban ID #%s). Motivo: %s. %s Para recorrer, indica o Ban ID.',
    BanPermanent = 'Ban permanente.',
    BanUntil = 'Termina a %s.',
}

-- Anti-batota (server/anticheat.lua + client/anticheat.lua). Cada deteção tem um castigo e quantas vezes tem de
-- acontecer (strikes) dentro de Window segundos até ele ser aplicado. Castigos: 'log' (só aviso na aba Admin e no
-- Discord), 'kick' (expulsa) ou 'ban' (BanHours; 0 = permanente). A staff (moderadores/admins) nunca é castigada.
-- O que dá para bloquear no servidor (explosões, dar armas, tirar tarefas, fogo…) é SEMPRE bloqueado, seja qual for o castigo.
Config.Anticheat = {
    Enabled = true,
    -- Temporário (21/12), pedido do Antonio: nenhuma deteção expulsa nem bane, todas só reportam (aba Admin e Discord).
    -- Para repor os castigos de cada deteção (action), voltar a pôr false.
    ReportOnly = true,
    BanHours = 0,          -- duração dos bans automáticos (0 = permanente; 1, 24, 168 ou 720 também servem)
    Window = 60,           -- segundos em que as deteções de um jogador se somam
    Heartbeat = 15,        -- o client dá sinal de vida a cada N segundos…
    HeartbeatTimeout = 90, -- …e sem sinal durante isto (depois do primeiro) conta como anti-batota parado
    Detections = {
        -- Certezas: o jogo nunca faz isto sozinho
        honeypot   = { action = 'ban',  strikes = 1, label = 'Evento de menu de batota' },
        -- Explosões: são TODAS canceladas no servidor (ninguém leva dano), por isso só se regista. Dar tiros numa bomba
        -- de gasolina manda uma explosão do próprio jogador (18/12: dava ban a quem o fazia).
        explosion  = { action = 'log',  strikes = 3, label = 'Explosão criada pelo jogador' },
        giveweapon = { action = 'ban',  strikes = 1, label = 'Dar/tirar armas a outro jogador' },
        badweapon  = { action = 'ban',  strikes = 1, label = 'Arma que não existe no servidor' },
        injection  = { action = 'ban',  strikes = 1, label = 'Recurso injetado no jogo' },
        cleartasks = { action = 'kick', strikes = 1, label = 'Congelar/derrubar outro jogador (ClearPedTasks)' },
        fire       = { action = 'log',  strikes = 3, label = 'Fogo criado pelo jogador' }, -- carros a arder também mandam isto
        projectile = { action = 'kick', strikes = 1, label = 'Projétil de arma não entregue' },
        -- Estado do próprio jogador durante a partida (lido no servidor e no client)
        godmode    = { action = 'ban',  strikes = 2, label = 'Godmode (invencível)' },
        godmodesrv = { action = 'log',  strikes = 3, label = 'Godmode (lido no servidor)' }, -- novo a 19/12: por validar
        health     = { action = 'kick', strikes = 2, label = 'Vida/colete acima do máximo ou a subir sozinho' },
        weapon     = { action = 'kick', strikes = 2, label = 'Arma na mão que o servidor não entregou' },
        damage     = { action = 'ban',  strikes = 2, label = 'Multiplicador de dano alterado' },
        invisible  = { action = 'kick', strikes = 3, label = 'Invisível em partida' },
        noclip     = { action = 'kick', strikes = 3, label = 'NoClip / a voar' },
        speed      = { action = 'kick', strikes = 4, label = 'Velocidade impossível a pé' },
        teleport   = { action = 'kick', strikes = 3, label = 'Teletransporte' },
        ragdoll    = { action = 'log',  strikes = 3, label = 'Pedido de ragdoll a outro jogador' },
        killmenu   = { action = 'kick', strikes = 5, label = 'Tiros com arma que não está na mão (menu de kill)' },
        ptfx       = { action = 'log',  strikes = 5, label = 'Efeitos de partículas em rede' },
        heartbeat  = { action = 'kick', strikes = 1, label = 'Anti-batota parado no client' },
        -- Mira (19/12): heurísticas novas, só report (com clip) até serem validadas no servidor ao vivo.
        magicbullet = { action = 'log', strikes = 6, label = 'Magic bullet (acertos sem linha de vista)' }, -- 20/12: 4→6 e raios novos
        silentaim   = { action = 'log', strikes = 4, label = 'Silent aim (acertos para onde não está virado)' },
        aimbot      = { action = 'log', strikes = 1, label = 'Aimbot (percentagem de headshots anormal)' },
        aimsnap     = { action = 'log', strikes = 3, label = 'Aimbot (mira a saltar para o alvo antes de acertar)' },
        resource   = { action = 'kick', strikes = 1, label = 'Recurso do servidor parado no client' },
    },
    Limits = {
        MaxHealth = 200,       -- vida máxima de um jogador
        MaxArmour = 100,
        HealthRegen = 15,      -- subida de vida aceite entre duas leituras (1 s) sem usar consumível (a adrenalina dá 10)
        FootSpeed = 14.0,      -- m/s na horizontal a pé (sprint com adrenalina ≈ 9,5)
        RiseSpeed = 9.0,       -- m/s a subir a pé
        Teleport = 80.0,       -- metros num segundo a pé; num veículo conta VehicleFactor×
        VehicleFactor = 2.5,
        FloatTime = 2500,      -- ms parado no ar (sem cair nem saltar) até contar como NoClip
        DamageModifier = 1.05, -- multiplicador de dano acima disto = batota (o jogo usa 1,0)
    },
    -- Mira e anti-ESP (server/anticheat.lua secção 4, client/anticheat.lua)
    Aim = {
        -- 21/12 (Antonio): a gravação do ecrã dos suspeitos dava quebras de fps → desligada. Os reports continuam, sem clip.
        Clips = false,
        CullRadius = 250.0,     -- anti-ESP: numa ronda, vivo, só se recebe quem está a menos disto (0 = normal do OneSync, 424 m)
        SilentAngle = 60.0,     -- graus entre para onde o atirador está virado e a vítima (visto no jogo da vítima); 21/12: era 75
        -- Aimbot por headshots. 21/12: com o antitank um tiro na cabeça mata, por isso um aimbot faz 1 acerto por kill e
        -- nunca chegava aos 25 acertos de antes numa partida (o Antonio testou com aimbot no máximo e não houve report).
        HeadshotMinHits = 8,    -- acertos em jogadores na partida antes de contar a percentagem…
        HeadshotRatio = 0.7,    -- …e a partir desta fração na cabeça conta (tiros no corpo precisam de vários acertos)
        RecordMinHits = 3,      -- começa a gravar o ecrã a partir de 3 acertos com RecordRatio na cabeça
        RecordRatio = 0.5,
        SnapAngle = 35.0,       -- aimbot de câmara: graus que a mira roda nos ~80 ms antes de um tiro que acerta
        SnapWindow = 80,
        RecordSeconds = 120,    -- o suspeito grava durante isto depois do último sinal
        ClipSeconds = 10,       -- duração do clip guardado no report
        ClipFps = 8,            -- 20/12 (Antonio): mais fluido; era 3. Cada captura custa uns ms ao suspeito, por isso não mais.
        ClipWidth = 480,
        ClipQuality = 0.4,
        MaxFrames = 110,        -- (ClipSeconds + 2) × ClipFps = 96, com folga
        MaxFrameBytes = 90000,
        MaxClipBytes = 4000000,
        ClipDays = 30,          -- clips mais antigos são apagados no arranque
        ClipKinds = { magicbullet = true, silentaim = true, aimbot = true, aimsnap = true },
    },
    -- Eventos que só menus de batota disparam (de recursos que este servidor NÃO tem). Disparar um = honeypot.
    -- Nunca pôr aqui eventos de recursos instalados (es_extended, esx_skin, ox_lib, pma-voice…).
    Honeypots = {
        'esx_ambulancejob:revive', 'esx_ambulancejob:setDeathStatus', 'esx_policejob:handcuff', 'esx_policejob:drag',
        'esx_policejob:putInVehicle', 'esx_billing:sendBill', 'esx_society:withdrawMoney', 'esx_society:depositMoney',
        'esx_vehicleshop:setVehicleOwned', 'esx_dmvschool:addLicense', 'esx_truckerjob:pay', 'esx_garbagejob:pay',
        'esx_jailer:sendToJail', 'esx_mecanojob:onNPCJobCompleted', 'esx_drugs:startHarvestCoke', 'esx_jobs:startWork',
        'esx_banksecurity:pay', 'esx_moneywash:washMoney', 'lscustoms:payGarage', 'vrp_slotmachine:server:2',
        'esx_slotmachine:sv:2', 'esx_blanchisseur:washMoney', 'esx_carthief:pay', 'esx_gopostaljob:pay',
        'esx_pizza:pay', 'esx_godirtyjob:pay', 'esx_fueldelivery:pay', 'esx-qalle-jail:jailPlayer',
        'pvp:admin:giveCoins', 'pvp:giveMoney', 'pvp:server:addCoins', 'pvp:setAdmin',
    },
}

-- Painel da staff para ver os ecrãs (server/screens.lua, client/screens.lua, staff/index.html).
-- Site: http://<ip-do-servidor>:30120/pvp/painel/ (ou o endereço do convar pvp_painel_url). Entrada por IP, sem login:
-- só entra quem abre o site de um IP de staff. Os IPs vêm da base de dados (pvp_player_ids das contas com o grupo
-- admin ou moderator no ESX, vistos nos últimos StaffIpDays dias), mais os da staff ligada agora.
-- Só se pedem capturas enquanto houver alguém com o painel aberto.
Config.Screens = {
    Enabled = true,
    ThumbEvery = 5,        -- segundos entre capturas de cada jogador (miniaturas)
    ThumbWidth = 384,      -- largura da miniatura em px (a altura segue o ecrã)
    ThumbQuality = 0.5,    -- 0-1 (webp)
    LiveWidth = 720,       -- largura no vídeo ao vivo (imagens mais pequenas chegam melhor com o servidor cheio)
    LiveQuality = 0.55,
    LiveMaxFps = 6,        -- imagens por segundo no vídeo ao vivo (no máximo; depende da internet do jogador)
    MaxLive = 2,           -- jogadores em vídeo ao vivo ao mesmo tempo (no servidor todo)
    -- Ao vivo no painel de administração: vídeo por WebRTC, direto do jogador para o browser (não passa pelo servidor).
    -- Se não ligar em ~12 s, o painel volta às imagens de cima (LiveWidth/LiveMaxFps).
    -- Qualidades que se escolhem no painel (largura em px, fps, teto do débito em kb/s). Cada imagem do vídeo obriga o
    -- jogo do jogador a copiar o ecrã da placa gráfica e a codificá-lo: quanto maior a largura, mais quebras de fps
    -- (a 1280 px houve quebras a 21/12). O browser do jogo ainda baixa sozinho se a internet não aguentar.
    RtcPresets = {
        alta  = { width = 1280, fps = 30, kbps = 3500 },
        media = { width = 960,  fps = 30, kbps = 2200 },
        leve  = { width = 640,  fps = 30, kbps = 1200 },
    },
    RtcDefault = 'media',
    RtcIce = { 'stun:stun.l.google.com:19302', 'stun:stun.cloudflare.com:3478' },
    Roles = { '1582440647976288366', '1582530441448263802' }, -- Owner, Staff (cargos do Discord; usados pelo /staff do bot)
    StaffGroups = { 'admin', 'moderator' }, -- grupos do ESX (users.group) que contam como staff
    StaffIpDays = 30,      -- IPs de staff vistos há mais tempo do que isto deixam de entrar
    IpLinkDays = 30,       -- IP registado com o link do Discord (/staff painel) entra durante estes dias
    MaxImageKB = 400,      -- imagem maior que isto é recusada
}
