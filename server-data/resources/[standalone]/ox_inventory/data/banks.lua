-- Banco no inventário: ATMs (props do mapa) e balcões de banco abrem um painel no inventário secundário.
--
--   Contas:  pessoal (conta 'bank' do ESX), da empresa (esx_addonaccount `society_<job>`, só para cargos permitidos)
--            e partilhadas (um jogador dá acesso à sua conta pessoal a outro, por ID).
--   Ações:   depositar, levantar e transferir (por ID de jogador online). Tudo fica no histórico.
--   Dinheiro em mão = item `money` do inventário (levantar exige espaço na grelha).

return {
    enabled = false,

    currency = '€',

    -- dias de histórico mostrados e nº máximo de linhas
    historyDays = 7,
    maxHistory = 60,

    -- animação antes de abrir o banco / ATM (como no gbank); time em ms
    animation = { enabled = true, time = 2500, dict = 'mp_common', name = 'givetake1_a' },

    -- 0 = sem limite; limite de valor por operação
    maxAmount = 0,

    -- Transferência mínima/máxima por pessoa (0 = sem limite no máximo)
    minTransfer = 1,

    -- true = só abre num ATM se coincidir com uma coordenada de `atmCoords` (os props do mapa não são
    -- sincronizados, por isso o servidor não os consegue ver). false = aceita qualquer ATM detetado pelo cliente.
    strictATM = false,
    atmCoords = {
        -- vec3(149.4, -1038.9, 29.4),
    },

    -- props de ATM detetados pelo cliente (carrega E perto)
    atmModels = { `prop_atm_01`, `prop_atm_02`, `prop_atm_03`, `prop_fleeca_atm` },
    atmDistance = 1.6,

    -- balcões de banco (marcador + blip). Exemplos: confirma as coordenadas no teu mapa.
    bankDistance = 2.0,
    banks = {
        { label = 'Banco Fleeca', coords = vec3(149.9, -1040.46, 29.37) },
        { label = 'Banco Pacific', coords = vec3(247.2, 222.2, 106.29) },
        { label = 'Banco Fleeca', coords = vec3(-1212.98, -330.84, 37.79) },
        { label = 'Banco Fleeca', coords = vec3(-2962.58, 482.63, 15.7) },
    },
    blip = { sprite = 108, colour = 2, scale = 0.7 },

    -- Contas de empresa: cargos (job.grade_name) que podem mexer na conta `society_<job>`.
    businessRanks = { boss = true },
    -- por job: { gerente = true, boss = true }
    businessOverrides = {},

    -- Máximo de pessoas com acesso à tua conta
    maxShared = 5,
}
