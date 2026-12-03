-- SCN1 builder. The host supplies the panel chrome, title, status line and provenance; this
-- module writes everything inside it, in tenths of the 640 x 480 virtual screen. Every text
-- that reaches it is static or already validated, so each document is valid by construction.
local U = {}
local doc, enabled = {}, {}
local listRows, listRev, listSig = {}, {}, {}

function U.begin(w, h, sub)
    doc = {"SCN1", "panel|" .. w .. "|" .. h .. "|c", "title|TRACKER", "sub|" .. sub}
    enabled = {}
    U.w, U.h = w, h
end

function U.add(s) doc[#doc + 1] = s end
function U.allowed(id) return enabled[id] == true end
function U.clear() enabled = {} end

function U.txt(x, y, w, s, tone, scale, align)
    U.add("txt||" .. x .. "|" .. y .. "|" .. w .. "|" .. (align or "l") .. "|2|" .. (scale or 56) .. "|" .. (tone or "field") .. "|" .. s)
end

-- A word-wrapped paragraph (the host wraps; rows that do not fit end in "...").
function U.para(x, y, w, h, s, tone, scale)
    U.add("para||" .. x .. "|" .. y .. "|" .. w .. "|" .. h .. "|l|2|" .. (scale or 48) .. "|" .. (tone or "field") .. "|" .. s)
end

function U.line(x, y, w, h)
    U.add("line|" .. x .. "|" .. y .. "|" .. w .. "|" .. (h or 210))
end

function U.label(s, tone, scale)
    U.add("seg|t|2|" .. (scale or 48) .. "|" .. (tone or "muted") .. "|" .. s)
    U.add("seg|g|60")
end

function U.button(id, label, on, primary)
    if on then enabled[id] = true end
    U.add("seg|b|" .. id .. "|" .. (primary and "p" or "m") .. "|" .. (on and "1" or "0") .. "|" .. label)
    U.add("seg|g|65")
end

-- A switch applies at once: the host flips it on screen and sends action(id, "on" | "off").
function U.toggle(id, on, usable, label)
    if usable then enabled[id] = true end
    U.add("seg|o|" .. id .. "|" .. (on and "1" or "0") .. "|" .. (usable and "1" or "0") .. "|" .. (label or ""))
    U.add("seg|g|90")
end

function U.fill() U.add("seg|f|00000000") end

function U.rule(x, y, len, orient, tone)
    U.add("rule|" .. x .. "|" .. y .. "|" .. len .. "|" .. orient .. "|" .. tone)
end

function U.outline(x, y, w, h, tone)
    U.rule(x, y, w, "h", tone)
    U.rule(x, y + h - 1, w, "h", tone)
    U.rule(x, y, h, "v", tone)
    U.rule(x + w - 1, y, h, "v", tone)
end

function U.sprite(x, y, w, h, sprite, tone, action, flags)
    if action and action ~= "" then enabled[action] = true end
    U.add("spr||" .. x .. "|" .. y .. "|" .. w .. "|" .. h .. "|" .. sprite .. "|" .. tone .. "|" .. (action or "") .. "|" .. (flags or ""))
end

-- A key: a tinted plate (clickable when it has an action), an optional outline and a
-- centred label.
function U.key(x, y, w, h, label, o)
    U.sprite(x, y, w, h, "white", o.fill or "FFFFFF1C", o.action, o.action and "h" or "")
    if o.mark then U.outline(x, y, w, h, o.mark) end
    local scale = o.scale or 54
    U.txt(x, y + (h - scale * 2) // 2, w, label, o.tone or "text", scale, "c")
end

-- A host-scrolled list. rows: {tone, text, right, a1, l1, a2, l2, check, value}; a row click
-- or row button reports "<n> <rev>" and U.pick maps it back to that row's value. The rev
-- moves only when the rows' values change, so a refresh never drops a click.
function U.list(key, x, y, w, h, rowh, rows, selected)
    local sig = {}
    for i, row in ipairs(rows) do sig[i] = tostring(row.value) end
    sig = table.concat(sig, ",")
    if listSig[key] ~= sig then
        listSig[key], listRev[key] = sig, (listRev[key] or 0) % 999999999 + 1
    end
    listRows[key] = rows
    enabled[key] = true
    local selectedRow = 0
    for i, row in ipairs(rows) do
        if selected ~= nil and row.value == selected then selectedRow = i end
    end
    U.add("list|" .. key .. "|" .. x .. "|" .. y .. "|" .. w .. "|" .. h .. "|" .. rowh .. "|" .. selectedRow .. "|" .. selectedRow .. "|" .. listRev[key])
    for _, row in ipairs(rows) do
        local fields = {"row", row.tone or "text", row.text or "", row.right or "", row.a1 or "", row.l1 or "", row.a2 or "", row.l2 or ""}
        if row.a1 then enabled[row.a1] = true end
        if row.a2 then enabled[row.a2] = true end
        if row.check ~= nil then fields[9] = row.check and "1" or "0" end
        U.add(table.concat(fields, "|"))
    end
end

-- "row <n> <rev>" (a row click) or "<key> <n> <rev>" (a row button) -> that row, or nil when
-- the list changed since the press.
function U.pick(key, detail)
    local parts = sf.split(detail or "", " ", 4)
    local n, rev
    if #parts == 3 and (parts[1] == "row" or parts[1] == key) then
        n, rev = tonumber(parts[2]), tonumber(parts[3])
    end
    local rows = listRows[key]
    if not n or not rows or rev ~= listRev[key] then return nil end
    return rows[n]
end

function U.finish()
    return sf.scene(table.concat(doc, "\n")) and true or false
end

return U
