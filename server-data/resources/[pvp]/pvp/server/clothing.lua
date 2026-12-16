-- Roupa (servidor): posse das peças, compra no Vestuário, caixa de roupa, migração e ferramenta de fotos (/pvpfotos).
-- O client nunca diz o que tem: a posse é sempre p.inventory (pvp_inventory), o preço vem de shared/clothing.lua.
local T = Config.Text
local MIGRATED = 'cloth:migrated' -- marcador no inventário: já recebeu as peças que tinha vestidas antes deste sistema
local buying = {}

--- Peças vestidas que o jogador não pode usar: { key, ... } (vazio = tudo bem).
function Clothing.Unowned(skin, inventory)
    local bad, sex = {}, Clothing.Sex(skin.sex)
    for _, slot in ipairs(Clothing.Slots) do
        local n = math.tointeger(tonumber(skin[slot.key])) or (slot.prop and -1 or 0)
        if not Clothing.IsFree(slot.key, n) and not inventory[Clothing.Id(sex, slot.key, n)] then bad[#bad + 1] = slot.key end
    end
    return bad
end

--- Quem já jogou antes deste sistema fica com as peças que tem vestidas (uma vez por conta).
function Clothing.Migrate(p)
    if p.inventory[MIGRATED] or type(p.skin) ~= 'table' then return end
    local sex, ids = Clothing.Sex(p.skin.sex), { MIGRATED }
    for _, key in ipairs(Clothing.Unowned(p.skin, p.inventory)) do
        ids[#ids + 1] = Clothing.Id(sex, key, math.tointeger(tonumber(p.skin[key])))
    end
    if DB.GiveItems(p.identifier, ids, 'reward') then
        local now = os.time()
        for _, id in ipairs(ids) do p.inventory[id] = now end
    end
end

--- Caixa de roupa: dá já uma peça aleatória por obter (do sexo da personagem). Devolve o id ou nil (deu Coins).
function Clothing.GiveCrate(src)
    local p = PVP.Players[src]
    if not p then return end
    local id = Clothing.Random(Clothing.Sex(p.skin and p.skin.sex), p.inventory, math.random)
    if not id then
        Coins.Add(src, Config.Clothing.CrateFallbackCoins, 'reward', 'crate')
        return
    end
    if not DB.GiveItems(p.identifier, { id }, 'reward') then return end
    p.inventory[id] = os.time()
    local _, key, n = Clothing.Parse(id)
    PVP.Notify(src, 'success', T.CrateReceived:format(('%s %d'):format(Clothing.SlotByKey[key].label, n), Clothing.RarityOf(id).label))
    TriggerClientEvent('pvp:clothing:owned', src, id)
    return id
end

-- Dados do Vestuário: peças que tem (do inventário), raridades e quantas peças há.
lib.callback.register('pvp:clothing:get', function(src)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    local owned = {}
    for id in pairs(p.inventory) do
        if Clothing.Parse(id) then owned[#owned + 1] = id end
    end
    local slots = {}
    for _, s in ipairs(Clothing.Slots) do slots[#slots + 1] = { key = s.key, free = s.free, prop = s.prop } end
    return { ok = true, owned = owned, slots = slots, rarities = Config.Clothing.Rarities, rarity = Config.Clothing.Rarity }
end)

-- data = { id = 'cloth:m:torso_1:15' }. Compra direta pelo preço da raridade.
lib.callback.register('pvp:clothing:buy', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if buying[src] or not Utils.Throttle(src, 'clothing:buy', 500) then return { ok = false, error = T.TooFast } end
    local id = type(data) == 'table' and data.id
    local sex, key, n = Clothing.Parse(id)
    if not sex or not Clothing.Exists(sex, key, n) or Clothing.IsFree(key, n) then return { ok = false, error = T.ItemNotFound } end
    if p.inventory[id] then return { ok = false, error = T.AlreadyOwned } end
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
    return { ok = true, message = T.Purchased:format(('%s %d'):format(Clothing.SlotByKey[key].label, n)), coins = p.coins, id = id }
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
    if not SaveResourceFile(GetCurrentResourceName(), 'data/clothing.json', json.encode(clean), -1) then return false end
    Clothing.LoadCounts()
    print(('[pvp] data/clothing.json gravado por %s.'):format(GetPlayerName(src)))
    return true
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
