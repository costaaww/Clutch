-- Ruína: banco. O saldo está em pvp_ruin.bank (à parte da conta "bank" do ESX) e não se perde ao morrer. Cada mudança
-- é um UPDATE que só passa se houver saldo, por isso nunca fica negativo nem se gasta duas vezes. Levanta-se e
-- deposita-se no NPC BANCO da MAIN ou no NPC GERAL das outras safe zones. O dinheiro sujo não entra no banco.
local R = Config.Ruin
local S = Ruin.Server
local I = Ruin.Inv

Ruin.Bank = {}
local B = Ruin.Bank
local busy = {} -- [src] = true enquanto um movimento está a ser feito

local function fail(message) return { ok = false, error = message } end

function B.Get(identifier)
    return math.tointeger(tonumber(MySQL.scalar.await('SELECT bank FROM pvp_ruin WHERE identifier = ?', { identifier }))) or 0
end

--- Põe n no banco. Funciona também com o jogador fora da Ruína. Devolve se ficou gravado.
function B.Add(identifier, n)
    n = math.tointeger(n)
    if not n or n < 1 then return false end
    return (tonumber(MySQL.update.await('UPDATE pvp_ruin SET bank = bank + ? WHERE identifier = ?', { n, identifier })) or 0) == 1
end

--- Tira n do banco, só se lá houver tanto. Devolve se tirou.
function B.Take(identifier, n)
    n = math.tointeger(n)
    if not n or n < 1 then return false end
    return (tonumber(MySQL.update.await('UPDATE pvp_ruin SET bank = bank - ? WHERE identifier = ? AND bank >= ?', { n, identifier, n })) or 0) == 1
end

local function atBank(src, key, ms)
    local st = S.players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:' .. key, ms) then return nil, fail(Config.Text.TooFast) end
    if st.dead or not (S.nearRole(src, 'banco', 5.0) or S.nearRole(src, 'geral', 5.0)) then return nil, fail('Estás demasiado longe.') end
    return st
end

local function balance(src, st) return { ok = true, bank = B.Get(st.identifier), cash = I.Money(src) } end

lib.callback.register('pvp:ruin:bank', function(src)
    local st, err = atBank(src, 'bank', 800)
    if not st then return err end
    return balance(src, st)
end)

lib.callback.register('pvp:ruin:bank:move', function(src, data)
    local st, err = atBank(src, 'bank:move', 800)
    if not st then return err end
    local n = math.tointeger(tonumber(type(data) == 'table' and data.amount))
    if not n or n < 1 or n > 2000000000 then return fail('Quantidade inválida.') end
    if busy[src] then return fail(Config.Text.TooFast) end
    busy[src] = true
    local ok, res = pcall(function()
        if data.action == 'levantar' then
            if not I.Fits(src, 'money', n) then return fail('Não tens espaço suficiente') end
            if not B.Take(st.identifier, n) then return fail('Não tens esse dinheiro no banco.') end
            if not I.AddMoney(src, n) then
                B.Add(st.identifier, n)
                return fail('Não tens espaço suficiente')
            end
            return { ok = true, message = ('Levantaste $%s.'):format(S.fmt(n)) }
        elseif data.action == 'depositar' then
            if not I.TakeMoney(src, n) then return fail('Não tens esse dinheiro na mão.') end
            if not B.Add(st.identifier, n) then
                I.AddMoney(src, n)
                return fail(Config.Text.ServerError)
            end
            return { ok = true, message = ('Depositaste $%s.'):format(S.fmt(n)) }
        end
        return fail('Algo de errado aconteceu')
    end)
    busy[src] = nil
    if not ok then
        print(('[pvp] ruína: erro no banco: %s'):format(tostring(res)))
        return fail(Config.Text.ServerError)
    end
    return res
end)

AddEventHandler('playerDropped', function() busy[source] = nil end)
