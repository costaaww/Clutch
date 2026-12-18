-- Vestuário: equipar pinturas compradas e guardar a aparência do personagem (editor próprio na NUI).
local T = Config.Text

local WEAPON_IDS = {}
for _, w in ipairs(Weapons.List) do WEAPON_IDS[w.id] = true end

-- Campos que o editor pode mudar (+ as texturas que eles repõem). Tudo o resto da skin guardada fica igual.
local EDITABLE = {}
for _, section in ipairs(Config.Wardrobe) do
    for _, f in ipairs(section.fields) do
        EDITABLE[f.key] = true
        if f.texture then EDITABLE[f.texture] = true end
    end
end

--- Partilha com todos (state bag, só o servidor escreve) as skins equipadas: { [id da arma] = modelo da skin }.
function PVP.ShareSkins(src, equipped)
    local skins = {}
    for weaponId, itemId in pairs(equipped) do
        local item = Shop.ById[itemId]
        if item and item.model then skins[weaponId] = item.model end
    end
    Player(src).state:set('pvpSkins', skins, true)
end

-- Skins que o jogador tem (do catálogo) + as equipadas.
lib.callback.register('pvp:wardrobe:get', function(src)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    -- Todas as skins (para ver no Loadout), cada uma com `owned`; equipar continua a exigir a compra (wardrobe:equip).
    local skins = {}
    for _, item in ipairs(Shop.List) do
        local has = p.inventory[item.id] ~= nil
        local vip = not has and Vip.Covers(p, item.id) -- usável pelo VIP (etiqueta VIP na NUI)
        local copy = { owned = has or vip, vip = vip or nil }
        for k, v in pairs(item) do copy[k] = v end
        skins[#skins + 1] = copy
    end
    return { ok = true, skins = skins, equipped = p.equipped }
end)

-- data = { weapon = 'pistol50', item = 'skin:pistol50:rally' | nil (volta à arma de origem) }
lib.callback.register('pvp:wardrobe:equip', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if not Utils.Throttle(src, 'wardrobe:equip', 100) then return { ok = false, error = T.TooFast } end
    if type(data) ~= 'table' or not WEAPON_IDS[data.weapon] then return { ok = false, error = T.ItemNotFound } end

    local itemId = data.item
    if itemId ~= nil then
        local item = Shop.ById[itemId]
        if not item or item.weapon ~= data.weapon then return { ok = false, error = T.ItemNotFound } end
        if not Vip.CanUse(p, itemId) then return { ok = false, error = T.NotOwned } end -- tem-na ou o VIP cobre-a
    end

    if not DB.SetEquipped(p.identifier, data.weapon, itemId) then return { ok = false, error = T.ServerError } end
    p.equipped[data.weapon] = itemId
    PVP.ShareSkins(src, p.equipped)
    return { ok = true, message = itemId and T.Equipped or T.Unequipped, equipped = p.equipped }
end)

--- Junta à skin guardada só os campos editáveis (inteiros). O resto vem sempre da base de dados.
function PVP.MergeSkin(stored, changes)
    local skin = {}
    for k, v in pairs(type(stored) == 'table' and stored or {}) do skin[k] = v end
    for k, v in pairs(type(changes) == 'table' and changes or {}) do
        local n = type(v) == 'number' and math.tointeger(v) -- da NUI os números podem chegar como 3.0
        if EDITABLE[k] and n then skin[k] = n end
    end
    if skin.sex ~= 0 and skin.sex ~= 1 then skin.sex = 0 end
    return skin
end

-- Grava pelo export do esx_skin (verificado em esx_skin/server/main.lua: SaveSkin(playerId, skin, callback)),
-- que valida cada campo contra Config.SkinFields e aplica o seu próprio limite de gravações.
lib.callback.register('pvp:wardrobe:saveSkin', function(src, changes)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if p.status ~= PVP.Status.Available then return { ok = false, error = T.EditUnavailable } end
    if not Utils.Throttle(src, 'wardrobe:saveSkin', 2000) then return { ok = false, error = T.TooFast } end

    local skin = Clothing.Normalize(PVP.MergeSkin(p.skin, changes))
    if #Clothing.Unowned(skin, Vip.Usable(p)) > 0 then return { ok = false, error = T.ClothingNotOwned } end
    local done = promise.new()
    exports.esx_skin:SaveSkin(src, skin, function(success, reason) done:resolve({ success, reason }) end)
    local result = Citizen.Await(done)

    if not result[1] then
        print(('[pvp] Gravação da aparência falhou (%s): %s'):format(src, tostring(result[2])))
        return { ok = false, error = T.SkinSaveFailed }
    end
    PVP.ReloadSkin(src)
    return { ok = true, message = T.SkinSaved }
end)

-- Autoverificação: só campos editáveis e inteiros passam; o resto da skin guardada mantém-se.
do
    local merged = PVP.MergeSkin({ sex = 0, torso_1 = 4, bodyb_1 = 2 }, { torso_1 = 15, bodyb_1 = 9, hair_1 = 1.5, sex = 1, evil = 1, pants_1 = 3.0 })
    assert(math.type(merged.pants_1) == 'integer' and merged.torso_1 == 15 and merged.bodyb_1 == 2 and merged.hair_1 == nil and merged.sex == 1 and merged.evil == nil)
end
