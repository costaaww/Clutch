-- Peças de roupa: ids, raridade, preço e o que é grátis. Partilhado (servidor valida, NUI e client mostram).
-- Quantas peças há de cada campo vem de data/clothing.json, gerado no jogo pelo /pvpfotos (os limites reais
-- dos modelos mp_m/mp_f só se leem no client).
Clothing = { Slots = {}, SlotByKey = {}, Rarity = {}, Counts = { m = {}, f = {} } }

local CFG = Config.Clothing

-- Campos de roupa = os 'drawable'/'prop' das secções Roupa e Acessórios do editor (Config.Wardrobe).
for _, section in ipairs(Config.Wardrobe) do
    for _, f in ipairs(section.fields) do
        if f.kind == 'drawable' and f.comp ~= 2 or f.kind == 'prop' then -- comp 2 = cabelo (livre)
            local slot = { key = f.key, label = f.label, texture = f.texture, prop = f.kind == 'prop', id = f.prop or f.comp,
                free = f.key == 'arms' } -- braços: acompanham o casaco, sempre livres
            Clothing.Slots[#Clothing.Slots + 1] = slot
            Clothing.SlotByKey[f.key] = slot
        end
    end
end

for i, r in ipairs(CFG.Rarities) do
    r.rank = i
    Clothing.Rarity[r.id] = r
end

function Clothing.Sex(sex) return sex == 1 and 'f' or 'm' end

function Clothing.Id(sex, key, drawable)
    return ('cloth:%s:%s:%d'):format(sex, key, drawable)
end

--- 'cloth:m:torso_1:15' → 'm', 'torso_1', 15 (nil se não for uma peça válida).
function Clothing.Parse(id)
    if type(id) ~= 'string' then return end
    local sex, key, n = id:match('^cloth:([mf]):([%w_]+):(%d+)$')
    n = math.tointeger(tonumber(n))
    if sex and Clothing.SlotByKey[key] and n then return sex, key, n end
end

--- Peça de borla: roupa por defeito (0 nos componentes, -1 = nada nos acessórios) e os braços.
function Clothing.IsFree(key, drawable)
    local slot = Clothing.SlotByKey[key]
    if not slot then return true end -- não é roupa (cara, cabelo...)
    return slot.free or drawable == (slot.prop and -1 or 0)
end

--- A peça existe no jogo? Sem data/clothing.json só se conhecem as de borla.
function Clothing.Exists(sex, key, drawable)
    local count = Clothing.Counts[sex] and Clothing.Counts[sex][key]
    return count ~= nil and drawable >= 0 and drawable < count
end

function Clothing.RarityOf(id)
    return Clothing.Rarity[CFG.Rarity[id] or 'Common'] or Clothing.Rarity.Common
end

function Clothing.Price(id) return Clothing.RarityOf(id).price end

--- Lê data/clothing.json ({ m = { torso_1 = 392, ... }, f = { ... } }). Devolve true se carregou.
function Clothing.LoadCounts()
    local raw = LoadResourceFile(GetCurrentResourceName(), 'data/clothing.json')
    local data = raw and raw ~= '' and json.decode(raw)
    if type(data) ~= 'table' then return false end
    for _, sex in ipairs({ 'm', 'f' }) do
        Clothing.Counts[sex] = {}
        for key, n in pairs(type(data[sex]) == 'table' and data[sex] or {}) do
            n = math.tointeger(tonumber(n))
            if Clothing.SlotByKey[key] and n and n > 0 then Clothing.Counts[sex][key] = n end
        end
    end
    return true
end
Clothing.LoadCounts()

--- Peça aleatória que o jogador ainda não tem, sorteada por raridade (pesos de Config.Clothing.Rarities).
--- owned = { [id] = ... }; rand(n) devolve 1..n. nil se não houver nenhuma por obter.
function Clothing.Random(sex, owned, rand)
    local pools, total = {}, 0
    for _, slot in ipairs(Clothing.Slots) do
        for n = 0, (Clothing.Counts[sex][slot.key] or 0) - 1 do
            local id = Clothing.Id(sex, slot.key, n)
            if not Clothing.IsFree(slot.key, n) and not owned[id] then
                local r = Clothing.RarityOf(id).id
                pools[r] = pools[r] or {}
                pools[r][#pools[r] + 1] = id
            end
        end
    end
    for _, r in ipairs(CFG.Rarities) do
        if pools[r.id] then total = total + r.weight end
    end
    if total == 0 then return end
    local roll = rand(total)
    for _, r in ipairs(CFG.Rarities) do
        if pools[r.id] then
            if roll <= r.weight then return pools[r.id][rand(#pools[r.id])] end
            roll = roll - r.weight
        end
    end
end

-- Autoverificação
assert(Clothing.SlotByKey.torso_1 and Clothing.SlotByKey.helmet_1.prop and not Clothing.SlotByKey.hair_1 and Clothing.SlotByKey.arms.free)
assert(Clothing.Parse('cloth:f:torso_1:15') == 'f' and select(3, Clothing.Parse('cloth:m:helmet_1:3')) == 3)
assert(not Clothing.Parse('cloth:x:torso_1:1') and not Clothing.Parse('cloth:m:hair_1:1') and not Clothing.Parse('cloth:m:torso_1:-1'))
assert(Clothing.IsFree('torso_1', 0) and not Clothing.IsFree('torso_1', 1) and Clothing.IsFree('helmet_1', -1)
    and not Clothing.IsFree('helmet_1', 0) and Clothing.IsFree('arms', 40) and Clothing.IsFree('hair_1', 9))
do
    local saved = Clothing.Counts
    Clothing.Counts = { m = { torso_1 = 3 }, f = {} }
    local function first(n) return 1 end
    assert(Clothing.Random('m', {}, first) == 'cloth:m:torso_1:1')
    assert(Clothing.Random('m', { ['cloth:m:torso_1:1'] = 1 }, first) == 'cloth:m:torso_1:2')
    assert(Clothing.Random('m', { ['cloth:m:torso_1:1'] = 1, ['cloth:m:torso_1:2'] = 1 }, first) == nil)
    assert(Clothing.Random('f', {}, first) == nil and Clothing.Exists('m', 'torso_1', 2) and not Clothing.Exists('m', 'torso_1', 3))
    Clothing.Counts = saved
end
