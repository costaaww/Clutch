if not lib then return end

local Config = require 'modules.grid.shared'
local ItemList = require 'modules.items.shared'

local cfg = Config.Grid

---@class OxGridModule
local Grid = {}

Grid.config = Config

local mathType = math.type

---@param inv table
---@param x number
---@param y number
---@return number slot
local function slotAt(inv, x, y)
    return (y - 1) * inv.gridW + x
end

---@param inv table
---@param slot number
---@return number x, number y
local function cellOf(inv, slot)
    return (slot - 1) % inv.gridW + 1, (slot - 1) // inv.gridW + 1
end

Grid.slotAt = slotAt
Grid.cellOf = cellOf

---Tamanho base de uma grelha para um tipo de inventário.
---`slots` é o número de slots pedido por quem criou o inventário (compatibilidade): nunca perdemos slots.
---@param invType string
---@param slots? number
---@param override? number[] { width, height }
---@return number width, number height
function Grid.dimensionsFor(invType, slots, override)
    local preset = cfg.inventories[invType]
    local w = override and override[1] or preset and preset.width or cfg.defaultWidth
    local h = override and override[2] or preset and preset.height or cfg.defaultHeight

    w = math.max(1, math.floor(w))
    h = math.max(1, math.floor(h))

    if not override and not cfg.fixedSize and type(slots) == 'number' and slots > w * h then
        h = math.ceil(slots / w)
    end

    return w, h
end

---Define/atualiza a grelha de um inventário.
---@param inv table
---@param w number
---@param h number
function Grid.setDimensions(inv, w, h)
    inv.gridW, inv.gridH = w, h
    inv.slots = w * h
end

---@param name string
---@return boolean
function Grid.canRotate(name)
    if not cfg.enabled or not cfg.allowRotation then return false end

    local def = ItemList[name]
    if not def or def.rotate == false then return false end

    local size = def.size
    return size and size[1] ~= size[2] or false
end

---@param name string
---@param rot? number 0 | 1
---@return number width, number height
function Grid.sizeOf(name, rot)
    local size = ItemList[name]?.size
    local w, h = size and size[1] or 1, size and size[2] or 1

    if rot == 1 then return h, w end

    return w, h
end

---Valida e normaliza uma rotação recebida (nunca confiar no cliente).
---@param name string
---@param rot any
---@return number? rot 0 | 1, nil quando o valor é inválido
function Grid.sanitizeRotation(name, rot)
    if rot == nil then return nil end

    if rot ~= 0 and rot ~= 1 then return nil end

    if rot == 1 and not Grid.canRotate(name) then return 0 end

    return rot
end

---Mapa célula -> slot âncora do item que a ocupa.
---@param inv table
---@param ignore? table<number, true> slots (âncoras) a ignorar
---@return table<number, number>
function Grid.occupancy(inv, ignore)
    local occ = {}
    local gw, gh = inv.gridW, inv.gridH

    for slot, item in pairs(inv.items) do
        if item and not (ignore and ignore[slot]) then
            local w, h = Grid.sizeOf(item.name, item.rot)
            local x0, y0 = cellOf(inv, slot)

            for dy = 0, h - 1 do
                local y = y0 + dy

                if y <= gh then
                    for dx = 0, w - 1 do
                        local x = x0 + dx

                        if x <= gw then
                            occ[slotAt(inv, x, y)] = slot
                        end
                    end
                end
            end
        end
    end

    return occ
end

---Verifica se um retângulo w*h com âncora em `slot` cabe na grelha.
---@param inv table
---@param slot any
---@param w number
---@param h number
---@param occ table<number, number>
---@return boolean ok, string? reason, number? blockedBy
function Grid.fits(inv, slot, w, h, occ)
    if mathType(slot) ~= 'integer' or slot < 1 or slot > inv.slots then
        return false, 'invalid_slot'
    end

    local x0, y0 = cellOf(inv, slot)

    if x0 + w - 1 > inv.gridW or y0 + h - 1 > inv.gridH then
        return false, 'out_of_bounds'
    end

    for dy = 0, h - 1 do
        for dx = 0, w - 1 do
            local blocker = occ[slotAt(inv, x0 + dx, y0 + dy)]

            if blocker then return false, 'collision', blocker end
        end
    end

    return true
end

---Conveniência: verifica colocação de um item por nome.
---@param inv table
---@param slot any
---@param name string
---@param rot? number
---@param ignore? table<number, true>
---@param occ? table<number, number>
---@return boolean ok, string? reason
function Grid.canPlace(inv, slot, name, rot, ignore, occ)
    local w, h = Grid.sizeOf(name, rot)
    return Grid.fits(inv, slot, w, h, occ or Grid.occupancy(inv, ignore))
end

---Marca as células de um item numa tabela de ocupação (usado em colocações sucessivas).
---@param inv table
---@param occ table<number, number>
---@param slot number
---@param name string
---@param rot? number
function Grid.reserve(inv, occ, slot, name, rot)
    local w, h = Grid.sizeOf(name, rot)
    local x0, y0 = cellOf(inv, slot)

    for dy = 0, h - 1 do
        for dx = 0, w - 1 do
            occ[slotAt(inv, x0 + dx, y0 + dy)] = slot
        end
    end
end

---Procura o primeiro espaço livre (linha a linha) para um item.
---@param inv table
---@param name string
---@param opts? { occ?: table<number, number>, ignore?: table<number, true>, rotate?: boolean, rot?: number }
---@return number? slot, number? rot
function Grid.findSpot(inv, name, opts)
    opts = opts or {}
    local occ = opts.occ or Grid.occupancy(inv, opts.ignore)
    local allowRot = opts.rotate ~= false and Grid.canRotate(name)
    local rots = opts.rot and { opts.rot } or { 0 }

    if allowRot and not opts.rot then rots[2] = 1 end

    for r = 1, #rots do
        local rot = rots[r]
        local w, h = Grid.sizeOf(name, rot)

        for y = 1, inv.gridH - h + 1 do
            for x = 1, inv.gridW - w + 1 do
                local slot = slotAt(inv, x, y)

                if Grid.fits(inv, slot, w, h, occ) then
                    return slot, rot
                end
            end
        end
    end
end

---Quantas cópias de um item (1 por colocação) cabem atualmente, até `max`.
---@param inv table
---@param name string
---@param max number
---@return number
function Grid.countFits(inv, name, max, ignore)
    local occ, n = Grid.occupancy(inv, ignore), 0

    while n < max do
        local slot, rot = Grid.findSpot(inv, name, { occ = occ })

        if not slot then break end

        Grid.reserve(inv, occ, slot, name, rot)
        n += 1
    end

    return n
end

---Migração/reparação: garante que todos os itens têm posição válida e sem sobreposição.
---Itens antigos (sem rotação) mantêm o slot como célula; quem colidir ou sair da grelha é realocado.
---Altera `inv.items` no próprio lugar (o mesmo table pode já ter sido enviado ao cliente).
---@param inv table
---@return boolean changed
function Grid.normalize(inv)
    local items = inv.items

    if not items or not next(items) then return false end

    local order, nonInteger = {}, {}

    for slot, item in pairs(items) do
        if item and item.name then
            if mathType(slot) == 'integer' then
                order[#order + 1] = slot
            else
                -- chave inválida (ex.: vinda de dados corrompidos): realocar em vez de perder o item
                item.slot = nil
                nonInteger[#nonInteger + 1] = item
            end
        end
    end

    table.sort(order)

    local occ, keep, changed, pending = {}, {}, false, {}

    for i = 1, #nonInteger do
        pending[#pending + 1] = nonInteger[i]
        changed = true
    end

    for i = 1, #order do
        local slot = order[i]
        local item = items[slot]
        local rot = Grid.sanitizeRotation(item.name, item.rot) or 0

        if rot ~= (item.rot or 0) then changed = true end

        item.rot = rot == 1 and 1 or nil

        local w, h = Grid.sizeOf(item.name, rot)

        if item.slot == slot and Grid.fits(inv, slot, w, h, occ) then
            Grid.reserve(inv, occ, slot, item.name, rot)
            keep[slot] = item
        else
            pending[#pending + 1] = item
        end
    end

    for i = 1, #pending do
        local item = pending[i]
        local slot, rot = Grid.findSpot(inv, item.name, { occ = occ })

        -- Nunca perder itens: se não couber, a grelha cresce (configurável).
        while not slot and cfg.expandOnOverflow do
            Grid.setDimensions(inv, inv.gridW, inv.gridH + 1)
            slot, rot = Grid.findSpot(inv, item.name, { occ = occ })

            if not slot and inv.gridH > 200 then break end
        end

        if slot then
            item.slot = slot
            item.rot = rot == 1 and 1 or nil
            Grid.reserve(inv, occ, slot, item.name, rot)
            keep[slot] = item
            changed = true
        else
            shared.info(('^3grid: não foi possível posicionar %sx %s em %s^0'):format(item.count or 1, item.name, inv.id))
        end
    end

    -- Stacks acima do limite por slot (guardados antes de haver limite): o que passa vai para slots livres. Sem espaço,
    -- fica onde está.
    local over = {}

    for slot, item in pairs(keep) do
        local limit = ItemList[item.name]?.limit

        if limit and (item.count or 1) > limit then over[#over + 1] = slot end
    end

    for i = 1, #over do
        local item = keep[over[i]]
        local limit = ItemList[item.name].limit

        while item.count > limit do
            local slot, rot = Grid.findSpot(inv, item.name, { occ = occ })

            if not slot then break end

            local part = table.clone(item)
            part.metadata = item.metadata and table.clone(item.metadata)
            part.count = math.min(limit, item.count - limit)
            part.slot = slot
            part.rot = rot == 1 and 1 or nil

            if item.weight then
                part.weight = item.weight * part.count / item.count
                item.weight -= part.weight
            end

            item.count -= part.count
            Grid.reserve(inv, occ, slot, item.name, rot)
            keep[slot] = part
            changed = true
        end
    end

    if changed then
        for slot in pairs(items) do items[slot] = nil end
        for slot, item in pairs(keep) do items[slot] = item end

        if inv.changed ~= nil then inv.changed = true end
    end

    return changed
end

---Cresce a grelha (em altura) para acomodar `slots` slots; nunca encolhe, para não perder itens.
---@param inv table
---@param slots number
---@return boolean grew
function Grid.growTo(inv, slots)
    if cfg.fixedSize or type(slots) ~= 'number' or slots <= inv.slots then return false end

    Grid.setDimensions(inv, inv.gridW, math.ceil(slots / inv.gridW))

    return true
end

---Inicializa a grelha de um inventário acabado de criar.
---@param inv table
---@param slots? number
---@param override? number[]
function Grid.init(inv, slots, override)
    local w, h = Grid.dimensionsFor(inv.type, slots, override)
    Grid.setDimensions(inv, w, h)
end

---Calcula uma organização eficiente (maiores primeiro) sem alterar o inventário.
---Complexidade: O(n · células) por item, adequada a grelhas grandes.
---@param inv table
---@param allowRotation boolean
---@return table<number, { slot: number, rot: number }>? layout mapa slot antigo -> nova posição, nil se não couber tudo
function Grid.computeSort(inv, allowRotation)
    local list = {}

    for slot, item in pairs(inv.items) do
        if item then
            local w, h = Grid.sizeOf(item.name, 0)
            list[#list + 1] = { slot = slot, name = item.name, area = w * h, long = math.max(w, h) }
        end
    end

    table.sort(list, function(a, b)
        if a.area ~= b.area then return a.area > b.area end
        if a.long ~= b.long then return a.long > b.long end
        if a.name ~= b.name then return a.name < b.name end
        return a.slot < b.slot
    end)

    local occ, layout = {}, {}

    for i = 1, #list do
        local entry = list[i]
        local slot, rot = Grid.findSpot(inv, entry.name, { occ = occ, rotate = allowRotation })

        if not slot then return nil end

        Grid.reserve(inv, occ, slot, entry.name, rot)
        layout[entry.slot] = { slot = slot, rot = rot }
    end

    return layout
end

---Aplica uma organização calculada por `computeSort`.
---@param inv table
---@param layout table<number, { slot: number, rot: number }>
---@return table<number, true> touched slots (antigos e novos) que precisam de sincronização
function Grid.applySort(inv, layout)
    local old, touched = {}, {}

    for slot, item in pairs(inv.items) do
        old[slot] = item
        touched[slot] = true
    end

    for slot in pairs(old) do inv.items[slot] = nil end

    for oldSlot, pos in pairs(layout) do
        local item = old[oldSlot]
        item.slot = pos.slot
        item.rot = pos.rot == 1 and 1 or nil
        inv.items[pos.slot] = item
        touched[pos.slot] = true

        if inv.weapon == oldSlot then inv._newWeapon = pos.slot end
        if inv.containerSlot == oldSlot then inv._newContainerSlot = pos.slot end
    end

    if inv._newWeapon then inv.weapon, inv._newWeapon = inv._newWeapon, nil end
    if inv._newContainerSlot then inv.containerSlot, inv._newContainerSlot = inv._newContainerSlot, nil end

    if inv.changed ~= nil then inv.changed = true end

    return touched
end

return Grid
