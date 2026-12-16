-- Draws the chosen skin over the player's normal gun. Damage, ammo, recoil and
-- inventory are untouched: only the look changes.
SF = { byHash = {}, byWeapon = {}, rigs = {}, duis = {} }
local resource = GetCurrentResourceName()

for _, g in ipairs(Skins) do
    g.skin = {}
    for _, s in ipairs(g.skins) do g.skin[s.t] = s end
    SF.byHash[joaat(g.weapon)] = g
    SF.byWeapon[g.weapon] = g
end

local function loadModel(hash)
    if not IsModelInCdimage(hash) then return false end
    RequestModel(hash)
    local untilT = GetGameTimer() + 4000
    while not HasModelLoaded(hash) do
        if GetGameTimer() > untilT then return false end
        Wait(0)
    end
    return true
end

-- animated textures: one video per theme, shared by every gun in that theme ----
function SF.startGlow(theme)
    local set = SF.duis[theme]
    if set then set.seen = GetGameTimer() return end
    set = { seen = GetGameTimer(), list = {} }
    SF.duis[theme] = set
    for _, part in ipairs(Themes[theme].anim) do
        local dui = CreateDui(('nui://%s/html/fx.html?f=%s_%s'):format(resource, theme, part), 256, 256)
        local tries = 0
        while not IsDuiAvailable(dui) and tries < 100 do Wait(50) tries = tries + 1 end
        local txd = ('sf_%s_%s_%d'):format(theme, part, GetGameTimer())
        CreateRuntimeTextureFromDuiHandle(CreateRuntimeTxd(txd), 'fx', GetDuiHandle(dui))
        Wait(350) -- wait for the first video frame so the gun never flashes black
        AddReplaceTexture('vgt_' .. theme, ('vgt_%s_%s'):format(theme, part), txd, 'fx')
        set.list[#set.list + 1] = { dui = dui, tex = ('vgt_%s_%s'):format(theme, part) }
    end
    set.ready = true
end

function SF.stopGlow(theme)
    local set = SF.duis[theme]
    if not set or not set.ready then return end
    for _, d in ipairs(set.list) do
        RemoveReplaceTexture('vgt_' .. theme, d.tex)
        DestroyDui(d.dui)
    end
    SF.duis[theme] = nil
end

-- one skin in the world: the body, its moving parts and its smoke ---------------
function SF.build(gun, theme, coords)
    local s = gun.skin[theme]
    if not s or not loadModel(joaat(s.model)) then return end
    local o = { skin = s, theme = theme, spins = {}, fx = {} }
    local function spawn(model)
        local e = CreateObjectNoOffset(joaat(model), coords.x, coords.y, coords.z, false, false, false)
        SetEntityCollision(e, false, false)
        SetEntityAsMissionEntity(e, true, true)
        SetModelAsNoLongerNeeded(joaat(model))
        return e
    end
    o.body = spawn(s.model)
    if Config.MovingParts then
        for _, p in ipairs(s.sp) do
            if loadModel(joaat('w_vg_p_' .. p.p)) then
                o.spins[#o.spins + 1] = { ent = spawn('w_vg_p_' .. p.p), at = p.at, ax = p.ax, w = p.w }
            end
        end
    end
    local f = Config.Smoke and Themes[theme].fx and Config.Fx[Themes[theme].fx]
    if f then
        RequestNamedPtfxAsset(f.asset)
        local untilT = GetGameTimer() + 2000
        while not HasNamedPtfxAssetLoaded(f.asset) and GetGameTimer() < untilT do Wait(0) end
        if HasNamedPtfxAssetLoaded(f.asset) then
            for i = 1, math.min(2, #s.fx) do
                local a = s.fx[i]
                UseParticleFxAsset(f.asset)
                local h = StartParticleFxLoopedOnEntity(f.effect, o.body, a.x, a.y, a.z, 0.0, 0.0, 0.0, f.scale + 0.0, false, false, false)
                SetParticleFxLoopedColour(h, f.color[1] / 255, f.color[2] / 255, f.color[3] / 255, false)
                SetParticleFxLoopedAlpha(h, f.alpha + 0.0)
                o.fx[#o.fx + 1] = h
            end
        end
    end
    return o
end

function SF.destroy(o)
    if not o then return end
    for _, h in ipairs(o.fx) do StopParticleFxLooped(h, false) end
    for _, p in ipairs(o.spins) do if DoesEntityExist(p.ent) then DeleteEntity(p.ent) end end
    if DoesEntityExist(o.body) then DeleteEntity(o.body) end
end

function SF.animate(o)
    local t = GetGameTimer() / 1000.0
    for _, p in ipairs(o.spins) do
        local a = (t * p.w) % 360.0
        AttachEntityToEntity(p.ent, o.body, -1, p.at.x, p.at.y, p.at.z,
            p.ax == 'x' and a or 0.0, p.ax == 'y' and a or 0.0, p.ax == 'z' and a or 0.0, false, false, false, false, 2, true)
    end
    local l = Config.CastLight and Themes[o.theme].light
    if l then
        local c = GetOffsetFromEntityInWorldCoords(o.body, 0.10, 0.0, 0.09)
        DrawLightWithRange(c.x, c.y, c.z, l[1], l[2], l[3], 1.0, 1.4 + 0.5 * math.sin(t * 3.0))
    end
end

-- put a skin on a ped's gun -----------------------------------------------------
local tune = { x = 0.0, y = 0.0, z = 0.0 }

local function hide(gun, on)
    if not DoesEntityExist(gun) then return end
    if Config.HideMode == 'alpha' then
        if on then SetEntityAlpha(gun, 0, false) else ResetEntityAlpha(gun) end
    else
        SetEntityVisible(gun, not on, false)
    end
end

local function attach(r)
    -- every GTA gun has its grip at the bone Gun_GripR, so the skin lines up with it
    local bone = GetEntityBoneIndexByName(r.gun, 'Gun_GripR')
    local g = vec3(0.0, 0.0, 0.0)
    if bone ~= -1 then
        local w = GetWorldPositionOfEntityBone(r.gun, bone)
        g = GetOffsetFromEntityGivenWorldCoords(r.gun, w.x, w.y, w.z)
    end
    local a, b = Config.Offset, Config.OffsetFor[r.def.weapon] or { x = 0.0, y = 0.0, z = 0.0 }
    AttachEntityToEntity(r.obj.body, r.gun, -1,
        g.x + 0.100 + a.x + b.x + tune.x,
        g.y + (r.obj.skin.kind == 'p' and 0.016 or 0.023) + a.y + b.y + tune.y,
        g.z + 0.057 + a.z + b.z + tune.z,
        0.0, 0.0, 0.0, false, false, false, false, 2, true)
end

local function drop(ped)
    local r = SF.rigs[ped]
    if not r then return end
    SF.rigs[ped] = nil
    hide(r.gun, false)
    SF.destroy(r.obj)
end

local function skinsOf(ply)
    local id = GetPlayerServerId(ply)
    return id > 0 and Player(id).state.skinforge or nil
end

CreateThread(function()
    while true do
        local me, live, themes, count, near = GetEntityCoords(PlayerPedId()), {}, {}, 0, {}
        if SF.preview then themes[SF.preview.theme] = true count = 1 end
        for _, ply in ipairs(GetActivePlayers()) do
            local ped = GetPlayerPed(ply)
            if DoesEntityExist(ped) then
                local d = #(GetEntityCoords(ped) - me)
                if d < Config.Range then near[#near + 1] = { ply = ply, ped = ped, d = d } end
            end
        end
        table.sort(near, function(a, b) return a.d < b.d end)
        for _, n in ipairs(near) do
            local def = SF.byHash[GetSelectedPedWeapon(n.ped)]
            local mine = def and skinsOf(n.ply)
            local theme = mine and mine[def.weapon]
            local gun = theme and GetCurrentPedWeaponEntityIndex(n.ped) or 0
            if theme and def.skin[theme] and gun ~= 0 and DoesEntityExist(gun) and IsEntityVisible(n.ped) then
                live[n.ped] = true
                if not themes[theme] and count < Config.MaxAnimated then themes[theme] = true count = count + 1 end
                local r = SF.rigs[n.ped]
                if r and (r.gun ~= gun or r.theme ~= theme) then drop(n.ped) r = nil end
                if not r then
                    local obj = SF.build(def, theme, GetEntityCoords(n.ped))
                    -- loading can take a moment: make sure the same gun is still in hand
                    if obj and DoesEntityExist(gun) and GetCurrentPedWeaponEntityIndex(n.ped) == gun then
                        r = { gun = gun, def = def, theme = theme, obj = obj }
                        SF.rigs[n.ped] = r
                        attach(r)
                        hide(gun, true)
                    else
                        SF.destroy(obj)
                    end
                end
            end
        end
        for ped in pairs(SF.rigs) do if not live[ped] then drop(ped) end end
        if Config.AnimatedGlow then
            for theme in pairs(themes) do
                if #Themes[theme].anim > 0 then CreateThread(function() SF.startGlow(theme) end) end
            end
        end
        for theme, set in pairs(SF.duis) do
            if not themes[theme] and GetGameTimer() - set.seen > 8000 then SF.stopGlow(theme) end
        end
        Wait(250)
    end
end)

CreateThread(function()
    while true do
        local busy = false
        for _, r in pairs(SF.rigs) do
            if DoesEntityExist(r.gun) and DoesEntityExist(r.obj.body) then
                busy = true
                hide(r.gun, true) -- the game shows the gun again on some actions
                SF.animate(r.obj)
            end
        end
        Wait(busy and 0 or 200)
    end
end)

-- /skintune: arrow keys move the skin, Page Up / Page Down for height ------------
RegisterNetEvent('skinforge:tune', function()
    if SF.tuning then SF.tuning = false return end
    SF.tuning = true
    CreateThread(function()
        while SF.tuning do
            Wait(0)
            local r, step = SF.rigs[PlayerPedId()], 0.001
            if r then
                local x, y, z = tune.x, tune.y, tune.z
                if IsControlJustPressed(0, 172) then x = x + step end -- up arrow: forward
                if IsControlJustPressed(0, 173) then x = x - step end -- down arrow: back
                if IsControlJustPressed(0, 174) then y = y + step end -- left arrow
                if IsControlJustPressed(0, 175) then y = y - step end -- right arrow
                if IsControlJustPressed(0, 10) then z = z + step end  -- page up
                if IsControlJustPressed(0, 11) then z = z - step end  -- page down
                if x ~= tune.x or y ~= tune.y or z ~= tune.z then tune = { x = x, y = y, z = z } attach(r) end
            end
            SetTextScale(0.4, 0.4) SetTextOutline() BeginTextCommandDisplayText('STRING')
            AddTextComponentSubstringPlayerName(('%s = { x = %.3f, y = %.3f, z = %.3f }~n~Arrows / PgUp / PgDn. /skintune to stop'):format(r and r.def.weapon or 'hold a skinned gun', tune.x, tune.y, tune.z))
            EndTextCommandDisplayText(0.02, 0.45)
        end
        tune = { x = 0.0, y = 0.0, z = 0.0 }
        local r = SF.rigs[PlayerPedId()]
        if r then attach(r) end
    end)
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= resource then return end
    if SF.closeMenu then SF.closeMenu() end
    for ped in pairs(SF.rigs) do drop(ped) end
    for theme in pairs(SF.duis) do SF.stopGlow(theme) end
end)

exports('GetSkins', function() return Skins end)
