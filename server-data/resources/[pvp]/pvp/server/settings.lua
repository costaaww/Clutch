-- Definições do jogador. O servidor só aceita chaves conhecidas com o tipo certo.
Settings = {}

local defaults = Config.Settings.Defaults
local validSound = {}
Settings.SoundItem = {} -- ['sound:<id>'] = som (item do inventário)
for _, sound in ipairs(Config.Settings.KillSounds) do validSound[sound.id] = true; Settings.SoundItem['sound:' .. sound.id] = sound end

--- O jogador tem este som de kill (grátis ou no inventário)?
function Settings.OwnsSound(inventory, id)
    local sound = Settings.SoundItem['sound:' .. tostring(id)]
    return sound ~= nil and (sound.free == true or inventory['sound:' .. id] ~= nil)
end
local validWeather = {}
for _, w in ipairs(Config.Settings.Weathers) do validWeather[w.id] = true end
local validHour = {}
for _, h in ipairs(Config.Settings.Hours) do validHour[h.id] = true end

--- Devolve definições completas e válidas a partir de dados quaisquer (da BD ou da NUI). Com inventory, o som de kill
--- tem de ser um que o jogador tem.
function Settings.Sanitize(input, inventory)
    local result = {}
    for key, value in pairs(defaults) do
        local given = type(input) == 'table' and input[key]
        if type(given) == type(value) then result[key] = given else result[key] = value end -- sem `and/or`: false é um valor válido
    end
    if not validSound[result.killSoundId] or (inventory and not Settings.OwnsSound(inventory, result.killSoundId)) then result.killSoundId = defaults.killSoundId end
    if not Lang.Supported[result.language] then result.language = defaults.language end
    if not validWeather[result.weather] then result.weather = defaults.weather end
    if not validHour[result.hour] then result.hour = defaults.hour end
    result.radioVolume = math.max(0, math.min(100, math.floor(result.radioVolume + 0.5))) -- percentagem inteira
    result.keys = Settings.Keys(result.keys)
    return result
end

--- Teclas: uma por ação, só das Config.Keys.Options e sem repetir. O que faltar (ou repetir) volta ao valor por defeito
--- ou, se esse já estiver ocupado, à primeira tecla livre.
function Settings.Keys(input)
    local keys, used = {}, {}
    input = type(input) == 'table' and input or {}
    for _, b in ipairs(Config.Keys.Binds) do
        local k = input[b.id]
        if type(k) == 'string' and Config.Keys.Options[k] and not used[k] then keys[b.id], used[k] = k, true end
    end
    for _, b in ipairs(Config.Keys.Binds) do
        if not keys[b.id] then
            local k = not used[b.default] and b.default
            if not k then
                for option in pairs(Config.Keys.Options) do if not used[option] then k = option break end end
            end
            keys[b.id], used[k] = k, true
        end
    end
    return keys
end

lib.callback.register('pvp:settings:save', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = Config.Text.NotLoaded } end
    if not Utils.Throttle(src, 'settings', 100) then return { ok = false, error = Config.Text.TooFast } end

    p.settings = Settings.Sanitize(data, p.inventory)
    DB.SaveSettings(p.identifier, p.settings)
    return { ok = true, settings = p.settings }
end)

do
    local s = Settings.Sanitize({ killSoundId = 'nope', extra = 1, killSound = 'yes', language = 'xx', weather = 'NUKE' })
    assert(s.weather == defaults.weather and Settings.Sanitize({ weather = 'RAIN' }).weather == 'RAIN')
    assert(Settings.Sanitize({ hour = 22 }).hour == 22 and Settings.Sanitize({ hour = 13 }).hour == defaults.hour and Settings.Sanitize({ hour = '22' }).hour == defaults.hour)
    assert(Settings.Sanitize({ boostFps = true }).boostFps == true and Settings.Sanitize({ boostFps = 1 }).boostFps == false)
    local k = Settings.Sanitize({ keys = { buy = 'G', primary = 'G', knife = 'W', radio = 1 } }).keys
    assert(k.buy == 'G' and k.primary == '1' and k.knife == '3' and k.radio == 'LEFTALT')
    local swap = Settings.Keys({ buy = '1' }) -- a principal perde o 1 por defeito e fica com uma tecla livre
    assert(swap.buy == '1' and swap.primary ~= '1' and Config.Keys.Options[swap.primary] and swap.primary ~= swap.pistol)
    assert(Settings.Sanitize({ radioVolume = 140 }).radioVolume == 100 and Settings.Sanitize({ radioVolume = 33.6 }).radioVolume == 34
        and Settings.Sanitize({ radioVolume = '50' }).radioVolume == defaults.radioVolume and Settings.Sanitize({ radioClicks = false }).radioClicks == false)
    assert(Settings.Sanitize({ friendRequests = false }).friendRequests == false and Settings.Sanitize({}).friendRequests == true)
    assert(Settings.Sanitize({ killSoundId = 'bell' }, {}).killSoundId == defaults.killSoundId) -- som que não tem
    assert(Settings.Sanitize({ killSoundId = 'bell' }, { ['sound:bell'] = 1 }).killSoundId == 'bell')
    for _, key in ipairs({ 'hitmarker', 'killName' }) do -- ligados por defeito, também para quem ainda não os tem gravados
        assert(Settings.Sanitize({})[key] == true and Settings.Sanitize({ [key] = false })[key] == false and Settings.Sanitize({ [key] = 0 })[key] == true)
    end
    assert(s.killSoundId == defaults.killSoundId and s.killSound == defaults.killSound and s.extra == nil and s.language == defaults.language)
end
