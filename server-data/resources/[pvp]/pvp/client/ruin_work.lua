-- Ruína (client): sítios de trabalho no mapa (Config.Ruin.Work) — farms, lavagem, fabrico e venda de armas.
-- Mostra os blips, os NPCs, os menus e a barra; quem conta o tempo e dá os itens é o servidor (server/ruin_work.lua).
local R = Config.Ruin
local blips, peds = {}, {}
local working = nil -- { seconds } enquanto trabalha; seconds = duração da volta que vai começar, nil à espera do servidor

local function T(text) return PVP.T(text) end

--- Chamado 4x por segundo: junta os textos 3D dos sítios perto e devolve o que está ao alcance.
function Ruin.WorkNear(pos, labels)
    if working or IsPedInAnyVehicle(PlayerPedId(), true) then return nil end
    local best, bestD = nil, R.WorkRange
    for _, w in ipairs(R.Work) do
        local d = #(pos - vector3(w.x, w.y, w.z))
        if d <= 15.0 then labels[#labels + 1] = { x = w.x, y = w.y, z = w.z + (w.model and 1.2 or 0.4), text = T(w.label) } end
        if d <= bestD then best, bestD = w, d end
    end
    return best
end

local function deletePed(id)
    local ped = peds[id]
    peds[id] = nil
    if ped and DoesEntityExist(ped) then DeleteEntity(ped) end
end

--- NPCs dos sítios: só com o jogador perto (ao longe o chão ainda não carregou).
function Ruin.WorkTick(pos)
    for _, w in ipairs(R.Work) do
        if w.model then
            local d = #(pos - vector3(w.x, w.y, w.z))
            if d < 150.0 and not peds[w.id] then
                peds[w.id] = Ruin.SpawnNpc(w.model, w.x, w.y, w.z - 1.0, w.h)
            elseif d > 250.0 and peds[w.id] then
                deletePed(w.id)
            end
        end
    end
end

function Ruin.WorkStart()
    for _, w in ipairs(R.Work) do
        if w.kind == 'craft' then
            local bench = Ruin.CraftBench(w)
            bench.label = T(bench.label)
            exports.ox_inventory:RegisterCraftingBench(bench.id, bench)
        end
        if w.radius then
            local area = AddBlipForRadius(w.x, w.y, w.z, w.radius)
            SetBlipAlpha(area, 99)
            SetBlipColour(area, w.area)
            blips[#blips + 1] = area
        end
        local blip = AddBlipForCoord(w.x, w.y, w.z)
        SetBlipSprite(blip, w.blip[1])
        SetBlipColour(blip, w.blip[2])
        SetBlipScale(blip, 0.8)
        SetBlipAsShortRange(blip, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(T(w.label))
        EndTextCommandSetBlipName(blip)
        blips[#blips + 1] = blip
    end
end

local function stopWork()
    if not working then return end
    working = nil
    if lib.progressActive() then lib.cancelProgress() end
end

function Ruin.WorkStop()
    stopWork()
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    blips = {}
    for _, w in ipairs(R.Work) do deletePed(w.id) end
end

function Ruin.IsWorking() return working ~= nil or lib.progressActive() == true end

-- seconds = começou outra volta; false = acabou (o servidor já disse porquê no feed).
RegisterNetEvent('pvp:ruin:work', function(seconds)
    if not working then return end
    if seconds then working.seconds = seconds else stopWork() end
end)

local BAR = { farm = 'A trabalhar... (X para parar)', wash = 'A lavar dinheiro...', sell = 'A vender...' }

local function call(name, data)
    local res = PVP.Localize(lib.callback.await(name, false, data))
    if type(res) == 'table' and res.ok then return res end
    Ruin.Feed(type(res) == 'table' and res.error or Config.Text.ServerError, 'error')
    return nil
end

local function work(w, item, slot)
    if working or not Ruin.active or Ruin.IsDead() then return end
    local res = call('pvp:ruin:work:start', { id = w.id, item = item, slot = slot })
    if not res then return end
    local mine = { seconds = res.seconds }
    working = mine
    while working == mine and Ruin.active do
        if mine.seconds then
            local ms = mine.seconds * 1000
            mine.seconds = nil
            local done = lib.progressCircle({
                label = T(BAR[w.kind]), duration = ms, position = 'bottom', useWhileDead = false, canCancel = true,
                disable = { car = true, move = true, combat = true, sprint = true },
                anim = { dict = 'amb@prop_human_bum_bin@idle_a', clip = 'idle_a', flag = 49 },
            })
            if not done and working == mine then
                TriggerServerEvent('pvp:ruin:work:stop')
                working = nil
            end
        end
        Wait(50)
    end
end

--- E num sítio (client/ruin.lua). Corre numa thread.
function Ruin.WorkAction(w)
    if w.kind == 'farm' then
        CreateThread(function() work(w) end)
        return
    elseif w.kind == 'craft' then
        exports.ox_inventory:openInventory('crafting', { id = 'ruina_' .. w.id, index = 1 })
        return
    end
    local info = call('pvp:ruin:work:info', { id = w.id })
    if not info or not Ruin.active then return end
    local function run(item, slot) return function() CreateThread(function() work(w, item, slot) end) end end
    local options = {}
    if w.kind == 'wash' then
        options[1] = { title = T('Lavar tudo'), onSelect = run(),
            description = T('Tens $%s sujos. Recebes %d%%: $%s.'):format(Ruin.Fmt(info.dirty), info.rate, Ruin.Fmt(info.dirty * info.rate // 100)) }
    else
        for _, it in ipairs(info.weapons) do
            options[#options + 1] = { title = it.label, onSelect = run(it.item, it.slot),
                description = T('Recebes $%s sujos. Estado: %d%%.'):format(Ruin.Fmt(it.price), it.durability or 100) }
        end
        if #options == 0 then return Ruin.Feed('Não tens nenhuma arma que se possa vender aqui.', 'error') end
    end
    Ruin.RegisterMenu({ id = 'ruin_work', title = T(w.label), options = options })
    Ruin.ShowMenu('ruin_work')
end
