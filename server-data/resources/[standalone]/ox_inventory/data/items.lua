-- Itens do modo Ruína (o ox_inventory só funciona lá, ver exports setActive no client.lua). As armas estão em
-- data/weapons.lua. Pesos em gramas.
return {
	['money'] = {
		label = 'Dinheiro',
	},

	-- conta do ESX (não se usa, mas a ponte com o ESX espera que exista)
	['black_money'] = {
		label = 'Dinheiro sujo',
	},

	-- Contentor protegido: cada jogador da Ruína tem um. O recurso pvp não o deixa sair do inventário, nunca cai e
	-- nunca é revistado. O peso de dentro não conta para o jogador (Bags.weightContribution em data/grid.lua).
	['contentor'] = {
		label = 'Contentor protegido',
		weight = 0,
		size = { 2, 2 },
		stack = false,
		close = false,
		consume = 0,
		container = true,
		containerWidth = 7,
		containerHeight = 6,
		containerWeight = 25000,
		containerBlacklist = { 'contentor' },
		description = 'O que está aqui dentro nunca se perde.',
	},

	['bandage'] = {
		label = 'Ligadura',
		weight = 100,
		client = {
			anim = { dict = 'missheistdockssetup1clipboard@idle_a', clip = 'idle_a', flag = 49 },
			prop = { model = `prop_rolled_sock_02`, pos = vec3(-0.14, -0.14, -0.08), rot = vec3(-50.0, -50.0, 0.0) },
			disable = { move = true, car = true, combat = true },
			usetime = 2500,
		}
	},

	['armour'] = {
		label = 'Colete',
		weight = 3000,
		stack = false,
		client = {
			anim = { dict = 'clothingshirt', clip = 'try_shirt_positive_d' },
			usetime = 3500
		}
	},
}
