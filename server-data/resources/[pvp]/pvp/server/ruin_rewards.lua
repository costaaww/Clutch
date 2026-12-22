-- Ruína: o que se recebe por jogar — salário, prémio diário (/daily) e códigos (/resgatar). Config.Ruin.Salary e Daily.
local R = Config.Ruin
local S = Ruin.Server
local I = Ruin.Inv
local fail, players = S.fail, S.players

Ruin.Rewards = {}
local W = Ruin.Rewards

-- ------------------------------------------------------------------ salário

--- Quanto ganha quem tem estes VIP ({ [nível] = fim }): a base mais o melhor VIP ativo.
function W.Salary(vip, now)
    local best = 0
    for tier, ends in pairs(vip or {}) do
        if ends > now then best = math.max(best, R.Salary.Vip[tier] or 0) end
    end
    return R.Salary.Base + best
end

local minutes = {} -- [identifier] = minutos na Ruína desde o último salário (sair e voltar não os perde)

--- 1x por minuto.
function W.SalaryStep()
    for src, st in pairs(players) do
        local m = (minutes[st.identifier] or 0) + 1
        if m >= R.Salary.Minutes then
            m = 0
            local p = PVP.Players[src]
            local n = W.Salary(p and p.vip, os.time())
            CreateThread(function()
                if Ruin.Bank.Add(st.identifier, n) then S.notify(src, ('Recebeste o salário: $%s no banco.'):format(S.fmt(n)), 'success') end
            end)
        end
        minutes[st.identifier] = m
    end
end

CreateThread(function()
    while true do
        Wait(60000)
        W.SalaryStep()
    end
end)

-- ------------------------------------------------------------------ prémio diário

local function today() return tonumber(os.date('%Y%m%d')) end

local function hasVip(src)
    local p = PVP.Players[src]
    for _, ends in pairs(p and p.vip or {}) do if ends > os.time() then return true end end
    return false
end

local function guard(src, key, ms)
    local st = players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:' .. key, ms) then return nil, fail(Config.Text.TooFast) end
    return st
end

local function labelOf(name) return name == 'money' and 'Dinheiro' or Ruin.Items[name].label end

lib.callback.register('pvp:ruin:daily', function(src)
    local st, err = guard(src, 'daily', 800)
    if not st then return err end
    local vip = hasVip(src)
    local last = tonumber(MySQL.scalar.await('SELECT day FROM pvp_ruin_daily WHERE identifier = ?', { st.identifier })) or 0
    local days = {}
    for i, d in ipairs(vip and R.Daily.Vip or R.Daily.Normal) do days[i] = { label = labelOf(d[1]), count = d[2], money = d[1] == 'money' } end
    return { ok = true, vip = vip, day = tonumber(os.date('%d')), claimed = last >= today(), days = days }
end)

--- Um por dia do calendário. O UPDATE só passa uma vez por dia, mesmo com dois pedidos ao mesmo tempo.
lib.callback.register('pvp:ruin:daily:claim', function(src)
    local st, err = guard(src, 'daily:claim', 2000)
    if not st then return err end
    if st.dead then return fail('Agora não podes fazer isto.') end
    local day = today()
    local d = (hasVip(src) and R.Daily.Vip or R.Daily.Normal)[tonumber(os.date('%d'))]
    MySQL.update.await('INSERT IGNORE INTO pvp_ruin_daily (identifier, day) VALUES (?, 0)', { st.identifier })
    if tonumber(MySQL.update.await('UPDATE pvp_ruin_daily SET day = ? WHERE identifier = ? AND day < ?', { day, st.identifier, day })) ~= 1 then
        return fail('Já recebeste o prémio de hoje. Volta amanhã.')
    end
    local where = I.Reward(players[src] == st and src or nil, st.identifier, d[1], d[2])
    if not where then
        MySQL.update.await('UPDATE pvp_ruin_daily SET day = 0 WHERE identifier = ? AND day = ?', { st.identifier, day })
        return fail('O teu stash de recompensas está cheio.')
    end
    return { ok = true, message = (where == 'stash' and 'No stash de recompensas: %dx %s.' or 'Recebeste %dx %s.'):format(d[2], labelOf(d[1])) }
end)

-- ------------------------------------------------------------------ códigos

local LETTERS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789' -- sem I, O, 0 e 1, que se confundem

--- Código novo, de uso único: item = 'banco', 'money' ou um item da Ruína. Devolve o código, ou nil e o erro.
function W.NewCode(item, amount, by)
    item, amount = tostring(item or ''):lower(), math.tointeger(tonumber(amount))
    if not Ruin.Items[item] and Ruin.Items['weapon_' .. item] then item = 'weapon_' .. item end
    local cash = item == 'banco' or item == 'money'
    if not cash and not Ruin.Items[item] then return nil, 'Item desconhecido.' end
    if not amount or amount < 1 or amount > (cash and 100000000 or 1000) then return nil, 'Quantidade inválida.' end
    local code = ''
    for _ = 1, 10 do local i = math.random(#LETTERS); code = code .. LETTERS:sub(i, i) end
    if not MySQL.insert.await('INSERT INTO pvp_ruin_codes (code, item, amount, created_by) VALUES (?, ?, ?, ?)', { code, item, amount, by }) then
        return nil, Config.Text.ServerError
    end
    print(('[pvp] ruína: %s criou o código %s (%dx %s)'):format(by, code, amount, item))
    return code
end

RegisterCommand('resgatar', function(src, args)
    local st = players[src]
    if not st then return end
    if not Utils.Throttle(src, 'ruin:code', 3000) then return S.notify(src, Config.Text.TooFast, 'error') end
    local code = tostring(args[1] or ''):upper()
    if code == '' then return S.notify(src, 'Uso: /resgatar <código>') end
    CreateThread(function()
        -- Primeiro marca-o como usado (só um jogador o consegue) e só depois se dá.
        local used = #code == 10 and tonumber(MySQL.update.await('UPDATE pvp_ruin_codes SET used_by = ?, used_at = NOW() WHERE code = ? AND used_by IS NULL',
            { st.identifier, code })) == 1
        if not used then return S.notify(src, 'Código inválido ou já usado.', 'error') end
        local row = MySQL.single.await('SELECT item, amount FROM pvp_ruin_codes WHERE code = ?', { code })
        local given
        if row and row.item == 'banco' then
            given = Ruin.Bank.Add(st.identifier, row.amount)
        elseif row then
            given = I.Reward(players[src] == st and src or nil, st.identifier, row.item, row.amount)
        end
        if not given then
            MySQL.update.await('UPDATE pvp_ruin_codes SET used_by = NULL, used_at = NULL WHERE code = ? AND used_by = ?', { code, st.identifier })
            return S.notify(src, 'O teu stash de recompensas está cheio.', 'error')
        end
        print(('[pvp] ruína: %s usou o código %s (%dx %s)'):format(st.name, code, row.amount, row.item))
        if row.item == 'banco' then return S.notify(src, ('Recebeste $%s no banco.'):format(S.fmt(row.amount)), 'success') end
        S.notify(src, (given == 'stash' and 'No stash de recompensas: %dx %s.' or 'Recebeste %dx %s.'):format(row.amount, labelOf(row.item)), 'success')
    end)
end, false)

--- /gencode <item ou banco> <quantidade>, na consola do servidor ou por um admin.
RegisterCommand('gencode', function(src, args)
    if src ~= 0 and not Admin.Is(src) then return end
    local p = src ~= 0 and PVP.Players[src]
    CreateThread(function()
        local code, err = W.NewCode(args[1], args[2], p and p.name or 'consola')
        local text = code and ('Código: %s'):format(code) or ('%s Uso: /gencode <item ou banco> <quantidade>'):format(err)
        if src == 0 then print(text) else S.notify(src, text, code and 'success' or 'error') end
    end)
end, false)

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_daily (
        identifier VARCHAR(64) NOT NULL PRIMARY KEY, day INT NOT NULL DEFAULT 0
    )]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_codes (
        id INT NOT NULL AUTO_INCREMENT PRIMARY KEY, code VARCHAR(16) NOT NULL, item VARCHAR(64) NOT NULL, amount INT NOT NULL,
        created_by VARCHAR(64) NOT NULL, created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        used_by VARCHAR(64) NULL, used_at TIMESTAMP NULL, UNIQUE KEY uq_ruin_codes (code)
    )]])
end)

-- Autoverificação
for _, list in pairs(R.Daily) do
    assert(#list == 31)
    for _, d in ipairs(list) do assert(d[1] == 'money' or Ruin.Items[d[1]], 'prémio diário desconhecido: ' .. d[1]) end
end
