-- Itens do modo Ruína (o ox_inventory só funciona lá, ver exports setActive no client.lua). As armas estão em
-- data/weapons.lua. O peso não conta (data/grid.lua): o que manda é o máximo por slot.
return {
	['money'] = {
		label = 'Dinheiro',
	},

	-- conta do ESX: vem das farms, das zonas e das kills; não entra no banco
	['black_money'] = {
		label = 'Dinheiro sujo',
	},

	-- Contentor protegido antigo: já não se dá a ninguém. Fica definido para o recurso pvp passar o que lá está para o
	-- stash quando o jogador entra (server/ruin_inv.lua); sem isto o ox apagava-o.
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
		client = { image = 'paperbag.webp' },
		description = 'O que está aqui dentro nunca se perde.',
	},

	-- Consumíveis: usa-se a andar e com a arma na mão, e cancela-se com o X. Os efeitos da ligadura, do kit e do colete
	-- estão em modules/items/client.lua; o do energético no recurso pvp (client/ruin.lua).
	['bandage'] = {
		label = 'Ligadura',
		weight = 100,
		client = {
			anim = { dict = 'missheistdockssetup1clipboard@base', clip = 'base', flag = 49 },
			disable = { combat = false },
			cancel = true,
			usetime = 3000,
		}
	},

	['medkit'] = {
		label = 'Kit médico',
		weight = 500,
		client = {
			image = 'medikit.webp',
			anim = { dict = 'missheistdockssetup1clipboard@base', clip = 'base', flag = 49 },
			disable = { combat = false },
			cancel = true,
			usetime = 3000,
		}
	},

	['energetico'] = {
		label = 'Energético',
		weight = 200,
		allowArmed = true,
		client = {
			anim = { dict = 'mp_player_intdrink', clip = 'loop_bottle', flag = 49 },
			prop = { model = `prop_ecola_can`, pos = vec3(0.01, 0.01, 0.06), rot = vec3(5.0, 5.0, -180.5) },
			disable = { combat = false },
			cancel = true,
			usetime = 3000,
		}
	},

	-- Carregador: serve em todas as armas de fogo (balas em Ammo.clips, data/grid.lua)
	['clip'] = {
		label = 'Carregador',
		weight = 100,
		client = { image = 'clip.webp' },
	},

	-- Drogas: apanham-se e vendem-se nos sítios de Config.Ruin.Work (recurso pvp)
	['coke'] = { label = 'Cocaína', weight = 300, client = { image = 'cocaine.webp' } },
	['weed'] = { label = 'Erva', weight = 300 },
	['meth'] = { label = 'Metanfetamina', weight = 300 },

	['armour'] = {
		label = 'Colete',
		weight = 1000,
		client = {
			anim = { dict = 'clothingtie', clip = 'try_tie_negative_a', flag = 49 },
			disable = { combat = false },
			cancel = true,
			usetime = 8000,
		}
	},
}
