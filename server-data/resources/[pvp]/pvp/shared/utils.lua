Utils = {}

--- a / b com proteção contra divisão por zero, arredondado a `decimals`.
function Utils.Ratio(a, b, decimals)
    local m = 10 ^ (decimals or 2)
    return math.floor((a / math.max(b, 1)) * m + 0.5) / m
end

--- Corta `text` a `max` letras (não bytes: um "ã" a meio ficava partido em "�").
function Utils.Truncate(text, max)
    local cut = utf8.offset(text, max + 1)
    return cut and text:sub(1, cut - 1) or text
end
assert(Utils.Truncate('olá', 2) == 'ol' and Utils.Truncate('olã', 3) == 'olã' and Utils.Truncate('ããã', 2) == 'ãã')

if IsDuplicityVersion() then
    local throttles = {}

    --- Rate-limit por jogador. Devolve false se a ação foi repetida antes de `ms`.
    function Utils.Throttle(src, key, ms)
        local now = GetGameTimer()
        local list = throttles[src]
        if not list then
            list = {}
            throttles[src] = list
        end
        if list[key] and now < list[key] then return false end
        list[key] = now + ms
        return true
    end

    function Utils.ClearThrottle(src)
        throttles[src] = nil
    end
end

--- Posição segura dentro do mundo do GTA para câmaras e teleportes de quem assiste (client/admin.lua): devolve x, y, z
--- (floats) presos aos limites do mapa, ou nil se algum valor não for um número válido (nil, NaN, infinito).
local WORLD = { minX = -5000.0, maxX = 5000.0, minY = -5000.0, maxY = 9000.0, minZ = -50.0, maxZ = 1500.0 }
function Utils.SafeWorldPos(x, y, z)
    for _, v in ipairs({ x or false, y or false, z or false }) do
        if type(v) ~= 'number' or v ~= v or v == math.huge or v == -math.huge then return nil end
    end
    local function clamp(v, a, b) return math.max(a, math.min(b, v)) + 0.0 end
    return clamp(x, WORLD.minX, WORLD.maxX), clamp(y, WORLD.minY, WORLD.maxY), clamp(z, WORLD.minZ, WORLD.maxZ)
end
do
    local x, y, z = Utils.SafeWorldPos(100, -200, 30)
    assert(x == 100.0 and y == -200.0 and z == 30.0)
    x, y, z = Utils.SafeWorldPos(99999, -99999, 5000)
    assert(x == 5000.0 and y == -5000.0 and z == 1500.0)
    assert(Utils.SafeWorldPos(0 / 0, 1, 1) == nil and Utils.SafeWorldPos(1, nil, 1) == nil and Utils.SafeWorldPos(1, 1, math.huge) == nil)
    assert(Utils.SafeWorldPos(1, 1, -1000) and select(3, Utils.SafeWorldPos(1, 1, -1000)) == -50.0)
end
