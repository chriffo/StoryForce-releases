-- Hello World: the server half.
-- It counts the waves on this map and tells every player using the plugin who waved.

local names = {}   -- peer handle -> { name = shown name, last = time of their last wave }
local waves = 0

-- A player's name without its colour codes (^ and the character after it), made safe to
-- show with sf.clean. The sandbox has no string patterns, so this walks the bytes.
local function plain_name(name)
    local out, i = {}, 1
    while i <= #name do
        local b = string.byte(name, i)
        if b == 94 then                  -- "^"
            i = i + 2
        else
            out[#out + 1] = string.char(b)
            i = i + 1
        end
    end
    return sf.clean(table.concat(out), 32)
end

return {
    -- A player's client half connected. peer is a handle the game issues; name is the
    -- player's name, which they chose, so it is cleaned before it is shown to anyone.
    connect = function(peer, name)
        local shown = plain_name(name)
        if shown == "" then shown = "Someone" end
        names[peer] = { name = shown, last = -10 }
    end,

    disconnect = function(peer)
        names[peer] = nil
    end,

    message = function(peer, payload)
        local who = names[peer]
        if not who or payload ~= "wave" then return end   -- ignore anything unexpected

        local now = sf.now()                               -- needs clock.monotonic
        if now - who.last < 2 then return end              -- one wave per player every 2 seconds
        who.last = now

        waves = waves + 1
        sf.send_all(who.name .. " waved. Waves on this map: " .. waves)   -- needs net.clients
    end,
}
