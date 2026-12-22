-- Ruína (client): marketplace entre jogadores. Ecrã próprio na NUI (web/src/components/RuinMarket.tsx), com o aspeto do
-- inventário. Paga-se e recebe-se pelo banco; o servidor (server/ruin.lua) decide tudo.
local item -- artigo escolhido (as ofertas dele estão à vista)

local function open() return Ruin.active and Ruin.Screen() == 'market' end

local function refresh()
    local res = lib.callback.await('pvp:ruin:market', false)
    if type(res) ~= 'table' or not res.ok or not Ruin.active then return nil end
    return { items = res.items, mine = res.mine, sellable = res.sellable, bank = res.bank, safe = res.safe == true }
end

local function sendOffers()
    if not item then return end
    local res = lib.callback.await('pvp:ruin:market:offers', false, { item = item })
    if open() and type(res) == 'table' and res.ok and res.item == item then
        PVP.SendUI('ruin:offers', { item = res.item, items = res.items })
    end
end

function Ruin.OpenMarket()
    if Ruin.Screen() or Ruin.IsDead() then return end
    local data = refresh()
    if not data then return Ruin.Feed(Config.Text.ServerError, 'error') end
    if Ruin.Screen() or Ruin.IsDead() then return end
    item = nil
    PVP.SendUI('ruin:market', data)
    PVP.SendUI('ruin:marketOpen')
    Ruin.OpenScreen('market')
    TriggerScreenblurFadeIn(200.0)
    CreateThread(function() -- feche-se como se fechar (ESC, morte, sair da Ruína), o desfoque sai
        while open() do Wait(100) end
        TriggerScreenblurFadeOut(200.0)
    end)
end

RegisterNUICallback('ruin:market:select', function(data, cb)
    cb({})
    item = type(data) == 'table' and type(data.item) == 'string' and data.item or nil
    sendOffers()
end)

for _, action in ipairs({ 'buy', 'publish', 'claim', 'delete' }) do
    RegisterNUICallback('ruin:market:' .. action, function(data, cb)
        if not open() then return cb({ ok = false }) end
        local res = PVP.Localize(lib.callback.await('pvp:ruin:market:' .. action, false, data))
        cb({ ok = res.ok == true })
        if res.ok then Ruin.Feed(res.message, res.kind or 'success') else Ruin.Feed(res.error, 'error') end
    end)
end

RegisterNetEvent('pvp:ruin:market:changed', function()
    if not open() then return end
    local data = refresh()
    if data and open() then PVP.SendUI('ruin:market', data) end
    sendOffers()
end)
