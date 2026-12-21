-- Ruína: ponte com o ox_inventory (o inventário do jogador, o contentor protegido, o stash e as malas são dele).
-- Aqui ficam as contas dos itens e do dinheiro e as regras que o ox não tem: só há inventário dentro da Ruína, o
-- contentor protegido nunca sai do inventário do dono, cada um só abre o seu stash (e ao pé da caixa) e o inventário
-- de outro jogador só se abre a revistar um corpo (server/ruin.lua decide quem pode).
-- No pvp as armas são 'weapon_pistol' (Ruin.Items); no ox são 'WEAPON_PISTOL'.
local R = Config.Ruin
local ITEMS = Ruin.Items
local OX = 'ox_inventory'
local STASH, CONTAINER = 'ruina', 'contentor'

Ruin.Inv = {}
local I = Ruin.Inv
I.Container = CONTAINER

local function oxName(name) return name:sub(1, 7) == 'weapon_' and name:upper() or name end

--- Chama um export do ox. Um erro lá dentro fica na consola e devolve nil (nunca parte a ação a meio).
local function call(name, ...)
    if GetResourceState(OX) ~= 'started' then return nil end
    local ok, a, b = pcall(function(...) return exports[OX][name](nil, ...) end, ...)
    if not ok then
        print(('[pvp] ruína: erro no inventário (%s): %s'):format(name, tostring(a)))
        return nil
    end
    return a, b
end

--- O inventário de src já está carregado no ox?
function I.Ready(src) return type(call('GetInventoryItems', src)) == 'table' end

function I.Count(src, name) return math.tointeger(tonumber(call('GetItemCount', src, oxName(name)))) or 0 end

--- Há lugar na grelha e peso livre para n?
function I.Fits(src, name, n) return call('CanCarryItem', src, oxName(name), n) and true or false end

--- Dá n (ou nada, se não couber).
function I.Add(src, name, n)
    if n < 1 or not I.Fits(src, name, n) then return false end
    return call('AddItem', src, oxName(name), n) == true
end

--- Tira n (ou nada, se não tiver tantos).
function I.Take(src, name, n)
    if n < 1 or I.Count(src, name) < n then return false end
    return call('RemoveItem', src, oxName(name), n) == true
end

function I.Money(src) return I.Count(src, 'money') end
function I.AddMoney(src, n) return I.Add(src, 'money', n) end
function I.TakeMoney(src, n) return I.Take(src, 'money', n) end

--- Itens do ox ({ [slot] = item }) → lista por nome, pela ordem da loja. O dinheiro e o contentor ficam de fora.
local function toList(items)
    local counts, out = {}, {}
    for _, item in pairs(type(items) == 'table' and items or {}) do
        local name = type(item) == 'table' and type(item.name) == 'string' and item.name:lower()
        if name and ITEMS[name] then counts[name] = (counts[name] or 0) + (tonumber(item.count) or 1) end
    end
    for name, n in pairs(counts) do
        local it = ITEMS[name]
        out[#out + 1] = { name = name, label = it.label, count = n, type = it.type, weight = it.weight, order = it.order }
    end
    table.sort(out, function(a, b) return a.order < b.order end)
    return out
end

function I.List(src) return toList(call('GetInventoryItems', src)) end

function I.ProtectedList(src)
    for _, item in pairs(call('GetInventoryItems', src) or {}) do
        if type(item) == 'table' and item.name == CONTAINER then return toList(call('GetContainerItems', src, item.slot)) end
    end
    return {}
end

function I.StashList(identifier) return toList(call('GetInventoryItems', STASH, identifier)) end

--- Primeira entrada no inventário novo: o dinheiro inicial (uma só vez por jogador, tabela pvp_ruin_start). Todos têm
--- sempre um contentor protegido. Devolve se foi a primeira vez, ou nil se correu mal.
function I.Prepare(src, identifier)
    local first = (tonumber(MySQL.update.await('INSERT IGNORE INTO pvp_ruin_start (identifier) VALUES (?)', { identifier })) or 0) == 1
    if first then
        call('SetItem', src, 'money', R.StartMoney)
        if I.Money(src) ~= R.StartMoney then
            -- Não ficou com o dinheiro: a marca sai para voltar a tentar na próxima entrada.
            MySQL.update.await('DELETE FROM pvp_ruin_start WHERE identifier = ?', { identifier })
            return nil
        end
    end
    if I.Count(src, CONTAINER) < 1 and not I.Add(src, CONTAINER, 1) then
        Ruin.Server.notify(src, 'Não tens espaço para o contentor protegido. Liberta espaço e volta a entrar.', 'error')
    end
    return first
end

--- Fecha o inventário no ecrã de src (o ox fecha-o também no servidor).
function I.Close(src) TriggerClientEvent('ox_inventory:closeInventory', src) end
function I.Disarm(src) TriggerClientEvent('ox_inventory:disarm', src, true) end

--- Abre a src o inventário de target. Falha se já estiver aberto por outro.
function I.OpenPlayer(src, target) return call('forceOpenInventory', src, 'player', target) == target end

-- ------------------------------------------------------------------ malas no chão

--- A mala desaparece ao fim de seconds (mesmo com coisas dentro).
local function expire(dropId, seconds)
    SetTimeout(seconds * 1000, function() call('RemoveInventory', dropId) end)
end

--- Deixa no chão tudo o que src tem, menos o contentor protegido. Devolve se ficou alguma coisa no chão.
function I.DropAll(src, at)
    local id = call('CreateDropFromPlayer', src, CONTAINER, at, R.Bucket)
    if not id then return false end
    expire(id, R.BagSeconds)
    return true
end

AddEventHandler('ox_inventory:dropCreated', function(dropId, src)
    if type(dropId) == 'string' and Ruin.Has(src) then expire(dropId, R.DropSeconds) end
end)

-- ------------------------------------------------------------------ regras

local function isContainer(slot) return type(slot) == 'table' and slot.name == CONTAINER end

local function ownStash(st, id) return id == ('%s:%s'):format(STASH, st.identifier) end

--- Mexer num item (dentro do inventário, entre inventários, dar a alguém ou largar no chão). false = não deixa.
local function onSwap(p)
    local S = Ruin.Server
    local src = p.source
    local st = S.players[src]
    if not st or st.dead then return false end
    local from, to = p.fromInventory, p.toInventory
    if from == to then return p.fromType ~= 'player' or from == src end -- arrumar: só no que é meu, nunca no de um corpo
    if isContainer(p.fromSlot) or isContainer(p.toSlot) then
        S.notify(src, 'O contentor protegido não sai do teu inventário.', 'error')
        return false
    end
    if (p.toType == 'container' or (p.action == 'swap' and p.fromType == 'container')) and S.inCombat(st, S.now()) then
        S.notify(src, 'Estas em combat mode.', 'error')
        return false
    end
    if p.toType == 'player' and to ~= src then
        -- Dar a outro jogador da Ruína que esteja vivo. Pôr coisas num corpo não dá.
        local ts = S.players[to]
        return p.action == 'give' and from == src and ts ~= nil and not ts.dead and ts.farm == st.farm
    end
    if p.fromType == 'player' and from ~= src then
        if p.action == 'swap' or st.robOpen ~= from or not S.robTarget(src, st, from) then return false end
    end
    for _, side in ipairs({ { p.fromType, from }, { p.toType, to } }) do
        if side[1] == 'stash' and not (ownStash(st, side[2]) and S.nearStash(src, 6.0)) then return false end
    end
    return true
end

local OPEN = { drop = true, container = true }

local function onOpen(p)
    local S = Ruin.Server
    local st = S.players[p.source]
    if not st or st.dead then return false end
    if p.inventoryType == 'stash' then return ownStash(st, p.inventoryId) and S.nearStash(p.source, 6.0) end
    if p.inventoryType == 'player' then return p.inventoryId == p.source or st.robOpen == p.inventoryId end
    return OPEN[p.inventoryType] == true
end

local function setup()
    local coords = {}
    for i, s in ipairs(R.Stashes) do coords[i] = vector3(s.x, s.y, s.z) end
    call('RegisterStash', STASH, 'Stash', R.StashSlots, R.StashMaxWeight * 1000, true, nil, coords)
    call('registerHook', 'swapItems', onSwap, {})
    call('registerHook', 'openInventory', onOpen, {})
end

CreateThread(function()
    while GetResourceState(OX) ~= 'started' do Wait(500) end
    setup()
end)
AddEventHandler('onServerResourceStart', function(name)
    if name == OX then setup() end -- reiniciaram o ox: perdeu o stash e as regras
end)

-- Autoverificação
assert(oxName('weapon_pistol') == 'WEAPON_PISTOL' and oxName('money') == 'money')
do
    local l = toList({ { name = 'WEAPON_MG', count = 1 }, { name = 'WEAPON_PISTOL', count = 1 }, { name = 'WEAPON_PISTOL', count = 1 }, { name = 'money', count = 5 } })
    assert(#l == 2 and l[1].name == 'weapon_pistol' and l[1].count == 2 and l[2].name == 'weapon_mg')
end
