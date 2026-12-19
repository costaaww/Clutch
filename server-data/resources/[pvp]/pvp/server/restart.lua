-- Restart agendado (aba Admin > Restart, só admin). Avisos a todos 30, 15, 5 e 1 minuto antes (aviso grande no meio
-- do ecrã, como o "PARTIDA CANCELADA", e a faixa do topo no lobby). Na hora: expulsa toda a gente com a mensagem
-- do restart e fecha o FXServer, que o txAdmin (tcost) ou o serviço systemd (VPS) voltam a ligar.
-- O comando de fecho vem da convar pvp_restart_command (defeito "quit").
-- O agendamento fica guardado em KVP, por isso sobrevive a um restart do resource (não do servidor).

local T = Config.Text
local KVP = 'pvp:restart'
local WARN = { 30, 15, 5, 1 }         -- minutos antes do restart
local MIN_SECONDS, MAX_SECONDS = 60, 7 * 86400
local state                           -- { at, by, warned = { ['30'] = true, ... } }

local function fail(message) return { ok = false, error = message } end

local function save()
    if state then SetResourceKvp(KVP, json.encode(state)) else DeleteResourceKvp(KVP) end
end

--- Marca como já feitos os avisos que já passaram (ao agendar a 10 min não se mostra o de 30 nem o de 15).
local function markPast()
    local left = state.at - os.time()
    for _, m in ipairs(WARN) do
        if left < m * 60 - 5 then state.warned[tostring(m)] = true end
    end
end

local function public()
    if not state then return nil end
    return { at = state.at, by = state.by, left = math.max(0, state.at - os.time()) }
end

--- Mostra a todos os jogadores. kind: 'scheduled' | 'warn' | 'cancelled'; minutes só em 'warn'.
local function announce(kind, minutes)
    TriggerClientEvent('pvp:restart:announce', -1, { kind = kind, minutes = minutes, left = state and math.max(0, state.at - os.time()) })
end

local function schedule(seconds, by)
    state = { at = os.time() + seconds, by = by, warned = {} }
    markPast()
    save()
    announce('scheduled')
    print(('[pvp] restart agendado por %s para %s (daqui a %d s)'):format(by, os.date('%Y-%m-%d %H:%M', state.at), seconds))
    PVP.Audit(by, 'restart', ('agendado para %s'):format(os.date('%Y-%m-%d %H:%M', state.at)))
end

local function cancel(by)
    if not state then return false end
    state = nil
    save()
    announce('cancelled')
    print(('[pvp] restart cancelado por %s'):format(by))
    PVP.Audit(by, 'restart', 'cancelado')
    return true
end

local restarting = false
local function doRestart()
    restarting = true
    local by = state and state.by or '?'
    state = nil
    save()
    print(('[pvp] restart agendado (%s): a expulsar %d jogadores e a fechar o servidor'):format(by, #GetPlayers()))
    for _, id in ipairs(GetPlayers()) do
        DropPlayer(id, T.RestartKick)
    end
    Wait(5000) -- dá tempo às gravações na base de dados feitas ao sair
    ExecuteCommand(GetConvar('pvp_restart_command', 'quit'))
end

CreateThread(function()
    local raw = GetResourceKvpString(KVP)
    local saved = raw and json.decode(raw)
    -- Só retoma um agendamento ainda no futuro (um que já passou quer dizer que o servidor já reiniciou).
    if type(saved) == 'table' and tonumber(saved.at) and saved.at > os.time() + 5 then
        state = { at = math.floor(saved.at), by = tostring(saved.by or '?'), warned = type(saved.warned) == 'table' and saved.warned or {} }
        print(('[pvp] restart agendado retomado: %s'):format(os.date('%Y-%m-%d %H:%M', state.at)))
    else
        DeleteResourceKvp(KVP)
    end

    while true do
        Wait(1000)
        if state and not restarting then
            local left = state.at - os.time()
            if left <= 0 then
                doRestart()
            else
                -- O aviso mais próximo que já chegou (se vários chegarem ao mesmo tempo, só o menor).
                local due
                for _, m in ipairs(WARN) do
                    if not state.warned[tostring(m)] and left <= m * 60 then
                        state.warned[tostring(m)] = true
                        due = m
                    end
                end
                if due then
                    save()
                    announce('warn', due)
                end
            end
        end
    end
end)

--- Aba Admin > Restart. data.action: 'get' | 'schedule' (data.seconds a partir de agora) | 'cancel'.
lib.callback.register('pvp:admin:restart', function(src, data)
    local p = PVP.Players[src]
    if not p or not Admin.Is(src) then return fail(T.NoPermission) end
    local action = type(data) == 'table' and data.action or 'get'
    if action ~= 'get' and not Utils.Throttle(src, 'admin:restart', 1000) then return fail(T.TooFast) end
    if restarting then return fail(T.RestartRunning) end

    if action == 'schedule' then
        local seconds = math.tointeger(math.floor(tonumber(data.seconds) or 0))
        if not seconds or seconds < MIN_SECONDS or seconds > MAX_SECONDS then return fail(T.RestartInvalid) end
        schedule(seconds, p.name)
        return { ok = true, message = T.RestartScheduled, restart = public() }
    elseif action == 'cancel' then
        if not cancel(p.name) then return fail(T.RestartNone) end
        return { ok = true, message = T.RestartCancelled, restart = nil }
    end
    return { ok = true, restart = public() }
end)

-- Consola / txAdmin live console: pvp_restart <minutos> | pvp_restart cancel | pvp_restart (estado).
RegisterCommand('pvp_restart', function(src, args)
    if src ~= 0 and not Admin.Is(src) then return end
    local function reply(text) if src == 0 then print('[pvp] ' .. text) else PVP.Notify(src, 'info', text) end end
    local by = src == 0 and 'consola' or GetPlayerName(src)
    if args[1] == 'cancel' then
        return reply(cancel(by) and T.RestartCancelled or T.RestartNone)
    end
    local minutes = tonumber(args[1])
    if minutes then
        if minutes * 60 < MIN_SECONDS or minutes * 60 > MAX_SECONDS then return reply(T.RestartInvalid) end
        schedule(math.floor(minutes * 60), by)
        return reply(T.RestartScheduled)
    end
    reply(state and ('Restart às %s (daqui a %d min).'):format(os.date('%H:%M', state.at), math.ceil((state.at - os.time()) / 60)) or T.RestartNone)
end, true)

-- Para o painel de administração (server/webadmin.lua).
Restart = {
    MinSeconds = MIN_SECONDS, MaxSeconds = MAX_SECONDS,
    State = public,
    Running = function() return restarting end,
    Schedule = schedule,
    Cancel = cancel,
}
