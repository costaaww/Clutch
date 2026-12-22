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

--- ID do jogador (#pid) → source, só de quem está na Ruína.
function B.Player(pid)
    pid = math.tointeger(tonumber(pid))
    local src = pid and PVP.SourceFromPid(pid)
    return src and S.players[src] and src or nil
end

forOx('bankNear', B.Near)
forOx('bankGet', B.Get)
forOx('bankAdd', B.Add)
forOx('bankTake', B.Take)
forOx('bankPlayer', B.Player)
forOx('bankName', function(src)
    local p = PVP.Players[src]
    if p then return p.name, p.pid end
end)
