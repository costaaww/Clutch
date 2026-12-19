-- Catálogo da loja: skins de armas (shared/weaponskins.lua).
-- O preço é sempre lido daqui pelo servidor; o client nunca envia preços.
Shop = { List = {}, ById = {} }

-- Skins de armas: preço pela raridade. Uma skin equipada por arma.
local RARITY = {
    -- Preços em Coins (120 Coins ≈ 1 €, média dos pacotes de Coins): Comum 2,5 € · Rara 5 € · Épica 7,5 € · Lendária 10 €
    Common    = { label = 'Comum',    color = '#b9bec7', price = 300 },
    Uncommon  = { label = 'Incomum',  color = '#58d878', price = 450 },
    Rare      = { label = 'Rara',     color = '#5b9dff', price = 600 },
    Epic      = { label = 'Épica',    color = '#bd7bff', price = 900 },
    Legendary = { label = 'Lendária', color = '#ffb938', price = 1200 },
}
Shop.Rarity = RARITY -- os admins podem mudar a raridade de uma skin (server/store.lua)
Shop.SkinData = {} -- [model] = dados da skin (fx, sp, kind) para o client desenhar
for _, weapon in ipairs(Weapons.List) do
    for _, gun in ipairs(SkinGuns) do
        if gun.weapon == weapon.hash then
            for _, s in ipairs(gun.skins) do
                local theme = SkinThemes[s.t]
                local rarity = RARITY[theme.rarity]
                local item = {
                    id = ('skin:%s:%s'):format(weapon.id, s.t),
                    category = 'weapon_skin',
                    weapon = weapon.id,
                    weaponLabel = weapon.label,
                    label = theme.label,
                    rarityId = theme.rarity,
                    rarity = rarity.label,
                    color = rarity.color,
                    price = rarity.price,
                    model = s.model,
                    icon = ('skins/icons/%s.webp'):format(s.model:sub(6)), -- w_vg_pistol_field → pistol_field
                }
                Shop.List[#Shop.List + 1] = item
                Shop.ById[item.id] = item
                Shop.SkinData[s.model] = s
            end
        end
    end
end

Shop.DailyCount = 4

-- Pacotes mensais: roda pela lista, um por mês. discount aplica-se ao preço dos itens que o jogador ainda não tem.
Shop.Bundles = {
    { id = 'sunken', label = 'Pacote Sunken',       discount = 0.25, items = { 'skin:pistol:sunken', 'skin:pistol50:sunken', 'skin:assaultsmg:sunken', 'skin:bullpuprifle:sunken', 'skin:specialcarbine:sunken' } },
    { id = 'ember',  label = 'Pacote Emberforge',   discount = 0.30, items = { 'skin:assaultsmg:ember', 'skin:bullpuprifle_mk2:ember', 'skin:specialcarbine_mk2:ember' } },
    { id = 'coin',   label = 'Pacote Insert Coin',  discount = 0.25, items = { 'skin:microsmg:coin', 'skin:combatpdw:coin', 'skin:advancedrifle:coin', 'skin:bullpuprifle_mk2:coin', 'skin:specialcarbine_mk2:coin' } },
    { id = 'rally',  label = 'Pacote Rally Sport',  discount = 0.25, items = { 'skin:pistol:rally', 'skin:pistol50:rally', 'skin:assaultsmg:rally', 'skin:bullpuprifle:rally', 'skin:specialcarbine:rally' } },
    { id = 'cryo',   label = 'Pacote Cryo Lab',     discount = 0.25, items = { 'skin:pistol50:cryo', 'skin:microsmg:cryo', 'skin:bullpuprifle:cryo', 'skin:specialcarbine:cryo' } },
    { id = 'sugar',  label = 'Pacote Sugar Rush',   discount = 0.30, items = { 'skin:pistol50:sugar', 'skin:microsmg:sugar', 'skin:bullpuprifle:sugar', 'skin:specialcarbine:sugar' } },
    { id = 'boiler', label = 'Pacote Boiler Works', discount = 0.25, items = { 'skin:pistol:boiler', 'skin:combatpdw:boiler', 'skin:advancedrifle:boiler' } },
}

-- Skins do passe de batalha: exclusivas, nunca à venda (nem ofertas diárias, nem pacotes, nem compra solta).
Shop.PassOnly = {}
for _, level in pairs(Config.BattlePass.Levels) do
    for _, reward in pairs({ level.free, level.premium }) do
        -- Sons de kill e peças de roupa não são itens da loja de skins: são verificados em server/progression.lua
        -- (a roupa com Clothing.Allowed). Antes, a roupa do passe fazia falhar este assert e a loja toda não carregava.
        if reward.item and not reward.item:find('^sound:') and not reward.item:find('^cloth:') then
            assert(Shop.ById[reward.item], ('Shop: passe tem item inexistente %s'):format(reward.item))
            Shop.PassOnly[reward.item] = true
        end
    end
end
for _, bundle in ipairs(Shop.Bundles) do
    for _, id in ipairs(bundle.items) do
        assert(Shop.ById[id], ('Shop: pacote %s tem item inexistente %s'):format(bundle.id, id))
        assert(not Shop.PassOnly[id], ('Shop: pacote %s tem skin do passe %s'):format(bundle.id, id))
    end
end
assert(Shop.PassOnly['skin:advancedrifle:gala'] and not Shop.PassOnly['skin:pistol:sunken'])
assert(Shop.ById['skin:pistol:gala'].price == Shop.Rarity.Legendary.price and Shop.ById['skin:pistol:gala'].model == 'w_vg_pistol_gala' and Shop.SkinData.w_vg_pistol_gala)
do local n = 0 for _, i in ipairs(Shop.List) do if i.category == 'weapon_skin' then n = n + 1 end end assert(n == 50 and #Shop.List == 50, 'Shop: esperadas 50 skins') end
for _, item in ipairs(Shop.List) do
    assert(item.price > 0 and math.type(item.price) == 'integer', ('Shop: preço inválido em %s'):format(item.id))
end

-- VIPs (aba VIPs da Loja): subscrições pagas em Coins. Dão acesso, enquanto estão ativas, a todas as roupas e/ou a
-- todas as skins de armas (também as das caixas e do passe). Comprar outra vez prolonga `days` a partir do fim atual.
-- exclude = ids de itens que o VIP não cobre (ex.: 'skin:pistol:gala', 'cloth:m:torso_1:15').
Shop.Vip = {
    days = 30,
    maxDays = 365, -- máximo acumulado
    tiers = {
        { id = 'clothes', label = 'Acesso Roupas', price = 1000, clothes = true },
        { id = 'weapons', label = 'Acesso Armas',  price = 1000, weapons = true },
        { id = 'all',     label = 'Acesso All',    price = 1500, clothes = true, weapons = true, best = true },
    },
    exclude = {},
}
Shop.Vip.ById, Shop.Vip.Excluded = {}, {}
for _, tier in ipairs(Shop.Vip.tiers) do Shop.Vip.ById[tier.id] = tier end
for _, id in ipairs(Shop.Vip.exclude) do Shop.Vip.Excluded[id] = true end
