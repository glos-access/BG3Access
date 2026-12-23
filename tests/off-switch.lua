-- The off switch (2026-12-19): Ctrl+Shift+F11 stops the whole layer and starts it again, the choice
-- is kept on this computer, and a start with the layer off says one line and starts nothing.
-- The real client bootstrap is loaded with stand-in modules.
local root = assert(arg[1])
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

local files, spoken, started, stopped = {}, {}, {}, {}
local ticks, keys = {}, {}
local state, missing, printed = "Menu", nil, {}
local input -- the fork's live binding calls, when a test gives them
-- The game's client update: the fork allows UI reads and bindings only inside it, and the key
-- arrives outside it (2026-12-20). A module started outside it is noted.
local inUpdate, startedOutside = false, {}
local function module(name)
    return {
        start = function()
            started[#started + 1] = name
            if not inUpdate then startedOutside[#startedOutside + 1] = name end
            return true
        end,
        stop = function() stopped[#stopped + 1] = name end,
        unlisten = function() stopped[#stopped + 1] = name .. ":unlisten" end,
        unwatch = function() stopped[#stopped + 1] = name .. ":unwatch" end,
        status = function() return {} end,
        say = function(text) spoken[#spoken + 1] = text end,
        t = function(_, fallback) return fallback end,
        f = function(_, fallback, ...) return string.format(fallback, ...) end,
        keyName = function(name) return name end,
    }
end
local function runTicks()
    inUpdate = true
    local now = #ticks
    for i = 1, now do if ticks[i] then ticks[i]() end end
    inUpdate = false
end
local function boot()
    ticks, keys = {}, {}
    Ext = {
        Utils = { Print = function(line) printed[#printed + 1] = line end,
            PrintError = function(line) printed[#printed + 1] = line end, PrintWarning = function() end,
            MonotonicTime = function() return 0 end, GetGameState = function() return state end },
        IO = { LoadFile = function(path) return files[path] end, SaveFile = function(path, body) files[path] = body end },
        Json = { Stringify = function(t)
                local given = {}
                for event, key in pairs(t.given or {}) do given[#given + 1] = '"' .. event .. '":"' .. key .. '"' end
                table.sort(given)
                return '{"off":' .. tostring(t.off == true) .. (t.given and (',"given":{' .. table.concat(given, ",") .. '}') or '') .. '}'
            end,
            Parse = function(s)
                local given
                local inner = s:match('"given":{(.-)}')
                if inner then given = {}; for event, key in inner:gmatch('"([^"]+)":"([^"]+)"') do given[event] = key end end
                return { off = s:find('"off":true', 1, true) ~= nil, given = given }
            end },
        Input = input,
        Require = function(path)
            local name = path:match("A11y/(.-)%.lua$") or path
            if name == missing then return nil end
            return module(name)
        end,
        Mod = { GetLoadOrder = function() return {} end, GetMod = function() return nil end },
        Speech = { Speak = function(text) spoken[#spoken + 1] = text end, Stop = function() end, Refresh = function() end,
            GetStatus = function() return "ready", "NVDA", "", 0 end },
        Events = {
            Tick = { Subscribe = function(_, fn) ticks[#ticks + 1] = fn; return #ticks end,
                Unsubscribe = function(_, id) ticks[id] = false end },
            KeyInput = { Subscribe = function(_, fn) keys[#keys + 1] = fn; return #keys end,
                Unsubscribe = function(_, id) keys[id] = false end },
        },
    }
    local chunk = assert(loadfile(root .. "/BG3Access/Mods/BG3Access/ScriptExtender/Lua/BootstrapClient.lua"))
    chunk()
    -- One tick starts the layer, as the game's first client tick does.
    runTicks()
end
local function press(key, pressed, extra)
    local prevented = false
    local e = { Key = key, Pressed = pressed ~= false, Repeat = false }
    for k, v in pairs(extra or {}) do e[k] = v end
    function e:PreventAction() prevented = true end
    for i = 1, #keys do if keys[i] then keys[i](e) end end
    return prevented
end
local function has(list, name) for _, v in ipairs(list) do if v == name then return true end end end
-- The event's own Modifiers, as SDL gives them with the key (KeyInputEventParams).
local CTRL_SHIFT = { Modifiers = "SDLKeyModifier(LCtrl,LShift)" }
local function chord()
    press("LCTRL", true, { Modifiers = "SDLKeyModifier(LCtrl)" }); press("LSHIFT", true, { Modifiers = "SDLKeyModifier(LCtrl,LShift)" })
    local before = #started + #stopped
    local prevented = press("F11", true, CTRL_SHIFT)
    press("F11", false, CTRL_SHIFT); press("LSHIFT", false, { Modifiers = "SDLKeyModifier(LCtrl)" }); press("LCTRL", false)
    -- Nothing happens on the key itself; the next tick switches.
    check(#started + #stopped == before, "the key itself starts and stops nothing; the next tick does")
    runTicks()
    return prevented
end

-- A new computer: the layer starts on.
boot()
check(has(started, "a11y-world-ui") and has(started, "a11y-graph-nav"), "the layer starts on by default")
check(press("F11") == false and #stopped == 0, "F11 alone is the game's")
check(not press("F11", true, { Modifiers = "SDLKeyModifier(LCtrl)" }), "Ctrl+F11 alone is not the switch")
check(not press("A", true, { Modifiers = "SDLKeyModifier(LCtrl,LAlt)" }), "the old Ctrl+Alt+A is not the switch")
-- Review of the multiplayer branch (2026-12-20): a Ctrl and Shift whose release never arrived
-- do not stay held; F11 with no modifiers on the event is the game's.
press("LCTRL"); press("LSHIFT")
check(not press("F11") and #stopped == 0, "Ctrl and Shift pressed and never released do not make F11 the switch")

-- Ctrl+Shift+F11: off, remembered, the key taken from the game.
started, stopped, spoken = {}, {}, {}
check(chord(), "Ctrl+Shift+F11 is taken from the game")
check(has(stopped, "a11y-world-ui") and has(stopped, "a11y-graph-nav") and has(stopped, "a11y-pad"),
    "off stops the world, the screens and the pad")
-- Review of the multiplayer branch (2026-12-20): and what stayed behind before.
check(has(stopped, "a11y-nav:unlisten") and has(stopped, "a11y-knowledge") and has(stopped, "a11y-world-host:unwatch"),
    "off drops the server's messages to the world half, the knowledge exchange and the entity watches")
check(_G.A11y.off == true, "the speech module refuses while off")
check(spoken[#spoken] == "Accessibility off. Control Shift F11 turns it on.", "off says how to turn it on: " .. tostring(spoken[#spoken]))
check(files["A11y/layer-switch.json"] == '{"off":true}', "the choice is kept on this computer")

-- The next start of the game stays off, and says one line on how to turn it on.
started, stopped, spoken = {}, {}, {}
boot()
check(#started == 0, "a start with the layer off starts nothing")
check(spoken[#spoken] == "Accessibility off. Control Shift F11 turns it on.", "and says one line on how to turn it on")
check(_G.A11y.off == true, "the speech module refuses from the start")
-- A save load rebuilds the client too: off, and quiet (review of the multiplayer branch, 2026-12-20).
started, spoken, printed, state = {}, {}, {}, "LoadSession"
boot()
check(#started == 0 and #spoken == 0, "a save load with the layer off starts nothing and says nothing")
check(printed[#printed]:find("game state LoadSession, not said", 1, true), "and the log says why: " .. tostring(printed[#printed]))
state = nil
boot()
check(spoken[#spoken] == "Accessibility off. Control Shift F11 turns it on.", "an unreadable game state counts as the start")
state = "Menu"

-- Pressed again: on, and remembered.
started, spoken = {}, {}
check(chord() and has(started, "a11y-world-ui") and files["A11y/layer-switch.json"] == '{"off":false}',
    "Ctrl+Shift+F11 again starts the layer and keeps that")
check(has(started, "a11y-knowledge") and has(started, "a11y-pad"), "on takes the knowledge exchange and the pad again")
check(_G.A11y.off == nil, "the speech module speaks again")
check(chord() and files["A11y/layer-switch.json"] == '{"off":true}', "and off again")

-- Modules that did not load: switched on, the choice is kept, nothing starts, and the player hears why.
missing = "a11y-pad"
boot()
started, spoken, printed = {}, {}, {}
check(chord() and #started == 0 and files["A11y/layer-switch.json"] == '{"off":false}', "on is kept, and starts nothing")
check(spoken[#spoken] == "Accessibility could not start: part of the mod did not load.", "and says why: " .. tostring(spoken[#spoken]))
missing = nil

-- The real modules: the knowledge exchange stopped and started again listens once, and the speech
-- module says nothing while off.
do
    local live = { Tick = {}, NetMessage = {} }
    local serial = 0
    local function event(name)
        return { Subscribe = function(_, fn) serial = serial + 1; live[name][serial] = fn; return serial end,
            Unsubscribe = function(_, id) live[name][id] = nil end }
    end
    local posted = {}
    Ext = { Utils = { MonotonicTime = function() return 0 end, Print = function(line) printed[#printed + 1] = line end },
        Json = { Stringify = function(t) return t.cmd or "entry" end, Parse = function() return nil end },
        Net = { PostMessageToServer = function(_, body) posted[#posted + 1] = body end },
        Events = { Tick = event("Tick"), NetMessage = event("NetMessage") },
        Speech = { Speak = function(text) spoken[#spoken + 1] = text; return true end } }
    local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end
    _G.A11Y_KNOWLEDGE_NET, _G.A11Y_KNOWLEDGE_TICK = nil, nil
    local Knowledge = assert(loadfile(root .. "/lua/a11y-knowledge.lua"))()
    Knowledge.start()
    Knowledge.set({ "seen", "door" }, true)
    Knowledge.stop()
    check(count(live.Tick) == 0 and count(live.NetMessage) == 0, "stopped, the knowledge exchange listens to nothing")
    check(posted[#posted] == "set", "what was still waiting is sent as it stops")
    Knowledge.start(); Knowledge.start()
    check(count(live.Tick) == 1 and count(live.NetMessage) == 1, "started again, it listens once")
    _P = function() end
    local A = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
    spoken, printed = {}, {}
    A.off = true
    check(A.say("New waypoint") == nil and #spoken == 0, "off, the speech module says nothing")
    check(printed[#printed]:find("layer off", 1, true), "and logs what it held back")
    A.off = nil
    A.say("New waypoint")
    check(spoken[#spoken] == "New waypoint", "on, it speaks")
end

-- The game's plain keys given back while off, through the fork's live binding calls (2026-12-20).
-- The binding table: the installer moved Sneak and the map to Ctrl, Jump is the player's own on
-- Space, and the journal keeps J beside Ctrl+J. The fake is the fork's since bg3se#13's review:
-- RemoveBinding takes only what AddBinding added in this run of the game.
do
    local file = { ToggleSneak = { "ctrl+key:c", "c:dpad_down" }, ToggleMap = { "ctrl+key:m" },
        Jump = { "key:space" }, ToggleJournal = { "key:j", "ctrl+key:j" },
        -- The player put I back on the inventory themselves, beside the installer's Ctrl+I.
        ToggleInventory = { "ctrl+key:i", "key:i" } }
    local table_, added, calls = {}, {}, {}
    -- A new run of the game: the table read from the player's file, nothing added yet.
    local function run()
        table_, added = {}, {}
        for event, list in pairs(file) do table_[event] = {}; for i, b in ipairs(list) do table_[event][i] = b end end
    end
    run()
    input = {
        GetBindings = function(event) local out = {}; for i, b in ipairs(table_[event] or {}) do out[i] = b end; return out end,
        AddBinding = function(event, text)
            calls[#calls + 1] = "add " .. event .. " " .. text
            for i, b in ipairs(table_[event]) do if b == text then return true, "already at slot " .. i end end
            table.insert(table_[event], text); added[event .. " " .. text] = true; return true, "slot=" .. #table_[event]
        end,
        RemoveBinding = function(event, text)
            calls[#calls + 1] = "remove " .. event .. " " .. text
            if not added[event .. " " .. text] then return false, "not added here" end
            for i, b in ipairs(table_[event]) do
                if b == text then table.remove(table_[event], i); added[event .. " " .. text] = nil; return true, "slot=" .. i end
            end
            return false, "not bound"
        end,
    }
    local function tick() local now = ticks; for i = 1, #now do if now[i] then now[i]() end end end
    local function bound(event, text) for _, b in ipairs(table_[event]) do if b == text then return true end end end
    local function touched(event) for _, c in ipairs(calls) do if c:find(" " .. event .. " ", 1, true) then return true end end end
    files = {}
    boot()
    check(#calls == 0, "a start with the layer on touches no binding")
    chord(); tick()
    check(bound("ToggleSneak", "key:c") and bound("ToggleSneak", "ctrl+key:c") and bound("ToggleMap", "key:m"),
        "off gives the plain key back beside the Ctrl move")
    check(not bound("Jump", "key:z") and #table_.ToggleJournal == 2, "only where the Ctrl move is; J keeps what it had")
    check(files["A11y/layer-switch.json"] == '{"off":true}', "the switch file keeps only the switch: " .. tostring(files["A11y/layer-switch.json"]))
    check(not touched("ToggleInventory"), "a plain key the player bound is not given again")
    chord(); tick()
    check(not bound("ToggleSneak", "key:c") and bound("ToggleSneak", "ctrl+key:c") and not bound("ToggleMap", "key:m"),
        "on takes the plain keys away again, the Ctrl moves stay")
    check(bound("ToggleInventory", "key:i"), "and leaves the player's own plain key")
    -- Review of #11 (2026-12-21): the player binds C to sneak themselves in a later run; every
    -- start and every switch on leaves it.
    file.ToggleSneak[#file.ToggleSneak + 1] = "key:c"
    run(); calls = {}
    boot()
    check(bound("ToggleSneak", "key:c") and #calls == 0, "a plain key the player bound after the switch gave one stays theirs at a start")
    chord(); tick(); chord(); tick()
    check(bound("ToggleSneak", "key:c") and bound("ToggleInventory", "key:i"), "and through off and on again")
    -- A start with the layer off gives them again: the game read its file anew.
    chord(); tick()
    run()
    boot()
    check(bound("ToggleMap", "key:m"), "a start with the layer off gives the plain keys again")
    -- An extender without the calls, at a start with the layer off: logged, nothing else.
    input, printed = nil, {}
    boot()
    local said = false
    for _, line in ipairs(printed) do if line:find("cannot change bindings live", 1, true) then said = true end end
    check(said, "an extender without the calls is logged")
end

check(#startedOutside == 0, "every start ran inside the client update: " .. table.concat(startedOutside, ", "))

print("Off switch: " .. checks .. " checks passed")
