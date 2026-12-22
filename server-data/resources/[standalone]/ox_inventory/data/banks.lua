-- Banco no inventário: painel com depositar, levantar, transferir, movimentos e contas partilhadas.
--
-- O dinheiro NÃO está aqui nem na conta 'bank' do ESX: está no recurso `provider` (o saldo da Ruína, pvp_ruin.bank), que
-- também diz se o jogador está ao pé de um NPC que abre o banco. Exports usados: ver modules/bank/server.lua.
-- Dinheiro na mão = item `money` do inventário.

return {
    enabled = true,
    provider = 'pvp',

    currency = '$',

    -- dias de histórico mostrados e nº máximo de linhas
    historyDays = 7,
    maxHistory = 60,

    -- 0 = sem limite; limite de valor por operação
    maxAmount = 0,

    -- Transferência mínima
    minTransfer = 1,

    -- Máximo de pessoas com acesso à tua conta
    maxShared = 5,
}
