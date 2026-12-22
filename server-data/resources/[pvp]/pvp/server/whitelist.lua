-- Whitelist pelo Discord: só entra quem tem o cargo certo no servidor do Discord.
-- Até Whitelist.OpenAt só entram os Owners; a partir daí entra quem tem o cargo de verificado (ou de Owner).
-- Precisa das convars do servidor "discord:botToken" (token do bot que está no Discord) e "discord:guildId".
-- Com a convar pvp_whitelist_staffonly 1 (servidor de testes) só entram Owner e Staff (EarlyRoles).
-- Com a convar pvp_whitelist_off 1 (só no PC de desenvolvimento, em server-data/local.cfg, que não vai para o git) entra
-- quem quiser, sem cargos; os bans continuam a valer. Por defeito 0. Lê-se a cada ligação.
-- Os Owners ficam com os IDs 1 a 100; os restantes jogadores começam no 101 (ver DB.LoadPlayer).
Whitelist = {
    OwnerRole = '1582440647976288366',
    MemberRole = '1582441196695846922',
    EarlyRoles = { '1582530441448263802' }, -- entram já, antes da abertura (sem IDs de Owner)
    OpenAt = 1797624000, -- 18/12/2026 20:00 (hora de Portugal = UTC)
    OwnerIds = 100,
    Owners = {}, -- identifier (license sem prefixo) => true, preenchido à entrada
}

local API = 'https://discord.com/api/v10/guilds/%s/members/%s'

local function hasRole(roles, id)
    for _, r in ipairs(roles or {}) do if r == id then return true end end
    return false
end

--- Cargos do membro no Discord. Devolve roles (lista) ou nil e o código HTTP (404 = não está no servidor do Discord).
local function fetchRoles(discordId)
    local token, guild = GetConvar('discord:botToken', ''), GetConvar('discord:guildId', '')
    if token == '' or guild == '' then return nil, 'config' end
    local p = promise.new()
    PerformHttpRequest(API:format(guild, discordId), function(status, body)
        p:resolve({ status = status, body = body })
    end, 'GET', '', { Authorization = 'Bot ' .. token })
    local ok, r = pcall(Citizen.Await, p)
    if not ok or not r then return nil, 0 end
    if r.status ~= 200 then return nil, r.status end
    local okJson, data = pcall(json.decode, r.body or '')
    if not okJson or type(data) ~= 'table' then return nil, r.status end
    return data.roles or {}
end

--- Verifica quem se está a ligar. Devolve nil se pode entrar, ou a mensagem a mostrar.
function Whitelist.Check(src, identifier)
    local discordId = (GetPlayerIdentifierByType(src, 'discord') or ''):match('^discord:(%d+)$')
    if GetConvarInt('pvp_whitelist_off', 0) == 1 then
        -- Os cargos só se leem para um Owner novo ficar com um ID de Owner; se falhar, entra na mesma.
        local roles = discordId and fetchRoles(discordId)
        if identifier then Whitelist.Owners[identifier] = hasRole(roles or {}, Whitelist.OwnerRole) or nil end
        return nil
    end
    if not discordId then
        return 'Tens de ligar o Discord à FiveM e verificar-te no nosso Discord para entrar no Clutch PvP.'
    end
    local roles, err = fetchRoles(discordId)
    if not roles and err ~= 404 then
        print(('^1[pvp] whitelist: não consegui ler os cargos do Discord (%s)^7'):format(tostring(err)))
        return 'Não foi possível confirmar o teu Discord. Tenta de novo daqui a pouco.'
    end
    local owner = hasRole(roles, Whitelist.OwnerRole)
    if identifier then Whitelist.Owners[identifier] = owner or nil end
    if owner then return nil end
    for _, r in ipairs(Whitelist.EarlyRoles) do if hasRole(roles, r) then return nil end end
    -- Com a convar pvp_whitelist_staffonly 1 só entram Owner e Staff (por defeito 0). No servidor de testes está
    -- sempre a 1. No principal liga-se na consola para fechar por um tempo (set pvp_whitelist_staffonly 1), e com
    -- pvp_whitelist_reopen (por exemplo "17:00") a mensagem diz a hora a que volta a abrir.
    if GetConvarInt('pvp_whitelist_staffonly', 0) == 1 then
        local reopen = GetConvar('pvp_whitelist_reopen', '')
        if reopen ~= '' then
            return ('De momento só a staff pode entrar no Clutch PvP. Voltamos a abrir às %s.'):format(reopen)
        end
        return 'Este é o servidor de testes do Clutch PvP: só a staff pode entrar. Joga no servidor principal.'
    end
    if os.time() < Whitelist.OpenAt then
        return 'O Clutch PvP abre hoje às 20:00. Até lá só a equipa pode entrar.'
    end
    if hasRole(roles, Whitelist.MemberRole) then return nil end
    return 'Tens de te verificar no nosso Discord para entrar no Clutch PvP.'
end

Whitelist.FetchRoles = fetchRoles -- também usado pelo painel da staff (server/screens.lua)

function Whitelist.IsOwner(identifier)
    return Whitelist.Owners[identifier] == true
end

-- Os jogadores normais começam no ID 101 (os IDs 1 a 100 ficam para os Owners).
MySQL.ready(function()
    local nextId = MySQL.scalar.await([[SELECT AUTO_INCREMENT FROM information_schema.TABLES
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'pvp_players']])
    if nextId and tonumber(nextId) <= Whitelist.OwnerIds then
        MySQL.query.await(('ALTER TABLE `pvp_players` AUTO_INCREMENT = %d'):format(Whitelist.OwnerIds + 1))
    end
    if GetConvar('discord:botToken', '') == '' or GetConvar('discord:guildId', '') == '' then
        print('^1[pvp] whitelist: faltam as convars discord:botToken e/ou discord:guildId, ninguém consegue entrar^7')
    end
    if GetConvarInt('pvp_whitelist_off', 0) == 1 then print('^3[pvp] whitelist: desligada (pvp_whitelist_off 1), entra quem quiser^7') end
end)
