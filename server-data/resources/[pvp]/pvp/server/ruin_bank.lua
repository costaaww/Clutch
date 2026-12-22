-- Ruína: banco. O saldo está em pvp_ruin.bank (à parte da conta "bank" do ESX) e não se perde ao morrer. Cada mudança
-- é um UPDATE que só passa se houver saldo, por isso nunca fica negativo nem se gasta duas vezes. O ecrã (depositar,
-- levantar, transferir, movimentos e contas partilhadas) é o do ox_inventory, que usa os exports do fim deste ficheiro:
-- só abre no NPC BANCO da MAIN ou no NPC GERAL das outras safe zones. O dinheiro sujo não entra no banco.
local S = Ruin.Server

Ruin.Bank = {}
local B = Ruin.Bank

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

--- Cobra price em dinheiro limpo: primeiro o da mão e o que faltar do banco. Devolve duas funções, ou nil se os dois
--- juntos não chegarem: refund() põe tudo onde estava; done() regista nos movimentos do banco o que de lá saiu.
function B.Pay(src, identifier, price, note)
    local I = Ruin.Inv
    price = math.tointeger(price)
    if not price or price < 0 then return nil end
    local hand = math.min(I.Money(src), price)
    local rest = price - hand
    if rest > 0 and not B.Take(identifier, rest) then return nil end
    if hand > 0 and not I.TakeMoney(src, hand) then -- gastou o da mão enquanto se tirava do banco
        if rest > 0 then B.Add(identifier, rest) end
        return nil
    end
    return function()
        local back = rest
        if hand > 0 and not I.AddMoney(src, hand) then back = back + hand end -- saiu do servidor: vai para o banco
        if back > 0 and not B.Add(identifier, back) then
            print(('[pvp] ruína: não foi possível devolver $%d a %s'):format(back, identifier))
        end
    end, function()
        if rest > 0 then pcall(function() exports.ox_inventory:bankPurchase(identifier, rest, note) end) end
    end
end

-- ------------------------------------------------------------------ para o ecrã do ox_inventory (data/banks.lua)

--- Só o ox mexe no dinheiro por aqui.
local function forOx(name, fn)
    exports(name, function(...)
        if GetInvokingResource() ~= 'ox_inventory' then return nil end
        return fn(...)
    end)
end

--- src está vivo e ao pé de um NPC que abre o banco?
function B.Near(src)
    local st = S.players[src]
    return st ~= nil and not st.dead and (S.nearRole(src, 'banco', 6.0) or S.nearRole(src, 'geral', 6.0))
end

--- A conta com este ID fixo (#pid), esteja ou não no servidor: { identifier, name, pid, source? (só se estiver na Ruína) }.
function B.Account(pid)
    pid = math.tointeger(tonumber(pid))
    if not pid or pid < 1 then return nil end
    local row = MySQL.single.await('SELECT identifier, nickname, pid FROM pvp_players WHERE pid = ?', { pid })
    if not row then return nil end
    local src = PVP.SourceFromPid(pid)
    return { identifier = row.identifier, name = row.nickname or ('Jogador #%d'):format(pid), pid = pid, source = src and S.players[src] and src or nil }
end

--- Nome e ID fixo de cada identifier: { [identifier] = { name, pid } }.
function B.Names(identifiers)
    local out = {}
    if type(identifiers) ~= 'table' or #identifiers == 0 then return out end
    for _, row in ipairs(MySQL.query.await('SELECT identifier, nickname, pid FROM pvp_players WHERE identifier IN (?)', { identifiers }) or {}) do
        out[row.identifier] = { name = row.nickname or ('Jogador #%d'):format(row.pid), pid = row.pid }
    end
    return out
end

--- Põe n na conta de quem pode nunca ter entrado na Ruína: abre-lhe a conta com o saldo inicial.
function B.Receive(identifier, name, n)
    if B.Add(identifier, n) then return true end
    MySQL.update.await('INSERT IGNORE INTO pvp_ruin (identifier, `name`, version, bank) VALUES (?, ?, 3, ?)', { identifier, name, Config.Ruin.StartBank })
    return B.Add(identifier, n)
end

forOx('bankNear', B.Near)
forOx('bankGet', B.Get)
forOx('bankAdd', B.Add)
forOx('bankTake', B.Take)
forOx('bankAccount', B.Account)
forOx('bankNames', B.Names)
forOx('bankReceive', B.Receive)
forOx('bankName', function(src)
    local p = PVP.Players[src]
    if p then return p.name, p.pid end
end)
