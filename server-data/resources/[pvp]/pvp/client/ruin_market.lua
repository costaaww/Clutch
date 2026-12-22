-- Ruína (client): marketplace entre jogadores, no painel do inventário (openMarket do ox_inventory). Paga-se e recebe-se
-- pelo banco; o servidor (server/ruin.lua) decide tudo.
local isOpen = false

local function fetch()
    local res = lib.callback.await('pvp:ruin:market', false)
    return type(res) == 'table' and res.ok and Ruin.active and res.state or nil
end

function Ruin.OpenMarket()
    if isOpen or Ruin.Screen() or Ruin.IsDead() then return end
    local state = fetch()
    if not state then return Ruin.Feed(Config.Text.ServerError, 'error') end
    Ruin.PanelClosed() -- vindo de um menu, o painel ainda está a fechar
    if Ruin.Screen() or Ruin.IsDead() then return end
    isOpen = true
    exports.ox_inventory:openMarket({ label = 'Marketplace', state = state, onAction = function(action, a, b)
        local res = PVP.Localize(lib.callback.await('pvp:ruin:market:do', false, action, a, b))
        if type(res) ~= 'table' then return false, PVP.T(Config.Text.ServerError) end
        return res.ok == true, res.ok and res.message or res.error, res.state
    end })
    isOpen = false
end

RegisterNetEvent('pvp:ruin:market:changed', function()
    if not isOpen then return end
    local state = fetch()
    if state and isOpen then exports.ox_inventory:updateMarket(state) end
end)
