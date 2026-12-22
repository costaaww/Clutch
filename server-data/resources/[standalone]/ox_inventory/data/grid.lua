-- Configuração do sistema Grid e extras.
-- Todas as chaves são opcionais: o que faltar usa o valor por omissão de modules/grid/shared.lua.
--
-- Grid.enabled = false  -> todos os itens ocupam 1 slot (sem tamanhos nem rotação). O nº de slots continua a ser
-- width*height de cada tipo de inventário.

return {
    Grid = {
        enabled = false,
        allowRotation = true,
        defaultWidth = 5,
        defaultHeight = 4,

        -- true = todos os inventários têm EXATAMENTE width*height slots (ignora o nº de slots pedido por scripts/stash).
        -- A altura só cresce se, ao carregar, houver itens que não caibam (expandOnOverflow).
        fixedSize = true,

        -- Se os itens guardados não couberem na grelha (ex.: migração), a altura cresce em vez de perder itens.
        expandOnOverflow = true,

        -- Tamanho de grelha por tipo de inventário. Se um inventário registar mais slots do que
        -- width*height (ex.: stash com slots = 100), a altura é aumentada para não perder slots.
        inventories = {
            player      = { width = 5, height = 4 }, -- 20 slots
            stash       = { width = 5, height = 140 },
            glovebox    = { width = 5, height = 9 },
            trunk       = { width = 5, height = 9 },
            drop        = { width = 5, height = 9 },
            dumpster    = { width = 5, height = 9 },
            container   = { width = 5, height = 9 },
            shop        = { width = 5, height = 4 },
            crafting    = { width = 5, height = 4 }, -- o painel de craft usa sempre o tamanho do inventário do jogador
            policeevidence = { width = 5, height = 9 },
            temp        = { width = 5, height = 9 },
        },

        -- Tamanho por omissão (largura, altura) quando o item não define `size`.
        defaultSize = { 1, 1 },
        weaponSize = { 2, 2 },
        ammoSize = { 1, 1 },

        -- Substituições por nome de item (têm prioridade sobre tudo, exceto `size` definido em data/items.lua).
        itemSizes = {
            WEAPON_PISTOL50 = { 2, 1 },
            WEAPON_PISTOL = { 2, 1 },
            WEAPON_COMBATPISTOL = { 2, 1 },
            WEAPON_APPISTOL = { 2, 1 },
            WEAPON_PISTOL_MK2 = { 2, 1 },
            WEAPON_SNSPISTOL = { 2, 1 },
            WEAPON_SNSPISTOL_MK2 = { 2, 1 },
            WEAPON_HEAVYPISTOL = { 2, 1 },
            WEAPON_VINTAGEPISTOL = { 2, 1 },
            WEAPON_REVOLVER = { 2, 1 },
            WEAPON_REVOLVER_MK2 = { 2, 1 },
            WEAPON_DOUBLEACTION = { 2, 1 },
            WEAPON_MARKSMANPISTOL = { 2, 1 },
            WEAPON_RAYPISTOL = { 2, 1 },
            WEAPON_CERAMICPISTOL = { 2, 1 },
            WEAPON_MIIGHTYPISTOL = { 2, 1 },
            WEAPON_MICROSMG = { 2, 2 },
            WEAPON_SMG = { 2, 2 },
            WEAPON_SMG_MK2 = { 2, 2 },
            WEAPON_ASSAULTSMG = { 2, 2 },
            WEAPON_COMBATPDW = { 2, 2 },
            WEAPON_MACHINEPISTOL = { 2, 2 },
            WEAPON_MINISMG = { 2, 2 },
            WEAPON_PUMPSHOTGUN = { 3, 2 },
            WEAPON_PUMPSHOTGUN_MK2 = { 3, 2 },
            WEAPON_SAWNOFFSHOTGUN = { 3, 2 },
            WEAPON_ASSAULTSHOTGUN = { 3, 2 },
            WEAPON_BULLPUPSHOTGUN = { 3, 2 },
            WEAPON_HEAVYSHOTGUN = { 3, 2 },
            WEAPON_ASSAULTRIFLE = { 3, 2 },
            WEAPON_ASSAULTRIFLE_MK2 = { 3, 2 },
            WEAPON_CARBINERIFLE = { 3, 2 },
            WEAPON_CARBINERIFLE_MK2 = { 3, 2 },
            WEAPON_ADVANCEDRIFLE = { 3, 2 },
            WEAPON_SPECIALCARBINE = { 3, 2 },
            WEAPON_SPECIALCARBINE_MK2 = { 3, 2 },
            WEAPON_BULLPUPRIFLE = { 3, 2 },
            WEAPON_BULLPUPRIFLE_MK2 = { 3, 2 },
            WEAPON_COMPACTRIFLE = { 3, 2 },
            WEAPON_MG = { 3, 2 },
            WEAPON_COMBATMG = { 3, 2 },
            WEAPON_COMBATMG_MK2 = { 3, 2 },
            WEAPON_GUSENBERG = { 3, 2 },
            WEAPON_SNIPERRIFLE = { 4, 2 },
            WEAPON_HEAVYSNIPER = { 4, 2 },
            WEAPON_HEAVYSNIPER_MK2 = { 4, 2 },
            WEAPON_MARKSMANRIFLE = { 4, 2 },
            WEAPON_MARKSMANRIFLE_MK2 = { 4, 2 },
            WEAPON_HEAVYRIFLE = { 3, 2 },
            WEAPON_MILITARYRIFLE = { 3, 2 },
            WEAPON_TACTICALRIFLE = { 3, 2 },
            WEAPON_MUSKET = { 4, 2 },
            WEAPON_RPG = { 4, 2 },
            WEAPON_GRENADELAUNCHER = { 4, 2 },
            WEAPON_GRENADELAUNCHER_SMOKE = { 4, 2 },
            WEAPON_MINIGUN = { 4, 2 },
            WEAPON_FIREWORK = { 4, 2 },
            WEAPON_RAILGUN = { 4, 2 },
            WEAPON_HOMINGLAUNCHER = { 4, 2 },
            WEAPON_COMPACTLAUNCHER = { 4, 2 },
            WEAPON_RAYCARBINE = { 4, 2 },   
        },
    },

    Bags = {
        enabled = true,
        -- Fração do peso interno de um container que conta para o peso do jogador (1.0 = comportamento original).
        weightContribution = 0,
        -- Containers dentro de containers estão bloqueados (impede loops).
    },

    -- Limites por stack (estilo esx_inventoryhud): cada item tem um máximo por slot; ao passar o limite o resto
    -- vai para outro slot (que ocupa mais uma célula da grelha).
    Limits = {
        enabled = true,
        -- true = o peso deixa de limitar (só a grelha e o limite de stack contam). A interface esconde o peso.
        ignoreWeight = true,
        -- Limite para itens sem `limit` próprio (nil = sem limite de stack).
        defaultLimit = nil,
        -- Limite de cada acessório de arma. As armas não empilham: uma por slot.
        componentLimit = 10,
        -- Limite por nome de item (têm prioridade sobre defaultLimit; `limit = N` em data/items.lua tem prioridade sobre tudo).
        itemLimits = {
            energetico = 5,
            medkit = 5,
            armour = 10,
            bandage = 20,
            clip = 25,
            coke = 100,
            weed = 100,
            meth = 100,
        },
    },

    -- Munições guardadas na arma (estilo esx_inventoryhud): a arma guarda até `maxAmmo` balas no metadata
    -- (`ammo` = total, `ammoInClip` = carregador atual). As balas só entram na arma através de carregadores (itens).
    -- O R do GTA recarrega a partir das balas guardadas na própria arma.
    Ammo = {
        enabled = true,
        -- true = munições sem fim: as armas não guardam balas nem se gastam.
        infinite = false,
        maxAmmo = 250,
        -- Recarrega sozinho quando o carregador chega a 0 e a arma ainda tem balas guardadas.
        autoReload = true,
        -- false = itens de munição solta ('ammo-9', ...) deixam de poder carregar armas.
        allowLooseAmmo = false,
        -- Tempo (ms) da barra de progresso ao meter um carregador na arma. 0 = sem barra, entra logo.
        loadTime = 0,
        -- Carregadores: nome do item -> { ammo = tipo de munição das armas compatíveis, rounds = balas que traz }.
        -- Os itens estão definidos em data/items.lua; podes acrescentar mais aqui e lá.
        -- ammo = 'any' serve em todas as armas de fogo.
        clips = { clip = { ammo = 'any', rounds = 25 } },
    },

    -- Interface. contextMenu/tooltip desligados: sem menu do botão direito nem tooltip ao parar o rato num item.
    -- weaponPanel: com o rato sobre uma arma, Alt abre o painel com as balas e os componentes da arma.
    UI = {
        contextMenu = false,
        tooltip = false,
        weaponPanel = true,
    },

    -- Sistema de XP de craft. Cada receita pode ter `level` (nível mínimo), `xp` (XP ganho) e `skill`.
    -- Dados guardados na tabela `ox_crafting_xp` (criada automaticamente).
    Crafting = {
        enabled = false,
        defaultSkill = 'crafting',
        maxLevel = 50,
        -- XP total necessário para o nível N = baseXp * (N-1) ^ exponent  (nível 1 = 0 XP)
        baseXp = 200,
        exponent = 2.0,
        -- XP por omissão quando a receita não define `xp`.
        defaultXp = 10,
    },

    Durability = {
        enabled = true,
        -- O que acontece quando a durabilidade chega a 0, se o item não definir `durabilityEnd`:
        -- 'destroy' (remove o item), 'lock' (fica inutilizável até ser reparado) ou 'none'.
        onZero = 'lock',
    },

    Clothing = {
        enabled = false,
        -- Nome do adapter em modules/clothing/adapters/<nome>.lua
        adapter = 'default',
        maxOutfits = 10,
        -- Animação ao tirar/pôr cada peça na barra de roupa.
        animations = true,
    },

    Consume = {
        enabled = true,
        -- Nome do adapter em modules/consume/adapters/<nome>.lua
        adapter = 'esx_status',
        sounds = {
            eat = { name = 'eat', volume = 0.4 },
            drink = { name = 'drink', volume = 0.4 },
        },
    },

    AutoSort = {
        enabled = false, -- botão "Organizar" removido da interface (a lógica no servidor continua disponível)
        allowRotation = true,
        -- Tempo mínimo (ms) entre duas organizações do mesmo jogador.
        cooldown = 1500,
    },

    Metadata = {
        -- Limites aplicados no servidor às notas/etiquetas editáveis.
        maxLabel = 40,
        maxDescription = 200,
    },
}
