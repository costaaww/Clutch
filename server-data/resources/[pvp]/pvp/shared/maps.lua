-- Mapas disponíveis. Adicionar um mapa = adicionar uma entrada aqui.
-- Imagem opcional: web/public/maps/<id>.jpg (sem imagem, a NUI usa a cor do mapa).
--   center/radius = zona jogável (fora dela o jogador perde vida).
--   spawns        = ponto de cada equipa; a altura (z) é corrigida para o chão no client,
--                   por isso basta um z aproximado. Ajusta as posições em jogo (/coords ou similar).
Maps = {
    List = {
        {
            id = 'stab', label = 'Stab City', color = '#2f6f9f',
            description = '',
            center = vec3(122.9513, 3756.6602, 38.6307), radius = 120.0,
            spawns = { attackers = vec3(153.2736, 3668.1760, 31.5558), defenders = vec3(70.5360, 3782.7651, 33.7810) },
        },
        {
            id = 'monte_stab', label = 'Monte Stab', color = '#b5652b',
            description = '',
            center = vec3(545.7057, 3366.6982, 99.9868), radius = 125.0,
            spawns = { attackers = vec3(638.2607, 3404.0815, 82.7759), defenders = vec3(531.5421, 3352.4751, 97.9464) },
        },
        {
            id = 'cacadores', label = 'Caçadores', color = '#c9a227',
            description = '',
            center = vec3(-1123.5826, 4894.3052, 219.4197), radius = 75.0,
            spawns = { attackers = vec3(-1146.6621, 4919.0078, 220.3636), defenders = vec3(-1089.1036, 4879.0215, 216.2197) },
        },
        {
            id = 'airport', label = 'Aeroporto', color = '#5b6b80',
            description = '',
            center = vec3(-1200.0, -3350.0, 13.9), radius = 140.0,
            spawns = { attackers = vec3(-1310.0, -3350.0, 13.9), defenders = vec3(-1090.0, -3350.0, 13.9) },
        },
        {
            id = 'quarry', label = 'Pedreira', color = '#8a7356',
            description = '',
            center = vec3(2950.0, 2800.0, 41.0), radius = 130.0,
            spawns = { attackers = vec3(2850.0, 2800.0, 41.0), defenders = vec3(3050.0, 2800.0, 41.0) },
        },
    },
    ById = {},
}

for _, map in ipairs(Maps.List) do
    assert(map.center and map.radius and map.spawns.attackers and map.spawns.defenders, ('Maps: %s sem zona ou spawns'):format(map.id))
    Maps.ById[map.id] = map
end

-- Cada modo tem a sua lista de mapas (Config.Modes[].maps).
for _, mode in ipairs(Config.Modes) do
    assert(type(mode.maps) == 'table' and #mode.maps >= Config.Veto.MapsOffered,
        ('Maps: o modo %s precisa de pelo menos %d mapas'):format(mode.id, Config.Veto.MapsOffered))
    for _, id in ipairs(mode.maps) do
        assert(Maps.ById[id], ('Maps: o modo %s usa um mapa desconhecido (%s)'):format(mode.id, id))
    end
end
