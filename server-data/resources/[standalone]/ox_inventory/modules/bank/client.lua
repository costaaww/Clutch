if not lib then return end

-- Banco (cliente): abre o painel do inventário com o estado que vem do servidor. Quem o abre é o recurso `provider`
-- (data/banks.lua), nos NPCs dele. A lógica e a validação ficam no servidor (modules/bank/server.lua).
local cfg = lib.load('data.banks')

if not cfg or cfg.enabled == false then return {} end

local busy = false

---Pede o banco ao servidor e abre-o. O servidor recusa se o jogador não estiver ao pé de um NPC do banco.
exports('openNpcBank', function()
    if busy then return end

    busy = true

    local state, err = lib.callback.await('ox_inventory:bank:open', false)

    busy = false

    if not state then return lib.notify({ type = 'error', description = locale(err or 'bank_too_far') }) end

    exports.ox_inventory:openBank({ id = 'bank', label = locale('ui_bank'), state = state })
end)

return {}
