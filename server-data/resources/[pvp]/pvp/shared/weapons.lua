-- Armas das partidas. Ícone: web/public/weapons/gta/<nome>.webp (o nome de cada id está em GTA_ICON, web/src/components/BuyMenu.tsx).
-- category: 'pistol' (secundária), 'primary' ou 'melee' (a faca: sempre entregue, nunca à venda). price: custo na fase de compra.
-- A arma com default = true é a pistola grátis que cada jogador recebe quando não tem outra.
Weapons = {
    List = {
        { id = 'pistol',             hash = 'WEAPON_PISTOL',             ammo = 120, category = 'pistol',  price = 0,    default = true, label = 'Pistola',               description = 'Pistola de serviço. Grátis em todas as rondas.' },
        { id = 'pistol_mk2',         hash = 'WEAPON_PISTOL_MK2',         ammo = 120, category = 'pistol',  price = 500,  label = 'Pistola MK2',           description = 'Pistola melhorada, rápida e precisa. Boa escolha em rondas de poupança.' },
        { id = 'pistol50',           hash = 'WEAPON_PISTOL50',           ammo = 120, category = 'pistol',  price = 700,  label = 'Pistola .50',           description = 'Pistola pesada de alto dano. Precisa e letal a curta distância.' },
        { id = 'microsmg',           hash = 'WEAPON_MICROSMG',           ammo = 300, category = 'primary', price = 1250, label = 'Micro SMG',             description = 'Muito leve e rápida. Forte de perto, imprecisa ao longe.' },
        { id = 'combatpdw',          hash = 'WEAPON_COMBATPDW',          ammo = 300, category = 'primary', price = 1600, label = 'Combat PDW',            description = 'SMG compacta e estável, boa a curta e média distância.' },
        { id = 'smg',                hash = 'WEAPON_SMG',                ammo = 300, category = 'primary', price = 1750, label = 'SMG',                   description = 'SMG clássica, fiável e fácil de controlar.' },
        { id = 'assaultsmg',         hash = 'WEAPON_ASSAULTSMG',         ammo = 300, category = 'primary', price = 1900, label = 'Assault SMG',           description = 'Cadência elevada, ideal para entradas agressivas.' },
        { id = 'bullpuprifle',       hash = 'WEAPON_BULLPUPRIFLE',       ammo = 300, category = 'primary', price = 2500, label = 'Bullpup Rifle',         description = 'Compacta, com recuo controlado e boa mobilidade.' },
        { id = 'specialcarbine',     hash = 'WEAPON_SPECIALCARBINE',     ammo = 300, category = 'primary', price = 2900, label = 'Carabina Especial',     description = 'Espingarda de assalto equilibrada e precisa.' },
        { id = 'bullpuprifle_mk2',   hash = 'WEAPON_BULLPUPRIFLE_MK2',   ammo = 300, category = 'primary', price = 3100, label = 'Bullpup Rifle MK2',     description = 'Versão melhorada da Bullpup, mais letal a média distância.' },
        { id = 'advancedrifle',      hash = 'WEAPON_ADVANCEDRIFLE',      ammo = 300, category = 'primary', price = 3000, label = 'Espingarda Avançada',   description = 'Espingarda bullpup de cadência alta e muito precisa.' },
        { id = 'specialcarbine_mk2', hash = 'WEAPON_SPECIALCARBINE_MK2', ammo = 300, category = 'primary', price = 3300, label = 'Carabina Especial MK2', description = 'Versão melhorada: mais estabilidade e dano.' },
        { id = 'knife',              hash = 'WEAPON_KNIFE',              ammo = 0,   category = 'melee',   price = 0,    label = 'Faca',                  description = 'Faca de combate. Sempre contigo, em todas as rondas.' },
    },
    ById = {},
    Default = nil, -- id da pistola grátis
    Knife = nil,   -- id da faca (slot 3)
}

for _, weapon in ipairs(Weapons.List) do
    weapon.hashKey = GetHashKey(weapon.hash) & 0xFFFFFFFF -- sem sinal, para comparar com hashes vindos do jogo
    Weapons.ById[weapon.id] = weapon
    assert(weapon.category == 'pistol' or weapon.category == 'primary' or weapon.category == 'melee', ('Weapons: categoria inválida em %s'):format(weapon.id))
    if weapon.category == 'melee' then
        assert(not Weapons.Knife, 'Weapons: só pode haver uma faca')
        Weapons.Knife = weapon.id
    end
    assert(math.type(weapon.price) == 'integer' and weapon.price >= 0, ('Weapons: preço inválido em %s'):format(weapon.id))
    if weapon.default then
        assert(not Weapons.Default and weapon.category == 'pistol', 'Weapons: precisa de exatamente uma pistola default')
        Weapons.Default = weapon.id
    end
end
assert(Weapons.Default, 'Weapons: falta a pistola default')
assert(Weapons.Knife, 'Weapons: falta a faca')