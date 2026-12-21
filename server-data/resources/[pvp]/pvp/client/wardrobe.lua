-- Vestuário (client): editor de personagem com pré-visualização no PED do lobby, pinturas equipadas e
-- aplicação das pinturas nas armas da partida.
PVP.equipped = {}
PVP.Forward('wardrobe:get', 'pvp:wardrobe:get')
PVP.Forward('wardrobe:saveSkin', 'pvp:wardrobe:saveSkin')
PVP.Forward('loadout:get', 'pvp:loadout:get')
PVP.Forward('loadout:attach', 'pvp:loadout:attach')
-- Loadout do torneio (sub-aba da aba Torneio; server/tournament_loadout.lua)
PVP.Forward('tournament:loadoutGet', 'pvp:tournament:loadout:get')
PVP.Forward('tournament:loadoutAttach', 'pvp:tournament:loadout:attach')
PVP.Forward('tournament:loadoutSkin', 'pvp:tournament:loadout:skin')

RegisterNUICallback('wardrobe:equip', function(data, cb)
    local res = PVP.Localize(lib.callback.await('pvp:wardrobe:equip', false, data))
    if res.ok then PVP.equipped = res.equipped or {} end
    cb(res)
end)

local FIELDS = {}
for _, section in ipairs(Config.Wardrobe) do
    for _, f in ipairs(section.fields) do FIELDS[#FIELDS + 1] = f end
end

local function num(skin, key) return math.floor(tonumber(skin[key]) or 0) end

--- Limites reais de cada campo para o modelo atual do PED: { [key] = { min, max } }.
local function limitsFor(ped, skin)
    local limits = {}
    for _, f in ipairs(FIELDS) do
        local min, max = f.min or 0, f.max or 0
        if f.kind == 'drawable' then
            max = GetNumberOfPedDrawableVariations(ped, f.comp) - 1
        elseif f.kind == 'texture' then
            max = GetNumberOfPedTextureVariations(ped, f.comp, num(skin, f.of)) - 1
        elseif f.kind == 'prop' then
            min, max = -1, GetNumberOfPedPropDrawableVariations(ped, f.prop) - 1
        elseif f.kind == 'propTexture' then
            max = GetNumberOfPedPropTextureVariations(ped, f.prop, num(skin, f.of)) - 1
        elseif f.kind == 'hairColor' then
            max = GetNumHairColors() - 1
        elseif f.kind == 'gloves' then
            max = #Config.Clothing.Gloves[Clothing.Sex(skin.sex)].Starts
        elseif f.kind == 'overlay' then
            max = GetPedHeadOverlayNum(f.index) - 1
        end
        limits[f.key] = { min, math.max(min, max) }
    end
    return limits
end

-- Aplica a skin ao PED do lobby e devolve-a corrigida aos limites do modelo (ex.: depois de trocar de sexo).
RegisterNUICallback('wardrobe:preview', function(data, cb)
    local skin = Clothing.Normalize(type(data) == 'table' and type(data.skin) == 'table' and data.skin or {})
    -- Ajuste a ser testado por um admin (só visual: gravar passa por pvp:clothing:saveFit, validado no servidor).
    -- O teste entra como ajuste do casaco durante a pré-visualização (o Normalize do Appearance.Apply aceita assim
    -- qualquer t-shirt, não só as de Config.Clothing.Only) e o ajuste gravado volta logo a seguir.
    local test = type(data) == 'table' and type(data.fitTest) == 'table' and data.fitTest
    local fits, torso, saved = Clothing.Fit[Clothing.Sex(skin.sex)], math.tointeger(tonumber(skin.torso_1)) or 0, nil
    if test then
        saved = fits[torso]
        fits[torso] = { arms = math.tointeger(tonumber(test.arms)), tshirt = math.tointeger(tonumber(test.tshirt)) }
        skin = Clothing.Normalize(skin)
    end
    local ped = Lobby.PreviewSelf(skin)
    if not ped then
        if test then fits[torso] = saved end
        return cb({ ok = false })
    end

    local limits = limitsFor(ped, skin)
    local fixed = false
    for key, l in pairs(limits) do
        local v = num(skin, key)
        local clamped = math.min(math.max(v, l[1]), l[2])
        if skin[key] ~= nil and clamped ~= v then skin[key], fixed = clamped, true end
    end
    if fixed then
        Appearance.Apply(ped, skin)
        limits = limitsFor(ped, skin)
    end
    if test then fits[torso] = saved end
    skin.gloves = Clothing.GloveOf(Clothing.Sex(skin.sex), num(skin, 'arms')) -- só para a NUI mostrar a luva vestida
    cb({ ok = true, skin = skin, limits = limits })
end)

-- Lista de câmaras do editor para a NUI (id + nome).
local cameras = {}
for _, def in ipairs(Config.Lobby.EditCameras) do cameras[#cameras + 1] = { id = def.id, label = def.label } end

-- Abrir/fechar o editor: pose em T e câmara no próprio PED; ao fechar, o roster volta a pôr a skin guardada.
RegisterNUICallback('wardrobe:editor', function(data, cb)
    local open = type(data) == 'table' and data.open
    cb(open and { cameras = cameras } or {})
    if open then
        Lobby.EditMode(true, type(data.camera) == 'string' and data.camera or nil)
    else
        Lobby.EditMode(false)
        if PVP.party then Lobby.SetRoster(PVP.party.members) end
    end
end)

RegisterNUICallback('wardrobe:camera', function(data, cb)
    cb({})
    if type(data) == 'table' and type(data.id) == 'string' then Lobby.EditCamera(data.id) end
end)

-- A / D na NUI: dir = -1 (esquerda), 1 (direita) ou 0 (largou a tecla).
RegisterNUICallback('wardrobe:turn', function(data, cb)
    cb({})
    local dir = type(data) == 'table' and tonumber(data.dir) or 0
    Lobby.Turn(dir > 0 and 1 or dir < 0 and -1 or 0)
end)

local hashes = {}
for _, w in ipairs(Weapons.List) do hashes[w.id] = GetHashKey(w.hash) end

-- Clone da arma (Loadout e Loja): data = { weapon = 'pistol50', skin = 'w_vg_pistol50_rally'?, layout = 'side'|'center',
-- attachments = { 'scope', ... }? } ou {} para esconder.
RegisterNUICallback('wardrobe:weaponPreview', function(data, cb)
    cb({})
    local hash = type(data) == 'table' and hashes[data.weapon]
    if not hash then return Lobby.ClearWeapon() end
    local skin = Shop.SkinData[data.skin] and data.skin or nil -- só modelos do catálogo
    local components = {}
    for _, id in ipairs(type(data.attachments) == 'table' and data.attachments or {}) do
        local a = Loadout.ById[data.weapon][id] -- só acessórios desta arma
        if a then components[#components + 1] = a.hash end
    end
    local layout = (data.layout == 'center' or data.layout == 'tour') and data.layout or 'side'
    Lobby.PreviewWeapon(hash, layout, skin, components)
end)

-- Arrastar com o botão esquerdo na NUI: data = { yaw, pitch } em graus.
RegisterNUICallback('wardrobe:weaponRotate', function(data, cb)
    cb({})
    if type(data) ~= 'table' then return end
    local yaw, pitch = tonumber(data.yaw) or 0.0, tonumber(data.pitch) or 0.0
    Lobby.RotateWeapon(yaw, math.min(math.max(pitch, -60.0), 60.0)) -- sem % 360: a suavização daria a volta ao contrário
end)
