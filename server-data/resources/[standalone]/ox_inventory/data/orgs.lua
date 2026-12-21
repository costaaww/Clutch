-- Organizações: marcador no local da org (só para quem tem o job) que abre o menu de ações no próprio inventário
-- (Baú, Roupa e, para o chefe, Gestão e Baú Chefia). Os baús são registados pelo servidor a partir daqui.
return {
	enabled = false,

	interactDistance = 1.5,   -- distância para interagir (E)
	markerDistance = 10.0,    -- distância a partir da qual o marcador aparece
	bossGradeName = 'boss',   -- grade_name que vê Gestão e Baú Chefia
	society = true,           -- mostra "Gestão" (esx_society:openBossMenu) ao chefe

	-- 'inventory' = outfits guardados do próprio inventário (/outfits); 'dressing' = guarda-roupa ESX
	-- (callbacks zcore:orgs:getPlayerDressing / zcore:orgs:getPlayerOutfit, como no script antigo)
	clothes = 'inventory',

	stash = { slots = 42, weight = 200000 },      -- baú da org
	bossStash = { slots = 42, weight = 100000 },   -- baú da chefia (id = <job>_chefes)

	orgs = {
		acres    = { label = 'Vagos',         actions = vec3(341.9472, -2064.2874, 20.9364) },
		families = { label = 'Family Angles', actions = vec3(-120.1366, -1574.6760, 34.1765) },
		bloods   = { label = 'Red Venom',     actions = vec3(-17.4618, -1428.1267, 30.6569) },
		kodaks   = { label = 'Ballas',        actions = vec3(114.2042, -1960.9937, 21.3342) },
		crips    = { label = 'Bairro 37',     actions = vec3(256.8299, -1723.4086, 29.6541) },
		pcc      = { label = 'Bufas',         actions = vec3(-379.6790, 3062.8743, 32.5499) },
		tc       = { label = 'Demonike',      actions = vec3(210.0992, 1291.1471, 244.4634) },
		triade   = { label = 'Cartel',        actions = vec3(-812.4667, 184.5548, 72.4782) },
		sinaloa  = { label = 'Malavitta',     actions = vec3(-1531.6440, 142.7099, 55.6681) },
		russa    = { label = 'Sprinters',     actions = vec3(1399.7981, 1139.6199, 114.3337) },
		medellin = { label = 'Tribonera',     actions = vec3(180.1316, 1714.7076, 227.3900) },
		-- opcional por org: stash = {slots=,weight=}, bossStash = {slots=,weight=}, job = 'nome_do_job' (por omissão a chave)
	},
}
