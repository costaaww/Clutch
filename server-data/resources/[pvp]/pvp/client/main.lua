-- Núcleo do client (pvp_core): ponte Lua ↔ NUI e lobby. O lobby abre sozinho ao entrar e no fim de cada partida;
-- o jogador não o pode fechar (só fecha quando a partida começa).
PVP = { ready = false, uiReady = false, profile = nil, party = nil, match = nil }

function PVP.SendUI(action, data)
    SendNUIMessage({ action = action, data = data })
end

--- Texto do servidor (em português) no idioma escolhido nas definições.
function PVP.T(text)
    return Lang.T(text, PVP.settings and PVP.settings.language or Lang.Default)
end

--- Resposta de um lib.callback para a NUI: traduz o erro / a mensagem.
function PVP.Localize(res)
    res = res or { ok = false, error = Config.Text.ServerError }
    res.error, res.message = PVP.T(res.error), PVP.T(res.message)
    return res
end

--- Liga um callback da NUI a um lib.callback do servidor. O servidor valida; o client só reencaminha.
function PVP.Forward(nuiName, serverName)
    RegisterNUICallback(nuiName, function(data, cb)
        cb(PVP.Localize(lib.callback.await(serverName, false, data)))
    end)
end

function PVP.OpenLobby()
    if Lobby.open or not PVP.uiReady then return false end

    local data = lib.callback.await('pvp:getLobbyData', false)
    if not data or Lobby.open then return false end

    PVP.ready = true
    PVP.profile, PVP.party, PVP.match, PVP.settings = data.profile, data.party, data.match, data.settings
    PVP.ApplyBoostFps(PVP.Setting('boostFps'))
    PVP.ApplyRadio()
    PVP.equipped = data.equipped or {}
    PVP.SendUI('lobby:open', {
        settings = data.settings,
        weapons = Weapons.List,
        wardrobe = Config.Wardrobe,
        weathers = Config.Settings.Weathers,
        hours = Config.Settings.Hours,
        selfId = GetPlayerServerId(PlayerId()),
        profile = data.profile,
        party = data.party,
        counts = data.counts,
        match = data.match,
        modes = Config.Modes,
        ranks = Ranks.List,
        languages = Lang.List,
        reportReasons = Config.Reports.Reasons,
        lang = { en = Lang.en }, -- dicionários para a NUI traduzir labels dos configs
        admin = data.admin, -- só mostra a aba; o servidor verifica cada ação
        staff = data.staff,
        coinPackages = Config.CoinPackages,
        smartAfter = Config.Matchmaking.Alternatives and Config.Matchmaking.Alternatives.After or 45,
        keyBinds = Config.Keys.Binds, -- ações com tecla (a tecla de cada uma vem em settings.keys)
        keyOptions = Config.Keys.Options,
        navStyle = Config.Lobby.NavStyle, -- 'nova' | 'classica' (barra de topo do lobby)
    })
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(true) -- o jogo continua a receber o teclado: Alt+Enter funciona no lobby
    Lobby.Enter(data.party.members)
    return true
end

--- Chamado quando a partida começa, ao assistir uma partida ou em "Sair do lobby" (aba Admin).
function PVP.CloseLobby()
    if not Lobby.open then return end
    SetNuiFocus(false, false)
    SetNuiFocusKeepInput(false)
    PVP.SendUI('lobby:close')
    Lobby.Leave()
end

local function autoOpen()
    -- Abre ainda com o ecrã preto do spawn do ESX, para o mundo nunca chegar a aparecer antes do lobby.
    local timeout = GetGameTimer() + 15000
    while not ESX.PlayerLoaded and GetGameTimer() < timeout do Wait(0) end
    PVP.OpenLobby()
end

RegisterNetEvent('pvp:client:ready', function(open)
    PVP.ready = true
    if open then autoOpen() end
end)

RegisterNetEvent('pvp:notify', function(kind, text)
    text = PVP.T(text)
    PVP.SendUI('notify', { type = kind, text = text }) -- notificação própria (NUI), no lobby e em jogo
end)

RegisterNUICallback('ui:ready', function(_, cb)
    PVP.uiReady = true
    cb({})
    -- Restart do resource: o servidor pode ter enviado 'ready' antes deste script existir.
    for _ = 1, 5 do
        if Lobby.open or not ESX.PlayerLoaded then break end
        if PVP.OpenLobby() then break end
        Wait(1000)
    end
end)


-- A escrever num campo do lobby, o jogo deixa de receber o teclado (senão o T do chat, etc. disparavam).
RegisterNUICallback('ui:typing', function(data, cb)
    cb({})
    if Lobby.open then SetNuiFocusKeepInput(not (data and data.typing == true)) end
end)

RegisterNUICallback('lobby:focus', function(data, cb)
    cb({})
    Lobby.Focus(tonumber(data and data.id))
end)

-- Nome escolhido na primeira entrada: o servidor valida e devolve o perfil atualizado.
PVP.Forward('profile:setName', 'pvp:profile:setName')

-- Sem minimapa (nem as barras de vida/colete do GTA por baixo dele): o HUD é o da NUI.
-- Repetido porque o jogo e outros scripts podem voltar a ligá-lo (ex.: ao renascer).
-- Andar de mota sem o jogo pôr um capacete (em todos os modos). Os chapéus e capacetes da roupa ficam como estão.
CreateThread(function()
    while true do
        local ped = PlayerPedId()
        SetPedConfigFlag(ped, 35, false) -- PutOnMotorcycleHelmet
        SetPedHelmet(ped, false)
        Wait(1000)
    end
end)

CreateThread(function()
    while true do
        if not (Game and Game.MinimapOn and Game.MinimapOn()) and not Ruin.active then DisplayRadar(false) end -- tempestade: client/game.lua; Ruína: client/ruin.lua
        Wait(1000)
    end
end)
AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    SetNuiFocus(false, false)
    SetNuiFocusKeepInput(false)
    Lobby.Leave()
end)
