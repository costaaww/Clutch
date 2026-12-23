-- Ruína: ponte com o ox_inventory (o inventário do jogador, os stashes e as malas são dele).
-- Aqui ficam as contas dos itens e do dinheiro e as regras que o ox não tem: só há inventário dentro da Ruína, cada um só
-- abre os seus stashes (na caixa ou ao pé do NPC GERAL) e o inventário de outro jogador só se abre a revistar um corpo
-- (server/ruin.lua decide quem pode).
-- No pvp as armas são 'weapon_pistol' (Ruin.Items); no ox são 'WEAPON_PISTOL'.
local R = Config.Ruin
local ITEMS = Ruin.Items
local OX = 'ox_inventory'
local OLD_CONTAINER = 'contentor' -- o contentor protegido antigo: já não existe (ver moveContainer)

Ruin.Inv = {}
local I = Ruin.Inv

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

--- Há espaço para n?
function I.Fits(src, name, n) return call('CanCarryItem', src, oxName(name), n) and true or false end

--- Dá n (ou nada, se não couber). metadata: só para armas que já foram de alguém.
function I.Add(src, name, n, metadata)
    if n < 1 or not I.Fits(src, name, n) then return false end
    return call('AddItem', src, oxName(name), n, metadata) == true
end

--- Tira n (ou nada, se não tiver tantos).
function I.Take(src, name, n)
    if n < 1 or I.Count(src, name) < n then return false end
    return call('RemoveItem', src, oxName(name), n) == true
end

function I.Money(src) return I.Count(src, 'money') end
function I.AddMoney(src, n) return I.Add(src, 'money', n) end
function I.TakeMoney(src, n) return I.Take(src, 'money', n) end

--- Itens do ox ({ [slot] = item }) → lista por nome, pela ordem da loja. O dinheiro fica de fora.
local function toList(items)
    local counts, out = {}, {}
    for _, item in pairs(type(items) == 'table' and items or {}) do
        local name = type(item) == 'table' and type(item.name) == 'string' and item.name:lower()
        if name and ITEMS[name] then counts[name] = (counts[name] or 0) + (tonumber(item.count) or 1) end
    end
    for name, n in pairs(counts) do
        local it = ITEMS[name]
        out[#out + 1] = { name = name, label = it.label, count = n, type = it.type, order = it.order }
    end
    table.sort(out, function(a, b) return a.order < b.order end)
    return out
end

--- As armas de src, uma a uma: { slot, name (em minúsculas), durability, metadata }.
function I.Weapons(src)
    local out = {}
    for _, item in pairs(call('GetInventoryItems', src) or {}) do
        local name = type(item) == 'table' and type(item.name) == 'string' and item.name:lower()
        if name and ITEMS[name] and ITEMS[name].type == 'weapon' then
            out[#out + 1] = { slot = item.slot, name = name, durability = item.metadata and tonumber(item.metadata.durability), metadata = item.metadata }
        end
    end
    table.sort(out, function(a, b) return a.slot < b.slot end)
    return out
end

--- Tira a arma name que está no slot (e só essa). Devolve se tirou e o metadata dela (acessórios, balas, durabilidade).
function I.TakeWeapon(src, name, slot)
    for _, w in ipairs(I.Weapons(src)) do
        if w.slot == slot and w.name == name then
            return call('RemoveItem', src, oxName(name), 1, nil, slot) == true, w.metadata
        end
    end
    return false
end

function I.List(src) return toList(call('GetInventoryItems', src)) end

--- O que está nos stashes do jogador, todos juntos.
function I.StashList(identifier)
    local all = {}
    for _, s in ipairs(R.Stashes) do
        for _, item in pairs(call('GetInventoryItems', s.id, identifier) or {}) do all[#all + 1] = item end
    end
    return toList(all)
end

--- Dá n de name; o que não couber no inventário vai para o stash de recompensas (também com o jogador já fora da
--- Ruína: src = nil). Devolve 'inventory', 'stash' ou nil se não coube em lado nenhum.
function I.Reward(src, identifier, name, n)
    if src and I.Add(src, name, n) then return 'inventory' end
    local stash = { id = R.Stashes[#R.Stashes].id, owner = identifier }
    if call('AddItem', stash, oxName(name), n) == true then return 'stash' end
    return nil
end

--- Stash partilhado (sem dono): os das crews. Quem o pode abrir decide-se em onOpen e onSwap.
function I.RegisterStash(id, label) call('RegisterStash', id, label, R.StashSlots, R.StashMaxWeight * 1000) end
function I.StashAdd(id, name, n) return call('AddItem', id, oxName(name), n) == true end
--- Mala de um carro que não é de ninguém: não se grava e desaparece com ele. Devolve o id.
function I.TempStash(label, slots, kg) return call('CreateTemporaryStash', { label = label, slots = slots, maxWeight = kg * 1000, items = {} }) end
function I.CarStash(id, label, slots, kg) call('RegisterStash', id, label, slots, kg * 1000) end
function I.RemoveStash(id) call('RemoveInventory', id) end
--- Está vazio? false também quando não se consegue ver.
function I.StashEmpty(id)
    local items = call('GetInventoryItems', id)
    return type(items) == 'table' and next(items) == nil
end

--- O contentor protegido deixou de existir: o que lá estava passa para o Stash 1 e só depois sai o contentor. Se alguma
--- coisa não couber, fica tudo o que falta no contentor e tenta-se outra vez na próxima entrada.
local function moveContainer(src, identifier)
    for _, bag in pairs(call('GetInventoryItems', src) or {}) do
        if type(bag) == 'table' and bag.name == OLD_CONTAINER then
            local id = bag.metadata and bag.metadata.container
            for slot, item in pairs(call('GetContainerItems', src, bag.slot) or {}) do
                if type(item) == 'table' and (item.count or 0) > 0 then
                    local name, count, metadata = item.name, item.count, item.metadata
                    if call('RemoveItem', id, name, count, metadata, slot) ~= true then return end
                    if call('AddItem', { id = R.Stashes[1].id, owner = identifier }, name, count, metadata) ~= true then
                        call('AddItem', id, name, count, metadata)
                        return
                    end
                end
            end
            if next(call('GetContainerItems', src, bag.slot) or {}) then return end
            call('RemoveItem', src, OLD_CONTAINER, 1, nil, bag.slot)
        end
    end
end

--- Ao entrar na Ruína, com o inventário já carregado.
function I.Prepare(src, identifier)
    MySQL.update.await('INSERT IGNORE INTO pvp_ruin_start (identifier) VALUES (?)', { identifier })
    moveContainer(src, identifier)
end

--- Kit inicial (Config.Ruin.StartKit), uma só vez por conta. O UPDATE só passa uma vez, por isso nunca se repete.
function I.StartKit(src, st)
    if tonumber(MySQL.update.await('UPDATE pvp_ruin_start SET kit = 1 WHERE identifier = ? AND kit = 0', { st.identifier })) ~= 1 then return end
    local S, given, stashed = Ruin.Server, 0, false
    for _, e in ipairs(R.StartKit) do
        local each = ITEMS[e[1]].type == 'weapon' and 1 or e[2] -- as armas uma a uma: cabem as que couberem
        for _ = 1, e[2] // each do
            local where = I.Reward(S.players[src] == st and src or nil, st.identifier, e[1], each)
            if where then given = given + 1 end
            if where == 'stash' then stashed = true end
            if not where then print(('[pvp] ruína: kit inicial de %s: %dx %s não coube em lado nenhum'):format(st.name, each, e[1])) end
        end
    end
    if given == 0 then -- nada coube: tenta-se outra vez na próxima entrada
        MySQL.update('UPDATE pvp_ruin_start SET kit = 0 WHERE identifier = ?', { st.identifier })
        return S.notify(src, 'O teu kit inicial não coube no inventário nem no stash. Arranja espaço e volta a entrar.', 'error')
    end
    if S.players[src] ~= st then return end
    S.notify(src, stashed and 'Recebeste o kit inicial. O que não coube está no stash de recompensas.' or 'Recebeste o kit inicial: 5 Pistol .50 e 50 carregadores.', 'success')
end

--- Fecha o inventário no ecrã de src (o ox fecha-o também no servidor).
function I.Close(src) TriggerClientEvent('ox_inventory:closeInventory', src) end
function I.Disarm(src) TriggerClientEvent('ox_inventory:disarm', src, true) end

--- Abre a src o inventário de target. Falha se já estiver aberto por outro.
function I.OpenPlayer(src, target) return call('forceOpenInventory', src, 'player', target) == target end

--- Abre à staff src o inventário de target, para tirar e pôr itens (onOpen e onSwap). Se o jogador o tiver aberto, fecha-lho.
function I.StaffOpen(src, st, target)
    st.staffWants = target
    local ok = I.OpenPlayer(src, target)
    if not ok then
        I.Close(target)
        Wait(500)
        ok = I.OpenPlayer(src, target)
    end
    st.staffWants = nil
    return ok
end

-- ------------------------------------------------------------------ malas no chão

--- A mala desaparece ao fim de seconds (mesmo com coisas dentro).
local function expire(dropId, seconds)
    SetTimeout(seconds * 1000, function() call('RemoveInventory', dropId) end)
end

--- Deixa no chão o que src tem, menos os KeepOnQuit. Devolve se ficou alguma coisa no chão.
function I.DropAll(src, at)
    local id = call('CreateDropFromPlayer', src, R.KeepOnQuit, at, R.Bucket)
    if not id then return false end
    expire(id, R.BagSeconds)
    return true
end

AddEventHandler('ox_inventory:dropCreated', function(dropId, src)
    if type(dropId) == 'string' and Ruin.Has(src) then expire(dropId, R.DropSeconds) end
end)

-- ------------------------------------------------------------------ regras

--- id é um dos stashes deste jogador?
local function ownStash(st, id)
    if type(id) ~= 'string' then return false end
    for _, s in ipairs(R.Stashes) do if id == ('%s:%s'):format(s.id, st.identifier) then return true end end
    return Ruin.Crew.CanStash(st, id) -- os da crew, conforme o cargo
end

--- src pode abrir este stash daqui? Os dele nas caixas e no NPC GERAL; os da crew também no NPC CREW.
local function canStash(src, st, id)
    if not ownStash(st, id) then return false end
    return Ruin.Server.nearStash(src, 6.0) or (Ruin.Server.nearRole(src, 'crew', 6.0) and Ruin.Crew.CanStash(st, id))
end

--- O que mudou de sítio num stash da crew fica no registo dela.
local function logCrewStash(st, p)
    local function log(id, taken, item, n)
        if type(item) == 'table' and item.name then Ruin.Crew.Log(st, id, taken, item.name:lower(), n or item.count or 1) end
    end
    local swap = p.action == 'swap' and p.toSlot -- troca de dois itens: o outro faz o caminho contrário
    if p.fromType == 'stash' and Ruin.Crew.CanStash(st, p.fromInventory) then
        log(p.fromInventory, true, p.fromSlot, not swap and p.count or nil)
        log(p.fromInventory, false, swap)
    end
    if p.toType == 'stash' and Ruin.Crew.CanStash(st, p.toInventory) then
        log(p.toInventory, false, p.fromSlot, not swap and p.count or nil)
        log(p.toInventory, true, swap)
    end
end

--- Mexer num item (dentro do inventário, entre inventários, dar a alguém ou largar no chão). false = não deixa.
local function onSwap(p)
    local S = Ruin.Server
    local src = p.source
    local st = S.players[src]
    if not st or st.dead then return false end
    local from, to = p.fromInventory, p.toInventory
    local open = st.staffOpen
    if open and (from == open or to == open) and (from == src or from == to or to == src) and Admin.IsMod(src) then
        local ts = S.players[open]
        if ts and from ~= to and type(p.fromSlot) == 'table' then
            print(('[pvp] ruína staff %s: %s %dx %s %s %s'):format(st.name, from == open and 'tirou' or 'pôs', p.count or 1, tostring(p.fromSlot.name),
                from == open and 'do inventário de' or 'no inventário de', ts.name))
        end
        return ts ~= nil
    end
    local body = p.action ~= 'give' and st.robOpen
    if body and ((from == body and to == src) or (from == src and to == body)) then
        -- A revistar um corpo: tira-se e põe-se, enquanto ele estiver no chão e ao pé.
        local vt = S.robTarget(src, st, body)
        if not vt then return false end
        if type(p.fromSlot) == 'table' then
            print(('[pvp] ruína: %s %s %dx %s (%s de %s)'):format(st.name, from == body and 'tirou' or 'pôs', p.count or 1, tostring(p.fromSlot.name),
                p.action == 'swap' and 'troca com um item' or 'corpo', vt.name))
        end
        return true
    end
    if from == to then return p.fromType ~= 'player' or from == src end -- arrumar: só no que é meu, nunca no de um corpo
    if p.toType == 'player' and to ~= src then
        -- Dar a outro jogador da Ruína que esteja vivo (num corpo só se põe a revistá-lo).
        local ts = S.players[to]
        return p.action == 'give' and from == src and ts ~= nil and not ts.dead
    end
    if p.fromType == 'player' and from ~= src then return false end
    for _, side in ipairs({ { p.fromType, from }, { p.toType, to } }) do
        if side[1] == 'stash' or side[1] == 'temp' then
            local car = Ruin.Vehicles.TrunkOf(side[2])
            if car then
                if not Ruin.Vehicles.CanTrunk(src, st, car) then return false end
            elseif not canStash(src, st, side[2]) then
                return false
            end
        end
    end
    logCrewStash(st, p)
    return true
end

local OPEN = { drop = true, container = true }

local function onOpen(p)
    local S = Ruin.Server
    local st = S.players[p.source]
    if not st or st.dead then return false end
    local car = Ruin.Vehicles.TrunkOf(p.inventoryId)
    if car then
        if not Ruin.Vehicles.CanTrunk(p.source, st, car) then return false end
        st.trunkOpen = car
        return true
    end
    if p.inventoryType == 'stash' then return canStash(p.source, st, p.inventoryId) end
    if p.inventoryType == 'player' then
        if st.staffWants == p.inventoryId and Admin.IsMod(p.source) then
            st.staffOpen = p.inventoryId
            return true
        end
        return p.inventoryId == p.source or st.robOpen == p.inventoryId
    end
    return OPEN[p.inventoryType] == true
end

AddEventHandler('ox_inventory:closedInventory', function(src)
    local st = Ruin.Server.players[src]
    if st then st.trunkOpen, st.staffOpen = nil, nil end
end)

local function setup()
    for _, s in ipairs(R.Stashes) do call('RegisterStash', s.id, s.label, R.StashSlots, R.StashMaxWeight * 1000, true) end
    Ruin.Crew.RegisterAll()
    call('registerHook', 'swapItems', onSwap, {})
    call('registerHook', 'openInventory', onOpen, {})
    call('registerHook', 'craftItem', Ruin.CanCraft, {})
    local ok, err = pcall(Ruin.RegisterShops)
    if not ok then print(('[pvp] ruína: erro ao registar as lojas: %s'):format(tostring(err))) end
    ok, err = pcall(Ruin.RegisterBenches)
    if not ok then print(('[pvp] ruína: erro ao registar as bancadas: %s'):format(tostring(err))) end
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
