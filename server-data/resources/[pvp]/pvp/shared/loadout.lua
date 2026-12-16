-- Loadout: cada arma tem nível próprio (XP ganho com kills dessa arma) e acessórios que se desbloqueiam por nível.
-- Nomes dos componentes confirmados na lista do ESX (es_extended/shared/config/weapons.lua) para cada arma.
-- Um slot só leva um acessório (no GTA o silenciador e os freios de boca ocupam o mesmo encaixe: slot 'muzzle').
Loadout = {
    XpKill = 100,
    XpHeadshot = 50, -- a somar à kill
    -- XP total para chegar a cada nível: Levels[n] = XP do nível n (o 1 começa em 0).
    Levels = { 0, 300, 700, 1200, 1800, 2600, 3600, 4800, 6200, 8000 },
    Slots = {
        { id = 'sight',  label = 'Mira' },
        { id = 'muzzle', label = 'Boca do cano' },
        { id = 'barrel', label = 'Cano' },
        { id = 'mag',    label = 'Carregador' },
        { id = 'grip',   label = 'Punho' },
        { id = 'flash',  label = 'Lanterna' },
    },
    -- [id da arma] = { { id, slot, label, component, level }, ... }
    Weapons = {
        pistol = {
            { id = 'flash',  slot = 'flash',  label = 'Lanterna',            component = 'COMPONENT_AT_PI_FLSH',      level = 2 },
            { id = 'mag2',   slot = 'mag',    label = 'Carregador alargado', component = 'COMPONENT_PISTOL_CLIP_02',  level = 4 },
            { id = 'supp',   slot = 'muzzle', label = 'Silenciador',         component = 'COMPONENT_AT_PI_SUPP_02',   level = 6 },
        },
        pistol_mk2 = {
            { id = 'flash',  slot = 'flash',  label = 'Lanterna',            component = 'COMPONENT_AT_PI_FLSH_02',     level = 2 },
            { id = 'rail',   slot = 'sight',  label = 'Mira red dot',        component = 'COMPONENT_AT_PI_RAIL',        level = 3 },
            { id = 'mag2',   slot = 'mag',    label = 'Carregador alargado', component = 'COMPONENT_PISTOL_MK2_CLIP_02', level = 4 },
            { id = 'comp',   slot = 'muzzle', label = 'Compensador',         component = 'COMPONENT_AT_PI_COMP',        level = 5 },
            { id = 'supp',   slot = 'muzzle', label = 'Silenciador',         component = 'COMPONENT_AT_PI_SUPP_02',     level = 7 },
        },
        microsmg = {
            { id = 'flash',  slot = 'flash',  label = 'Lanterna',            component = 'COMPONENT_AT_PI_FLSH',       level = 2 },
            { id = 'scope',  slot = 'sight',  label = 'Mira macro',          component = 'COMPONENT_AT_SCOPE_MACRO',   level = 3 },
            { id = 'mag2',   slot = 'mag',    label = 'Carregador alargado', component = 'COMPONENT_MICROSMG_CLIP_02', level = 5 },
            { id = 'supp',   slot = 'muzzle', label = 'Silenciador',         component = 'COMPONENT_AT_AR_SUPP_02',    level = 7 },
        },
        smg = {
            { id = 'flash',  slot = 'flash',  label = 'Lanterna',             component = 'COMPONENT_AT_AR_FLSH',        level = 2 },
            { id = 'scope',  slot = 'sight',  label = 'Mira macro',           component = 'COMPONENT_AT_SCOPE_MACRO_02', level = 3 },
            { id = 'mag2',   slot = 'mag',    label = 'Carregador alargado',  component = 'COMPONENT_SMG_CLIP_02',       level = 5 },
            { id = 'supp',   slot = 'muzzle', label = 'Silenciador',          component = 'COMPONENT_AT_PI_SUPP',        level = 7 },
            { id = 'drum',   slot = 'mag',    label = 'Carregador de tambor', component = 'COMPONENT_SMG_CLIP_03',       level = 9 },
        },
        advancedrifle = {
            { id = 'flash',  slot = 'flash',  label = 'Lanterna',            component = 'COMPONENT_AT_AR_FLSH',            level = 2 },
            { id = 'scope',  slot = 'sight',  label = 'Mira pequena',        component = 'COMPONENT_AT_SCOPE_SMALL',        level = 3 },
            { id = 'mag2',   slot = 'mag',    label = 'Carregador alargado', component = 'COMPONENT_ADVANCEDRIFLE_CLIP_02', level = 6 },
            { id = 'supp',   slot = 'muzzle', label = 'Silenciador',         component = 'COMPONENT_AT_AR_SUPP',            level = 8 },
        },
        pistol50 = {
            { id = 'flash',  slot = 'flash',  label = 'Lanterna',            component = 'COMPONENT_AT_PI_FLSH',       level = 2 },
            { id = 'mag2',   slot = 'mag',    label = 'Carregador alargado', component = 'COMPONENT_PISTOL50_CLIP_02', level = 4 },
            { id = 'supp',   slot = 'muzzle', label = 'Silenciador',         component = 'COMPONENT_AT_AR_SUPP_02',    level = 6 },
        },
        combatpdw = {
            { id = 'flash',  slot = 'flash',  label = 'Lanterna',             component = 'COMPONENT_AT_AR_FLSH',        level = 2 },
            { id = 'scope',  slot = 'sight',  label = 'Mira pequena',         component = 'COMPONENT_AT_SCOPE_SMALL',    level = 3 },
            { id = 'grip',   slot = 'grip',   label = 'Punho',                component = 'COMPONENT_AT_AR_AFGRIP',      level = 5 },
            { id = 'mag2',   slot = 'mag',    label = 'Carregador alargado',  component = 'COMPONENT_COMBATPDW_CLIP_02', level = 6 },
            { id = 'drum',   slot = 'mag',    label = 'Carregador de tambor', component = 'COMPONENT_COMBATPDW_CLIP_03', level = 9 },
        },
        assaultsmg = {
            { id = 'flash',  slot = 'flash',  label = 'Lanterna',            component = 'COMPONENT_AT_AR_FLSH',         level = 2 },
            { id = 'scope',  slot = 'sight',  label = 'Mira macro',          component = 'COMPONENT_AT_SCOPE_MACRO',     level = 3 },
            { id = 'mag2',   slot = 'mag',    label = 'Carregador alargado', component = 'COMPONENT_ASSAULTSMG_CLIP_02', level = 5 },
            { id = 'supp',   slot = 'muzzle', label = 'Silenciador',         component = 'COMPONENT_AT_AR_SUPP_02',      level = 7 },
        },
        bullpuprifle = {
            { id = 'flash',  slot = 'flash',  label = 'Lanterna',            component = 'COMPONENT_AT_AR_FLSH',           level = 2 },
            { id = 'scope',  slot = 'sight',  label = 'Mira pequena',        component = 'COMPONENT_AT_SCOPE_SMALL',       level = 3 },
            { id = 'grip',   slot = 'grip',   label = 'Punho',               component = 'COMPONENT_AT_AR_AFGRIP',         level = 4 },
            { id = 'mag2',   slot = 'mag',    label = 'Carregador alargado', component = 'COMPONENT_BULLPUPRIFLE_CLIP_02', level = 6 },
            { id = 'supp',   slot = 'muzzle', label = 'Silenciador',         component = 'COMPONENT_AT_AR_SUPP',           level = 8 },
        },
        specialcarbine = {
            { id = 'flash',  slot = 'flash',  label = 'Lanterna',             component = 'COMPONENT_AT_AR_FLSH',             level = 2 },
            { id = 'scope',  slot = 'sight',  label = 'Mira média',           component = 'COMPONENT_AT_SCOPE_MEDIUM',        level = 3 },
            { id = 'grip',   slot = 'grip',   label = 'Punho',                component = 'COMPONENT_AT_AR_AFGRIP',           level = 4 },
            { id = 'mag2',   slot = 'mag',    label = 'Carregador alargado',  component = 'COMPONENT_SPECIALCARBINE_CLIP_02', level = 6 },
            { id = 'supp',   slot = 'muzzle', label = 'Silenciador',          component = 'COMPONENT_AT_AR_SUPP_02',          level = 8 },
            { id = 'drum',   slot = 'mag',    label = 'Carregador de tambor', component = 'COMPONENT_SPECIALCARBINE_CLIP_03', level = 10 },
        },
        bullpuprifle_mk2 = {
            { id = 'holo',      slot = 'sight',  label = 'Mira holográfica',         component = 'COMPONENT_AT_SIGHTS',                level = 2 },
            { id = 'flash',     slot = 'flash',  label = 'Lanterna',                 component = 'COMPONENT_AT_AR_FLSH',               level = 2 },
            { id = 'flat',      slot = 'muzzle', label = 'Freio de boca plano',      component = 'COMPONENT_AT_MUZZLE_01',             level = 3 },
            { id = 'grip',      slot = 'grip',   label = 'Punho',                    component = 'COMPONENT_AT_AR_AFGRIP_02',          level = 4 },
            { id = 'macro',     slot = 'sight',  label = 'Mira macro',               component = 'COMPONENT_AT_SCOPE_MACRO_02_MK2',    level = 5 },
            { id = 'tactical',  slot = 'muzzle', label = 'Freio de boca tático',     component = 'COMPONENT_AT_MUZZLE_02',             level = 5 },
            { id = 'mag2',      slot = 'mag',    label = 'Carregador alargado',      component = 'COMPONENT_BULLPUPRIFLE_MK2_CLIP_02', level = 6 },
            { id = 'precision', slot = 'muzzle', label = 'Freio de boca de precisão', component = 'COMPONENT_AT_MUZZLE_04',            level = 7 },
            { id = 'scope',     slot = 'sight',  label = 'Mira média',               component = 'COMPONENT_AT_SCOPE_SMALL_MK2',       level = 8 },
            { id = 'supp',      slot = 'muzzle', label = 'Silenciador',              component = 'COMPONENT_AT_AR_SUPP',               level = 9 },
            { id = 'heavy',     slot = 'barrel', label = 'Cano pesado',              component = 'COMPONENT_AT_BP_BARREL_02',          level = 10 },
        },
        specialcarbine_mk2 = {
            { id = 'holo',      slot = 'sight',  label = 'Mira holográfica',         component = 'COMPONENT_AT_SIGHTS',                  level = 2 },
            { id = 'flash',     slot = 'flash',  label = 'Lanterna',                 component = 'COMPONENT_AT_AR_FLSH',                 level = 2 },
            { id = 'flat',      slot = 'muzzle', label = 'Freio de boca plano',      component = 'COMPONENT_AT_MUZZLE_01',               level = 3 },
            { id = 'grip',      slot = 'grip',   label = 'Punho',                    component = 'COMPONENT_AT_AR_AFGRIP_02',            level = 4 },
            { id = 'macro',     slot = 'sight',  label = 'Mira macro',               component = 'COMPONENT_AT_SCOPE_MACRO_MK2',         level = 5 },
            { id = 'tactical',  slot = 'muzzle', label = 'Freio de boca tático',     component = 'COMPONENT_AT_MUZZLE_02',               level = 5 },
            { id = 'mag2',      slot = 'mag',    label = 'Carregador alargado',      component = 'COMPONENT_SPECIALCARBINE_MK2_CLIP_02', level = 6 },
            { id = 'precision', slot = 'muzzle', label = 'Freio de boca de precisão', component = 'COMPONENT_AT_MUZZLE_04',              level = 7 },
            { id = 'scope',     slot = 'sight',  label = 'Mira grande',              component = 'COMPONENT_AT_SCOPE_MEDIUM_MK2',        level = 8 },
            { id = 'supp',      slot = 'muzzle', label = 'Silenciador',              component = 'COMPONENT_AT_AR_SUPP_02',              level = 9 },
            { id = 'heavy',     slot = 'barrel', label = 'Cano pesado',              component = 'COMPONENT_AT_SC_BARREL_02',            level = 10 },
        },
    },
    ById = {}, -- [weaponId][attachmentId] = acessório
    MaxLevel = 0,
}
Loadout.MaxLevel = #Loadout.Levels

--- Nível (1..MaxLevel) para um total de XP.
function Loadout.Level(xp)
    local level = 1
    for n, need in ipairs(Loadout.Levels) do
        if xp >= need then level = n end
    end
    return level
end

local SLOT = {}
for _, s in ipairs(Loadout.Slots) do SLOT[s.id] = true end
for weaponId, list in pairs(Loadout.Weapons) do
    assert(Weapons.ById[weaponId], ('Loadout: arma desconhecida %s'):format(weaponId))
    Loadout.ById[weaponId] = {}
    for _, a in ipairs(list) do
        assert(SLOT[a.slot], ('Loadout: slot inválido em %s/%s'):format(weaponId, a.id))
        assert(a.level >= 1 and a.level <= Loadout.MaxLevel, ('Loadout: nível inválido em %s/%s'):format(weaponId, a.id))
        assert(not Loadout.ById[weaponId][a.id], ('Loadout: acessório repetido %s/%s'):format(weaponId, a.id))
        a.hash = GetHashKey(a.component)
        Loadout.ById[weaponId][a.id] = a
    end
end
for _, w in ipairs(Weapons.List) do Loadout.ById[w.id] = Loadout.ById[w.id] or {} end

assert(Loadout.Level(0) == 1 and Loadout.Level(299) == 1 and Loadout.Level(300) == 2 and Loadout.Level(99999) == Loadout.MaxLevel)
