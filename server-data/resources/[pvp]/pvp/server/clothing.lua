-- Roupa (servidor): posse das peças, compra no Vestuário, caixa de roupa, migração e ferramenta de fotos (/pvpfotos).
-- O client nunca diz o que tem: a posse é sempre p.inventory (pvp_inventory), o preço vem de shared/clothing.lua.
local T = Config.Text
local MIGRATED = 'cloth:migrated' -- marcador no inventário: já recebeu as peças que tinha vestidas antes deste sistema
local buying = {}

--- Peças vestidas que o jogador não pode usar: { key, ... } (vazio = tudo bem).
function Clothing.Unowned(skin, inventory)
    local bad, sex = {}, Clothing.Sex(skin.sex)
    local forced = Clothing.Undershirt(sex, skin.torso_1)
    for _, slot in ipairs(Clothing.Slots) do
        local n = slot.gloves and Clothing.GloveOf(sex, math.tointeger(tonumber(skin.arms)) or 0)
            or math.tointeger(tonumber(skin[slot.key])) or (slot.prop and -1 or 0)
        if slot.key == 'tshirt_1' and n == forced then -- t-shirt obrigatória do casaco: sempre válida
        elseif not Clothing.Allowed(sex, slot.key, n) -- escondida ou fora da lista fechada: nem com posse
            or not Clothing.IsFree(slot.key, n, sex) and not inventory[Clothing.Id(sex, slot.key, n)] then bad[#bad + 1] = slot.key end
    end
    return bad
end

--- Quem já jogou antes deste sistema fica com as peças que tem vestidas (uma vez por conta).
function Clothing.Migrate(p)
    if p.inventory[MIGRATED] or type(p.skin) ~= 'table' then return end
    local sex, ids = Clothing.Sex(p.skin.sex), { MIGRATED }
    for _, key in ipairs(Clothing.Unowned(p.skin, p.inventory)) do
        local n = math.tointeger(tonumber(p.skin[key]))
        if n and Clothing.Allowed(sex, key, n) then ids[#ids + 1] = Clothing.Id(sex, key, n) end
    end
    if DB.GiveItems(p.identifier, ids, 'reward') then
        local now = os.time()
        for _, id in ipairs(ids) do p.inventory[id] = now end
    end
end

--- Pacote de roupa para um jogador: ids do sexo dele, os que faltam e o preço ajustado (desce na proporção do valor que já tem).
function Clothing.PackFor(pack, sex, inventory)
    local ids, missing, total, missingValue = {}, {}, 0, 0
    for _, piece in ipairs(pack[sex] or {}) do
        local id = Clothing.Id(sex, piece[1], piece[2])
        local value = Clothing.Price(id)
        ids[#ids + 1], total = id, total + value
        if not inventory[id] then missing[#missing + 1], missingValue = id, missingValue + value end
    end
    local price = total > 0 and math.ceil(pack.price * missingValue / total) or 0
    return ids, missing, price
end

--- Peças que nunca entram na loja diária: de pacotes (todos, também os agendados), das caixas com itens escolhidos,
--- do passe atual e Config.Clothing.ShopExclude (passes anteriores).
function Clothing.Exclusive()
    local skip = {}
    for _, id in ipairs(Config.Clothing.ShopExclude or {}) do skip[id] = true end
    for _, pack in ipairs(Config.Clothing.Packs or {}) do
        for _, sex in ipairs({ 'm', 'f' }) do
            for _, piece in ipairs(pack[sex] or {}) do skip[Clothing.Id(sex, piece[1], piece[2])] = true end
        end
    end
    for _, crate in ipairs(Store and Store.Crates or {}) do -- caixa sem itens = qualquer peça: não reserva nenhuma
        for _, id in ipairs(crate.items or {}) do skip[id] = true end
    end
    for _, level in pairs(Config.BattlePass.Levels) do
        for _, reward in pairs(level) do if reward.item then skip[reward.item] = true end end
    end
    return skip
end

--- Loja diária de roupa: DailyCount peças por (jogador, dia), como Shop.DailyFor (sem tabela, não muda com restarts).
--- Roupa unissexo: o sorteio é sobre as peças dos dois sexos (um par conta uma vez) e mostra a versão do sexo do jogador;
--- peças só de um sexo também saem, seja qual for o sexo dele. Só tira as compradas antes de hoje.
function Clothing.DailyFor(identifier, sex, inventory, now)
    local today, skip, pool = Shop.DayStart(now), Clothing.Exclusive(), {}
    for _, s in ipairs(Clothing.Slots) do
        for _, listSex in ipairs({ 'm', 'f' }) do
            for _, n in ipairs((Config.Clothing.List[listSex] or {})[s.key] or {}) do
                local id = Clothing.Id(listSex, s.key, n)
                local other = Clothing.Twin[id]
                if not (other and listSex == 'f') then -- um par entra pela peça de homem
                    local acquired = inventory[id]
                    if not skip[id] and not (other and skip[other]) and not Clothing.IsFree(s.key, n, listSex) and (not acquired or acquired >= today) then
                        pool[#pool + 1] = (other and listSex ~= sex) and other or id
                    end
                end
            end
        end
    end
    local seed = 11
    for i = 1, #identifier do seed = (seed * 31 + identifier:byte(i)) % 2147483647 end
    seed = (seed + today) % 2147483647
    local offers = {}
    for i = 1, math.min(Config.Clothing.DailyCount, #pool) do
        seed = (seed * 1103515245 + 12345) % 2147483648
        local j = seed % (#pool - i + 1) + i -- Fisher-Yates parcial
        pool[i], pool[j] = pool[j], pool[i]
        offers[i] = pool[i]
    end
    return offers
end

--- Pode comprar a peça avulsa: está na loja diária dele hoje ou num pacote já à venda (comprar só uma peça do pacote).
function Clothing.Buyable(p, id, now)
    local sex = Clothing.Parse(id)
    for _, s in ipairs({ 'm', 'f' }) do -- a oferta é a mesma para os dois sexos (só muda a versão mostrada)
        for _, offer in ipairs(Clothing.DailyFor(p.identifier, s, p.inventory, now)) do if offer == id then return true end end
    end
    for _, pack in ipairs(Config.Clothing.Packs or {}) do
        if Shop.Started(pack.start, now) then
            for _, piece in ipairs(pack[sex] or {}) do if Clothing.Id(sex, piece[1], piece[2]) == id then return true end end
        end
    end
    return false
end

-- Dados do Vestuário: peças que tem (do inventário), raridades e quantas peças há.
lib.callback.register('pvp:clothing:get', function(src)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    local owned = {}
    for id in pairs(p.inventory) do
        local sex, key, n = Clothing.Parse(id)
        if sex and Clothing.Allowed(sex, key, n) and not Clothing.IsFree(key, n, sex) then -- as de borla (ex.: "sem t-shirt") e as retiradas não aparecem
            owned[#owned + 1] = id
            if Clothing.Twin[id] and not rawget(p.inventory, Clothing.Twin[id]) then owned[#owned + 1] = Clothing.Twin[id] end -- unissexo
        end
    end
    local slots = {}
    for _, s in ipairs(Clothing.Slots) do slots[#slots + 1] = { key = s.key, free = s.free, prop = s.prop, only = Config.Clothing.Only[s.key], extraFree = Config.Clothing.Free[s.key] } end
    local sex, packs = Clothing.Sex(p.skin and p.skin.sex), {}
    local now = os.time()
    for _, pack in ipairs(Config.Clothing.Packs or {}) do
        local ids, missing, price = Clothing.PackFor(pack, sex, p.inventory)
        if #ids > 0 and Shop.Started(pack.start, now) then packs[#packs + 1] = { id = pack.id, label = pack.label, fullPrice = pack.price, price = price, items = ids, owned = #missing == 0 } end
    end
    return { ok = true, sex = sex, packs = packs, owned = owned, vip = Vip.Until(p.vip, 'clothes', now), -- VIP: pode vestir todas as permitidas
        daily = Clothing.DailyFor(p.identifier, sex, p.inventory, now), dailyEndsIn = Shop.DayStart(now) + 86400 - now, slots = slots, rarities = Config.Clothing.Rarities, rarity = Config.Clothing.Rarity, defaults = Config.Clothing.Default,
        list = Config.Clothing.List, names = Clothing.RawNames or {}, customNames = Config.Clothing.Names }
end)

-- data = { id = 'cloth:m:torso_1:15' }. Compra direta pelo preço da raridade.
lib.callback.register('pvp:clothing:buy', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if buying[src] or not Utils.Throttle(src, 'clothing:buy', 500) then return { ok = false, error = T.TooFast } end
    local id = type(data) == 'table' and data.id
    local sex, key, n = Clothing.Parse(id)
    if not sex or not Clothing.Exists(sex, key, n) or Clothing.IsFree(key, n, sex) then return { ok = false, error = T.ItemNotFound } end
    if p.inventory[id] then return { ok = false, error = T.AlreadyOwned } end
    if not Clothing.Buyable(p, id, os.time()) then return { ok = false, error = T.ClothNotToday } end
    local price = Clothing.Price(id)
    if p.coins < price then return { ok = false, error = T.NotEnoughCoins } end

    buying[src] = true
    local ok = DB.Purchase(p.identifier, { id }, price, p.coins - price, id)
    buying[src] = nil
    if not ok then return { ok = false, error = T.PurchaseFailed } end
    if PVP.Players[src] ~= p then return { ok = false } end

    p.coins = p.coins - price
    p.inventory[id] = os.time()
    TriggerClientEvent('pvp:coins', src, p.coins)
    return { ok = true, message = T.Purchased:format(Clothing.Name(sex, key, n)), coins = p.coins, id = id }
end)

-- data = { id = 'urbano' }: compra as peças do pacote que faltam, pelo preço ajustado (calculado aqui, nunca vindo do client).
lib.callback.register('pvp:clothing:buyPack', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if buying[src] or not Utils.Throttle(src, 'clothing:buyPack', 1000) then return { ok = false, error = T.TooFast } end
    local pack
    for _, pk in ipairs(Config.Clothing.Packs or {}) do
        if type(data) == 'table' and pk.id == data.id then pack = pk end
    end
    if not pack or not Shop.Started(pack.start, os.time()) then return { ok = false, error = T.ItemNotFound } end
    local _, missing, price = Clothing.PackFor(pack, Clothing.Sex(p.skin and p.skin.sex), p.inventory)
    if #missing == 0 then return { ok = false, error = T.PackOwned } end
    if p.coins < price then return { ok = false, error = T.NotEnoughCoins } end

    buying[src] = true
    local ok = DB.Purchase(p.identifier, missing, price, p.coins - price, 'pack:' .. pack.id)
    buying[src] = nil
    if not ok then return { ok = false, error = T.PurchaseFailed } end
    if PVP.Players[src] ~= p then return { ok = false } end

    p.coins = p.coins - price
    local now = os.time()
    for _, id in ipairs(missing) do
        p.inventory[id] = now
        TriggerClientEvent('pvp:clothing:owned', src, id)
    end
    TriggerClientEvent('pvp:coins', src, p.coins)
    return { ok = true, message = T.Purchased:format(pack.label), coins = p.coins, ids = missing }
end)

AddEventHandler('playerDropped', function() buying[source] = nil end)

-- ---------------------------------------------------------------------------
-- /pvpfotos (só admins): o client mede quantas peças há e fotografa cada uma; o servidor grava em
-- data/clothing.json e clothes/<m|f>_<campo>_<n>.webp. Novas fotos aparecem depois de "restart pvp".
-- ---------------------------------------------------------------------------

lib.callback.register('pvp:clothing:photoStart', function(src)
    return Admin.Is(src) and PVP.Players[src] ~= nil
end)

-- counts = { m = { torso_1 = 392, ... }, f = { ... } } medidos no client do admin.
lib.callback.register('pvp:clothing:saveCounts', function(src, counts)
    if not Admin.Is(src) or type(counts) ~= 'table' then return false end
    local clean = { m = {}, f = {} }
    for _, sex in ipairs({ 'm', 'f' }) do
        for _, slot in ipairs(Clothing.Slots) do
            local n = math.tointeger(tonumber(type(counts[sex]) == 'table' and counts[sex][slot.key]))
            if n and n > 0 and n < 5000 then clean[sex][slot.key] = n end
        end
    end
    clean.names = Clothing.RawNames -- mantém os nomes e os ajustes já gravados
    clean.fit = Clothing.RawFit
    -- Peças de Config.Clothing.Collections convertidas no client: { m = { pants_1 = { 123, ... } } } (ordem = pares).
    clean.extra = { m = {}, f = {} }
    for _, sex in ipairs({ 'm', 'f' }) do
        for key in pairs(Config.Clothing.Collections or {}) do
            local list = type(counts.extra) == 'table' and type(counts.extra[sex]) == 'table' and counts.extra[sex][key]
            if Clothing.SlotByKey[key] and type(list) == 'table' then
                local out = {}
                for i = 1, #list do
                    local n = math.tointeger(tonumber(list[i]))
                    out[i] = n and n > 0 and n < (clean[sex][key] or 0) and n or -1 -- -1 = não encontrada (mantém a ordem dos pares)
                end
                clean.extra[sex][key] = out
            end
        end
    end
    if not SaveResourceFile(GetCurrentResourceName(), 'data/clothing.json', json.encode(clean), -1) then return false end
    Clothing.LoadCounts()
    print(('[pvp] data/clothing.json gravado por %s.'):format(GetPlayerName(src)))
    return true
end)

-- Nomes do GTA de um campo, lidos no client do admin: list = { ['15'] = 'Nome', ... }.
lib.callback.register('pvp:clothing:saveNames', function(src, sex, key, list)
    if not Admin.Is(src) or (sex ~= 'm' and sex ~= 'f') or not Clothing.SlotByKey[key] or type(list) ~= 'table' then return false end
    local clean, count = {}, Clothing.Counts[sex][key] or 0
    for n, name in pairs(list) do
        n = math.tointeger(tonumber(n))
        if n and n >= 0 and n < count and type(name) == 'string' and #name > 0 and #name <= 64 then clean[tostring(n)] = name end
    end
    Clothing.RawNames = Clothing.RawNames or {}
    Clothing.RawNames[sex] = Clothing.RawNames[sex] or {}
    Clothing.RawNames[sex][key] = clean
    local data = { m = Clothing.Counts.m, f = Clothing.Counts.f, names = Clothing.RawNames, fit = Clothing.RawFit, extra = Clothing.RawExtra }
    if not SaveResourceFile(GetCurrentResourceName(), 'data/clothing.json', json.encode(data), -1) then return false end
    Clothing.LoadCounts()
    return true
end)

-- Ajuste de um casaco (só admins, no Vestuário): braços e t-shirt que ficam bem com ele. Vale logo para todos os jogadores.
lib.callback.register('pvp:clothing:saveFit', function(src, data)
    if not Admin.Is(src) or type(data) ~= 'table' or (data.sex ~= 'm' and data.sex ~= 'f') then return { ok = false, error = T.ItemNotFound } end
    local torso, arms, tshirt = math.tointeger(tonumber(data.torso)), math.tointeger(tonumber(data.arms)), math.tointeger(tonumber(data.tshirt))
    if not torso or not arms or not tshirt or torso < 0 or arms < 0 or tshirt < 0 or torso > 5000 or arms > 5000 or tshirt > 5000 then
        return { ok = false, error = T.ItemNotFound }
    end
    Clothing.RawFit = Clothing.RawFit or {}
    Clothing.RawFit[data.sex] = Clothing.RawFit[data.sex] or {}
    Clothing.RawFit[data.sex][tostring(torso)] = { arms = arms, tshirt = tshirt }
    local file = { m = Clothing.Counts.m, f = Clothing.Counts.f, names = Clothing.RawNames, fit = Clothing.RawFit, extra = Clothing.RawExtra }
    if not SaveResourceFile(GetCurrentResourceName(), 'data/clothing.json', json.encode(file), -1) then return { ok = false, error = T.PurchaseFailed } end
    Clothing.LoadCounts()
    TriggerClientEvent('pvp:clothing:fit', -1, data.sex, torso, arms, tshirt)
    print(('[pvp] Ajuste do casaco %s %d (braços %d, t-shirt %d) gravado por %s.'):format(data.sex, torso, arms, tshirt, GetPlayerName(src)))
    return { ok = true, message = ('Ajuste do casaco %d gravado.'):format(torso) }
end)

local function photoFile(sex, key, n) return ('clothes/%s_%s_%d.webp'):format(sex, key, n) end

-- Que fotos já existem de um campo (para não as tirar outra vez): { [n] = true }.
lib.callback.register('pvp:clothing:photosDone', function(src, sex, key)
    if not Admin.Is(src) or (sex ~= 'm' and sex ~= 'f') or not Clothing.SlotByKey[key] then return {} end
    local done = {}
    for n = 0, (Clothing.Counts[sex][key] or 0) - 1 do
        local data = LoadResourceFile(GetCurrentResourceName(), photoFile(sex, key, n))
        if data and #data > 0 then done[#done + 1] = n end
    end
    return done
end)

local B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
local B64_INDEX = {}
for i = 1, #B64 do B64_INDEX[B64:byte(i)] = i - 1 end

--- Base64 → bytes (para gravar a imagem que vem da NUI). nil se não for base64 válido.
function Clothing.DecodeBase64(text)
    text = text:gsub('%s', '')
    if #text % 4 ~= 0 then return end
    local out = {}
    for i = 1, #text, 4 do
        local a, b, c, d = text:byte(i, i + 3)
        local va, vb = B64_INDEX[a], B64_INDEX[b]
        local vc, vd = c == 61 and 0 or B64_INDEX[c], d == 61 and 0 or B64_INDEX[d]
        if not (va and vb and vc and vd) then return end
        local n = va << 18 | vb << 12 | vc << 6 | vd
        out[#out + 1] = string.char(n >> 16 & 255)
        if c ~= 61 then out[#out + 1] = string.char(n >> 8 & 255) end
        if d ~= 61 then out[#out + 1] = string.char(n & 255) end
    end
    return table.concat(out)
end
assert(Clothing.DecodeBase64('TWFu') == 'Man' and Clothing.DecodeBase64('TWE=') == 'Ma' and Clothing.DecodeBase64('TQ==') == 'M')
assert(Clothing.DecodeBase64('AP8=') == '\0\255' and Clothing.DecodeBase64('abc') == nil and Clothing.DecodeBase64('a$c=') == nil)

-- Foto de uma peça (webp em base64, já recortada e sem fundo pela NUI do admin).
RegisterNetEvent('pvp:clothing:photo', function(sex, key, n, base64)
    local src = source
    if not Admin.Is(src) or (sex ~= 'm' and sex ~= 'f') or not Clothing.SlotByKey[key] or type(base64) ~= 'string' or #base64 > 400000 then return end
    n = math.tointeger(tonumber(n))
    if not n or n < 0 or n >= 5000 then return end
    local bytes = Clothing.DecodeBase64(base64)
    if not bytes or bytes:sub(1, 4) ~= 'RIFF' or bytes:sub(9, 12) ~= 'WEBP' then return end -- só imagens webp
    SaveResourceFile(GetCurrentResourceName(), photoFile(sex, key, n), bytes, #bytes)
end)

-- /pvpmapa (só admins): imagem do ecrã de escolha de mapa, gravada em maps/<id>.webp.
RegisterNetEvent('pvp:maps:photo', function(id, base64)
    local src = source
    if not Admin.Is(src) or not Maps.ById[id] or type(base64) ~= 'string' or #base64 > 6000000 then return end
    local bytes = Clothing.DecodeBase64(base64)
    if not bytes or bytes:sub(1, 4) ~= 'RIFF' or bytes:sub(9, 12) ~= 'WEBP' then return end -- só webp
    SaveResourceFile(GetCurrentResourceName(), ('maps/%s.webp'):format(id), bytes, #bytes)
    print(('[pvp] Imagem do mapa %s gravada por %s.'):format(id, GetPlayerName(src)))
    TriggerEvent('pvp:maps:photoSaved', id, base64) -- o gestor de mapas (/pvpmapas) mostra-a já
    PVP.Notify(src, 'success', ('Imagem de %s gravada. No veto aparece depois de "restart pvp".'):format(Maps.ById[id].label))
end)

-- Autoverificação da loja diária de roupa: estável no dia, sem peças exclusivas, sem compradas antes de hoje.
do
    local now = os.time({ year = 2026, month = 12, day = 15, hour = 15 })
    local a, b = Clothing.DailyFor('char1:abc', 'm', {}, now), Clothing.DailyFor('char1:abc', 'm', {}, now + 3600)
    assert(#a == math.min(Config.Clothing.DailyCount, #a) and #a > 0 and a[1] == b[1] and a[#a] == b[#b])
    local skip = Clothing.Exclusive()
    for d = 0, 30 do
        for _, id in ipairs(Clothing.DailyFor('char1:abc', 'f', {}, now + d * 86400)) do
            local sex, key, n = Clothing.Parse(id)
            assert(not skip[id] and not Clothing.IsFree(key, n, sex), id)
            assert(sex == 'f' or not Clothing.Twin[id], id) -- com par, mostra sempre a versão do sexo do jogador
        end
        -- mesmo sorteio para os dois sexos: a mesma peça (ou o par dela)
        local m, f = Clothing.DailyFor('char1:abc', 'm', {}, now + d * 86400), Clothing.DailyFor('char1:abc', 'f', {}, now + d * 86400)
        for i = 1, #m do assert(m[i] == f[i] or Clothing.Twin[m[i]] == f[i]) end
    end
    assert(skip[Clothing.Id('m', Config.Clothing.Packs[1].m[1][1], Config.Clothing.Packs[1].m[1][2])])
    for _, id in ipairs(Clothing.DailyFor('char1:abc', 'm', { [a[1]] = now - 2 * 86400 }, now)) do assert(id ~= a[1]) end
    assert(Clothing.DailyFor('char1:abc', 'm', { [a[1]] = now - 60 }, now)[1] == a[1]) -- comprada hoje: a oferta mantém-se
    local p = { identifier = 'char1:abc', inventory = {} }
    assert(Clothing.Buyable(p, a[1], now) and (not Clothing.Twin[a[1]] or Clothing.Buyable(p, Clothing.Twin[a[1]], now)))
end
