-- Definições do jogador. O servidor só aceita chaves conhecidas com o tipo certo.
Settings = {}

local defaults = Config.Settings.Defaults
local validSound = {}
for _, sound in ipairs(Config.Settings.KillSounds) do validSound[sound.id] = true end
local validWeather = {}
for _, w in ipairs(Config.Settings.Weathers) do validWeather[w.id] = true end
local validHour = {}
for _, h in ipairs(Config.Settings.Hours) do validHour[h.id] = true end

--- Devolve definições completas e válidas a partir de dados quaisquer (da BD ou da NUI).
function Settings.Sanitize(input)
    local result = {}
    for key, value in pairs(defaults) do
        local given = type(input) == 'table' and input[key]
        if type(given) == type(value) then result[key] = given else result[key] = value end -- sem `and/or`: false é um valor válido
    end
    if not validSound[result.killSoundId] then result.killSoundId = defaults.killSoundId end
    if not Lang.Supported[result.language] then result.language = defaults.language end
    if not validWeather[result.weather] then result.weather = defaults.weather end
    if not validHour[result.hour] then result.hour = defaults.hour end
    return result
end

lib.callback.register('pvp:settings:save', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = Config.Text.NotLoaded } end
    if not Utils.Throttle(src, 'settings', 500) then return { ok = false, error = Config.Text.TooFast } end

    p.settings = Settings.Sanitize(data)
    DB.SaveSettings(p.identifier, p.settings)
    return { ok = true, settings = p.settings }
end)

do
    local s = Settings.Sanitize({ hitmarker = false, killSoundId = 'nope', extra = 1, killSound = 'yes', language = 'xx', weather = 'NUKE' })
    assert(s.weather == defaults.weather and Settings.Sanitize({ weather = 'RAIN' }).weather == 'RAIN')
    assert(Settings.Sanitize({ hour = 22 }).hour == 22 and Settings.Sanitize({ hour = 13 }).hour == defaults.hour and Settings.Sanitize({ hour = '22' }).hour == defaults.hour)
    assert(Settings.Sanitize({ friendRequests = false }).friendRequests == false and Settings.Sanitize({}).friendRequests == true)
    assert(s.hitmarker == false and s.killSoundId == defaults.killSoundId and s.killSound == defaults.killSound and s.extra == nil and s.language == defaults.language)
end
