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
