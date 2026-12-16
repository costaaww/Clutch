-- The server decides who may use what, remembers each player's choice and shares it.
local guns, themes = {}, Themes
for _, g in ipairs(Skins) do
    guns[g.weapon] = {}
    for _, s in ipairs(g.skins) do guns[g.weapon][s.t] = true end
end

local function licence(src)
    return GetPlayerIdentifierByType(src, 'license') or GetPlayerIdentifierByType(src, 'license2')
end
local function read(kind, src)
    local id = licence(src)
    local raw = id and GetResourceKvpString(kind .. ':' .. id)
    return raw and json.decode(raw) or {}
end
local function write(kind, src, value)
    local id = licence(src)
    if id then SetResourceKvp(kind .. ':' .. id, json.encode(value)) end
end

local function canUse(src, weapon, theme, owned)
    local rarity = themes[theme].rarity
    if Config.Unlock == 'free' or Config.AlwaysFree[rarity] then return true end
    if Config.Unlock == 'ace' then return IsPlayerAceAllowed(src, 'skinforge.' .. rarity:lower()) end
    owned = owned or read('owned', src)
    return owned['all'] or owned[theme] or owned[weapon .. ':' .. theme] or false
end

local function access(src)
    local out, owned = {}, read('owned', src)
    for weapon, list in pairs(guns) do
        for theme in pairs(list) do
            if not canUse(src, weapon, theme, owned) then out[weapon .. ':' .. theme] = false end
        end
    end
    return out -- only the locked ones are listed
end

local function share(src, chosen) Player(src).state:set('skinforge', chosen, true) end

local function load(src)
    local chosen, owned, ok = read('chosen', src), read('owned', src), {}
    for weapon, theme in pairs(chosen) do
        if guns[weapon] and guns[weapon][theme] and canUse(src, weapon, theme, owned) then ok[weapon] = theme end
    end
    share(src, ok)
    TriggerClientEvent('skinforge:access', src, access(src))
end

RegisterNetEvent('skinforge:ready', function() load(source) end)
RegisterNetEvent('skinforge:access', function() TriggerClientEvent('skinforge:access', source, access(source)) end)

RegisterNetEvent('skinforge:equip', function(weapon, theme)
    local src = source
    if type(weapon) ~= 'string' or not guns[weapon] then return end
    local chosen = read('chosen', src)
    if theme == nil or theme == false then
        chosen[weapon] = nil
    elseif type(theme) == 'string' and guns[weapon][theme] and canUse(src, weapon, theme) then
        chosen[weapon] = theme
    else
        return
    end
    write('chosen', src, chosen)
    share(src, chosen)
end)

RegisterNetEvent('skinforge:equipTheme', function(theme)
    local src = source
    if type(theme) ~= 'string' or not themes[theme] then return end
    local chosen, owned = read('chosen', src), read('owned', src)
    for weapon, list in pairs(guns) do
        if list[theme] and canUse(src, weapon, theme, owned) then chosen[weapon] = theme end
    end
    write('chosen', src, chosen)
    share(src, chosen)
end)

-- what: 'all', a theme ('ember') or one skin ('WEAPON_PISTOL:gala')
local function valid(what)
    if what == 'all' or themes[what] then return true end
    local w, t = tostring(what):match('^(.-):(.+)$')
    return w and guns[w] and guns[w][t] or false
end
local function grant(src, what, on)
    src = tonumber(src)
    if not src or not GetPlayerName(src) or not valid(what) then return false end
    local owned = read('owned', src)
    owned[what] = on and true or nil
    write('owned', src, owned)
    load(src)
    return true
end
exports('GrantSkin', function(src, what) return grant(src, what, true) end)
exports('RevokeSkin', function(src, what) return grant(src, what, false) end)
exports('HasSkin', function(src, weapon, theme) return guns[weapon] and guns[weapon][theme] and canUse(src, weapon, theme) or false end)

local function admin(src) return src == 0 or IsPlayerAceAllowed(src, Config.AdminAce) end
local function say(src, text)
    if src == 0 then print(text) else TriggerClientEvent('chat:addMessage', src, { args = { 'Skins', text } }) end
end
for name, on in pairs({ giveskin = true, takeskin = false }) do
    RegisterCommand(name, function(src, args)
        if not admin(src) then return say(src, 'You do not have permission.') end
        if grant(args[1], args[2], on) then say(src, 'Done.')
        else say(src, ('Use: /%s <player id> <all | theme | WEAPON_NAME:theme>'):format(name)) end
    end, false)
end
RegisterCommand('skintune', function(src)
    if src ~= 0 and admin(src) then TriggerClientEvent('skinforge:tune', src) elseif src ~= 0 then say(src, 'You do not have permission.') end
end, false)
