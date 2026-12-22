-- Ruína (client): os menus de botões, no painel do inventário (openMenu do ox_inventory).
--   Ruin.RegisterMenu({ id, title, options, menu = id do menu anterior, clear = true, onClose = fn })
--   Ruin.ShowMenu(id)
-- Opção: { title, description, onSelect, arrow = abre outro menu, menu = id, stay = o menu fica aberto, disabled, readOnly }.
-- clear: sem desfoque nem inventário ao lado, para se ver o carro (stand e tuning). onClose: fechou sem escolher.
local menus, current, seq = {}, nil, 0
local moving = false -- a passar de um menu para outro, sem fechar o painel

local function T(text) return PVP.T(text) end
local function isOpen() return LocalPlayer.state.invOpen and true or false end

function Ruin.RegisterMenu(def) menus[def.id] = def end
--- O id do menu aberto, ou nil.
function Ruin.CurrentMenu() return current end

--- Espera que o inventário acabe de fechar (demora 200 ms no ox).
local function settle()
    local timeout = GetGameTimer() + 800
    while isOpen() and GetGameTimer() < timeout do Wait(20) end
end

Ruin.PanelClosed = settle

local function closePanel() CreateThread(function() exports.ox_inventory:closeMenu() end) end

--- Fecha o menu aberto, como se fosse o jogador (ao morrer, ao sair da Ruína...).
function Ruin.HideMenu()
    local def = current and menus[current]
    if not def then return end
    seq, current, moving = seq + 1, nil, false
    closePanel()
    if def.onClose then def.onClose() end
end

--- Corre a opção escolhida. As que abrem outro menu deixam o painel aberto; se nada abrir, fecha-se.
local function choose(def, o, mine)
    if not (o.arrow or o.menu or o.stay) then
        current = nil
        if o.onSelect then o.onSelect() end
        return
    end
    moving = true
    if o.menu then Ruin.ShowMenu(o.menu) elseif o.onSelect then o.onSelect() end
    if seq ~= mine then return end
    moving, current = false, nil
    closePanel()
    if def.onClose then def.onClose() end
end

function Ruin.ShowMenu(id)
    local def = menus[id]
    if not def or not Ruin.active or Ruin.IsDead() then return end
    seq = seq + 1
    local mine, keep = seq, moving
    moving, current = false, id
    if keep and not isOpen() then -- fechou o painel enquanto se esperava pelo servidor
        current = nil
        if def.onClose then def.onClose() end
        return
    end
    CreateThread(function()
        if not keep then settle() end
        if seq ~= mine then return end
        local list = {}
        for i, o in ipairs(def.options) do
            list[i] = { label = o.title, description = o.description, disabled = o.disabled or nil, readOnly = o.readOnly or nil,
                keepOpen = (o.arrow or o.menu or o.stay) and true or nil, value = i }
        end
        if def.menu then list[#list + 1] = { label = T('Voltar'), keepOpen = true, value = 0 } end
        local picked = exports.ox_inventory:openMenu({ id = id, label = def.title, clear = def.clear, options = list })
        if seq ~= mine then return end -- já há outro menu por cima
        if picked == 0 then return choose(def, { menu = def.menu }, mine) end
        local o = picked and def.options[picked]
        if o then return choose(def, o, mine) end
        current = nil
        if def.onClose then def.onClose() end
    end)
end

--- Pergunta de sim ou não. Espera pela resposta.
function Ruin.Confirm(text)
    settle()
    if not Ruin.active or Ruin.IsDead() then return false end
    menus.ruin_confirm = { id = 'ruin_confirm' }
    seq, current, moving = seq + 1, 'ruin_confirm', false
    local mine = seq
    local picked = exports.ox_inventory:openMenu({ id = 'ruin_confirm', label = T(text), options = {
        { label = T('Sim'), value = 'yes' }, { label = T('Cancelar'), value = 'no' },
    } })
    if seq == mine then current = nil end
    return picked == 'yes' and Ruin.active and not Ruin.IsDead()
end
