-- Ruína: lojas (Config.Ruin.Shops) no ox_inventory. O ox mostra a loja e entrega; aqui registam-se os artigos,
-- decide-se quem pode comprar (ao pé de um dos NPCs da loja, numa safe zone) e cobra-se: o dinheiro da mão e, no que
-- faltar, o do banco (Ruin.Bank.Pay), ou as Coins.
local R = Config.Ruin
local ITEMS = Ruin.Items
local OX = 'ox_inventory'
local LABEL = { loja = 'Loja', vip = 'Loja VIP' }

local paying = {} -- [src] = true enquanto se cobra
local refunds = {} -- [src] = { refund, done } da última compra (ver ox_inventory:buyFailed e ox_inventory:bought)

--- Pode usar a loja id? (Só na Ruína, vivo e ao pé de um NPC dela; também se confirma em cada compra.)
local function allowed(src, id)
    local S = Ruin.Server
    local st, shop = S.players[src], R.Shops[id]
    if not st or not shop or st.dead or not st.safe then return false end
    for _, role in ipairs(shop.roles) do
        if S.nearRole(src, role, 6.0) then return true end
    end
    return false
end

local function onOpen(p) return allowed(p.source, p.shopType) end

--- Antes de o ox entregar o artigo. false = não há compra. O pagamento sai aqui.
local function onBuy(p)
    local src = p.source
    if not allowed(src, p.shopType) then
        Ruin.Server.notify(src, 'Estás demasiado longe.', 'error')
        return false
    end
    local name = tostring(p.itemName):lower()
    local price, n = Ruin.ShopPrice(p.shopType, name), math.tointeger(p.count)
    if not price or not n or n < 1 or paying[src] then return false end
    paying[src] = true
    local coins = p.currency == 'coins'
    local ok, refund, done
    if coins then
        ok, refund = pcall(Ruin.Server.chargeCoins, src, price * n, ('ruin-item:%s:%d'):format(name, n))
    else
        ok, refund, done = pcall(Ruin.Bank.Pay, src, Ruin.Server.players[src].identifier, price * n, 'Compra na loja')
    end
    paying[src] = nil
    if not ok then print(('[pvp] ruína: erro a cobrar na loja: %s'):format(tostring(refund))) end
    if not ok or not refund then
        Ruin.Server.notify(src, not ok and Config.Text.ServerError or coins and 'Não tens Coins suficientes.' or 'Não tens dinheiro suficiente.', 'error')
        return false
    end
    refunds[src] = { refund, done }
    return true
end

-- O pagamento já saiu mas o artigo não coube ou o inventário mudou entretanto.
AddEventHandler('ox_inventory:buyFailed', function(src)
    local refund = refunds[src]
    refunds[src] = nil
    if refund then CreateThread(refund[1]) end
end)

AddEventHandler('ox_inventory:bought', function(src)
    local paid = refunds[src]
    refunds[src] = nil
    if paid and paid[2] then paid[2]() end
end)

AddEventHandler('playerDropped', function() paying[source] = nil end)

--- Regista as lojas no ox (ao arrancar e se reiniciarem o ox). Chamado por server/ruin_inv.lua.
function Ruin.RegisterShops()
    for id, shop in pairs(R.Shops) do
        local list = {}
        for i, e in ipairs(shop.items) do
            local it = ITEMS[e[1]]
            list[i] = { name = it.type == 'weapon' and it.name:upper() or it.name, price = e[2], currency = shop.coin }
        end
        exports[OX]:RegisterShop(id, { name = LABEL[id] or id, inventory = list, hookPays = true })
    end
    exports[OX]:registerHook('openShop', onOpen, {})
    exports[OX]:registerHook('buyItem', onBuy, {})
end
