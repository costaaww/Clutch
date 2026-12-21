-- Peças de roupa: ids, raridade, preço e o que é grátis. Partilhado (servidor valida, NUI e client mostram).
-- Quantas peças há de cada campo vem de data/clothing.json, gerado no jogo pelo /pvpfotos (os limites reais
-- dos modelos mp_m/mp_f só se leem no client).
Clothing = { Slots = {}, SlotByKey = {}, Rarity = {}, Counts = { m = {}, f = {} }, Names = { m = {}, f = {} }, Only = {}, List = { m = {}, f = {} } }

local CFG = Config.Clothing

-- Campos de roupa = os 'drawable'/'prop' das secções Roupa e Acessórios do editor (Config.Wardrobe).
for _, section in ipairs(Config.Wardrobe) do
    for _, f in ipairs(section.fields) do
        if f.kind == 'drawable' and f.comp ~= 2 or f.kind == 'prop' then -- comp 2 = cabelo (livre)
            local slot = { key = f.key, label = f.label, texture = f.texture, prop = f.kind == 'prop', id = f.prop or f.comp,
                free = f.key == 'arms' } -- braços: acompanham o casaco, sempre livres
            Clothing.Slots[#Clothing.Slots + 1] = slot
            Clothing.SlotByKey[f.key] = slot
        elseif f.kind == 'gloves' then -- luvas: peça paga, mas a "n" é a luva (fica no "arms", ver Clothing.GloveOf)
            local slot = { key = f.key, label = f.label, gloves = true }
            Clothing.Slots[#Clothing.Slots + 1] = slot
            Clothing.SlotByKey[f.key] = slot
        end
    end
end

for i, r in ipairs(CFG.Rarities) do
    r.rank = i
    Clothing.Rarity[r.id] = r
end

-- Listas do config viram conjuntos: Only[key][n] = true, List[sex][key][n] = true.
for key, list in pairs(CFG.Only or {}) do
    Clothing.Only[key] = {}
    for _, n in ipairs(list) do Clothing.Only[key][n] = true end
end
for sex, slots in pairs(CFG.List or {}) do
    for key, list in pairs(slots) do
        Clothing.List[sex][key] = {}
        for _, n in ipairs(list) do Clothing.List[sex][key][n] = true end
    end
end

function Clothing.Sex(sex) return sex == 1 and 'f' or 'm' end

-- Roupa unissexo: Twin['cloth:m:torso_1:4'] = 'cloth:f:torso_1:7' e vice-versa (Config.Clothing.Twins e SameNumber).
Clothing.Twin = {}
local function twin(key, m, f)
    local a, b = ('cloth:m:%s:%d'):format(key, m), ('cloth:f:%s:%d'):format(key, f)
    Clothing.Twin[a], Clothing.Twin[b] = b, a
end
for key, pairsOf in pairs(CFG.Twins or {}) do
    for m, f in pairs(pairsOf) do twin(key, m, f) end
end
for key in pairs(CFG.SameNumber or {}) do
    local fl = Clothing.List.f[key] or {}
    for _, n in ipairs(CFG.List.m[key] or {}) do if fl[n] then twin(key, n, n) end end
end

-- Os pares têm o mesmo nome: a peça de mulher fica com o nome da de homem (se não tiver um próprio).
local copies = {} -- recolhe primeiro: não se acrescentam chaves a uma tabela a meio de um pairs
for id, name in pairs(CFG.Names) do
    local other = Clothing.Twin[id]
    if other and not CFG.Names[other] then copies[other] = name end
end
for id, name in pairs(copies) do CFG.Names[id] = name end
do -- todas as peças pagas das listas têm nome (menos as luvas, que se chamam pelo número)
    for sex, slots in pairs(CFG.List) do
        for key, list in pairs(slots) do
            for _, n in ipairs(key == 'gloves' and {} or list) do
                local id = ('cloth:%s:%s:%d'):format(sex, key, n)
                assert(CFG.Names[id] or n == 0, 'Peça sem nome: ' .. id)
            end
        end
    end
end

--- Inventário unissexo: inventory[peça] também responde pela peça equivalente do outro sexo (sem gravar nada a mais).
local unisex = { __index = function(inv, id) local other = Clothing.Twin[id] return other and rawget(inv, other) end }
function Clothing.Unisex(inventory) return setmetatable(inventory, unisex) end

function Clothing.Id(sex, key, drawable)
    return ('cloth:%s:%s:%d'):format(sex, key, drawable)
end

do -- pares válidos: os dois lados existem nas listas e cada peça tem no máximo um par
    for key, pairsOf in pairs(CFG.Twins or {}) do
        local seen = {}
        for m, f in pairs(pairsOf) do
            assert((Clothing.List.m[key] or {})[m] or m == 0, ('Twins %s: homem %d não está na lista'):format(key, m))
            assert((Clothing.List.f[key] or {})[f] or f == 0, ('Twins %s: mulher %d não está na lista'):format(key, f))
            assert(not seen[f], ('Twins %s: mulher %d repetida'):format(key, f))
            seen[f] = true
        end
    end
    local inv = Clothing.Unisex({ ['cloth:m:torso_1:4'] = 5 })
    assert(inv['cloth:f:torso_1:7'] == 5 and inv['cloth:m:torso_1:4'] == 5 and inv['cloth:f:torso_1:9'] == nil)
    assert(Clothing.Twin['cloth:f:mask_1:14'] == 'cloth:m:mask_1:14' and Clothing.Twin['cloth:m:mask_1:208'] == nil)
end

--- 'cloth:m:torso_1:15' → 'm', 'torso_1', 15 (nil se não for uma peça válida).
function Clothing.Parse(id)
    if type(id) ~= 'string' then return end
    local sex, key, n = id:match('^cloth:([mf]):([%w_]+):(%d+)$')
    n = math.tointeger(tonumber(n))
    if sex and Clothing.SlotByKey[key] and n then return sex, key, n end
end

--- Pode ser usada? Num campo com lista fechada (Only, ou List do sexo) tem de estar na lista.
function Clothing.Allowed(sex, key, drawable)
    local list = Clothing.List[sex] and Clothing.List[sex][key]
    local slot = Clothing.SlotByKey[key]
    if list and not list[drawable] and not (slot and drawable == (slot.prop and -1 or 0)) then return false end -- a por defeito (0 / nada) fica sempre
    return not Clothing.Only[key] or Clothing.Only[key][drawable] == true
end

-- Ajuste de cada casaco, gravado pelos admins no Vestuário (data/clothing.json → fit): { m = { [torso] = { arms = 4, tshirt = 15 } } }.
Clothing.Fit = { m = {}, f = {} }

--- Ajuste do casaco: { arms?, tshirt? } (o gravado no Vestuário; a t-shirt cai para Config.Clothing.Undershirt).
function Clothing.FitFor(sex, torso)
    torso = math.tointeger(tonumber(torso)) or -1
    local fit = Clothing.Fit[sex] and Clothing.Fit[sex][torso] or {}
    local map = CFG.Undershirt and CFG.Undershirt[sex]
    return { arms = fit.arms, tshirt = fit.tshirt or (map and map[torso]) }
end

--- Luva (0 = nenhuma) e tipo de braço base de um valor de "arms" (ver Config.Clothing.Gloves).
function Clothing.GloveOf(sex, arms)
    local G = CFG.Gloves[sex]
    for g, start in ipairs(G.Starts) do
        local i = arms - start + 1
        if i >= 1 and i <= #G.Order then return g, G.Order[i] end
    end
    return 0, arms
end

--- "arms" da luva glove para o braço base. Sem luva, ou sem variante dessa luva para esse braço, fica o braço base.
function Clothing.GloveArms(sex, base, glove)
    local G = CFG.Gloves[sex]
    if glove < 1 or not G.Starts[glove] then return base end
    local want = G.Same[base] or base
    for i, b in ipairs(G.Order) do
        if b == want then return G.Starts[glove] + i - 1 end
    end
    return base
end

--- T-shirt obrigatória do casaco vestido ou nil.
function Clothing.Undershirt(sex, torso)
    return Clothing.FitFor(sex, torso).tshirt
end

--- Acerta a t-shirt ao casaco (altera e devolve skin): obrigatória se o casaco pedir uma; senão, fora de Only volta a NoUndershirt.
--- Acessórios retirados do servidor (brincos, relógios, pulseiras): nunca se vestem nem se gravam.
Clothing.Removed = { 'ears', 'watches', 'bracelets' }

function Clothing.Normalize(skin)
    for _, k in ipairs(Clothing.Removed) do skin[k .. '_1'], skin[k .. '_2'] = -1, 0 end
    local sex = Clothing.Sex(skin.sex)
    local forced = Clothing.Undershirt(sex, skin.torso_1)
    local current = math.tointeger(tonumber(skin.tshirt_1)) or 0
    if forced then
        if current ~= forced then skin.tshirt_1, skin.tshirt_2 = forced, 0 end
    elseif not Clothing.Allowed(sex, 'tshirt_1', current) then
        skin.tshirt_1, skin.tshirt_2 = CFG.NoUndershirt, 0
    end
    -- Braços: os do casaco (ajuste do admin; sem buracos nem braços por dentro), na variante da luva escolhida.
    -- skin.gloves só vem do Vestuário e não se grava (o esx_skin só aceita os seus campos): a luva fica no próprio "arms".
    local current = math.tointeger(tonumber(skin.arms)) or 0
    local glove, base = Clothing.GloveOf(sex, current)
    local pick = math.tointeger(tonumber(skin.gloves))
    skin.gloves = nil
    if pick and pick >= 0 and pick <= #CFG.Gloves[sex].Starts then glove = pick end
    local fitArms = Clothing.FitFor(sex, skin.torso_1).arms
    if fitArms then base = select(2, Clothing.GloveOf(sex, fitArms)) end
    local arms = Clothing.GloveArms(sex, base, glove)
    if arms ~= current then skin.arms, skin.arms_2 = arms, 0 end
    return skin
end

--- Peça de borla: roupa por defeito (0 nos componentes, -1 = nada nos acessórios), os braços e as dos campos Only.
function Clothing.IsFree(key, drawable, sex) -- sex ('m'/'f') opcional: conta também a roupa inicial (Config.Clothing.Default)
    local slot = Clothing.SlotByKey[key]
    if not slot then return true end -- não é roupa (cara, cabelo...)
    if Clothing.Only[key] then return Clothing.Only[key][drawable] == true end
    for _, n in ipairs(CFG.Free and CFG.Free[key] or {}) do if n == drawable then return true end end
    if sex and CFG.Default and CFG.Default[sex] and CFG.Default[sex][key] == drawable then return true end
    return slot.free or drawable == (slot.prop and -1 or 0)
end

--- A peça existe no jogo e pode ser usada? Sem data/clothing.json só se conhecem as de borla.
function Clothing.Exists(sex, key, drawable)
    local count = Clothing.Counts[sex] and Clothing.Counts[sex][key]
    return count ~= nil and drawable >= 0 and drawable < count and Clothing.Allowed(sex, key, drawable)
end

--- Nome da peça: Config.Clothing.Names, senão o do GTA (data/clothing.json), senão "<campo> <n>".
function Clothing.Name(sex, key, drawable)
    local id = Clothing.Id(sex, key, drawable)
    local gta = Clothing.Names[sex][key] and Clothing.Names[sex][key][drawable]
    return CFG.Names[id] or gta or ('%s %d'):format(Clothing.SlotByKey[key].label, drawable)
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
        Clothing.Counts[sex].gloves = #CFG.Gloves[sex].Starts + 1 -- 0 = sem luvas
        Clothing.RawFit = type(data.fit) == 'table' and data.fit or {}
        Clothing.Fit[sex] = {}
        for torso, fit in pairs(type(Clothing.RawFit[sex]) == 'table' and Clothing.RawFit[sex] or {}) do
            torso = math.tointeger(tonumber(torso))
            if torso and type(fit) == 'table' then
                Clothing.Fit[sex][torso] = { arms = math.tointeger(tonumber(fit.arms)), tshirt = math.tointeger(tonumber(fit.tshirt)) }
            end
        end
        -- extra = { m = { pants_1 = { 123, ... } } }: peças de Config.Clothing.Collections já convertidas no jogo.
        Clothing.RawExtra = type(data.extra) == 'table' and data.extra or {}
        for key, list in pairs(type(Clothing.RawExtra[sex]) == 'table' and Clothing.RawExtra[sex] or {}) do
            if Clothing.SlotByKey[key] and type(list) == 'table' then
                for _, n in ipairs(list) do
                    n = math.tointeger(tonumber(n))
                    if n and n > 0 and n < (Clothing.Counts[sex][key] or 0) then
                        Clothing.List[sex][key] = Clothing.List[sex][key] or {}
                        Clothing.List[sex][key][n] = true
                    end
                end
            end
        end
        -- names = { m = { torso_1 = { ['15'] = 'Nome' } } } (chaves em texto por ser JSON; RawNames vai assim para a NUI)
        Clothing.RawNames = type(data.names) == 'table' and data.names or {}
        Clothing.Names[sex] = {}
        local names = type(data.names) == 'table' and type(data.names[sex]) == 'table' and data.names[sex] or {}
        for key, list in pairs(names) do
            if Clothing.SlotByKey[key] and type(list) == 'table' then
                Clothing.Names[sex][key] = {}
                for n, name in pairs(list) do
                    n = math.tointeger(tonumber(n))
                    if n and type(name) == 'string' then Clothing.Names[sex][key][n] = name end
                end
            end
        end
    end
    -- Pares homem/mulher das peças extra (a n.º i de cada lista).
    local em, ef = type(Clothing.RawExtra.m) == 'table' and Clothing.RawExtra.m or {}, type(Clothing.RawExtra.f) == 'table' and Clothing.RawExtra.f or {}
    for key, list in pairs(em) do
        if Clothing.SlotByKey[key] and type(list) == 'table' and type(ef[key]) == 'table' then
            for i, m in ipairs(list) do
                local f = ef[key][i]
                if math.tointeger(m) and math.tointeger(f) and m > 0 and f > 0 then twin(key, m, f) end
            end
        end
    end
    return true
end
Clothing.LoadCounts()

--- Peça aleatória que o jogador ainda não tem, sorteada por raridade (pesos de Config.Clothing.Rarities).
--- owned = { [id] = ... }; rand(n) devolve 1..n; pool = { [id] = true } opcional (caixa só com essas peças). nil se não houver nenhuma por obter.
function Clothing.Random(sex, owned, rand, pool)
    local pools, total = {}, 0
    for _, slot in ipairs(Clothing.Slots) do
        for n = 0, (Clothing.Counts[sex][slot.key] or 0) - 1 do
            local id = Clothing.Id(sex, slot.key, n)
            if Clothing.Allowed(sex, slot.key, n) and not Clothing.IsFree(slot.key, n, sex) and not owned[id] and (not pool or pool[id]) then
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
    local saved, list = Clothing.Counts, Clothing.List
    Clothing.Counts, Clothing.List = { m = { torso_1 = 3 }, f = {} }, { m = {}, f = {} }
    local function first(n) return 1 end
    assert(Clothing.Random('m', {}, first) == 'cloth:m:torso_1:1')
    assert(Clothing.Random('m', { ['cloth:m:torso_1:1'] = 1 }, first) == 'cloth:m:torso_1:2')
    assert(Clothing.Random('m', { ['cloth:m:torso_1:1'] = 1, ['cloth:m:torso_1:2'] = 1 }, first) == nil)
    assert(Clothing.Random('f', {}, first) == nil and Clothing.Exists('m', 'torso_1', 2) and not Clothing.Exists('m', 'torso_1', 3))
    Clothing.Counts, Clothing.List = saved, list
end
do -- listas fechadas
    local only, list = Clothing.Only, Clothing.List
    Clothing.Only, Clothing.List = { tshirt_1 = { [0] = true, [3] = true } }, { m = { torso_1 = { [0] = true, [1] = true } }, f = {} }
    assert(Clothing.IsFree('tshirt_1', 3) and Clothing.IsFree('tshirt_1', 0) and not Clothing.IsFree('tshirt_1', 2))
    assert(Clothing.Allowed('m', 'tshirt_1', 3) and not Clothing.Allowed('m', 'tshirt_1', 2) and not Clothing.Allowed('f', 'tshirt_1', 7))
    assert(not Clothing.Allowed('m', 'torso_1', 2) and Clothing.Allowed('f', 'torso_1', 2) and Clothing.Allowed('m', 'torso_1', 1))
    local counts = Clothing.Counts
    Clothing.Counts = { m = { torso_1 = 3, tshirt_1 = 5 }, f = {} }
    assert(Clothing.Random('m', {}, function() return 1 end) == 'cloth:m:torso_1:1')
    assert(Clothing.Random('m', { ['cloth:m:torso_1:1'] = 1 }, function() return 1 end) == nil) -- 2 escondida, t-shirts grátis
    Clothing.Counts, Clothing.Only, Clothing.List = counts, only, list
end
-- listas reais: a peça por defeito (nada = -1) fica sempre, o chapéu 1 (chapéu de burro) não
assert(Clothing.Allowed('m', 'helmet_1', -1) and not Clothing.Allowed('m', 'helmet_1', 1) and Clothing.Allowed('f', 'shoes_1', 0))
assert(Clothing.IsFree('torso_1', 38, 'm') and not Clothing.IsFree('torso_1', 38, 'f') and Clothing.IsFree('shoes_1', 3, 'f'))
for sex, d in pairs(Config.Clothing.Default) do for key, n in pairs(d) do assert(Clothing.Allowed(sex, key, n), sex .. ' ' .. key) end end -- a roupa inicial tem de estar nas listas
assert(Clothing.IsFree('torso_1', 15) and Clothing.Allowed('m', 'torso_1', 15) and Clothing.Allowed('f', 'torso_1', 15) and Clothing.Name('m', 'torso_1', 15) == 'Sem casaco')
do -- t-shirt obrigatória (valores reais do config, sem os ajustes gravados em data/clothing.json)
    local fit = Clothing.Fit
    Clothing.Fit = { m = {}, f = {} }
    local m = Clothing.Normalize({ sex = 0, torso_1 = 4, tshirt_1 = 0, tshirt_2 = 3 })
    assert(m.tshirt_1 == 10 and m.tshirt_2 == 0)
    local back = Clothing.Normalize({ sex = 0, torso_1 = 1, tshirt_1 = 10 })
    assert(back.tshirt_1 == Config.Clothing.NoUndershirt)
    assert(Clothing.Normalize({ sex = 0, torso_1 = 1, tshirt_1 = 3, tshirt_2 = 2 }).tshirt_2 == 2)
    assert(Clothing.Normalize({ sex = 1, torso_1 = 7, tshirt_1 = 0 }).tshirt_1 == 38)
    -- ajuste gravado: braços e t-shirt do casaco ganham ao que vinha na skin
    Clothing.Fit = { m = { [4] = { arms = 6, tshirt = 31 } }, f = {} }
    local s = Clothing.Normalize({ sex = 0, torso_1 = 4, tshirt_1 = 0, arms = 2, arms_2 = 1 })
    assert(s.arms == 6 and s.arms_2 == 0 and s.tshirt_1 == 31)
    assert(Clothing.Normalize({ sex = 0, torso_1 = 1, arms = 2 }).arms == 2) -- casaco sem ajuste: braços ficam
    -- luvas: a luva fica no "arms" e segue os braços do casaco
    local g, b = Clothing.GloveOf('m', 29)
    assert(g == 1 and b == 15 and Clothing.GloveOf('m', 15) == 0 and Clothing.GloveArms('m', 15, 2) == 40 and Clothing.GloveArms('m', 3, 1) == 22)
    assert(Clothing.GloveArms('m', 16, 1) == 16) -- braço sem variante: fica sem luva
    local gl = Clothing.Normalize({ sex = 0, torso_1 = 1, arms = 15, gloves = 3 })
    assert(gl.arms == 51 and gl.gloves == nil and Clothing.Normalize({ sex = 0, torso_1 = 1, arms = 51, gloves = 0 }).arms == 15)
    assert(Clothing.Normalize({ sex = 0, torso_1 = 4, arms = 30 }).arms == 35) -- casaco com braços 6 + luva 2
    assert(Clothing.Normalize({ sex = 1, torso_1 = 1, arms = 0, gloves = 1 }).arms == 20)
    assert(Clothing.IsFree('gloves', 0) and not Clothing.IsFree('gloves', 3) and Clothing.Parse('cloth:m:gloves:3') == 'm')
    Clothing.Fit = fit
end
assert(Clothing.Name('m', 'torso_1', 7) == 'Casaco 7' or Config.Clothing.Names['cloth:m:torso_1:7'])
-- Pacotes: só peças que existem (List), que se pagam, e com id único.
for _, pack in ipairs(CFG.Packs or {}) do
    assert(type(pack.id) == 'string' and pack.price > 0, 'Clothing.Packs: id/price')
    for _, sex in ipairs({ 'm', 'f' }) do
        for _, piece in ipairs(pack[sex] or {}) do
            assert(Clothing.Allowed(sex, piece[1], piece[2]) and not Clothing.IsFree(piece[1], piece[2], sex),
                ('Clothing.Packs %s: peça inválida %s %s %s'):format(pack.id, sex, piece[1], piece[2]))
        end
    end
end

--- Roupa das partidas do torneio (Antonio, 21/12): a roupa por defeito do servidor (Config.Clothing.Default) para
--- todos, com o casaco na cor `color` (0 para uma equipa, 1 para a outra). Fica o corpo do jogador (sexo, cara,
--- cabelo, barba...); toda a roupa e os acessórios dele saem. Braços e t-shirt vêm do ajuste do casaco (Clothing.FitFor).
function Clothing.TournamentOutfit(skin, color)
    local out = {}
    for k, v in pairs(type(skin) == 'table' and skin or {}) do out[k] = v end
    if out.sex ~= 0 and out.sex ~= 1 then out.sex = 0 end
    local sex = out.sex == 1 and 'f' or 'm'
    for _, slot in ipairs(Clothing.Slots) do
        if slot.gloves then
            out[slot.key] = nil
        else
            out[slot.key] = slot.prop and -1 or 0 -- prop -1 = nenhum; drawable 0 (o casaco, as calças... vêm a seguir)
            if slot.texture then out[slot.texture] = 0 end
        end
    end
    for key, n in pairs(CFG.Default[sex] or {}) do out[key] = n end
    out.torso_2 = color == 1 and 1 or 0
    local fit = Clothing.FitFor(sex, out.torso_1)
    if fit.arms then out.arms = fit.arms end
    if fit.tshirt then out.tshirt_1 = fit.tshirt end
    out.tournamentOutfit = true -- o client confirma que a cor do casaco existe (GetNumberOfPedTextureVariations)
    return out
end
do
    local m = Clothing.TournamentOutfit({ sex = 0, face = 7, hair_1 = 12, torso_1 = 200, torso_2 = 5, mask_1 = 40, helmet_1 = 12, pants_1 = 99 }, 1)
    assert(m.face == 7 and m.hair_1 == 12, 'o corpo do jogador fica')
    assert(m.torso_1 == CFG.Default.m.torso_1 and m.torso_2 == 1 and m.pants_1 == CFG.Default.m.pants_1 and m.shoes_1 == CFG.Default.m.shoes_1)
    assert(m.mask_1 == 0 and m.helmet_1 == -1, 'sem acessórios')
    local f = Clothing.TournamentOutfit({ sex = 1 }, 0)
    assert(f.torso_1 == CFG.Default.f.torso_1 and f.torso_2 == 0)
    assert(Clothing.TournamentOutfit(nil, 7).torso_2 == 0 and Clothing.TournamentOutfit(nil, 7).sex == 0)
end
