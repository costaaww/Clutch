-- Modo Ruína: mundo aberto com a identidade do Clutch. Entra-se na MAIN (um interior sem saída a pé) e o teleporte leva
-- às safe zones do mapa, cada uma com os NPCs GERAL (banco, loja, stashes e garagem), TELEPORTAR e LOBBY. O STAND fica no
-- MOTEL. O inventário (TAB, atalhos 1–5), o dinheiro da mão, os stashes e as malas no chão são do ox_inventory, que só
-- funciona aqui: slots em ox_inventory/data/grid.lua, itens em data/items.lua, armas em data/weapons.lua; as regras
-- estão em server/ruin_inv.lua. O peso não conta: o limite são os slots e o máximo
-- de cada item por slot (itemLimits em ox_inventory/data/grid.lua).
-- O dinheiro do banco (server/ruin_bank.lua) não se perde ao morrer; o da mão e o sujo são itens e podem ser roubados.
-- Quem morre fora de uma safe zone fica no chão DownSeconds e os outros podem revistá-lo, revivê-lo ou carregá-lo.
-- Os carros não são itens: compram-se no stand e ficam na garagem do jogador (nunca se perdem).
-- Config.Ruin é usado no servidor (que decide tudo) e no client (zonas, NPCs, stashes e textos).
-- Por agora só a staff entra (StaffOnly). Os avisos são as notificações do Clutch; do GTA só a ajuda no canto e os textos 3D.
Config.Ruin = {
    Enabled = true,
    StaffOnly = true,       -- só Admin.IsMod entra (o botão do Jogar só aparece à staff)
    Bucket = 7777,          -- routing bucket do mundo da Ruína (todos juntos, sem população do GTA)
    StartBank = 25000,      -- dinheiro no banco de quem entra pela primeira vez (na mão começa-se com 0)
    -- Kit inicial, uma vez por conta (também às contas antigas, na próxima entrada). O que não couber vai para o stash.
    StartKit = { { 'weapon_pistol50', 5 }, { 'clip', 50 } },
    StashSlots = 700,       -- slots do stash (5 por linha)
    StashMaxWeight = 5000,  -- kg do stash (só conta se o ox_inventory voltar a usar o peso)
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
    AntiTank = true,        -- um tiro na cabeça mata logo e tira o colete, com qualquer arma (client/ruin_antitank.lua)
    KillfeedRange = 500.0,  -- metros a que se vê uma morte no killfeed
    RecentKillers = 5,      -- quantos mostra o /mortes
    BagSeconds = 180,       -- quem sai do jogo fora de uma safe zone deixa as coisas numa mala, que fica lá este tempo
    KeepOnQuit = { 'armour', 'bandage', 'medkit', 'energetico' }, -- menos isto, que fica com ele
    -- Dano de cada arma (1.0 = o do GTA). Os socos não tiram vida.
    WeaponDamage = { weapon_pistol50 = 0.39, weapon_sawnoffshotgun = 0.6, weapon_unarmed = 0.0 },
    DropSeconds = 600,      -- o que um jogador larga no chão fica lá este tempo
    Plate = 'CL',           -- início da matrícula dos carros grátis e alugados (CL e 5 números)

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

    -- Rádio da Ruína (menu radial): frequências de 1 a Max; Base = primeiro canal no pma-voice (longe dos do FFA).
    Radio = { Base = 2900000, Max = 999 },
    -- Chat da Ruína (tecla T, o recurso chat do FiveM): só existe aqui; no lobby, no veto e nas partidas não há chat.
    Chat = { MaxLength = 200, Cooldown = 800 },

    -- Safe zones (raio SafeRadius): invencível, sem dano entre jogadores. A primeira é o spawn (interior: não aparece no
    -- mapa e só se sai pelo teleporte). npcs = { papel = { x, y, z, h } } com as coordenadas de um jogador nesse sítio.
    -- A staff muda um NPC com /ruina npc <papel> [reset] (fica em data/ruin_npcs.json).
    SafeZones = {
        { id = 'main', label = 'MAIN', x = -1267.0, y = -2987.0, z = -48.49, h = 0.0, interior = true, npcs = {
            loja = { -1273.4, -2984.2, -48.49, 246.37 },
            vip = { -1260.6, -2984.2, -48.49, 113.63 },
            banco = { -1274.4, -2988.4, -48.49, 280.71 },
            mercado = { -1259.6, -2988.4, -48.49, 79.29 },
            crew = { -1263.2, -2980.4, -48.49, 150.07 },
            teleportar = { -1267.0, -2979.4, -48.49, 180.0 },
            lobby = { -1270.8, -2980.4, -48.49, 209.93 },
        } },
        { id = 'motel', label = 'MOTEL', x = 337.0, y = -207.6, z = 54.1, h = 249.68, npcs = {
            geral = { 342.4, -209.6, 54.22, 69.68 },
            teleportar = { 340.4, -214.4, 54.22, 26.57 },
            lobby = { 344.2, -204.6, 54.22, 112.62 },
            stand = { 313.3, -175.1, 58.0, 67.48 },
        } },
        { id = 'sandy', label = 'SANDY SHORES', x = 356.0, y = 3428.0, z = 35.8, h = 273.07, npcs = {
            geral = { 361.6, 3428.3, 35.8, 93.07 },
            teleportar = { 360.6, 3423.9, 35.8, 48.29 },
            lobby = { 360.4, 3432.7, 35.8, 136.89 },
        } },
        { id = 'litoral', label = 'LITORAL', x = -2547.5, y = 2341.8, z = 33.06, h = 274.4, npcs = {
            geral = { -2541.0, 2342.3, 33.06, 94.4 },
            teleportar = { -2542.4, 2346.4, 33.06, 132.05 },
            lobby = { -2542.4, 2338.0, 33.06, 53.31 },
        } },
        { id = 'paleto', label = 'PALETO', x = -694.5, y = 5806.5, z = 17.33, h = 357.36, npcs = {
            geral = { -694.2, 5813.0, 17.33, 177.36 },
            teleportar = { -698.8, 5811.4, 17.33, 221.27 },
            lobby = { -689.8, 5811.6, 17.33, 137.34 },
        } },
        { id = 'campos', label = 'CAMPOS', x = 1971.5, y = 5162.5, z = 46.8, h = 226.36, npcs = {
            geral = { 1975.8, 5158.4, 46.8, 46.36 },
            teleportar = { 1977.4, 5162.9, 46.8, 93.88 },
            lobby = { 1971.4, 5156.4, 46.8, 359.06 },
        } },
        { id = 'praia', label = 'PRAIA', x = -1535.3, y = -446.4, z = 35.7, h = 178.36, npcs = {
            geral = { -1535.5, -453.4, 35.88, 358.36 },
            teleportar = { -1541.6, -448.8, 35.9, 290.85 },
            lobby = { -1528.6, -450.4, 35.6, 59.16 },
        } },
        { id = 'hookies', label = 'HOOKIES', x = -2201.0, y = 4273.0, z = 48.6, h = 305.84, npcs = {
            geral = { -2195.6, 4276.9, 49.17, 125.84 },
            teleportar = { -2198.7, 4278.6, 49.17, 157.67 },
            lobby = { -2202.4, 4279.9, 49.17, 191.47 },
        } },
        { id = 'arena', label = 'ARENA', x = -223.5, y = -2027.5, z = 27.76, h = 89.64, npcs = {
            geral = { -229.82, -2027.46, 27.76, 269.64 },
            teleportar = { -229.4, -2022.6, 27.76, 230.29 },
            lobby = { -228.8, -2032.2, 27.76, 311.57 },
        } },
        { id = 'teatro', label = 'TEATRO', x = 224.2, y = 1197.3, z = 225.46, h = 187.43, npcs = {
            geral = { 225.1, 1190.4, 225.46, 7.43 },
            teleportar = { 220.0, 1191.9, 225.46, 322.13 },
            lobby = { 230.2, 1191.6, 225.46, 46.47 },
        } },
        { id = 'ikea', label = 'IKEA', x = 2703.0, y = 3450.4, z = 55.6, h = 345.96, npcs = {
            geral = { 2704.7, 3457.2, 55.6, 165.96 },
            teleportar = { 2699.6, 3458.6, 55.6, 202.52 },
            lobby = { 2709.9, 3454.3, 55.6, 119.48 },
        } },
        { id = 'petroleo', label = 'PETRÓLEO', x = 1431.2, y = -2613.8, z = 48.15, h = 48.73, npcs = {
            geral = { 1426.3, -2609.5, 48.15, 228.73 },
            teleportar = { 1425.4, -2614.4, 48.15, 275.91 },
            lobby = { 1431.0, -2607.2, 48.15, 181.74 },
        } },
        { id = 'estrada', label = 'ESTRADA', x = 2409.5, y = -229.5, z = 85.4, h = 132.88, npcs = {
            geral = { 2405.3, -233.4, 85.4, 312.88 },
            teleportar = { 2409.2, -235.6, 85.4, 357.18 },
            lobby = { 2403.9, -228.3, 85.4, 257.91 },
        } },
        { id = 'ilha1', label = 'CAYO PERICO 1', x = 4892.0, y = -5558.0, z = 28.45, h = 178.09, npcs = {
            geral = { 4891.8, -5564.0, 28.45, 358.09 },
            teleportar = { 4887.2, -5562.6, 28.45, 313.78 },
            lobby = { 4897.0, -5562.8, 28.45, 46.17 },
        } },
        { id = 'ilha2', label = 'CAYO PERICO 2', x = 5189.5, y = -5007.4, z = 13.95, h = 205.64, npcs = {
            geral = { 5191.9, -5012.4, 13.95, 25.64 },
            teleportar = { 5196.3, -5009.8, 13.95, 70.56 },
            lobby = { 5186.4, -5012.6, 13.95, 329.2 },
        } },
    },
    -- Interior da MAIN (hangar do GTA): pede-se ao entrar na Ruína e larga-se ao sair.
    Interior = {
        ipl = 'sm_smugdlc_interior_placement_interior_0_smugdlc_int_01_milo_',
        x = -1267.0, y = -3013.0, z = -49.5,
        sets = { { 'set_tint_shell', 7 }, { 'set_floor_1' }, { 'set_floor_decal_1', 7 }, { 'set_crane_tint', 7 }, { 'set_modarea', 7 },
            { 'set_lighting_hangar_a' }, { 'set_lighting_wall_neutral' }, { 'set_lighting_tint_props', 7 },
            { 'set_office_modern' }, { 'set_bedroom_modern' }, { 'set_bedroom_tint', 7 }, { 'set_bedroom_blinds_open' } },
        off = { 'set_floor_2', 'set_lighting_hangar_b', 'set_lighting_hangar_c', 'set_office_basic', 'set_office_traditional',
            'set_bedroom_traditional', 'set_bedroom_blinds_closed' },
    },
    -- Interiores do GTA que só existem se forem pedidos: Max Renda (fabrico da cidade), quinta de Grapeseed (AFK Farm) e
    -- a entrada da Life Invader (dominação a solo).
    Ipls = { 'refit_unload', 'farm', 'farmint', 'farm_lod', 'farm_props', 'des_farmhouse', 'facelobby' },
    -- Ilha de Cayo Perico: só fica carregada com o jogador a menos de Radius do centro.
    Island = { x = 4840.571, y = -5174.425, radius = 2000.0 },

    -- Stashes: três por jogador, iguais em todo o lado. Abrem-se na caixa da MAIN ou no NPC GERAL.
    -- id = nome no ox_inventory (o primeiro é o stash antigo). O das recompensas recebe os prémios que não couberem.
    Stashes = {
        { id = 'ruina', label = 'Stash 1' },
        { id = 'ruina2', label = 'Stash 2' },
        { id = 'ruinapremios', label = 'Stash de recompensas' },
    },
    StashBoxes = { { x = -1259.2, y = -2992.4, z = -48.49, h = 60.0, model = 'prop_mil_crate_01' } },

    -- Papéis dos NPCs (onde ficam: SafeZones[].npcs).
    Npcs = {
        { role = 'loja', label = 'LOJA', model = 's_m_y_ammucity_01' },
        { role = 'vip', label = 'LOJA VIP', model = 's_m_m_highsec_01' },
        { role = 'banco', label = 'BANCO', model = 'a_m_y_busicas_01' },
        { role = 'mercado', label = 'MARKETPLACE', model = 's_m_m_strvend_01' },
        { role = 'crew', label = 'CREW', model = 'g_m_y_lost_01' },
        { role = 'geral', label = 'GERAL', model = 's_m_m_dockwork_01' },
        { role = 'stand', label = 'STAND', model = 's_m_m_autoshop_02' },
        { role = 'teleportar', label = 'TELEPORTAR', model = 's_m_m_pilot_01' },
        { role = 'lobby', label = 'LOBBY', model = 's_m_y_valet_01' },
    },

    -- Garagem (no NPC GERAL): os carros comprados no stand ficam gravados em pvp_ruin_vehicles e
    -- nunca se perdem. Tirar um carro apaga o que estiver no mundo com a mesma matrícula e cria-o junto do NPC, de graça.
    -- Os carros grátis aparecem sempre (só um de cada vez por jogador). Ao sair da Ruína os
    -- carros do jogador desaparecem do mundo (continuam na garagem).
    Garage = {
        Cooldown = 10,      -- segundos entre carros tirados da garagem
        Range = 4.0,        -- metros até ao NPC para abrir a garagem
        Free = { { 'revolter', 'Revolter' }, { 'bf400', 'BF400' } },
        RentPrice = 500,    -- os mesmos carros numa garagem de aluguer fora das safe zones (da mão e, no que faltar, do banco); dentro é grátis
        RentModel = 's_m_y_xmech_01',
        -- Garagens de aluguer, na cidade, em Sandy, em Paleto e ao pé de cada atividade: { NPC x, y, z, h, carro x, y, z, h }. Também dão os carros do jogador.
        Rentals = {
            { 310.7, -722.3, 29.3, 164.9, 309.1, -728.23, 29.32, 256.2 }, -- Los Santos: a norte da Legion Square
            { 225.29, 296.22, 105.53, 279.0, 228.24, 298.69, 105.23, 328.8 }, -- Los Santos: Vinewood
            { 1045.76, -785.57, 57.6, 356.02, 1046.53, -774.49, 57.9, 319.0 }, -- Los Santos: Mirror Park
            { -1512.29, -714.0, 27.34, 46.07, -1519.67, -706.89, 27.28, 359.4 }, -- Los Santos: Del Perro
            { 41.4, -1568.4, 29.3, 196.6, 44.34, -1578.26, 29.41, 319.7 }, -- Los Santos: Davis
            { 829.43, -2123.99, 29.3, 85.0, 826.46, -2119.02, 29.25, 0.9 }, -- Los Santos: Cypress Flats
            { 1730.4, 3711.4, 34.15, 42.9, 1725.4, 3716.78, 34.15, 20.5 }, -- Sandy Shores
            { 1352.99, 3576.42, 34.87, 278.3, 1363.23, 3577.66, 34.48, 288.1 }, -- Sandy Shores
            { 198.31, 6635.79, 31.63, 215.1, 205.43, 6625.66, 31.63, 180.0 }, -- Paleto Bay
            { -211.4, 6206.5, 31.4, 335.76, -204.6, 6221.6, 31.4, 227.2 }, -- Paleto Bay
            -- uma ao pé de cada sítio de atividade, fora da área de combate (o auto-teste confirma)
            { -553.72, -1108.56, 22.0, 309.0, -547.4, -1113.8, 21.4, 173.0 }, -- zona Redline
            { -858.5, -1268.32, 5.0, 243.15, -851.39, -1271.92, 5.0, 300.0 }, -- zona Praia
            { -1316.2, 249.9, 62.2, 354.38, -1315.56, 256.4, 62.36, 97.1 }, -- zona Playboy House
            { -239.19, 3927.74, 40.56, 338.0, -244.75, 3921.47, 39.68, 48.0 }, -- dominação Stab City
            { 2441.98, -704.69, 62.86, 262.4, 2447.08, -699.97, 62.35, 86.4 }, -- dominação 450
            { -1027.6, 4722.6, 236.0, 46.18, -1031.07, 4725.93, 235.94, 57.4 }, -- dominação Caçadores
            { -2689.6, 3258.6, 32.81, 128.72, -2694.24, 3254.88, 32.81, 60.0 }, -- dominação Zancudo
            { 1330.8, 4226.6, 33.9, 154.82, 1326.86, 4218.22, 33.55, 270.0 }, -- dominação 2008
            { 873.4, 1287.2, 357.8, 19.8, 871.6, 1292.2, 357.8, 350.0 }, -- dominação Vinewood
            { 5604.67, -5664.29, 11.1, 100.75, 5598.61, -5665.44, 11.8, 260.0 }, -- dominação Areia (ilha)
            { 4954.36, -4474.66, 9.4, 264.35, 4966.99, -4475.91, 10.43, 220.0 }, -- dominação Barco (ilha)
            { -619.73, 5264.14, 71.94, 132.8, -626.38, 5259.73, 74.49, 121.3 }, -- dominação Lenhadores
            { -1099.89, -362.58, 37.65, 241.02, -1085.19, -370.72, 36.94, 213.6 }, -- dominação Life Invader
            { 455.4, -1090.6, 29.2, 307.27, 459.25, -1087.67, 29.2, 269.3 }, -- dominação Esquadra
            { -1892.09, 2040.26, 140.9, 150.6, -1895.73, 2034.67, 140.66, 159.7 }, -- dominação Vinha
            { 2449.0, 4954.6, 45.4, 231.69, 2452.86, 4951.55, 45.12, 229.5 }, -- AFK Farm
            { 2305.4, 2606.4, 45.8, 29.05, 2303.4, 2610.0, 45.6, 0.6 }, -- cocaína
            { 985.83, -138.14, 73.9, 57.96, 977.65, -133.02, 73.9, 59.4 }, -- venda de cocaína
            { 2189.6, 5608.4, 53.6, 123.69, 2183.6, 5604.4, 53.0, 170.0 }, -- erva
            { 1325.8, -1726.93, 55.31, 317.94, 1331.89, -1720.18, 56.09, 8.4 }, -- venda de erva
            { 1515.6, -2139.4, 76.6, 48.8, 1511.19, -2135.54, 76.56, 104.2 }, -- metanfetamina
            { 120.57, -2196.57, 6.0, 301.79, 126.54, -2192.87, 6.0, 271.0 }, -- venda de metanfetamina
            { 602.06, -3139.0, 6.06, 112.9, 595.48, -3141.78, 6.06, 0.0 }, -- lavagem de dinheiro
            { -636.74, -233.6, 37.89, 135.0, -650.32, -229.27, 37.41, 53.0 }, -- fabrico de armas da cidade
            { 2332.29, 3119.32, 48.19, 101.21, 2324.57, 3117.79, 48.21, 4.0 }, -- venda de armas
        },
    },

    -- Carros no mundo (server/ruin_vehicles.lua). Distâncias em metros até ao centro do carro.
    Vehicles = {
        KeysRange = 4.0,
        RepairRange = 4.0, RepairSeconds = 3,
        TrunkRange = 5.0, TrunkSlots = 70, -- slots da mala (5 por linha)
        TrunkWeight = 50,   -- kg (só conta se o ox_inventory voltar a usar o peso); os modelos de Trunks levam mais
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
        Preview = { x = 305.1, y = -171.7, z = 58.1, h = 69.4 }, -- onde aparece o carro da pré-visualização
        TestAt = { x = 321.72, y = -241.98, z = 53.96, h = 160.0 }, -- onde começa o test drive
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
    -- Shops. Novas armas: também em ox_inventory (data/weapons.lua e web/images).
    Weapons = {
        { 'weapon_snspistol', 'SNS Pistol' }, { 'weapon_pistol', 'Pistol' }, { 'weapon_pistol_mk2', 'Pistol MK II' }, { 'weapon_pistol50', 'Pistol .50' },
        { 'weapon_machinepistol', 'Machine Pistol' }, { 'weapon_microsmg', 'Micro SMG' }, { 'weapon_combatpdw', 'Combat PDW' }, { 'weapon_smg', 'SMG' },
        { 'weapon_smg_mk2', 'SMG MK II' }, { 'weapon_assaultsmg', 'Assault SMG' }, { 'weapon_sawnoffshotgun', 'Sawnoff Shotgun' }, { 'weapon_compactrifle', 'Compact Rifle' },
        { 'weapon_advancedrifle', 'Advanced Rifle' }, { 'weapon_bullpuprifle', 'Bullpup Rifle' }, { 'weapon_militaryrifle', 'Military Rifle' }, { 'weapon_specialcarbine', 'Special Carbine' },
        { 'weapon_carbinerifle_mk2', 'Carbine MK II' }, { 'weapon_specialcarbine_mk2', 'Special Carbine MK II' }, { 'weapon_bullpuprifle_mk2', 'Bullpup Rifle MK II' }, { 'weapon_mg', 'MG' },
    },
    -- Os outros itens: { nome, etiqueta, tipo }. O que fazem está em ox_inventory/data/items.lua e data/weapons.lua.
    OtherItems = {
        { 'armour', 'Colete', 'consumivel' }, { 'bandage', 'Ligadura', 'consumivel' }, { 'medkit', 'Kit médico', 'consumivel' },
        { 'clip', 'Carregador', 'consumivel' }, { 'energetico', 'Energético', 'consumivel' },
        { 'coke', 'Cocaína', 'droga' }, { 'weed', 'Erva', 'droga' }, { 'meth', 'Metanfetamina', 'droga' },
        { 'at_flashlight', 'Lanterna', 'acessorio' }, { 'at_suppressor', 'Silenciador', 'acessorio' }, { 'at_grip', 'Punho', 'acessorio' },
        { 'at_clip_extended', 'Carregador alargado', 'acessorio' }, { 'at_compensator', 'Compensador', 'acessorio' }, { 'at_scope', 'Mira', 'acessorio' },
    },
    -- Lojas: { item, preço }. coin = 'money' (da mão) ou 'coins' (Coins do Clutch); roles = NPCs que a abrem.
    Shops = {
        loja = { coin = 'money', roles = { 'loja', 'geral' }, items = {
            { 'armour', 1000 }, { 'bandage', 100 }, { 'medkit', 500 }, { 'clip', 250 }, { 'energetico', 200 },
            { 'weapon_snspistol', 10000 }, { 'weapon_pistol', 25000 }, { 'weapon_pistol_mk2', 30000 },
            { 'at_flashlight', 1000 }, { 'at_suppressor', 1000 }, { 'at_grip', 1000 }, { 'at_clip_extended', 1000 },
            { 'at_compensator', 1000 }, { 'at_scope', 1000 },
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
    -- Mercado: paga-se com o dinheiro da mão e, no que faltar, com o do banco; recebe-se pelo banco. Uma oferta = 1 unidade.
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
            { name = 'Redline', x = -626.0, y = -870.0, z = 25.2 },
            { name = 'Forum Drive', x = -206.0, y = -1634.0, z = 33.0 },
            { name = 'Praia', x = -1129.0, y = -1376.0, z = 4.7 },
            { name = 'Pier', x = -1622.0, y = -984.0, z = 13.0 },
            { name = 'Mirror Park', x = 1026.0, y = -545.0, z = 60.5 },
            { name = 'Playboy House', x = -1522.0, y = 82.0, z = 56.6 },
            { name = 'Praça', x = 173.0, y = -909.0, z = 30.3 },
            { name = 'Sandy', x = 1912.0, y = 3822.0, z = 32.4 },
            { name = 'Paleto', x = -39.0, y = 6489.0, z = 31.6 },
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
                { name = 'Stab City', x = 17.0, y = 3685.0, z = 39.5, radius = 180.0 },
                { name = '450', x = 2692.0, y = -702.0, z = 38.5, radius = 180.0 },
                { name = 'Caçadores', x = -1118.0, y = 4928.0, z = 217.0, radius = 120.0 },
                { name = 'Zancudo', x = -3026.0, y = 3350.0, z = 12.0, radius = 180.0 },
                { name = '2008', x = 1318.0, y = 4400.0, z = 44.4, radius = 120.0 },
                { name = 'Vinewood', x = 724.0, y = 1288.0, z = 360.3, radius = 120.0 },
                { name = 'Areia', x = 5420.0, y = -5790.0, z = 26.0, radius = 120.0 },
                { name = 'Barco', x = 4779.0, y = -4413.0, z = 20.9, radius = 120.0 },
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
            Model = 'g_m_m_armboss_01',
            Places = {
                { name = 'Banco', x = 259.86, y = 216.68, z = 106.29, radius = 27.5, h = 61.65 },
                { name = 'Lenhadores', x = -552.82, y = 5348.57, z = 74.74, radius = 33.0, h = 182.53 },
                { name = 'Life Invader', x = -1057.03, y = -239.54, z = 44.02, radius = 33.0, h = 115.0 },
                { name = 'Esquadra', x = 438.63, y = -981.98, z = 30.68, radius = 25.0, h = 90.0 },
                { name = 'Vinha', x = -1884.73, y = 2101.78, z = 138.43, radius = 15.0, h = 180.0 },
            },
            Prizes = {
                { 'black_money', 12500, 25000, 0.2 }, { 'black_money', 25000, 37500, 0.08 }, { 'black_money', 37500, 50000, 0.05 },
                { 'black_money', 50000, 75000, 0.02 }, { 'weapon_pistol', 1, 1, 0.14 }, { 'weapon_snspistol', 1, 1, 0.14 },
                { 'weapon_pistol_mk2', 1, 1, 0.14 }, { 'weapon_pistol50', 1, 1, 0.08 }, { 'weapon_machinepistol', 1, 1, 0.04 },
                { 'weapon_microsmg', 1, 1, 0.04 }, { 'weapon_smg', 1, 1, 0.04 }, { 'weapon_smg_mk2', 1, 1, 0.03 },
            },
        },
    },

    -- Cabeça a prémio (server/ruin_bounty.lua). O prémio é em dinheiro sujo.
    Bounty = {
        Kills = 5,           -- kills seguidas sem morrer para ficar a prémio (as da mesma crew não contam)
        Prize = 25000,       -- prémio ao ficar marcado
        PerKill = 10000,     -- a mais por cada kill depois disso
        Max = 150000,
        BlipSeconds = 10,    -- de quanto em quanto tempo o ponto no mapa se atualiza
        SafeMinutes = 3,     -- mais do que isto seguido numa safe zone: perde a marca e não recebe
        SurviveMinutes = 15, -- aguentar este tempo marcado
        SurviveShare = 0.5,  -- dá esta parte do prémio
    },

    -- Territórios de crew (server/ruin_territory.lua): os sítios das dominações de crews.
    Territory = {
        Max = 3,             -- territórios por crew (contam também as guerras marcadas para os conquistar)
        Income = 50000,      -- dinheiro sujo por dia de cada um, à meia-noite do servidor, para o stash da crew
        Colours = { 3, 2, 5, 27, 17, 8, 30, 29, 10 }, -- cores do mapa (GTA), à vez pelas crews
        War = {
            Cost = 100000,   -- quem declara paga isto em dinheiro limpo (da mão e, no que faltar, do banco)
            Hour = 21,       -- hora a que começam (hora do servidor)
            Notice = 3,      -- horas de aviso, no mínimo; com menos fica para o dia seguinte
            Warn = 10,       -- minutos antes em que se avisa outra vez
            Minutes = 15,    -- duração: quem chegar aos 100% ganha logo; no fim ganha quem lidera
            MinAlive = 4,    -- membros vivos lá dentro para contar
            ShowMinutes = 5, -- até aqui cada lado tem de ter tido MinAlive lá dentro, senão conta como não ter aparecido
            TestShowMinutes = 1, -- o mesmo nas guerras de teste da staff, em que basta 1 vivo
        },
    },

    -- Trabalhos no mapa (server/ruin_work.lua). kind:
    --   'farm'  repete a cada seconds: tira take e dá give { item, quantidade } ('bank' = vai direto para o banco)
    --   'wash'  lava todo o dinheiro sujo da mão (Wash)
    --   'craft' bancada do ox_inventory: cada arma custa dinheiro limpo da mão. items = { arma, preço }
    --   'sell'  compra armas por metade do preço da loja ou do fabrico, em dinheiro sujo
    -- (x, y, z) = coordenadas de um jogador nesse sítio. model = NPC; sem model é só o texto. radius = círculo no mapa.
    WorkRange = 3.0,      -- metros para começar
    WorkLeave = 10.0,     -- metros a que o trabalho se cancela (também ao morrer ou ao entrar num veículo)
    Wash = { Min = 50000, Rate = 75 }, -- mínimo de dinheiro sujo e % que se recebe
    Work = {
        { id = 'afk', kind = 'farm', label = 'AFK Farm', x = 2451.09, y = 4988.05, z = 46.81, seconds = 60,
            give = { 'bank', 1000 }, blip = { 276, 37 } },
        { id = 'coca', kind = 'farm', label = 'Cocaína', x = 2338.5, y = 2585.0, z = 46.65, seconds = 10,
            give = { 'coke', 10 }, blip = { 501, 37 }, radius = 100.0, area = 37 },
        { id = 'coca_venda', kind = 'farm', label = 'Venda de cocaína', x = 980.83, y = -120.3, z = 73.91, seconds = 10,
            take = { 'coke', 10 }, give = { 'black_money', 25000 }, blip = { 501, 37 }, radius = 100.0, area = 27 },
        { id = 'erva', kind = 'farm', label = 'Erva', x = 2195.94, y = 5595.43, z = 53.77, seconds = 10,
            give = { 'weed', 10 }, blip = { 469, 69 }, radius = 100.0, area = 37 },
        { id = 'erva_venda', kind = 'farm', label = 'Venda de erva', x = 1286.8, y = -1698.55, z = 55.07, seconds = 10,
            take = { 'weed', 10 }, give = { 'black_money', 25000 }, blip = { 469, 69 }, radius = 100.0, area = 27 },
        { id = 'meta', kind = 'farm', label = 'Metanfetamina', x = 1549.1, y = -2143.62, z = 77.95, seconds = 10,
            give = { 'meth', 10 }, blip = { 499, 3 }, radius = 100.0, area = 37 },
        { id = 'meta_venda', kind = 'farm', label = 'Venda de metanfetamina', x = 160.22, y = -2196.5, z = 6.05, seconds = 10,
            take = { 'meth', 10 }, give = { 'black_money', 25000 }, blip = { 499, 3 }, radius = 100.0, area = 27 },
        { id = 'lavagem', kind = 'wash', label = 'Lavagem de dinheiro', x = 583.58, y = -3107.64, z = 6.07, h = 180.0,
            seconds = 30, model = 'g_m_m_chiboss_01', blip = { 500, 37 }, radius = 100.0, area = 36 },
        { id = 'fabrico_sandy', kind = 'craft', label = 'Fabrico de armas', x = 1402.51, y = 3599.8, z = 35.03, h = 186.7,
            seconds = 5, model = 's_m_y_armymech_01', blip = { 402, 37 }, radius = 100.0, area = 27, items = {
                { 'weapon_pistol50', 50000 }, { 'weapon_microsmg', 225000 }, { 'weapon_combatpdw', 250000 }, { 'weapon_assaultsmg', 280000 },
                { 'weapon_mg', 450000 }, { 'weapon_bullpuprifle', 750000 }, { 'weapon_specialcarbine', 800000 },
                { 'weapon_bullpuprifle_mk2', 850000 }, { 'weapon_specialcarbine_mk2', 900000 },
            } },
        { id = 'fabrico_cidade', kind = 'craft', label = 'Fabrico de armas', x = -586.48, y = -255.96, z = 35.91, h = 210.5,
            seconds = 5, model = 's_m_y_armymech_01', blip = { 402, 37 }, radius = 100.0, area = 27, items = {
                { 'weapon_machinepistol', 200000 }, { 'weapon_smg', 250000 }, { 'weapon_smg_mk2', 300000 }, { 'weapon_sawnoffshotgun', 350000 },
                { 'weapon_compactrifle', 550000 }, { 'weapon_militaryrifle', 800000 }, { 'weapon_carbinerifle_mk2', 850000 },
                { 'weapon_advancedrifle', 1000000 },
            } },
        { id = 'venda_armas', kind = 'sell', label = 'Vender armas', x = 2362.95, y = 3135.6, z = 48.26, h = 105.0,
            seconds = 5, model = 'g_m_y_salvaboss_01', blip = { 110, 2 }, radius = 100.0, area = 20 },
    },
}

Ruin = Ruin or {}
local R = Config.Ruin

-- Catálogo: Ruin.Items[nome] = { name, label, type = 'weapon' | 'consumivel' | 'droga' | 'acessorio', maxPrice (mercado,
-- ou nil), order }. Ruin.ItemList segue a ordem da configuração (é a ordem das listas).
Ruin.Items, Ruin.ItemList = {}, {}
local function addItem(name, label, kind)
    assert(not Ruin.Items[name], 'item repetido na Ruína: ' .. name)
    local it = { name = name, label = label, type = kind, order = #Ruin.ItemList + 1 }
    Ruin.Items[name] = it
    Ruin.ItemList[#Ruin.ItemList + 1] = it
    if kind == 'weapon' then it.maxPrice = R.MarketMaxPrice end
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

--- A bancada de um sítio 'craft' para o ox_inventory (RegisterCraftingBench). O dinheiro é o único ingrediente.
function Ruin.CraftBench(w)
    local items = {}
    for i, e in ipairs(w.items) do
        items[i] = { name = e[1]:upper(), ingredients = { money = e[2] }, duration = w.seconds * 1000, count = 1 }
    end
    return { id = 'ruina_' .. w.id, label = w.label, items = items }
end

--- O que dão por uma arma usada: metade do preço da loja (dinheiro) ou do fabrico. nil = não a compram.
function Ruin.SellPrice(name)
    local it = Ruin.Items[name]
    local price = it and it.type == 'weapon' and (Ruin.ShopPrice('loja', name) or crafted[name])
    return price and price // 2 or nil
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
do -- cada farm, venda, fabrico, lavagem, zona e dominação tem uma garagem de aluguer perto, fora das áreas de combate
    for _, list in ipairs({ R.Work, R.Zones.Places, R.Domination.Crew.Places, R.Domination.Solo.Places }) do
        for _, p in ipairs(list) do
            local combat = list == R.Zones.Places and R.Zones.Radius or list ~= R.Work and p.radius or 0.0
            local reach, near = math.max(250.0, combat + 200.0), false
            for _, g in ipairs(Ruin.Rentals) do
                local d = math.sqrt((g.x - p.x) ^ 2 + (g.y - p.y) ^ 2)
                near = near or d <= reach
                assert(d > combat and (g.spot.x - p.x) ^ 2 + (g.spot.y - p.y) ^ 2 > combat ^ 2, 'garagem de aluguer dentro de ' .. (p.name or p.id))
            end
            assert(near, 'sem garagem de aluguer perto: ' .. (p.name or p.id))
        end
    end
end
assert(#R.SafeZones == 15 and Ruin.SafeZoneAt(-1267.0, -3013.0, -48.5).id == 'main' and Ruin.SafeZoneAt(-1267.0, -3013.0, 14.0) == nil)
assert(Ruin.SafeZoneAt(337.0 + 90.0, -207.0, 54.0).id == 'motel' and Ruin.SafeZoneAt(0.0, 0.0, 30.0) == nil)
assert(Ruin.RespawnFor(2700.0, 3000.0, 50.0).id == 'ikea' and Ruin.RespawnFor(-1267.0, -3013.0, 14.0).id ~= 'main')
for _, zone in ipairs(R.SafeZones) do -- todas têm teleporte e lobby, e os NPCs estão dentro da zona
    assert(zone.npcs.teleportar and zone.npcs.lobby, zone.id)
    for role, p in pairs(zone.npcs) do assert(Ruin.NpcRoles[role] and Ruin.SafeZoneAt(p[1], p[2], p[3]) == zone, zone.id .. ' ' .. role) end
end
assert(Ruin.NpcSpot('motel', 'stand') and not Ruin.NpcSpot('main', 'stand') and Ruin.NpcSpot('main', 'loja', { x = 0, y = 0, z = 0 }) == -1273.4)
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
do -- territórios: nomes diferentes (são a chave na base de dados) e valores com sentido
    local seen, T, B = {}, R.Territory, R.Bounty
    for _, p in ipairs(R.Domination.Crew.Places) do
        assert(not seen[p.name] and #p.name <= 32, p.name)
        seen[p.name] = true
    end
    assert(T.War.ShowMinutes < T.War.Minutes and T.War.TestShowMinutes < T.War.Minutes and #T.Colours > 0)
    assert(B.Prize <= B.Max and B.Kills > 0 and B.SurviveShare <= 1)
end
