-- Mapas disponíveis. Adicionar um mapa = adicionar uma entrada aqui.
-- Imagem opcional: maps/<id>.webp, tirada em jogo com /pvpmapa <id> (sem imagem, a NUI usa a cor do mapa).
--   center/radius = zona jogável (fora dela o jogador perde vida).
--   spawns        = ponto de cada equipa; a altura (z) é corrigida para o chão no client,
--                   por isso basta um z aproximado. Ajusta as posições em jogo (/coords ou similar).
--   storm         = (modo tempestade) { radius = número ou { ['1v1'] = ..., ['5v5'] = ... }, angle = graus
--                   da linha entre as duas equipas, avoid = { { x, y, r }, ... } círculos de água onde as zonas
--                   seguintes não podem ter o centro }. Centro, spawns e carros podem ser gravados em jogo com /pvpstorm
--                   (ficam em data/stormmaps.json e têm prioridade).
--   vehicles      = (opcional) veículos fixos em todas as partidas do mapa, para servir de cobertura:
--                   trancados, imóveis e indestrutíveis. { model = 'burrito', coords = vec4(x, y, z, heading) }
Maps = {
    List = {
        {
            -- Baixa (Pillbox Hill, Legion Square, Mission Row, Little Seoul, La Mesa): só cidade, sem água.
            id = 'centro', label = 'Centro de Los Santos', color = '#2f6f9f',
            description = '',
            center = vec3(200.0, -800.0, 31.0), radius = 120.0,
            spawns = { attackers = vec3(120.0, -800.0, 31.0), defenders = vec3(280.0, -800.0, 31.0) },
            storm = { radius = { ['1v1'] = 550.0, ['2v2'] = 650.0, ['5v5'] = 750.0 }, angle = 0 },
        },
        {
            -- Vinewood Blvd, Alta e West Vinewood; a norte sobem as colinas de Vinewood (estradas às curvas).
            id = 'vinewood', label = 'Vinewood', color = '#7a5cc2',
            description = '',
            center = vec3(250.0, 150.0, 95.0), radius = 120.0,
            spawns = { attackers = vec3(170.0, 150.0, 95.0), defenders = vec3(330.0, 150.0, 95.0) },
            storm = { radius = { ['1v1'] = 500.0, ['2v2'] = 600.0, ['5v5'] = 700.0 }, angle = 0 },
        },
        {
            -- Del Perro, Vespucci e Rockford Hills; centro puxado para leste por causa do mar (a oeste e a sul).
            id = 'del_perro', label = 'Del Perro', color = '#2f8f8a',
            description = '',
            center = vec3(-1000.0, -700.0, 37.0), radius = 120.0,
            spawns = { attackers = vec3(-1080.0, -700.0, 37.0), defenders = vec3(-920.0, -700.0, 37.0) },
            storm = { radius = { ['1v1'] = 500.0, ['2v2'] = 550.0, ['5v5'] = 650.0 }, angle = 0,
                avoid = { { x = -2000.0, y = -1100.0, r = 450.0 }, { x = -1650.0, y = -1700.0, r = 400.0 } } },
        },
        {
            -- Mirror Park, La Mesa e El Burro; o lago pequeno de Mirror Park fica fora das zonas seguintes.
            id = 'mirror_park', label = 'Mirror Park', color = '#b5652b',
            description = '',
            center = vec3(1000.0, -750.0, 60.0), radius = 120.0,
            spawns = { attackers = vec3(920.0, -750.0, 60.0), defenders = vec3(1080.0, -750.0, 60.0) },
            storm = { radius = { ['1v1'] = 500.0, ['2v2'] = 600.0, ['5v5'] = 700.0 }, angle = 90,
                avoid = { { x = 1085.0, y = -640.0, r = 90.0 } } },
        },
        {
            -- Davis, Strawberry, Chamberlain e Rancho: bairros baixos, ruas largas e muitos becos.
            id = 'sul_ls', label = 'Sul de Los Santos', color = '#b8475a',
            description = '',
            center = vec3(50.0, -1650.0, 29.0), radius = 120.0,
            spawns = { attackers = vec3(-30.0, -1650.0, 29.0), defenders = vec3(130.0, -1650.0, 29.0) },
            storm = { radius = { ['1v1'] = 550.0, ['2v2'] = 650.0, ['5v5'] = 750.0 }, angle = 90 },
        },
        {
            -- Vila, aeródromo e deserto; o lago Alamo (a norte) fica fora das zonas seguintes.
            id = 'sandy', label = 'Sandy Shores', color = '#c08a3e',
            description = '',
            center = vec3(1750.0, 3350.0, 35.0), radius = 120.0,
            spawns = { attackers = vec3(1670.0, 3350.0, 35.0), defenders = vec3(1830.0, 3350.0, 35.0) },
            storm = { radius = { ['1v1'] = 500.0, ['2v2'] = 550.0, ['5v5'] = 650.0 }, angle = 0,
                avoid = { { x = 1150.0, y = 4050.0, r = 550.0 }, { x = 1650.0, y = 4250.0, r = 300.0 } } },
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
