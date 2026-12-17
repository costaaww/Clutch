-- Aplica uma skin no formato do skinchanger/esx_skin a qualquer PED (não só ao PlayerPedId).
-- Na etapa do VESTUÁRIO esta camada passa a ler a aparência de pvp_appearance.
Appearance = {}

local MALE, FEMALE = `mp_m_freemode_01`, `mp_f_freemode_01`

local FACE_FEATURES = {
    'nose_1', 'nose_2', 'nose_3', 'nose_4', 'nose_5', 'nose_6', 'eyebrows_5', 'eyebrows_6',
    'cheeks_1', 'cheeks_2', 'cheeks_3', 'eye_squint', 'lip_thickness', 'jaw_1', 'jaw_2',
    'chin_1', 'chin_2', 'chin_3', 'chin_4', 'neck_thickness',
}

local OVERLAYS = { -- índice = posição - 1
    { 'blemishes_1', 'blemishes_2' }, { 'beard_1', 'beard_2' }, { 'eyebrows_1', 'eyebrows_2' },
    { 'age_1', 'age_2' }, { 'makeup_1', 'makeup_2' }, { 'blush_1', 'blush_2' },
    { 'complexion_1', 'complexion_2' }, { 'sun_1', 'sun_2' }, { 'lipstick_1', 'lipstick_2' },
    { 'moles_1', 'moles_2' }, { 'chest_1', 'chest_2' },
}

local OVERLAY_COLORS = {
    [1] = { 'beard_3', 'beard_4' }, [2] = { 'eyebrows_3', 'eyebrows_4' }, [4] = { 'makeup_3', 'makeup_4' },
    [5] = { 'blush_3' }, [8] = { 'lipstick_3', 'lipstick_4' }, [10] = { 'chest_3' },
}

local COMPONENTS = {
    { 'tshirt_1', 'tshirt_2', 8 }, { 'torso_1', 'torso_2', 11 }, { 'decals_1', 'decals_2', 10 },
    { 'arms', 'arms_2', 3 }, { 'pants_1', 'pants_2', 4 }, { 'shoes_1', 'shoes_2', 6 },
    { 'mask_1', 'mask_2', 1 }, { 'bproof_1', 'bproof_2', 9 }, { 'chain_1', 'chain_2', 7 },
    { 'bags_1', 'bags_2', 5 },
}

local PROPS = {
    { 'helmet_1', 'helmet_2', 0 }, { 'glasses_1', 'glasses_2', 1 }, { 'ears_1', 'ears_2', 2 },
    { 'watches_1', 'watches_2', 6 }, { 'bracelets_1', 'bracelets_2', 7 },
}

function Appearance.ModelFor(skin)
    return type(skin) == 'table' and tonumber(skin.sex) == 1 and FEMALE or MALE
end

function Appearance.Apply(ped, skin)
    SetPedDefaultComponentVariation(ped)
    if type(skin) ~= 'table' then return end
    -- Braços e t-shirt certos do casaco (também em skins gravadas antes do ajuste). Cópia: não mexe na tabela de quem chamou.
    local copy = {}
    for k, v in pairs(skin) do copy[k] = v end
    skin = Clothing.Normalize(copy)

    local function n(key) return math.floor(tonumber(skin[key]) or 0) end

    SetPedHeadBlendData(ped, n('mom'), n('dad'), n('grandparents'), n('mom'), n('dad'), n('grandparents'),
        n('face_md_weight') / 100 + 0.0, n('skin_md_weight') / 100 + 0.0, n('face_g_weight') / 100 + 0.0, false)

    for i, key in ipairs(FACE_FEATURES) do
        SetPedFaceFeature(ped, i - 1, n(key) / 10 + 0.0)
    end
    SetPedEyeColor(ped, n('eye_color'))

    for i, pair in ipairs(OVERLAYS) do
        SetPedHeadOverlay(ped, i - 1, n(pair[1]), n(pair[2]) / 10 + 0.0)
    end
    for index, pair in pairs(OVERLAY_COLORS) do
        SetPedHeadOverlayColor(ped, index, 1, n(pair[1]), pair[2] and n(pair[2]) or 0)
    end

    SetPedComponentVariation(ped, 2, n('hair_1'), n('hair_2'), 2)
    SetPedHairColor(ped, n('hair_color_1'), n('hair_color_2'))

    for _, c in ipairs(COMPONENTS) do
        SetPedComponentVariation(ped, c[3], n(c[1]), n(c[2]), 2)
    end

    for _, p in ipairs(PROPS) do
        local value = skin[p[1]] == nil and -1 or n(p[1])
        if value == -1 then
            ClearPedProp(ped, p[3])
        else
            SetPedPropIndex(ped, p[3], value, n(p[2]), true)
        end
    end
end
