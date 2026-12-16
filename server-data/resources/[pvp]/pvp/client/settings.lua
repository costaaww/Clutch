-- Definições (client): guardar e pré-visualizar o som de kill.
local sounds = {}
for _, sound in ipairs(Config.Settings.KillSounds) do sounds[sound.id] = sound end

function PVP.Setting(key)
    local s = PVP.settings or Config.Settings.Defaults
    return s[key]
end

function PVP.PlayKillSound(id)
    local sound = sounds[id]
    if sound then PlaySoundFrontend(-1, sound.name, sound.set, true) end
end

function PVP.KillSoundList()
    local list = {}
    for _, sound in ipairs(Config.Settings.KillSounds) do list[#list + 1] = { id = sound.id, label = sound.label } end
    return list
end

RegisterNUICallback('settings:save', function(data, cb)
    local res = PVP.Localize(lib.callback.await('pvp:settings:save', false, data))
    if res.ok then PVP.settings = res.settings end
    cb(res)
end)

RegisterNUICallback('settings:preview', function(data, cb)
    cb({})
    PVP.PlayKillSound(data and data.id)
end)
