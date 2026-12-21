-- Influências: zonas onde os jobs disputam influência (territórios).
-- Os crafts ligam-se a estas zonas em data/crafting.lua (`influence = 'id_da_zona'`); aqui só se define a disputa.
--
-- Dentro de cada zona, o job (ou grupo) com MAIS jogadores presentes ganha influência; se o dono atual tiver menos
-- jogadores que outro grupo, a influência dele desce até 0% (zona neutra) e depois o novo grupo começa a subir.
-- Empate no topo = nada muda. Um grupo só conta se tiver pelo menos `minMembers` jogadores dentro da zona.
--
-- Em `jobs` podes pôr nomes de jobs e/ou a palavra 'civis': todos os jobs NÃO whitelisted (coluna `whitelisted`
-- da tabela `jobs`) que não estejam listados à parte contam juntos como um único grupo chamado 'civis'.

return {
    enabled = false,

    -- Escreve na consola do servidor, a cada tick, quem está em cada zona e o estado (para testar).
    debug = false,

    -- Segundos entre cada atualização da influência e quantos % sobe/desce em cada uma (podem ser alterados por zona).
    tick = 5,
    step = 1,

    -- Nº mínimo de membros de um grupo dentro da zona para este poder subir/descer a influência (podes alterar por zona).
    minMembers = 2,

    -- Cor de cada grupo na NUI e no mapa (hex). Grupos sem cor usam uma cor gerada.
    colors = {
        civis = '#9aa4b2',
        kodaks = '#f5a623',
        triade = '#e0443e',
        families = '#3fb950',
        crips = '#3d7dff',
        bloods = '#d63384',
        acres = '#a371f7',
    },

    -- Nome mostrado na NUI. Se faltar, usa o label do job (tabela jobs).
    labels = {
        civis = 'Civis',
    },

    -- Cor do blip (id de cor do GTA) por grupo no mapa; `neutral` é usada quando a zona não tem dono.
    blipColours = {
        neutral = 4,
        civis = 0,
        kodaks = 81,
        triade = 1,
        families = 2,
        crips = 3,
        bloods = 59,
        acres = 27,
    },

    zones = {
        {
            id = 'marine',
            label = 'Marine',
            coords = vec3(-502.2796, -2704.3169, 8.7580),
            radius = 250.0,
            -- quem pode disputar a zona
            jobs = { 'kodaks', 'triade', 'families', 'civis' },
            -- opcionais (substituem os valores globais):
            minMembers = 1,                         -- número, ou { default = 2, kodaks = 3 }
            tick = 5,
            -- step = 1,
            -- blip = false,                           -- sem blip de raio no mapa
            -- initial = { owner = 'kodaks', influence = 40 }, -- estado inicial (só quando a zona ainda não existe na base de dados)
        },
    },
}
