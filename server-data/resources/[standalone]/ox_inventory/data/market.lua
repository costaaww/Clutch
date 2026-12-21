-- Marketplace: os jogadores põem itens à venda (armas incluídas, com o metadata) e outros compram a partir do banco.
--
--   - Pontos fixos no mapa (marcador + tecla E + blip), como o banco.
--   - Pagamento sempre pelo banco do comprador; o vendedor recebe os ganhos (menos a taxa) e recolhe-os no marketplace.
--   - Anúncios expiram: o item não se perde, o vendedor cancela e recebe-o de volta.

return {
    enabled = false,

    currency = '€',

    -- taxa cobrada ao vendedor sobre o preço (0.05 = 5%)
    fee = 0.02,

    -- anúncios ativos por jogador, preço mínimo/máximo POR UNIDADE e duração em horas
    maxListings = 10,
    minPrice = 1,
    maxPrice = 5000000,
    duration = 72,

    -- máximo de anúncios mostrados na lista de compras (os mais recentes)
    maxShown = 150,

    -- itens que não se podem vender (nome do item)
    blockedItems = { money = true, black_money = true },

    -- distância para usar o ponto
    useDistance = 2.0,

    blip = { sprite = 605, colour = 5, scale = 0.7 },

    -- pontos do marketplace (exemplos: confirma as coordenadas no teu mapa)
    points = {
        { label = 'Mercado', coords = vec3(-1082.1077, -247.6864, 37.7632) },
    },
}
