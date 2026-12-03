-- Used by the authoritative server and the live receiver, so the beat, the HUD meter and the
-- fob face's five-box meter all agree.
local S = {}

-- Heading is deliberately absent. Exponentiation uses Lua arithmetic in the minimal sandbox.
function S.fromSquare(square, jammed)
    if not square or square > 2048 * 2048 then return "quiet", 0 end
    if jammed then return "jam", 0 end
    return "clean", 400 + math.floor(1800 * (square ^ 0.5) / 2048 + 0.5)
end

function S.reading(row, jammed, x, y, z)
    if not row or not x then return "quiet", 0 end
    local dx, dy, dz = x - row.x, y - row.y, z - row.z
    return S.fromSquare(dx * dx + dy * dy + dz * dz, jammed)
end

-- Signal strength from the beat (400 ms at the source, 2200 ms at the 2048-unit edge): 5 at
-- or within 600 ms (about 230 units), then 900, 1200 and 1700 ms, and 1 out to the edge.
-- 0 is no reading.
S.LEVEL_LIMITS = {600, 900, 1200, 1700}

function S.level(ms)
    if not ms or ms < 400 then return 0 end
    local n = 5
    for _, limit in ipairs(S.LEVEL_LIMITS) do
        if ms > limit then n = n - 1 end
    end
    return n
end

-- The HUD meter, lit from the middle out like the face's: [--#--] [-##--] [-###-] [####-] [#####].
-- The HUD takes printable ASCII only.
local METERS = {[0] = "[-----]", "[--#--]", "[-##--]", "[-###-]", "[####-]", "[#####]"}
function S.meter(level) return METERS[level] or METERS[0] end

return S
