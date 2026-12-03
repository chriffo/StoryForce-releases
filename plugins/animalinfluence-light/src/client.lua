-- Animal Influence and Force Light: the client half. Only a help window: the two powers live
-- entirely on the server and work for every player, whether or not they installed this package.
-- This half never talks to the server (no net.server), so the help shows anywhere.
--
-- sf.panel: a title, at most 12 lines of at most 96 printable characters (no ^, none empty),
-- and 1..8 buttons. It may open only while handling `open` or `action`.

local TITLE="Animal Influence and Force Light"

local BUTTONS={
    {id="about",label="About"},
    {id="animal",label="Animal Influence"},
    {id="light",label="Force Light"},
    {id="keys",label="Keys and binds"},
}

local PAGES={
    about={
        "Two light side Force powers, bought with XP like the game's own.",
        "Buy ranks in ESC > Force > MORE POWERS. Each power has three ranks.",
        "Prices (XP for ranks 1, 2, 3) are the server's: shown on the MORE POWERS screen.",
        "A character must be Force sensitive to buy or use them.",
        "Lower one there like the game's own: free, and the ranks you bought stay yours.",
        " ",
        "Animal Influence: calm a creature, then share its mind and move it.",
        "Force Light: a soft light in your hand that lights the room around you.",
        " ",
        "The server must run this plugin. This window is only help: the powers",
        "work for every player on that server, with or without this package.",
    },
    -- 0.4.0: no reach, Force or drain numbers here. The server states them once (the power's
    -- definition), its HUD fades a power you lack the Force for, and the MORE POWERS screen and
    -- the server operator are the place for exact figures.
    animal={
        "Aim at an animal (rancor, wampa, howler, and any NPC the server tags as one)",
        "and use the power. Each rank reaches further; with nothing in reach, nothing happens.",
        " ",
        "Rank 1  calms it for a short while.",
        "Rank 2  calms it until something hurts it.",
        "Rank 3  a hostile animal is calmed until hurt; an animal that is already calm",
        "        (or never hostile) lets you share its mind, which drains your Force.",
        " ",
        "While linked you kneel in a trance and steer the animal. Its Force bar shows;",
        "the Force chip beside it is YOUR Force, kept live. Press any Force key to come back.",
        "The link breaks if your body is hurt, your Force runs out, or it strays too far.",
    },
    light={
        "Use it once to light it, once more to put it out.",
        " ",
        "Rank 1  a small light in your hand",
        "Rank 2  and a ring of small lights circling you, each wandering on its own, rising and falling,",
        "        their shadows sweeping the room",
        "Rank 3  the ring's lights fly off into the dark open parts of a large hall, following you,",
        "        and the light in your hand burns brighter",
        " ",
        "It drains Force while lit, more at each rank, and your Force does not refill.",
        "It goes out when your Force runs out, when you die or log out, or when you use it again.",
        "A new rank, higher or lower, puts it out: light it again to get that rank's light.",
        "You hold it in a hand pose; an emote or a gun lowers the hand, the light stays.",
    },
    keys={
        "Cycle your Force powers to select one, then press your use force key.",
        "A power shows faded while your Force is too low to use it.",
        "Or bind a key straight to a power, in the console:",
        "  bind f sf_ability animalinfluence_light animal_influence",
        "  bind g sf_ability animalinfluence_light force_light",
        " ",
        "A lit Force Light shows in your HUD's active powers row; while linked, the",
        "chips show the link and your own Force.",
    },
}

local current="about"

local function show(page)
    current=PAGES[page] and page or "about"
    sf.panel(TITLE,PAGES[current],BUTTONS)
end

return {
    open=function() show(current) end,
    action=function(id) show(id) end,
}
