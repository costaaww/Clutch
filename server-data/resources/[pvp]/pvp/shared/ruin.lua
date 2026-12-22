-- Modo Ruína: mundo aberto com a identidade do Clutch. Entra-se na MAIN (um interior sem saída a pé) e o teleporte leva
-- às safe zones do mapa, cada uma com os NPCs GERAL (banco, loja, stashes e garagem), TELEPORTAR e LOBBY. O STAND fica no
-- MOTEL. O inventário (TAB, atalhos 1–5), o dinheiro da mão, os stashes e as malas no chão são do ox_inventory, que só
-- funciona aqui: grelha em ox_inventory/data/grid.lua, itens em data/items.lua, armas em data/weapons.lua; as regras
-- estão em server/ruin_inv.lua. O peso máximo do jogador é o Config.MaxWeight do es_extended.
-- O dinheiro do banco (server/ruin_bank.lua) não se perde ao morrer; o da mão e o sujo são itens e podem ser roubados.
-- Quem morre fora de uma safe zone fica no chão DownSeconds e os outros podem revistá-lo, revivê-lo ou carregá-lo.
-- Os carros não são itens: compram-se no stand e ficam na garagem do jogador (nunca se perdem).
-- Config.Ruin é usado no servidor (que decide tudo) e no client (zonas, NPCs, stashes e textos).
-- Por agora só a staff entra (StaffOnly). Os avisos são sempre os nativos do GTA (feed, ajuda e textos 3D).
Config.Ruin = {
    Enabled = true,
    StaffOnly = true,       -- só Admin.IsMod entra (o botão do Jogar só aparece à staff)
    Bucket = 7777,          -- routing bucket do mundo da Ruína (todos juntos, sem população do GTA)
    StartBank = 50000,      -- dinheiro no banco de quem entra pela primeira vez (na mão começa-se com 0)
    BankSeconds = 2,        -- barra de abrir o banco
    StashSlots = 700,       -- células do stash (7 de largura)
    StashMaxWeight = 5000,  -- kg do stash
    SquadMax = 4,           -- jogadores por squad dentro da Ruína
    CrewMax = 25,           -- membros por crew (as crews ficam gravadas; na mesma crew há fogo amigo e não há blips)
    CrewName = { Min = 3, Max = 20 }, -- caracteres no nome de uma crew
    CrewClothes = 10,       -- roupas guardadas por crew
    CrewInviteMinutes = 10, -- um convite para uma crew vale este tempo
    SafeRadius = 100.0,
    SafeHeight = 20.0,      -- metros acima e abaixo do centro da safe zone que ainda contam
    ExitInvincible = 5,     -- segundos invencível (meio transparente) ao sair de uma safe zone
    CombatSeconds = 5,      -- depois de disparar fora de uma safe zone: está em combate (não volta ao lobby)
    RespawnSeconds = 4,     -- morrer numa safe zone: renasce logo a seguir
    DownSeconds = 30,       -- morrer fora de uma safe zone: fica no chão este tempo (sem câmara) e depois E para renascer
    DownMaxSeconds = 180,   -- renasce sozinho se ao fim disto ainda não carregou no E
    RobSeconds = 5,         -- barra de revistar um corpo (o inventário do morto)
    RobRange = 3.0,         -- metros até ao corpo para revistar, reviver ou carregar
    ReviveSeconds = 10,     -- barra de reviver quem está no chão (levanta-se ali, com a vida cheia e sem colete)
    KillfeedRange = 500.0,  -- metros a que se vê uma morte no killfeed
    RecentKillers = 5,      -- quantos mostra o /mortes
    BagSeconds = 180,       -- quem sai do jogo fora de uma safe zone deixa as coisas numa mala, que fica lá este tempo
    KeepOnQuit = { 'armour', 'bandage', 'medkit', 'energetico' }, -- menos isto, que fica com ele
    -- Dano de cada arma (1.0 = o do GTA). Os socos não tiram vida.
    WeaponDamage = { weapon_pistol50 = 0.39, weapon_sawnoffshotgun = 0.6, weapon_unarmed = 0.0 },
    DropSeconds = 600,      -- o que um jogador larga no chão fica lá este tempo
    Plate = 'CL',           -- início da matrícula dos carros grátis e alugados (CL e 5 números)
    Discord = nil,          -- convite do Discord no ícone da barra lateral das lojas (nil = sem ícone)
    StaffKey = 'F9',        -- menu da staff na Ruína (noclip, spectate, dar dinheiro e itens...)

    TopSize = 50,           -- linhas de cada top
    IdleSeconds = 180,      -- parado numa safe zone (menos a MAIN): volta ao lobby

    -- Salário: a cada Minutes na Ruína, Base mais o do melhor VIP (os de Shop.Vip), no banco.
    Salary = { Minutes = 30, Base = 500, Vip = { clothes = 5000, weapons = 5000, all = 10000 } },
    -- Prémio diário (/daily): { item, quantidade } por dia do mês. Vip = para quem tem qualquer VIP.
    Daily = {
        Normal = {
            { 'money', 5000 }, { 'weapon_pistol50', 1 }, { 'money', 10000 }, { 'armour', 10 }, { 'weapon_pistol50', 2 },
            { 'money', 5000 }, { 'weapon_combatpdw', 1 }, { 'armour', 25 }, { 'money', 5000 }, { 'weapon_pistol50', 2 },
            { 'money', 7000 }, { 'armour', 10 }, { 'weapon_pistol50', 2 }, { 'money', 5000 }, { 'armour', 15 },
            { 'weapon_pistol50', 2 }, { 'money', 8000 }, { 'weed', 50 }, { 'weapon_pistol50', 3 }, { 'money', 6000 },
            { 'armour', 25 }, { 'weapon_combatpdw', 1 }, { 'money', 9000 }, { 'weapon_pistol50', 1 }, { 'money', 15000 },
            { 'weapon_pistol50', 3 }, { 'coke', 50 }, { 'money', 5000 }, { 'weapon_pistol50', 1 }, { 'armour', 10 },
            { 'weapon_combatpdw', 1 },
        },
        Vip = {
            { 'money', 25000 }, { 'weapon_pistol50', 5 }, { 'money', 25000 }, { 'armour', 50 }, { 'weapon_pistol50', 5 },
            { 'money', 75000 }, { 'weapon_specialcarbine', 3 }, { 'armour', 75 }, { 'money', 150000 }, { 'weapon_pistol50', 10 },
            { 'money', 200000 }, { 'armour', 100 }, { 'weapon_specialcarbine_mk2', 5 }, { 'money', 5000 }, { 'weapon_microsmg', 5 },
            { 'weapon_mg', 2 }, { 'money', 80000 }, { 'armour', 50 }, { 'weapon_pistol50', 5 }, { 'money', 25000 },
            { 'armour', 40 }, { 'weapon_bullpuprifle_mk2', 3 }, { 'money', 9000 }, { 'weapon_combatpdw', 3 }, { 'money', 100000 },
            { 'weapon_pistol50', 10 }, { 'weapon_assaultsmg', 1 }, { 'money', 50000 }, { 'weapon_pistol50', 5 }, { 'weapon_bullpuprifle', 3 },
            { 'money', 250000 },
        },
    },

    -- Chat da Ruína (tecla T): só existe aqui; no lobby, no veto e nas partidas não há chat.
    Chat = { MaxLength = 200, Cooldown = 800 },

    -- Mapa do teleporte, desenhado no client com a altura do terreno e a água do próprio jogo (sem imagens).
    -- Uma célula a cada Step metros; LevelStep metros por cor de relevo.
    Map = { MinX = -4200, MaxX = 5800, MinY = -6200, MaxY = 8600, Step = 50, LevelStep = 13 },

    -- Safe zones (raio SafeRadius): invencível, sem dano entre jogadores. A primeira é o spawn (interior: não aparece no
    -- mapa e só se sai pelo teleporte). npcs = { papel = { x, y, z, h } } com as coordenadas de um jogador nesse sítio.
    -- A staff muda um NPC com /ruina npc <papel> [reset] (fica em data/ruin_npcs.json).
    SafeZones = {
        { id = 'main', label = 'MAIN', x = -1267.0273, y = -3013.1592, z = -48.4902, h = 184.83, interior = true, npcs = {
            loja = { -1273.2686, -3017.6392, -48.4902, 309.83 },
            vip = { -1259.5315, -3012.9688, -48.4902, 95.0 },
            banco = { -1274.6104, -3013.3145, -48.4902, 270.0 },
            mercado = { -1260.4955, -3017.2732, -48.4902, 65.0 },
            crew = { -1263.178, -3020.0344, -48.4903, 26.0 },
            teleportar = { -1266.8358, -3020.7073, -48.4903, 1.31 },
            lobby = { -1270.3762, -3020.1199, -48.4902, 333.78 },
        } },
        { id = 'motel', label = 'MOTEL', x = 328.6525, y = -201.6891, z = 54.2265, h = 160.13, npcs = {
            geral = { 321.046, -222.7186, 54.0716, 338.0 },
            teleportar = { 317.8211, -218.581, 54.0863, 297.19 },
            lobby = { 326.0217, -221.7288, 54.0863, 21.65 },
            stand = { 301.7015, -190.8505, 61.5704, 68.39 },
        } },
        { id = 'sandy', label = 'SANDY SHORES', x = 346.0067, y = 3407.6204, z = 36.5758, h = 17.48, npcs = {
            geral = { 342.6344, 3415.1794, 36.5357, 203.52 },
            teleportar = { 338.4379, 3413.1897, 36.6039, 248.7 },
            lobby = { 346.2586, 3416.3069, 36.475, 166.38 },
        } },
        { id = 'litoral', label = 'LITORAL', x = -2538.6274, y = 2325.8718, z = 33.0599, h = 267.29, npcs = {
            geral = { -2523.541, 2326.5396, 33.0599, 79.13 },
            teleportar = { -2525.6272, 2322.7566, 33.0599, 62.4 },
            lobby = { -2525.0459, 2330.0747, 33.0599, 122.0 },
        } },
        { id = 'paleto', label = 'PALETO', x = -690.6952, y = 5773.3154, z = 17.3309, h = 60.74, npcs = {
            geral = { -704.2804, 5787.0645, 17.3309, 155.06 },
            teleportar = { -696.9474, 5783.6548, 17.331, 159.95 },
            lobby = { -705.0535, 5769.2793, 17.331, 344.86 },
        } },
        { id = 'campos', label = 'CAMPOS', x = 1976.1659, y = 5176.2412, z = 47.754, h = 37.44, npcs = {
            geral = { 1966.4978, 5185.3101, 47.8822, 184.29 },
            teleportar = { 1961.4707, 5178.6133, 47.9204, 277.7 },
            lobby = { 1980.9934, 5180.1274, 47.7103, 40.52 },
        } },
        { id = 'praia', label = 'PRAIA', x = -1533.5668, y = -422.892, z = 35.5919, h = 228.41, npcs = {
            geral = { -1522.1897, -432.0693, 35.4421, 48.93 },
            teleportar = { -1529.7137, -432.9248, 35.4421, 16.2 },
            lobby = { -1522.8625, -424.6507, 35.4421, 93.69 },
        } },
        { id = 'hookies', label = 'HOOKIES', x = -2198.1631, y = 4257.1279, z = 47.9188, h = 122.65, npcs = {
            geral = { -2205.9375, 4252.0454, 47.4789, 304.89 },
            teleportar = { -2201.418, 4249.0, 47.7525, 358.4 },
            lobby = { -2208.8809, 4257.4258, 47.4288, 283.23 },
        } },
        { id = 'arena', label = 'ARENA', x = -230.6922, y = -1997.4927, z = 30.0062, h = 259.89, npcs = {
            geral = { -212.3784, -1999.6514, 27.7554, 82.89 },
            teleportar = { -218.4838, -2007.6906, 27.7554, 30.2 },
            lobby = { -216.3623, -1990.3486, 27.7554, 132.66 },
        } },
        { id = 'teatro', label = 'TEATRO', x = 226.4028, y = 1172.1919, z = 225.4602, h = 281.98, npcs = {
            geral = { 234.0062, 1174.4282, 225.4597, 101.45 },
            teleportar = { 233.5719, 1169.6659, 225.4601, 76.37 },
            lobby = { 231.1445, 1178.5177, 225.4601, 133.07 },
        } },
        { id = 'ikea', label = 'IKEA', x = 2749.1868, y = 3472.2644, z = 55.6795, h = 245.02, npcs = {
            geral = { 2766.9624, 3463.5403, 55.6427, 68.32 },
            teleportar = { 2762.6021, 3452.7012, 55.8243, 27.39 },
            lobby = { 2771.6172, 3474.1958, 55.4638, 115.17 },
        } },
        { id = 'petroleo', label = 'PETRÓLEO', x = 1449.0543, y = -2617.7864, z = 48.4671, h = 344.27, npcs = {
            geral = { 1452.0295, -2607.4463, 48.4588, 161.41 },
            teleportar = { 1456.4241, -2611.1597, 48.5708, 127.64 },
            lobby = { 1445.8611, -2608.4307, 48.3441, 210.81 },
        } },
        { id = 'estrada', label = 'ESTRADA', x = 2422.9849, y = -212.2563, z = 86.2823, h = 151.67, npcs = {
            geral = { 2417.6897, -222.2137, 85.886, 332.83 },
            teleportar = { 2423.3706, -222.8676, 86.1173, 353.12 },
            lobby = { 2413.2935, -217.6712, 86.125, 301.05 },
        } },
        { id = 'ilha1', label = 'CAYO PERICO 1', x = 4897.9121, y = -5464.6626, z = 30.498, h = 198.77, npcs = {
            geral = { 4905.9854, -5465.9668, 30.3853, 111.74 },
            teleportar = { 4889.0757, -5469.5786, 30.3541, 277.68 },
            lobby = { 4888.8193, -5459.2739, 30.7434, 181.89 },
        } },
        { id = 'ilha2', label = 'CAYO PERICO 2', x = 5173.9321, y = -4986.4985, z = 13.9142, h = 354.56, npcs = {
            geral = { 5177.5947, -4991.1631, 14.0957, 341.19 },
            teleportar = { 5171.9526, -4989.7861, 13.7249, 349.6 },
            lobby = { 5169.1235, -4987.5908, 13.6673, 291.79 },
        } },
    },
    -- Interior da MAIN (hangar do GTA): pede-se ao entrar na Ruína e larga-se ao sair.
    Interior = {
        ipl = 'sm_smugdlc_interior_placement_interior_0_smugdlc_int_01_milo_',
        x = -1267.0, y = -3013.0, z = -49.5,
        sets = { { 'set_tint_shell', 7 }, { 'set_floor_1' }, { 'set_floor_decal_1', 7 }, { 'set_crane_tint', 7 }, { 'set_modarea', 7 },
            { 'set_lighting_hangar_a' }, { 'set_lighting_wall_neutral' }, { 'set_lighting_tint_props', 7 },
            { 'set_office_modern' }, { 'set_bedroom_modern' }, { 'set_bedroom_tint', 7 }, { 'set_bedroom_blinds_open' } },
    },
    -- Ilha de Cayo Perico: só fica carregada com o jogador a menos de Radius do centro.
    Island = { x = 4840.571, y = -5174.425, radius = 2000.0 },

    -- Stashes: três por jogador, iguais em todo o lado. Abrem-se na caixa da MAIN ou no NPC GERAL.
    -- id = nome no ox_inventory (o primeiro é o stash antigo). O das recompensas recebe os prémios que não couberem.
    Stashes = {
        { id = 'ruina', label = 'Stash 1' },
        { id = 'ruina2', label = 'Stash 2' },
        { id = 'ruinapremios', label = 'Stash de recompensas' },
    },
    StashBoxes = { { x = -1267.6206, y = -3005.2598, z = -48.4901, h = 1.31, model = 'hei_prop_carrier_crate_01a' } },

    -- Papéis dos NPCs (onde ficam: SafeZones[].npcs).
    Npcs = {
        { role = 'loja', label = 'LOJA', model = 'mp_m_shopkeep_01' },
        { role = 'vip', label = 'LOJA VIP', model = 'csb_reporter' },
        { role = 'banco', label = 'BANCO', model = 'cs_bankman' },
        { role = 'mercado', label = 'MARKETPLACE', model = 'cs_milton' },
        { role = 'crew', label = 'CREW', model = 'cs_prolsec_02' },
        { role = 'geral', label = 'GERAL', model = 'u_m_m_jesus_01' },
        { role = 'stand', label = 'STAND', model = 'cs_fbisuit_01' },
        { role = 'teleportar', label = 'TELEPORTAR', model = 's_m_m_movspace_01' },
        { role = 'lobby', label = 'LOBBY', model = 'u_m_y_imporage' },
    },

    -- Garagem (no NPC GERAL): os carros comprados no stand ficam gravados em pvp_ruin_vehicles e
    -- nunca se perdem. Tirar um carro apaga o que estiver no mundo com a mesma matrícula e cria-o junto do NPC, de graça.
    -- Os carros grátis aparecem sempre (só um de cada vez por jogador). Ao sair da Ruína os
    -- carros do jogador desaparecem do mundo (continuam na garagem).
    Garage = {
        Cooldown = 10,      -- segundos entre carros tirados da garagem
        Range = 4.0,        -- metros até ao NPC para abrir a garagem
        Free = { { 'revolter', 'Revolter' }, { 'bf400', 'BF400' } },
        RentPrice = 500,    -- os mesmos carros numa garagem de aluguer (da mão ou, se não chegar, do banco)
        RentModel = 'a_m_m_hillbilly_01',
        -- Garagens de aluguer pelo mapa: { NPC x, y, z, h, carro x, y, z, h }. Também dão os carros do jogador.
        Rentals = {
            { 955.9, -137.07, 74.48, 334.02, 961.37, -137.92, 74.02, 148.02 },
            { 1271.81, -1732.81, 51.68, 200.68, 1266.6, -1739.88, 50.01, 118.07 },
            { 2323.11, 2591.87, 46.64, 89.25, 2317.84, 2596.27, 46.26, 0.55 },
            { 2224.57, 5604.76, 54.92, 105.91, 2207.15, 5605.61, 53.24, 170.77 },
            { 2438.54, 4985.19, 46.05, 39.33, 2426.21, 4979.84, 45.44, 138.67 },
            { 1407.92, 3619.29, 34.89, 288.08, 1417.89, 3614.14, 34.51, 203.5 },
            { 145.01, -2185.94, 5.95, 180.44, 143.43, -2190.92, 6.0, 271.26 },
            { 614.6, -3058.77, 6.07, 359.28, 609.1, -3045.29, 5.65, 358.63 },
            { -42.82, -1108.18, 26.44, 158.9, -52.76, -1108.85, 26.01, 68.95 },
            { -575.31, -287.22, 35.15, 301.71, -571.72, -280.93, 34.73, 209.74 },
            { 212.83, -807.48, 30.83, 74.05, 212.66, -797.42, 30.87, 157.84 },
            { 1034.52, -763.46, 58.14, 63.73, 1023.92, -763.23, 57.97, 319.04 },
            { 476.77, -1885.98, 26.09, 216.87, 481.8, -1890.66, 26.09, 302.14 },
            { -34.91, -1676.31, 29.49, 230.01, -31.91, -1682.96, 29.4, 117.61 },
            { -1083.26, -1262.1, 5.59, 305.15, -1074.18, -1254.87, 5.62, 235.12 },
            { -1667.97, -981.69, 7.36, 49.41, -1675.6, -969.59, 7.73, 62.97 },
            { -1551.44, 209.86, 58.86, 293.94, -1538.39, 213.2, 59.19, 184.6 },
            { -1092.12, -490.63, 36.21, 317.0, -1086.43, -484.24, 36.62, 205.82 },
            { -121.32, -360.15, 36.13, 167.8, -130.63, -361.44, 34.87, 71.63 },
            { -591.5, -892.62, 25.94, 88.75, -606.26, -890.33, 25.1, 84.68 },
            { 452.6, 209.97, 103.11, 344.18, 456.01, 222.79, 103.12, 329.43 },
            { 805.81, -2117.11, 29.42, 184.91, 810.38, -2126.24, 29.32, 79.13 },
            { 2351.68, 3151.9, 48.22, 352.99, 2345.13, 3156.58, 48.17, 109.75 },
            { 131.7, 6638.49, 31.84, 222.08, 140.98, 6628.24, 31.69, 135.76 },
            { 1366.06, 4358.27, 44.5, 356.26, 1368.8, 4371.71, 43.92, 271.3 },
            { -601.76, -1590.54, 26.75, 0.07, -594.98, -1586.22, 26.75, 95.63 },
            { 431.83, -1308.87, 31.1, 338.61, 442.96, -1300.99, 30.27, 353.5 },
            { 732.82, 2523.49, 73.22, 274.25, 743.44, 2524.34, 73.14, 187.6 },
            { 1520.81, -2114.51, 76.87, 272.76, 1531.77, -2112.35, 76.81, 354.2 },
            { -132.98, 6355.52, 31.49, 133.28, -138.61, 6352.59, 31.49, 40.78 },
            { 252.56, 283.88, 105.53, 75.88, 243.21, 284.61, 105.5, 163.05 },
            { -850.56, 167.32, 67.06, 86.73, -853.45, 159.54, 65.4, 91.03 },
            { 947.19, -2199.92, 30.55, 357.13, 945.72, -2186.43, 30.56, 36.89 },
            { 55.5, 3742.45, 39.68, 187.69, 52.65, 3733.97, 39.27, 110.7 },
            { -1058.79, 4915.24, 211.82, 186.87, -1054.71, 4906.97, 210.35, 287.34 },
            { 3439.5, 3754.94, 30.64, 309.1, 3446.61, 3754.72, 30.54, 27.39 },
            { 2670.23, 1626.26, 24.53, 268.91, 2677.01, 1625.68, 24.06, 256.52 },
            { -1081.86, -309.13, 37.82, 100.63, -1093.88, -302.45, 37.65, 32.59 },
            { 1759.1, 3867.02, 34.51, 309.37, 1771.24, 3873.24, 34.49, 205.81 },
            { 2798.63, -637.39, 4.09, 288.72, 2814.25, -637.61, 2.8, 142.79 },
            { -568.78, 5248.55, 70.47, 78.32, -579.11, 5246.77, 70.47, 146.8 },
            { -3060.0, 3324.77, 9.86, 188.3, -3078.33, 3316.99, 8.1, 348.05 },
            { 841.04, 1287.39, 359.77, 228.88, 856.01, 1289.64, 358.77, 350.49 },
            { -1925.31, 2048.21, 140.83, 258.36, -1910.86, 2047.18, 140.74, 182.49 },
            { 472.21, -1072.39, 29.21, 20.04, 461.1, -1066.93, 29.21, 93.61 },
            { 4818.65, -4309.42, 5.53, 342.8, 4824.94, -4307.11, 5.36, 220.54 },
            { 5482.96, -5850.94, 20.25, 210.18, 5492.2, -5857.39, 19.89, 126.81 },
            { 4977.56, -5715.56, 19.89, 53.14, 4978.15, -5706.42, 19.89, 47.86 },
        },
    },

    -- Carros no mundo (server/ruin_vehicles.lua). Distâncias em metros até ao centro do carro.
    Vehicles = {
        KeysRange = 4.0,
        RepairRange = 4.0, RepairSeconds = 3,
        TrunkRange = 5.0, TrunkSlots = 70, -- células da mala (7 de largura)
        TrunkWeight = 50,   -- kg; os modelos de Trunks levam mais
        Trunks = { kuruma = 100, kuruma2 = 100, baller7 = 200, baller8 = 200, jubilee = 250, rebla = 250 },
        -- Segundos que um carro vazio dura, conforme o sítio. Desaparece logo se quem saiu se afastar Distance metros.
        Empty = { Default = 20, Farm = 15, Red = 10, Blue = 5, Domination = 0, Distance = 7.5 },
    },

    -- /tunning no próprio carro (grátis). Mods = { propriedade do ox_lib, tipo no GTA, nome }; Colours = { nome, cor do GTA }.
    Tuning = {
        Mods = {
            { 'modEngine', 11, 'Motor' }, { 'modBrakes', 12, 'Travões' }, { 'modTransmission', 13, 'Transmissão' },
            { 'modSuspension', 15, 'Suspensão' }, { 'modArmor', 16, 'Blindagem' }, { 'modFrontWheels', 23, 'Jantes' },
            { 'modSpoilers', 0, 'Spoiler' }, { 'modFrontBumper', 1, 'Para-choques da frente' }, { 'modRearBumper', 2, 'Para-choques de trás' },
            { 'modSideSkirt', 3, 'Saias laterais' }, { 'modExhaust', 4, 'Escape' }, { 'modGrille', 6, 'Grelha' }, { 'modHood', 7, 'Capô' },
        },
        Colours = {
            { 'Preto', 0 }, { 'Branco', 111 }, { 'Vermelho', 27 }, { 'Azul', 64 }, { 'Verde', 53 }, { 'Amarelo', 88 },
            { 'Laranja', 38 }, { 'Rosa', 135 }, { 'Roxo', 145 }, { 'Cinzento', 4 },
        },
        Neons = {
            { 'Branco', 255, 255, 255 }, { 'Vermelho', 255, 0, 0 }, { 'Azul', 0, 0, 255 }, { 'Verde', 0, 255, 0 },
            { 'Amarelo', 255, 255, 0 }, { 'Rosa', 255, 0, 255 }, { 'Laranja', 255, 165, 0 }, { 'Roxo', 128, 0, 128 },
        },
    },

    -- Stand (NPC STAND, no MOTEL): pré-visualização sentado no carro (setas para trocar), test drive num mundo só
    -- do jogador e compra. Carros a dinheiro (da mão, a conta 'money' do ESX) e VIP a Coins do Clutch.
    -- Só modelos do GTA normal que existem no sv_enforceGameBuild (3258), sem armas, sem voar e sem mais blindagem que o
    -- Kuruma Blindado. O client esconde qualquer modelo que o jogo não tenha (nunca aparece um carro invisível).
    Stand = {
        Range = 4.0,
        Preview = { x = 299.7593, y = -183.3025, z = 61.1512, h = 69.39 }, -- onde aparece o carro da pré-visualização
        TestAt = { x = 271.701, y = -171.6019, z = 60.1139, h = 70.4 },    -- onde começa o test drive
        Cooldown = 5,       -- segundos entre compras
        TestSeconds = 30,   -- duração do test drive
        Categories = {
            { label = 'CARROS A DINHEIRO', coin = 'money', cars = {
                { 'riata', 'Riata', 1000000 }, { 'manchez', 'Manchez', 1500000 }, { 'cypher', 'Cypher', 2500000 },
                { 'pariah', 'Pariah', 2500000 }, { 'jester', 'Jester', 2500000 }, { 'jester4', 'Jester RR', 2500000 },
                { 'rhinehart', 'Rhinehart', 5000000 }, { 'jugular', 'Jugular', 5000000 }, { 'kuruma', 'Kuruma', 5000000 },
                { 'toros', 'Toros', 6000000 }, { 'dubsta2', 'Dubsta', 6000000 }, { 'novak', 'Novak', 6000000 },
                { 'rebla', 'Rebla', 6000000 }, { 'schafter6', 'Schafter', 10000000 }, { 'xls2', 'XLS', 12000000 },
                { 'jubilee', 'Jubilee', 15000000 }, { 'baller8', 'Baller', 15000000 }, { 'dukes2', 'Duke', 17000000 },
                { 'kuruma2', 'Kuruma Blindado', 20000000 },
            } },
            { label = 'VIP 1000', coin = 'coins', cars = {
                { 'bati', 'Bati 801', 1000 }, { 'sultanrs', 'Sultan RS', 1000 }, { 'manchez2', 'Manchez Scout', 1000 },
                { 'hakuchou2', 'Hakuchou Drag', 1000 }, { 'shinobi', 'Shinobi', 1000 },
            } },
            { label = 'VIP 1500', coin = 'coins', cars = {
                { 'vectre', 'Vectre', 1500 }, { 'euros', 'Euros', 1500 }, { 'elegy', 'Elegy Retro Custom', 1500 },
            } },
            { label = 'VIP 2500', coin = 'coins', cars = {
                { 'baller7', 'Baller ST', 2500 }, { 'iwagen', 'I-Wagen', 2500 }, { 'astron', 'Astron', 2500 },
                { 'granger2', 'Granger 3600LX', 2500 },
            } },
            { label = 'EXCLUSIVOS', coin = 'coins', cars = {
                { 'ignus', 'Ignus', 1000000 }, { 'zeno', 'Zeno', 1000000 },
            } },
        },
    },

    -- Armas que podem existir na Ruína: { nome, etiqueta }. Todas se podem anunciar no mercado; as que se compram estão em
    -- Shops. Novas armas: também em ox_inventory/data/weapons.lua e a imagem em web/public/ruin/items.
    Weapons = {
        { 'weapon_snspistol', 'SNS Pistol' }, { 'weapon_pistol', 'Pistol' }, { 'weapon_pistol_mk2', 'Pistol MK II' },
        { 'weapon_pistol50', 'Pistol .50' }, { 'weapon_revolver', 'Revolver' }, { 'weapon_revolver_mk2', 'Revolver MK II' },
        { 'weapon_machinepistol', 'Machine Pistol' }, { 'weapon_minismg', 'Mini SMG' }, { 'weapon_microsmg', 'Micro SMG' },
        { 'weapon_tecpistol', 'Tec Pistol' }, { 'weapon_combatpdw', 'Combat PDW' }, { 'weapon_smg', 'SMG' },
        { 'weapon_smg_mk2', 'SMG MK II' }, { 'weapon_assaultsmg', 'Assault SMG' }, { 'weapon_sawnoffshotgun', 'Sawnoff Shotgun' },
        { 'weapon_compactrifle', 'Compact Rifle' }, { 'weapon_assaultrifle', 'Assault Rifle' }, { 'weapon_advancedrifle', 'Advanced Rifle' },
        { 'weapon_gusenberg', 'Gusenberg Sweeper' }, { 'weapon_carbinerifle', 'Carbine Rifle' }, { 'weapon_bullpuprifle', 'Bullpup Rifle' },
        { 'weapon_militaryrifle', 'Military Rifle' }, { 'weapon_specialcarbine', 'Special Carbine' }, { 'weapon_carbinerifle_mk2', 'Carbine MK II' },
        { 'weapon_specialcarbine_mk2', 'Special Carbine MK II' }, { 'weapon_bullpuprifle_mk2', 'Bullpup Rifle MK II' },
        { 'weapon_heavyrifle', 'Heavy Rifle' }, { 'weapon_tacticalrifle', 'Tactical Rifle' }, { 'weapon_mg', 'MG' },
        { 'weapon_combatmg', 'M60' }, { 'weapon_combatmg_mk2', 'M60 MK II' }, { 'weapon_musket', 'Musket' }, { 'weapon_rpg', 'RPG' },
        { 'weapon_marksmanrifle', 'Marksman Rifle' }, { 'weapon_hominglauncher', 'Homing Launcher' },
        { 'weapon_marksmanrifle_mk2', 'Marksman Rifle MK II' }, { 'weapon_heavysniper', 'AWP' }, { 'weapon_heavysniper_mk2', 'AWP MK II' },
        { 'weapon_sniperrifle', 'Sniper Rifle' },
    },
    -- Os outros itens: { nome, etiqueta, tipo }. O que fazem está em ox_inventory/data/items.lua e data/weapons.lua.
    OtherItems = {
        { 'armour', 'Colete', 'consumivel' }, { 'bandage', 'Ligadura', 'consumivel' }, { 'medkit', 'Kit médico', 'consumivel' },
        { 'clip', 'Carregador', 'consumivel' }, { 'energetico', 'Energético', 'consumivel' },
        { 'coke', 'Cocaína', 'droga' }, { 'weed', 'Erva', 'droga' }, { 'meth', 'Metanfetamina', 'droga' },
        { 'at_flashlight', 'Lanterna', 'acessorio' }, { 'at_suppressor_light', 'Silenciador de pistola', 'acessorio' },
        { 'at_suppressor_heavy', 'Silenciador', 'acessorio' }, { 'at_grip', 'Punho', 'acessorio' }, { 'at_compensator', 'Compensador', 'acessorio' },
        { 'at_scope_macro', 'Mira macro', 'acessorio' }, { 'at_scope_small', 'Mira pequena', 'acessorio' }, { 'at_scope_medium', 'Mira média', 'acessorio' },
        { 'at_clip_extended_pistol', 'Carregador alargado (pistola)', 'acessorio' }, { 'at_clip_extended_smg', 'Carregador alargado (SMG)', 'acessorio' },
        { 'at_clip_extended_rifle', 'Carregador alargado (espingarda)', 'acessorio' }, { 'at_clip_extended_mg', 'Carregador alargado (metralhadora)', 'acessorio' },
    },
    -- Lojas: { item, preço }. coin = 'money' (da mão) ou 'coins' (Coins do Clutch); roles = NPCs que a abrem.
    Shops = {
        loja = { coin = 'money', roles = { 'loja', 'geral' }, items = {
            { 'armour', 1000 }, { 'bandage', 100 }, { 'medkit', 500 }, { 'clip', 250 }, { 'energetico', 200 },
            { 'weapon_snspistol', 10000 }, { 'weapon_pistol', 25000 }, { 'weapon_pistol_mk2', 30000 },
            { 'at_flashlight', 1000 }, { 'at_suppressor_light', 1000 }, { 'at_suppressor_heavy', 1000 },
            { 'at_grip', 1000 }, { 'at_compensator', 1000 }, { 'at_scope_macro', 1000 }, { 'at_scope_small', 1000 },
            { 'at_scope_medium', 1000 }, { 'at_clip_extended_pistol', 1000 }, { 'at_clip_extended_smg', 1000 },
            { 'at_clip_extended_rifle', 1000 }, { 'at_clip_extended_mg', 1000 },
        } },
        vip = { coin = 'coins', roles = { 'vip' }, items = {
            { 'weapon_pistol50', 25 }, { 'weapon_machinepistol', 62 }, { 'weapon_smg', 62 }, { 'weapon_microsmg', 62 },
            { 'weapon_smg_mk2', 75 }, { 'weapon_sawnoffshotgun', 75 }, { 'weapon_assaultsmg', 75 },
            { 'weapon_combatpdw', 75 }, { 'weapon_compactrifle', 80 }, { 'weapon_bullpuprifle', 100 },
            { 'weapon_militaryrifle', 100 }, { 'weapon_specialcarbine', 100 }, { 'weapon_bullpuprifle_mk2', 125 },
            { 'weapon_mg', 125 }, { 'weapon_specialcarbine_mk2', 125 }, { 'weapon_carbinerifle_mk2', 125 },
            { 'weapon_advancedrifle', 140 },
        } },
    },
    EnergySeconds = 30, EnergySpeed = 1.3, -- energético: corre-se mais depressa durante uns segundos
    -- Mercado: paga-se e recebe-se pelo banco. Uma oferta = 1 unidade.
    MarketMaxPrice = 100000000,
    MarketMaxOffers = 15, -- ofertas por vender ao mesmo tempo, por jogador

    -- Zona vermelha e zona azul (server/ruin_zones.lua): sítios de raio Radius que mudam a cada Minutes.
    Zones = {
        Minutes = 15, Warn = { 5, 1 },  -- minutos entre mudanças e quando se avisa
        BothFrom = 60,                  -- com menos jogadores na Ruína só há uma das duas
        Radius = 200.0,
        Kill = 1000,                    -- dinheiro sujo por cada kill lá dentro
        Red = { prize = { 'money', 300000 } },  -- para quem matou mais
        Blue = { prize = { 'weapon_pistol50', 2 }, weapon = 'weapon_pistol50', downSeconds = 5 }, -- só se usa esta arma
        Places = {
            { name = 'Redline', x = -649.8141, y = -890.8467, z = 24.7171 },
            { name = 'Forum Drive', x = -183.5634, y = -1616.7775, z = 33.7226 },
            { name = 'Praia', x = -1104.9393, y = -1393.8213, z = 4.631 },
            { name = 'Pier', x = -1598.1511, y = -963.0269, z = 13.0132 },
            { name = 'Mirror Park', x = 1003.8005, y = -523.683, z = 60.6972 },
            { name = 'Playboy House', x = -1553.9619, y = 115.6081, z = 56.7802 },
            { name = 'Praça', x = 149.6298, y = -890.3719, z = 30.4769 },
            { name = 'Sandy', x = 1888.2029, y = 3837.8191, z = 32.4437 },
            { name = 'Paleto', x = -14.9676, y = 6502.4878, z = 31.6157 },
        },
    },

    -- Dominações (server/ruin_doms.lua). Prizes = { item, mínimo, máximo, peso }.
    Domination = {
        Crew = {
            Weekday = { 15, 22 }, Weekend = { 13, 22 }, -- horário (hora do servidor): da primeira até antes da segunda
            Step = 5,           -- segundos entre cada 1%
            MinAlive = 4,       -- membros vivos lá dentro para a percentagem mexer
            Kill = 1000,        -- dinheiro sujo por matar alguém de outra crew lá dentro
            PrizeSeconds = 60,  -- a crew que lidera recebe um prémio no stash da liderança
            Places = {
                { name = 'Stab City', x = 39.4071, y = 3665.1311, z = 39.5894, radius = 180.0 },
                { name = '450', x = 2671.8999, y = -721.0949, z = 38.7849, radius = 180.0 },
                { name = 'Caçadores', x = -1093.3944, y = 4917.0083, z = 215.4065, radius = 120.0 },
                { name = 'Zancudo', x = -3048.282, y = 3331.324, z = 11.8977, radius = 180.0 },
                { name = '2008', x = 1340.2074, y = 4377.7974, z = 44.3544, radius = 120.0 },
                { name = 'Vinewood', x = 754.2391, y = 1283.8372, z = 360.2933, radius = 120.0 },
                { name = 'Areia', x = 5441.6504, y = -5808.1719, z = 25.8613, radius = 120.0 },
                { name = 'Barco', x = 4798.3848, y = -4394.002, z = 20.9521, radius = 120.0 },
            },
            Prizes = {
                { 'black_money', 25000, 50000, 0.3975 }, { 'black_money', 50000, 75000, 0.075 }, { 'black_money', 75000, 100000, 0.025 },
                { 'black_money', 100000, 150000, 0.0025 }, { 'weapon_pistol50', 2, 4, 0.1779 }, { 'weapon_machinepistol', 2, 4, 0.0445 },
                { 'weapon_microsmg', 1, 3, 0.0395 }, { 'weapon_smg', 1, 3, 0.0356 }, { 'weapon_combatpdw', 1, 3, 0.0356 },
                { 'weapon_assaultsmg', 1, 3, 0.0318 }, { 'weapon_sawnoffshotgun', 1, 3, 0.0254 }, { 'weapon_mg', 1, 3, 0.0198 },
                { 'weapon_compactrifle', 1, 2, 0.0162 }, { 'weapon_bullpuprifle', 1, 2, 0.0119 }, { 'weapon_specialcarbine', 1, 2, 0.0111 },
                { 'weapon_militaryrifle', 1, 1, 0.0111 }, { 'weapon_bullpuprifle_mk2', 1, 1, 0.0105 }, { 'weapon_carbinerifle_mk2', 1, 1, 0.0105 },
                { 'weapon_specialcarbine_mk2', 1, 1, 0.0099 }, { 'weapon_advancedrifle', 1, 1, 0.0089 },
            },
        },
        Solo = {
            PerPlayers = 50,    -- um sítio ativo por cada 50 jogadores
            Check = 150,        -- segundos entre cada contagem dos jogadores
            PrizeSeconds = 30,
            StashChance = 0.25, -- probabilidade de o prémio ir direto para o stash de recompensas
            Model = 'a_m_m_farmer_01',
            Places = {
                { name = 'Banco', x = 255.1909, y = 228.5123, z = 106.2869, radius = 27.5, h = 158.2057 },
                { name = 'Lenhadores', x = -552.2354, y = 5328.0322, z = 73.6391, radius = 33.0, h = 180.0536 },
                { name = 'Life Invader', x = -1075.2103, y = -247.2475, z = 44.0213, radius = 33.0, h = 69.9335 },
                { name = 'Esquadra', x = 452.1831, y = -988.5888, z = 26.6742, radius = 25.0, h = 1.5548 },
                { name = 'Vinha', x = -1864.7635, y = 2064.1672, z = 140.9771, radius = 15.0, h = 89.5204 },
            },
            Prizes = {
                { 'black_money', 12500, 25000, 0.2 }, { 'black_money', 25000, 37500, 0.08 }, { 'black_money', 37500, 50000, 0.05 },
                { 'black_money', 50000, 75000, 0.02 }, { 'weapon_pistol', 1, 1, 0.14 }, { 'weapon_snspistol', 1, 1, 0.14 },
                { 'weapon_pistol_mk2', 1, 1, 0.14 }, { 'weapon_pistol50', 1, 1, 0.08 }, { 'weapon_machinepistol', 1, 1, 0.04 },
                { 'weapon_microsmg', 1, 1, 0.04 }, { 'weapon_smg', 1, 1, 0.04 }, { 'weapon_smg_mk2', 1, 1, 0.03 },
            },
        },
    },

    -- Trabalhos no mapa (server/ruin_work.lua). kind:
    --   'farm'  repete a cada seconds: tira take e dá give { item, quantidade } ('bank' = vai direto para o banco)
    --   'wash'  lava todo o dinheiro sujo da mão (Wash)
    --   'craft' fabrica uma arma com dinheiro limpo: items = { arma, preço }
    --   'sell'  compra armas por metade do preço da loja ou do fabrico, em dinheiro sujo
    -- (x, y, z) = coordenadas de um jogador nesse sítio. model = NPC; sem model é só o texto. radius = círculo no mapa.
    WorkRange = 3.0,      -- metros para começar
    WorkLeave = 10.0,     -- metros a que o trabalho se cancela (também ao morrer ou ao entrar num veículo)
    Wash = { Min = 50000, Rate = 50, BonusRate = 75, BonusFrom = 18, BonusTo = 21 }, -- %; das 18:00 às 20:59 rende mais
    Work = {
        { id = 'afk', kind = 'farm', label = 'AFK Farm', x = 2443.0774, y = 4974.5161, z = 46.8106, seconds = 60,
            give = { 'bank', 1000 }, blip = { 276, 37 } },
        { id = 'coca', kind = 'farm', label = 'Cocaína', x = 2329.9661, y = 2571.8018, z = 46.6788, seconds = 10,
            give = { 'coke', 10 }, blip = { 501, 37 }, radius = 100.0, area = 37 },
        { id = 'coca_venda', kind = 'farm', label = 'Venda de cocaína', x = 976.1706, y = -102.5322, z = 74.8452, seconds = 10,
            take = { 'coke', 10 }, give = { 'black_money', 25000 }, blip = { 501, 37 }, radius = 100.0, area = 27 },
        { id = 'erva', kind = 'farm', label = 'Erva', x = 2213.8667, y = 5577.5728, z = 53.8075, seconds = 10,
            give = { 'weed', 10 }, blip = { 469, 69 }, radius = 100.0, area = 37 },
        { id = 'erva_venda', kind = 'farm', label = 'Venda de erva', x = 1272.8702, y = -1711.926, z = 54.7714, seconds = 10,
            take = { 'weed', 10 }, give = { 'black_money', 25000 }, blip = { 469, 69 }, radius = 100.0, area = 27 },
        { id = 'meta', kind = 'farm', label = 'Metanfetamina', x = 1565.6782, y = -2166.1318, z = 77.5368, seconds = 10,
            give = { 'meth', 10 }, blip = { 499, 3 }, radius = 100.0, area = 37 },
        { id = 'meta_venda', kind = 'farm', label = 'Venda de metanfetamina', x = 143.9769, y = -2201.8567, z = 4.688, seconds = 10,
            take = { 'meth', 10 }, give = { 'black_money', 25000 }, blip = { 499, 3 }, radius = 100.0, area = 27 },
        { id = 'lavagem', kind = 'wash', label = 'Lavagem de dinheiro', x = 569.3703, y = -3124.5679, z = 18.7686, h = 357.81,
            seconds = 30, model = 'a_m_y_downtown_01', blip = { 500, 37 }, radius = 100.0, area = 36 },
        { id = 'fabrico_sandy', kind = 'craft', label = 'Fabrico de armas (Sandy)', x = 1388.0469, y = 3605.0569, z = 38.9419, h = 294.54,
            seconds = 5, model = 'a_m_y_soucent_02', blip = { 402, 37 }, radius = 100.0, area = 27, items = {
                { 'weapon_pistol50', 50000 }, { 'weapon_microsmg', 225000 }, { 'weapon_combatpdw', 250000 }, { 'weapon_assaultsmg', 280000 },
                { 'weapon_mg', 450000 }, { 'weapon_bullpuprifle', 750000 }, { 'weapon_specialcarbine', 800000 },
                { 'weapon_bullpuprifle_mk2', 850000 }, { 'weapon_specialcarbine_mk2', 900000 },
            } },
        { id = 'fabrico_cidade', kind = 'craft', label = 'Fabrico de armas (cidade)', x = -583.3687, y = -287.4453, z = 41.694, h = 56.57,
            seconds = 5, model = 'a_m_y_soucent_02', blip = { 402, 37 }, radius = 100.0, area = 27, items = {
                { 'weapon_machinepistol', 200000 }, { 'weapon_smg', 250000 }, { 'weapon_smg_mk2', 300000 }, { 'weapon_sawnoffshotgun', 350000 },
                { 'weapon_compactrifle', 550000 }, { 'weapon_militaryrifle', 800000 }, { 'weapon_carbinerifle_mk2', 850000 },
                { 'weapon_advancedrifle', 1000000 },
            } },
        { id = 'venda_armas', kind = 'sell', label = 'Vender armas', x = 2351.2417, y = 3112.6479, z = 48.2088, h = 346.13,
            seconds = 5, model = 'a_m_m_malibu_01', blip = { 110, 2 }, radius = 100.0, area = 20 },
    },
}

Ruin = Ruin or {}
local R = Config.Ruin

-- Catálogo: Ruin.Items[nome] = { name, label, type = 'weapon' | 'consumivel' | 'droga' | 'acessorio', weight (kg), maxPrice (mercado,
-- ou nil), order }. Ruin.ItemList segue a ordem da configuração (é a ordem das listas).
Ruin.Items, Ruin.ItemList, Ruin.MarketList = {}, {}, {}
local function addItem(name, label, kind)
    assert(not Ruin.Items[name], 'item repetido na Ruína: ' .. name)
    local it = { name = name, label = label, type = kind, weight = kind == 'weapon' and 1 or kind == 'droga' and 0.3 or 0.1, order = #Ruin.ItemList + 1 }
    Ruin.Items[name] = it
    Ruin.ItemList[#Ruin.ItemList + 1] = it
    if kind == 'weapon' then
        it.maxPrice = R.MarketMaxPrice
        Ruin.MarketList[#Ruin.MarketList + 1] = it
    end
end
for _, w in ipairs(R.Weapons) do addItem(w[1], w[2], 'weapon') end
for _, i in ipairs(R.OtherItems) do addItem(i[1], i[2], i[3]) end

--- Preço de um item numa loja, ou nil se não está lá à venda.
function Ruin.ShopPrice(shopId, name)
    local shop = type(shopId) == 'string' and R.Shops[shopId]
    for _, e in ipairs(shop and shop.items or {}) do if e[1] == name then return e[2] end end
    return nil
end

Ruin.WorkById = {}
local crafted = {}
for _, w in ipairs(R.Work) do
    Ruin.WorkById[w.id] = w
    for _, e in ipairs(w.items or {}) do crafted[e[1]] = e[2] end
end

--- Preço de fabricar name no sítio w, ou nil se não se faz lá.
function Ruin.CraftPrice(w, name)
    for _, e in ipairs(w.items or {}) do if e[1] == name then return e[2] end end
    return nil
end

--- O que dão por uma arma usada: metade do preço da loja (dinheiro) ou do fabrico. nil = não a compram.
function Ruin.SellPrice(name)
    local it = Ruin.Items[name]
    local price = it and it.type == 'weapon' and (Ruin.ShopPrice('loja', name) or crafted[name])
    return price and price // 2 or nil
end

--- Percentagem que a lavagem rende à hora hour (0–23).
function Ruin.WashRate(hour)
    local w = R.Wash
    return hour >= w.BonusFrom and hour < w.BonusTo and w.BonusRate or w.Rate
end

--- Safe zone em (x, y, z), ou nil. Conta a altura: por cima da MAIN (um interior debaixo do aeroporto) já não é.
function Ruin.SafeZoneAt(x, y, z)
    local r2 = R.SafeRadius * R.SafeRadius
    for _, zone in ipairs(R.SafeZones) do
        local dx, dy = x - zone.x, y - zone.y
        if dx * dx + dy * dy <= r2 and math.abs(z - zone.z) <= R.SafeHeight then return zone end
    end
    return nil
end

function Ruin.ZoneById(id)
    for _, z in ipairs(R.SafeZones) do if z.id == id then return z end end
    return nil
end

--- Onde renasce quem morre em (x, y, z): a safe zone do mapa mais perto (ou a MAIN, se morreu lá dentro).
function Ruin.RespawnFor(x, y, z)
    local inside = Ruin.SafeZoneAt(x, y, z)
    if inside then return inside end
    local best, bestD
    for _, zone in ipairs(R.SafeZones) do
        local d = (x - zone.x) ^ 2 + (y - zone.y) ^ 2
        if not zone.interior and (not bestD or d < bestD) then best, bestD = zone, d end
    end
    return best
end

Ruin.NpcRoles = {}
for _, n in ipairs(R.Npcs) do Ruin.NpcRoles[n.role] = n end

--- Onde está o NPC role na safe zone zoneId: x, y, z (o chão) e h, ou nil se não existe lá. o = posição escolhida pela
--- staff (só conta se ainda for dentro desta safe zone).
function Ruin.NpcSpot(zoneId, role, o)
    local zone = Ruin.ZoneById(zoneId)
    local p = zone and zone.npcs[role]
    if not p then return nil end
    if type(o) == 'table' then
        local x, y, z = tonumber(o.x), tonumber(o.y), tonumber(o.z)
        if x and y and z and Ruin.SafeZoneAt(x, y, z) == zone then return x, y, z, tonumber(o.h) or 0.0 end
    end
    return p[1], p[2], p[3] - 1.0, p[4]
end

function Ruin.StashById(id)
    for _, s in ipairs(R.Stashes) do if s.id == id then return s end end
    return nil
end

-- Stand: Ruin.Stand[i] = { label, coin, cars = { { model, label, price, coin } } }.
Ruin.Stand = {}
do
    local S = R.Stand
    for _, c in ipairs(S.Categories) do
        local cars = {}
        for _, v in ipairs(c.cars) do
            cars[#cars + 1] = { model = v[1], label = v[2], price = v[3], coin = c.coin }
        end
        if #cars > 0 then Ruin.Stand[#Ruin.Stand + 1] = { label = c.label, coin = c.coin, cars = cars } end
    end
end

--- Carro do stand pela categoria e posição (índices a partir de 1), ou nil.
function Ruin.StandCar(cat, idx)
    local c = Ruin.Stand[math.tointeger(tonumber(cat)) or 0]
    return c and c.cars[math.tointeger(tonumber(idx)) or 0] or nil
end

-- Garagens de aluguer: Ruin.Rentals[i] = { x, y, z, h, spot = { x, y, z, w } } (z = o de um jogador nesse sítio).
Ruin.Rentals = {}
for i, g in ipairs(R.Garage.Rentals) do
    Ruin.Rentals[i] = { x = g[1], y = g[2], z = g[3], h = g[4], spot = { x = g[5], y = g[6], z = g[7], w = g[8] } }
end

--- Carro grátis da garagem pelo modelo, ou nil.
function Ruin.FreeCar(model)
    for _, v in ipairs(R.Garage.Free) do if v[1] == model then return { model = v[1], label = v[2] } end end
    return nil
end

-- Auto-testes
for id, shop in pairs(R.Shops) do -- tudo o que se vende existe e tem preço inteiro
    for _, e in ipairs(shop.items) do assert(Ruin.Items[e[1]] and math.type(e[2]) == 'integer' and e[2] > 0, id .. ': ' .. tostring(e[1])) end
    for _, role in ipairs(shop.roles) do assert(Ruin.NpcRoles[role], role) end
end
assert(Ruin.ShopPrice('loja', 'clip') == 250 and Ruin.ShopPrice('vip', 'weapon_mg') == 125 and not Ruin.ShopPrice('loja', 'weapon_mg') and not Ruin.ShopPrice('x', 'clip'))
for _, w in ipairs(R.Work) do
    assert(Ruin.WorkById[w.id] == w and w.seconds > 0 and (w.kind ~= 'farm' or w.give), w.id)
    for _, e in ipairs(w.items or {}) do assert(Ruin.Items[e[1]] and e[2] > 0, e[1]) end
end
assert(Ruin.SellPrice('weapon_snspistol') == 5000 and Ruin.SellPrice('weapon_advancedrifle') == 500000 and not Ruin.SellPrice('weapon_rpg') and not Ruin.SellPrice('clip'))
assert(Ruin.WashRate(17) == 50 and Ruin.WashRate(18) == 75 and Ruin.WashRate(20) == 75 and Ruin.WashRate(21) == 50)
assert(#R.SafeZones == 15 and Ruin.SafeZoneAt(-1267.0, -3013.0, -48.5).id == 'main' and Ruin.SafeZoneAt(-1267.0, -3013.0, 14.0) == nil)
assert(Ruin.SafeZoneAt(328.0 + 90.0, -201.0, 54.0).id == 'motel' and Ruin.SafeZoneAt(0.0, 0.0, 30.0) == nil)
assert(Ruin.RespawnFor(2700.0, 3000.0, 50.0).id == 'ikea' and Ruin.RespawnFor(-1267.0, -3013.0, 14.0).id ~= 'main')
for _, zone in ipairs(R.SafeZones) do -- todas têm teleporte e lobby, e os NPCs estão dentro da zona
    assert(zone.npcs.teleportar and zone.npcs.lobby, zone.id)
    for role, p in pairs(zone.npcs) do assert(Ruin.NpcRoles[role] and Ruin.SafeZoneAt(p[1], p[2], p[3]) == zone, zone.id .. ' ' .. role) end
end
assert(Ruin.NpcSpot('motel', 'stand') and not Ruin.NpcSpot('main', 'stand') and Ruin.NpcSpot('main', 'loja', { x = 0, y = 0, z = 0 }) == -1273.2686)
assert(Ruin.StandCar(1, 1).model == 'riata' and Ruin.StandCar(1, 1).price == 1000000 and Ruin.StandCar(1, 19).price == 20000000)
assert(#Ruin.Stand == 5 and Ruin.StandCar(2, 1).model == 'bati' and Ruin.StandCar(2, 1).price == 1000 and Ruin.StandCar(5, 2).price == 1000000)
do -- nenhum carro repetido no stand
    local seen = {}
    for _, c in ipairs(Ruin.Stand) do
        for _, car in ipairs(c.cars) do
            assert(not seen[car.model], 'carro repetido no stand: ' .. car.model)
            seen[car.model] = true
        end
    end
end
assert(Ruin.StandCar(1, 20) == nil and Ruin.StandCar('x', 1) == nil and Ruin.FreeCar('bf400') and not Ruin.FreeCar('riata'))
