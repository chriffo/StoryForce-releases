-- Hello World: the client half.
-- A window with one button. Pressing it tells this plugin's server half, and
-- whatever the server sends back is shown in the window.

local TITLE = "Hello World"
local BUTTONS = { { id = "wave", label = "Wave" } }

-- sf.panel shows at most 12 lines of at most 96 plain characters. A line may not
-- be empty, so a blank line is a single space.
local lines = {
    "Press Wave to say hello to everyone on this server who uses the plugin.",
    " ",
}

local function show()
    sf.panel(TITLE, lines, BUTTONS)          -- needs ui.panel
end

return {
    -- The player pressed OPEN in the plugin manager, or ran "plugin open hello_world".
    open = function()
        show()
    end,

    -- The player pressed a button. id is the button's id.
    action = function(id)
        if id == "wave" then
            local ok, why = sf.send("wave")   -- needs net.server
            if ok then
                lines[2] = "Sent. Waiting for the server..."
            elseif why == "offline" then
                lines[2] = "Not sent: not connected to Hello World on this server."
            else                              -- "rate", "full" or "budget"
                lines[2] = "Not sent: too many messages. Try again in a moment."
            end
        end
        show()
    end,

    -- The server half sent us something. Treat it as untrusted text.
    message = function(payload)
        local text = sf.clean(payload, 96)
        if text == "" then text = " " end
        lines[2] = text
        show()   -- refreshes the window if it is open; never reopens a closed one
    end,
}
