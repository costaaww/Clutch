-- VIPs da Loja: subscrições pagas em Coins (Shop.Vip em shared/shop.lua), guardadas em pvp_vip.
-- Enquanto um VIP está ativo o jogador pode USAR todas as roupas e/ou skins de armas; a posse (pvp_inventory) não muda,
-- por isso na Loja os itens continuam à venda para ficar com eles para sempre.
-- Quando acaba, o que está vestido/equipado sem posse volta ao padrão (ao entrar, ao abrir o lobby e a cada 5 min).
Vip = {}
local T = Config.Text
local DAY = 86400
local buying = {}

--- Novo fim depois de comprar `days` dias: a partir do fim atual (se ainda não acabou), no máximo maxDays à frente.
function Vip.Extend(current, now, days)
    local base = (current and current > now) and current or now
    return math.min(base + days * DAY, now + Shop.Vip.maxDays * DAY)
end

--- vip = { [tier] = fim }. kind = 'clothes' | 'weapons'. Algum nível ativo dá esse acesso?
function Vip.Access(vip, kind, now)
    for id, ends in pairs(vip or {}) do
        local tier = Shop.Vip.ById[id]
        if tier and tier[kind] and ends > now then return true end
    end
    return false
end

--- Até quando dura o acesso (o fim mais longe dos níveis que o dão), ou nil.
function Vip.Until(vip, kind, now)
    local best
    for id, ends in pairs(vip or {}) do
        local tier = Shop.Vip.ById[id]
        if tier and tier[kind] and ends > now and (not best or ends > best) then best = ends end
    end
    return best
end

--- O VIP do jogador cobre este item (skin de arma ou peça de roupa permitida)?
function Vip.Covers(p, id, now)
    if not p or type(id) ~= 'string' or Shop.Vip.Excluded[id] then return false end
    now = now or os.time()
    if Shop.ById[id] then return Vip.Access(p.vip, 'weapons', now) end
    local sex, key, n = Clothing.Parse(id)
    if sex and Clothing.Allowed(sex, key, n) then return Vip.Access(p.vip, 'clothes', now) end
    return false
end

--- Pode usar o item: tem-no ou o VIP cobre-o.
function Vip.CanUse(p, id)
    return p.inventory[id] ~= nil or Vip.Covers(p, id)
end

--- Inventário "para usar" (para Clothing.Unowned e afins): o real mais o que o VIP cobre.
function Vip.Usable(p)
    local now = os.time()
    return setmetatable({}, { __index = function(_, id)
        local v = p.inventory[id]
        if v ~= nil then return v end
        if Vip.Covers(p, id, now) then return 0 end
    end })
end

--- Dados para a NUI: { tiers, active = { [tier] = fim }, clothes = fim|nil, weapons = fim|nil, days }.
function Vip.Payload(p)
    local now, active = os.time(), {}
    for id, ends in pairs(p.vip or {}) do if ends > now then active[id] = ends end end
    local tiers = {}
    for i, tier in ipairs(Shop.Vip.tiers) do
        tiers[i] = { id = tier.id, label = tier.label, price = tier.price, clothes = tier.clothes == true, weapons = tier.weapons == true, best = tier.best == true, ends = active[tier.id] }
    end
    return { tiers = tiers, days = Shop.Vip.days, maxDays = Shop.Vip.maxDays, now = now,
        clothes = Vip.Until(p.vip, 'clothes', now), weapons = Vip.Until(p.vip, 'weapons', now) }
end

-- ---------------------------------------------------------------------------- fim do VIP
--- Tira o que está vestido/equipado sem posse nem VIP. Devolve true se mudou alguma coisa.
function Vip.Enforce(src)
    local p = PVP.Players[src]
    if not p then return false end
    local changed = false

    -- Skins de armas equipadas.
    for weaponId, itemId in pairs(p.equipped or {}) do
        if not Vip.CanUse(p, itemId) and DB.SetEquipped(p.identifier, weaponId, nil) then
            p.equipped[weaponId] = nil
            changed = true
        end
    end
    if changed then PVP.ShareSkins(src, p.equipped) end

    -- Roupa vestida: as peças sem posse voltam à roupa inicial (Config.Clothing.Default) ou a "nada".
    if type(p.skin) == 'table' and p.status == PVP.Status.Available then
        local bad = Clothing.Unowned(p.skin, Vip.Usable(p))
        if #bad > 0 then
            local skin, sex = {}, Clothing.Sex(p.skin.sex)
            for k, v in pairs(p.skin) do skin[k] = v end
            local defaults = Config.Clothing.Default and Config.Clothing.Default[sex] or {}
            for _, key in ipairs(bad) do
                local slot = Clothing.SlotByKey[key]
                if slot and slot.gloves then
                    local _, base = Clothing.GloveOf(sex, math.tointeger(tonumber(skin.arms)) or 0)
                    skin.arms = base
                elseif slot then
                    skin[key] = defaults[key] or (slot.prop and -1 or 0)
                    if slot.texture then skin[slot.texture] = 0 end
                end
            end
            skin = Clothing.Normalize(skin)
            local done = promise.new()
            exports.esx_skin:SaveSkin(src, skin, function(success) done:resolve(success) end)
            if Citizen.Await(done) then
                PVP.ReloadSkin(src)
                changed = true
            end
        end
    end

    if changed then PVP.Notify(src, 'info', T.VipEnded) end
    return changed
end

-- Verificação a cada 5 min para quem está ligado.
CreateThread(function()
    while true do
        Wait(5 * 60 * 1000)
        for src in pairs(PVP.Players) do pcall(Vip.Enforce, src) end
    end
end)

-- ---------------------------------------------------------------------------- compra
lib.callback.register('pvp:vip:get', function(src)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    return { ok = true, vip = Vip.Payload(p) }
end)

-- ---------------------------------------------------------------------------- oferta do inventário
-- Ao abrir o Inventário a NUI mostra a oferta do Acesso All com miniaturas de roupa e skins a rolar.
-- As peças de roupa saem das listas da loja (Config.Clothing.List, sexo do jogador) e só entram as que têm foto.
local hasPhoto = {} -- [id] = true/false (cache de LoadResourceFile)
local function photoOf(id)
    if hasPhoto[id] == nil then
        local _, sex, key, n = id:match('^(cloth):(%a):([%w_]+):(%d+)$')
        local raw = sex and LoadResourceFile(GetCurrentResourceName(), ('clothes/%s_%s_%s.webp'):format(sex, key, n))
        hasPhoto[id] = raw ~= nil and raw ~= ''
    end
    return hasPhoto[id]
end

local function shuffled(list)
    for i = #list, 2, -1 do
        local j = math.random(i)
        list[i], list[j] = list[j], list[i]
    end
    return list
end

--- { clothes = { { id, color } }, skins = { { icon, color } } }: amostra nova a cada pedido, as raras primeiro.
function Vip.Showcase(p, max)
    max = max or 24
    local sex = Clothing.Sex(type(p.skin) == 'table' and p.skin.sex)
    local pool = {}
    for _, s in ipairs(Clothing.Slots) do
        for _, n in ipairs((Config.Clothing.List[sex] or {})[s.key] or {}) do
            if not Clothing.IsFree(s.key, n, sex) then
                local id = Clothing.Id(sex, s.key, n)
                if not Shop.Vip.Excluded[id] then pool[#pool + 1] = id end
            end
        end
    end
    shuffled(pool)
    table.sort(pool, function(a, b) return Clothing.RarityOf(a).rank > Clothing.RarityOf(b).rank end)
    local clothes, tries = {}, 0
    for _, id in ipairs(pool) do
        if #clothes >= max or tries >= max * 6 then break end
        tries = tries + 1
        if photoOf(id) then clothes[#clothes + 1] = { id = id, color = Clothing.RarityOf(id).color } end
    end
    shuffled(clothes)
    local skins = {}
    for _, item in ipairs(Shop.List) do
        if item.category == 'weapon_skin' and not Shop.Vip.Excluded[item.id] then skins[#skins + 1] = { icon = item.icon, color = item.color } end
    end
    shuffled(skins)
    for i = #skins, max + 1, -1 do skins[i] = nil end
    return { clothes = clothes, skins = skins }
end

lib.callback.register('pvp:vip:offer', function(src)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if not Utils.Throttle(src, 'vip:offer', 500) then return { ok = false } end
    return { ok = true, vip = Vip.Payload(p), showcase = Vip.Showcase(p) }
end)

-- data = { tier = 'clothes' | 'weapons' | 'all' }
lib.callback.register('pvp:vip:buy', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if buying[src] or not Utils.Throttle(src, 'vip:buy', 1000) then return { ok = false, error = T.TooFast } end
    local tier = type(data) == 'table' and Shop.Vip.ById[data.tier]
    if not tier then return { ok = false, error = T.ItemNotFound } end
    if p.coins < tier.price then return { ok = false, error = T.NotEnoughCoins } end

    local now = os.time()
    p.vip = p.vip or {}
    local ends = Vip.Extend(p.vip[tier.id], now, Shop.Vip.days)
    if ends <= (p.vip[tier.id] or 0) then return { ok = false, error = T.VipMax } end

    buying[src] = true
    local ok = DB.BuyVip(p.identifier, tier.id, ends, tier.price, p.coins - tier.price)
    buying[src] = nil
    if not ok then return { ok = false, error = T.PurchaseFailed } end
    if PVP.Players[src] ~= p then return { ok = false } end -- saiu durante a compra (ficou gravada)

    p.coins = p.coins - tier.price
    p.vip[tier.id] = ends
    TriggerClientEvent('pvp:coins', src, p.coins)
    print(('[pvp] VIP %s comprado por %s até %s'):format(tier.id, p.name or GetPlayerName(src), os.date('%Y-%m-%d', ends)))
    return { ok = true, message = T.VipBought:format(tier.label, os.date('%d/%m/%Y', ends)), coins = p.coins, vip = Vip.Payload(p) }
end)

AddEventHandler('playerDropped', function() buying[source] = nil end)

-- Só consola ou admins (ace "command.pvp_givevip"). Uso: pvp_givevip <ID fixo> <clothes|weapons|all> <dias> (0 tira).
RegisterCommand('pvp_givevip', function(source, args)
    local function reply(text)
        if source == 0 then print(text) else PVP.Notify(source, 'info', text) end
    end
    local target, tier, days = PVP.SourceFromPid(tonumber(args[1])), Shop.Vip.ById[args[2] or ''], math.tointeger(tonumber(args[3]))
    if not target or not tier or not days or days < 0 then return reply('Uso: pvp_givevip <ID fixo> <clothes|weapons|all> <dias> (0 tira)') end
    local p = PVP.Players[target]
    if not p then return reply(T.PlayerNotFound) end

    local now = os.time()
    local ends = days > 0 and Vip.Extend(p.vip and p.vip[tier.id], now, days) or nil
    if not DB.SetVip(p.identifier, tier.id, ends) then return reply('Falhou a gravar na base de dados.') end
    PVP.Audit(source == 0 and 'consola' or GetPlayerName(source), 'vip', ('%s %d dias a #%d'):format(tier.id, days, p.pid))
    if PVP.Players[target] ~= p then return end
    p.vip = p.vip or {}
    p.vip[tier.id] = ends
    if ends then
        PVP.Notify(target, 'success', T.VipBought:format(tier.label, os.date('%d/%m/%Y', ends)))
        reply(('%s tem %s até %s.'):format(p.name, tier.label, os.date('%d/%m/%Y', ends)))
    else
        Vip.Enforce(target)
        reply(('%s já não tem %s.'):format(p.name, tier.label))
    end
end, true)

-- Autoverificação: datas e acessos.
do
    local now = 1800000000
    assert(Vip.Extend(nil, now, 30) == now + 30 * DAY)
    assert(Vip.Extend(now - 5, now, 30) == now + 30 * DAY)                -- já tinha acabado: conta a partir de agora
    assert(Vip.Extend(now + 10 * DAY, now, 30) == now + 40 * DAY)         -- ainda ativo: soma ao fim
    assert(Vip.Extend(now + 360 * DAY, now, 30) == now + Shop.Vip.maxDays * DAY) -- máximo acumulado
    local vip = { clothes = now + DAY, weapons = now - 1 }
    assert(Vip.Access(vip, 'clothes', now) and not Vip.Access(vip, 'weapons', now))
    assert(Vip.Access({ all = now + 1 }, 'weapons', now) and Vip.Access({ all = now + 1 }, 'clothes', now))
    assert(not Vip.Access({}, 'clothes', now) and not Vip.Access({ bogus = now + DAY }, 'clothes', now))
    assert(Vip.Until({ clothes = now + DAY, all = now + 5 * DAY }, 'clothes', now) == now + 5 * DAY)
    local skin = Shop.List[1].id
    local p = { vip = { weapons = os.time() + DAY }, inventory = {} }
    assert(Vip.Covers(p, skin) and not Vip.Covers({ vip = {}, inventory = {} }, skin) and not Vip.Covers(p, 'cloth:m:torso_1:4'))
    assert(Vip.Usable(p)[skin] ~= nil and Vip.Usable({ vip = {}, inventory = {} })[skin] == nil)
    for _, tier in ipairs(Shop.Vip.tiers) do assert(tier.price > 0 and math.type(tier.price) == 'integer' and (tier.clothes or tier.weapons)) end
end
