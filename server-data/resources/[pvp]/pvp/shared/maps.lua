-- Mapas disponíveis. Adicionar um mapa = adicionar uma entrada aqui.
-- Imagem opcional: maps/<id>.webp, tirada em jogo com /pvpmapa <id> (sem imagem, a NUI usa a cor do mapa).
--   center/radius = zona jogável (fora dela o jogador perde vida).
--   spawns        = ponto de cada equipa; a altura (z) é corrigida para o chão no client,
--                   por isso basta um z aproximado. Ajusta as posições em jogo (/coords ou similar).
--   storm         = (opcional, modo tempestade) { radius = número ou { ['1v1'] = ..., ['5v5'] = ... }, angle = graus
--                   da linha entre as duas equipas }. Centro, spawns e carros podem ser gravados em jogo com /pvpstorm
--                   (ficam em data/stormmaps.json e têm prioridade).
--   vehicles      = (opcional) veículos fixos em todas as partidas do mapa, para servir de cobertura:
--                   trancados, imóveis e indestrutíveis. { model = 'burrito', coords = vec4(x, y, z, heading) }
Maps = {
    List = {
        {
            id = 'stab', label = 'Stab City', color = '#2f6f9f',
            description = '',
            center = vec3(122.9513, 3756.6602, 38.6307), radius = 120.0,
            spawns = { attackers = vec3(153.2736, 3668.1760, 31.5558), defenders = vec3(70.5360, 3782.7651, 33.7810) },
            -- Tempestade: centro puxado ~115 m para sul (o lago Alamo fica a norte); equipas a este e a oeste, ao longo da margem.
            storm = { center = vec3(115.0, 3640.0, 34.0), radius = { ['1v1'] = 200.0, ['2v2'] = 200.0, ['5v5'] = 300.0 }, angle = 0 },
        },
        {
            id = 'monte_stab', label = 'Monte Stab', color = '#b5652b',
            description = '',
            center = vec3(545.7057, 3366.6982, 99.9868), radius = 125.0,
            spawns = { attackers = vec3(638.2607, 3404.0815, 82.7759), defenders = vec3(531.5421, 3352.4751, 97.9464) },
            -- Tempestade: colinas entre Stab City e Sandy; zona média e equipas na diagonal das duas encostas.
            storm = { radius = { ['1v1'] = 180.0, ['2v2'] = 200.0, ['5v5'] = 300.0 }, angle = 20 },
        },
        {
            id = 'cacadores', label = 'Caçadores', color = '#c9a227',
            description = '',
            center = vec3(-1123.5826, 4894.3052, 219.4197), radius = 75.0,
            spawns = { attackers = vec3(-1146.6621, 4919.0078, 220.3636), defenders = vec3(-1089.1036, 4879.0215, 216.2197) },
            -- Tempestade: monte íngreme à volta; zona mais pequena para não meter as equipas em ribanceiras.
            storm = { radius = { ['1v1'] = 150.0, ['2v2'] = 180.0, ['5v5'] = 250.0 }, angle = 45 },
            vehicles = {
                { model = 'burrito', coords = vec4(-1126.4457, 4907.5132, 218.5435, 47.5976) },
                { model = 'tiptruck2', coords = vec4(-1137.4565, 4893.1309, 218.5160, 37.8811) },
            },
        },
        {
            id = 'pescadores', label = 'Pescadores', color = '#2f8f8a',
            description = '',
            center = vec3(3893.7859, 4369.6938, 19.7351), radius = 75.0,
            spawns = { attackers = vec3(3869.2993, 4348.2671, 6.2760), defenders = vec3(3929.6003, 4391.0195, 16.6911) },
            -- Tempestade: o mar fica a este; centro puxado ~130 m para oeste e equipas a norte e a sul, ao longo da costa.
            storm = { center = vec3(3765.0, 4370.0, 30.0), radius = { ['1v1'] = 150.0, ['2v2'] = 180.0, ['5v5'] = 250.0 }, angle = 90 },
        },
        {
            id = 'mirror_park', label = 'Mirror Park', color = '#7a5cc2',
            description = '',
            center = vec3(1329.5200, -561.7224, 73.1615), radius = 95.0,
            spawns = { attackers = vec3(1280.0021, -508.6007, 69.0927), defenders = vec3(1360.0181, -602.8637, 74.3379) },
            -- Tempestade: bairro com muitas ruas; zona grande e equipas em cantos opostos do bairro.
            storm = { radius = { ['1v1'] = 220.0, ['2v2'] = 230.0, ['5v5'] = 350.0 }, angle = 45 },
        },
        {
            -- Mapa grande de teste do modo tempestade (Sandy Shores: vila, aeródromo e deserto à volta).
            id = 'sandy', label = 'Sandy Shores', color = '#c08a3e',
            description = '',
            center = vec3(1780.0, 3680.0, 34.0), radius = 250.0,
            spawns = { attackers = vec3(1580.0, 3620.0, 35.0), defenders = vec3(1980.0, 3740.0, 32.0) },
            -- Tempestade: vila e aeródromo em terreno plano; o lago Alamo fica a oeste, longe da zona.
            storm = { radius = { ['1v1'] = 220.0, ['2v2'] = 250.0, ['5v5'] = 400.0 }, angle = 15 },
        },
        {
            id = 'fuente_blanca', label = 'La Fuente Blanca', color = '#b8475a',
            description = '',
            center = vec3(1428.0203, 1154.5625, 114.3696), radius = 75.0,
            spawns = { attackers = vec3(1380.3250, 1147.4604, 114.3259), defenders = vec3(1481.3741, 1154.2369, 114.2993) },
            -- Tempestade: rancho no meio das colinas; equipas a este e a oeste, como na arena.
            storm = { radius = { ['1v1'] = 200.0, ['2v2'] = 220.0, ['5v5'] = 320.0 }, angle = 0 },
        },
    },
    ById = {},
}

for _, map in ipairs(Maps.List) do
    assert(map.center and map.radius and map.spawns.attackers and map.spawns.defenders, ('Maps: %s sem zona ou spawns'):format(map.id))
    Maps.ById[map.id] = map
    map.vehicles = map.vehicles or {}
    for i, v in ipairs(map.vehicles) do
        assert(type(v.model) == 'string' and v.model ~= '' and type(v.coords) == 'vector4',
            ('Maps: %s, veículo %d precisa de model (texto) e coords (vec4)'):format(map.id, i))
    end
end

-- Cada modo tem a sua lista de mapas (Config.Modes[].maps).
for _, mode in ipairs(Config.Modes) do
    assert(type(mode.maps) == 'table' and #mode.maps >= Config.Veto.MapsOffered,
        ('Maps: o modo %s precisa de pelo menos %d mapas'):format(mode.id, Config.Veto.MapsOffered))
    for _, id in ipairs(mode.maps) do
        assert(Maps.ById[id], ('Maps: o modo %s usa um mapa desconhecido (%s)'):format(mode.id, id))
    end
end
