-- The wardrobe: a live 3D preview of the real in-game model, with its moving parts and smoke.
local cam, view, busy, want
local access = {}

local function center()
    local lo, hi = GetModelDimensions(joaat(view.obj.skin.model))
    return (lo + hi) / 2, hi - lo
end

local function place()
    local c = center()
    SetEntityRotation(view.obj.body, 0.0, 0.0, view.yaw, 2, true)
    local w, p = GetOffsetFromEntityInWorldCoords(view.obj.body, c.x, c.y, c.z), GetEntityCoords(view.obj.body)
    local q = view.at - (w - p)
    SetEntityCoordsNoOffset(view.obj.body, q.x, q.y, q.z, false, false, false)
    local e = math.rad(view.pitch)
    local d = view.dist * view.zoom
    SetCamCoord(cam, view.at.x, view.at.y - d * math.cos(e), view.at.z + d * math.sin(e))
    PointCamAtCoord(cam, view.at.x, view.at.y, view.at.z)
end

local function loadPreview()
    if busy then return end
    busy = true
    while want and view do
        local w = want
        want = nil
        local def = SF.byWeapon[w.weapon]
        if def and def.skin[w.theme] then
            local obj = SF.build(def, w.theme, view.at)
            if not view then SF.destroy(obj) break end
            if obj then
                SF.destroy(view.obj)
                view.obj = obj
                SF.preview = { theme = w.theme }
                local _, size = center()
                -- the gun fills about half of a 16:9 screen, between the two side panels
                view.dist = math.max(size.x * 1.95, size.z * 3.6, 0.5)
                view.zoom = 1.0
                FreezeEntityPosition(obj.body, true)
                SendNUIMessage({ type = 'loaded', weapon = w.weapon, theme = w.theme })
            end
        end
    end
    busy = false
end

function SF.closeMenu()
    if not view then return end
    local v = view
    view, want, SF.preview = nil, nil, nil
    SetNuiFocus(false, false)
    SendNUIMessage({ type = 'close' })
    RenderScriptCams(false, false, 0, true, true)
    if cam then DestroyCam(cam, false) cam = nil end
    SF.destroy(v.obj)
end

local function openMenu()
    if view or IsPauseMenuActive() or IsEntityDead(PlayerPedId()) then return end
    local ped = PlayerPedId()
    local p = GetEntityCoords(ped)
    view = { at = vec3(p.x, p.y, p.z + 60.0), yaw = 0.0, pitch = 8.0, zoom = 1.0, dist = 1.2 }
    cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', view.at.x, view.at.y - 1.2, view.at.z, 0.0, 0.0, 0.0, 28.0, false, 2)
    SetCamActive(cam, true)
    RenderScriptCams(true, false, 0, true, true)
    SetNuiFocus(true, true)
    local held = {}
    for _, g in ipairs(Skins) do if HasPedGotWeapon(ped, joaat(g.weapon), false) then held[g.weapon] = true end end
    local now = SF.byHash[GetSelectedPedWeapon(ped)]
    SendNUIMessage({ type = 'open', locale = Config.Locale, guns = Skins, themes = Themes, rarity = Config.Rarity,
        equipped = LocalPlayer.state.skinforge or {}, access = access, held = held, current = now and now.weapon })
    TriggerServerEvent('skinforge:access')
    CreateThread(function()
        while view do
            Wait(0)
            if not view then break end
            DisableAllControlActions(0)
            HideHudAndRadarThisFrame()
            if IsEntityDead(PlayerPedId()) then SF.closeMenu() break end
            if view.obj then
                if view.turn then view.yaw = (view.yaw + GetFrameTime() * 18.0) % 360.0 end
                place()
                SF.animate(view.obj)
                local a = view.at
                DrawLightWithRange(a.x - 0.8, a.y - 1.2, a.z + 0.9, 255, 246, 232, 4.0, 5.0)
                DrawLightWithRange(a.x + 0.9, a.y + 0.6, a.z + 0.5, 190, 214, 255, 4.0, 3.5)
            end
        end
    end)
end

local function cb(name, fn)
    RegisterNUICallback(name, function(data, done) if view then fn(data) end done('ok') end)
end
cb('close', function() SF.closeMenu() end)
cb('show', function(d) want = { weapon = d.weapon, theme = d.theme } CreateThread(loadPreview) end)
cb('rotate', function(d)
    view.yaw = (view.yaw + (tonumber(d.x) or 0) * 0.35) % 360.0
    view.pitch = math.max(-70.0, math.min(70.0, view.pitch + (tonumber(d.y) or 0) * 0.25))
end)
cb('zoom', function(d) view.zoom = math.max(0.45, math.min(1.6, view.zoom * ((tonumber(d.d) or 0) > 0 and 1.08 or 0.93))) end)
cb('turn', function(d) view.turn = d.on == true end)
cb('equip', function(d) TriggerServerEvent('skinforge:equip', d.weapon, d.theme) end)
cb('equipAll', function(d) TriggerServerEvent('skinforge:equipTheme', d.theme) end)

RegisterNetEvent('skinforge:access', function(list)
    access = list
    if view then SendNUIMessage({ type = 'access', access = access }) end
end)
AddStateBagChangeHandler('skinforge', ('player:%s'):format(GetPlayerServerId(PlayerId())), function(_, _, value)
    if view then SendNUIMessage({ type = 'equipped', equipped = value or {} }) end
end)

if Config.Command then
    RegisterCommand(Config.Command, openMenu, false)
    if Config.Key then RegisterKeyMapping(Config.Command, 'Weapon skins', 'keyboard', Config.Key) end
end
exports('OpenWardrobe', openMenu)
CreateThread(function() Wait(1500) TriggerServerEvent('skinforge:ready') end)
