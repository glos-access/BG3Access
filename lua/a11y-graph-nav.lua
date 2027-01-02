-- Graph policy and screen lifecycle. Host functions are injected for offline tests.
local M = {}
local BASE_KEYS = { "UP", "DOWN", "LEFT", "RIGHT", "TAB", "HOME", "END", "RETURN", "KP_ENTER", "SPACE" }
-- An entry that can go on a number key (entry.assignKey, the action bar's actions): Backslash,
-- the key left of Enter on a German board (#), starts it, and the next number key places it.
-- The game fires the Custom bar's slots with 1 to 0, Minus and Equals (UISelectSlot1..12).
local ASSIGN_KEYS = { "BACKSLASH", "NONUSHASH" }
-- The wait for that number ends on its own after ASSIGN_WAIT ms, and on any change of screen or
-- of character (the bar's context names the character): it once took a number key ten minutes
-- later, and on the next character's bar (blindadventurer, review of #5, 2026-12-19). Ten
-- seconds from the prompt's start: five left little once the prompt was heard out, and a late
-- number went to the game (review of #5, 2026-12-20). Its end is said, so the player knows the
-- number keys are the game's again.
local ASSIGN_WAIT = 10000
local NUMBER_KEYS = { NUM_1 = 1, NUM_2 = 2, NUM_3 = 3, NUM_4 = 4, NUM_5 = 5, NUM_6 = 6, NUM_7 = 7, NUM_8 = 8,
    NUM_9 = 9, NUM_0 = 10, MINUS = 11, EQUALS = 12 }
-- A device change tears one twin's widgets down and builds the other's a few frames later.
-- Within this window the same screen coming back in the other mode is the same screen.
local TWIN_GRACE = 1500
-- How long no screen may be up between one and what is opened from it (the main menu and its
-- difficulty page, an object's menu and Examine): 0.1 to 0.25 s in the logs of December 2026. A
-- player who closes a screen and opens it again took 0.4 s at the least.
local EMPTY_GRACE = 300
-- A screen its back entry closes (Escape on the inventory's Close) is still read for a few frames
-- while the game takes it down, its controls turned off: the entry under the cursor going
-- unavailable was said, "unavailable" alone, after every close (heard 2026-12-21, seen in logs
-- since 2026-12-08). That alone is held back for this long, or until another screen is up: a
-- landing on another entry is said (Escape from a spell's variants stays on the action bar,
-- review of #16, 2026-12-22), and an entry still unavailable afterwards is said then.
local LEAVE_QUIET = 1000
local SKILLS_OPEN_WAIT = 500
local SKILLS_OPEN_KEYS = { "ESCAPE" }

-- The pad on a followed screen, through the extender's PadInput chords and the buttons of
-- a11y-world-keys.lua (P). Back + Y opens the tooltip reader where the game's cursor is, as
-- Space does on the keyboard; Back + X says the screen's prompts, both triggers the prompts and
-- the layer's own buttons (Ctrl+F1 the keys on a keyboard screen). While the reader is open the
-- bare buttons of the navigation settings menu stand for its keys (d-pad, A, B), with d-pad left
-- and right as its Home and End; everything else stays the game's.
local READER_KEY = { LEFT = "HOME", RIGHT = "END" }

local PAD_STEP = { UP = -1, LEFT = -1, DOWN = 1, RIGHT = 1 }
function M.new(host, K, T, P)
    T = T or _G.Tooltips
    local n = { active = false, states = {}, stateContexts = {}, scopes = {}, open = {}, widgetOf = {}, passiveSpeech = {},
        gapsNoted = {}, serial = 0, lastScan = -math.huge }
    local pad = P and P.padChord and P.padMenu
        -- Back alone opens the reader, as Space does on the keyboard: the game binds it to pinning
        -- a tooltip, which shows a picture and says nothing, so the game's own Back moves to Back + Y.
        and { open = P.padChord("BACK"), gameBack = P.padChord("Y", "BACK"), prompts = P.padChord("X", "BACK"),
            keyHelp = P.padButtons.TRIGGERS and P.padChord("TRIGGERS"),
            back = P.padButtons and P.padButtons.BACK, keys = {} } or nil
    if pad then for button, key in pairs(P.padMenu) do pad.keys[P.padChord(button)] = key end end
    local openTooltip
    local function trace(message) if host.trace then host.trace(message) end end
    local function clearTooltips()
        if not host.clearTooltips then return end
        local ok, err = pcall(host.clearTooltips)
        if not ok then host.log(err) end
    end
    K.hooks.positionText = function(i, count) return host.format("PositionOf", "%s of %s", i, count) end
    K.hooks.expandedStateText = function(expanded) return (expanded and host.translate("Expanded", "expanded") or host.translate("Collapsed", "collapsed")) end
    local roles = { TickBox = "checkbox", Slider = "slider", ComboBox = "list", String = "heading", Edit = "text field",
        RadioButton = "radio button", Tab = "tab" }
    local function spokenValue(value)
        if type(value) == "boolean" then return (value and host.translate("On", "on") or host.translate("Off", "off")) end
        -- A whole number has no decimal place to say ("20.0", "0.0" on the options' sliders).
        if math.type(value) == "float" and value == math.floor(value) and math.abs(value) < 1e15 then value = math.tointeger(value) end
        return value ~= nil and tostring(value) or host.translate("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty")
    end

    -- The search by typing compares letters, not bytes: a label and what was typed are both
    -- put in lower case and without their accents, so "u" finds "Über", "e" finds "ёж" and a
    -- Polish name is found from a keyboard that types its base letters. The extender's Lua
    -- lowers ASCII only, so the letters of the game's languages are lowered here by their place
    -- in Unicode: Latin-1, Latin Extended-A, and Cyrillic. It needs Lua's utf8 library, which
    -- an older extender does not open: there the search is off (canSearch) and the table is
    -- never built, so every screen works as before.
    local function canSearch() return utf8 ~= nil and host.canType ~= nil and host.canType() end
    local BARE
    local function bare()
        if BARE then return BARE end
        BARE = {}
        for base, marked in pairs({ a = "àáâãäåąā", c = "çćč", d = "ď", e = "èéêëęěē", g = "ğ", i = "ìíîïıī",
            l = "ł", n = "ñńň", o = "òóôõöőō", r = "ř", s = "śšş", t = "ť", u = "ùúûüůűū", y = "ýÿ", z = "źżž",
            ["е"] = "ё" }) do
            for _, code in utf8.codes(marked) do BARE[code] = base end
        end
        BARE[0xDF] = "ss"
        return BARE
    end
    local function fold(text)
        local BARE = bare()
        local out = {}
        for _, code in utf8.codes(text) do
            if code >= 0x41 and code <= 0x5A then code = code + 32
            elseif code >= 0xC0 and code <= 0xDE and code ~= 0xD7 then code = code + 32
            elseif code == 0x178 then code = 0xFF
            elseif (code >= 0x100 and code <= 0x137) or (code >= 0x14A and code <= 0x177) then
                if code % 2 == 0 then code = code + 1 end
            elseif (code >= 0x139 and code <= 0x148) or (code >= 0x179 and code <= 0x17E) then
                if code % 2 == 1 then code = code + 1 end
            elseif code >= 0x400 and code <= 0x40F then code = code + 80
            elseif code >= 0x410 and code <= 0x42F then code = code + 32 end
            out[#out + 1] = BARE[code] or utf8.char(code)
        end
        return table.concat(out)
    end
    -- A search stands only where it was made: on its screen, with the cursor on its hit. It has
    -- no time limit: a pause of 1.5 s ended it, and the same letter pressed again after
    -- listening to a name started anew on the entry the cursor was on instead of walking on
    -- (blindadventurer, review of #2, 2026-12-20). A tooltip opened on a hit leaves it standing.
    local function searchStands()
        local s, cur = n.search, n.state and n.state.curKey
        return s ~= nil and n.snapshot ~= nil and s.context == n.snapshot.context and cur ~= nil
            and s.key == cur.key
    end
    -- What starts a word besides a space or an ASCII sign: the quotes, brackets, dashes and
    -- spaces of the game's languages outside ASCII, so "ж" finds "Книга «Жрецы»"
    -- (blindadventurer, review of #2, 2026-12-19). By code point: « » ‹ › ‘ ’ ‚ ‛ “ ” „ ‟
    -- ¡ ¿, the no-break space, the dashes and the ellipsis.
    local WORD_START = {}
    for _, code in ipairs({ 0xA0, 0xA1, 0xAB, 0xBB, 0xBF, 0x2010, 0x2011, 0x2012, 0x2013, 0x2014,
        0x2015, 0x2018, 0x2019, 0x201A, 0x201B, 0x201C, 0x201D, 0x201E, 0x201F, 0x2026, 0x2039,
        0x203A, 0x202F }) do WORD_START[code] = true end
    -- Whether the letter at byte `at` of a folded label begins a word: the character before it,
    -- read whole (a « is two bytes), is a space, a sign or one of WORD_START.
    local function beginsWord(label, at)
        local i = at - 1
        while i > 1 and label:byte(i) >= 0x80 and label:byte(i) < 0xC0 do i = i - 1 end
        local ok, code = pcall(utf8.codepoint, label, i)
        if not ok then return false end
        if code < 0x80 then return string.char(code):match("[%s%p]") ~= nil end
        return WORD_START[code] == true
    end
    -- The entries of the cursor's stop that what was typed finds, best first: a label that
    -- begins with it, then one with a word that begins with it, then one that holds it
    -- anywhere. Within each, the screen's own order. Every place the label holds it is tried,
    -- not only the first: "л" goes to "Зелье лечения" by its second word, though "Зелье" holds
    -- an "л" too (blindadventurer, review of #2, 2026-12-19).
    local function searchHits(typed, stop)
        local tiers = { {}, {}, {} }
        for _, entry in ipairs(n.snapshot.entries) do
            if entry.stop == stop and type(entry.label) == "string" and entry.label ~= "" then
                local ok, label = pcall(fold, entry.label)
                local at = ok and label:find(typed, 1, true)
                local tier
                while at do
                    if at == 1 then tier = 1; break end
                    if beginsWord(label, at) then tier = 2; break end
                    tier = tier or 3
                    at = label:find(typed, at + 1, true)
                end
                if tier then tiers[tier][#tiers[tier] + 1] = entry.key end
            end
        end
        local hits = {}
        for _, tier in ipairs(tiers) do for _, key in ipairs(tier) do hits[#hits + 1] = key end end
        return hits
    end

    local function makeRender()
        n.buildProblem = nil
        local snapshot = n.snapshot
        if not snapshot then return nil end
        local b = K.newBuilder(n.state)
        local stop, region, groups, row = nil, nil, {}, nil
        for _, entry in ipairs(snapshot.entries) do
            -- Entries naming one row (entry.row) stand side by side: left and right walk them, up
            -- and down go to the first of the row before or after.
            if row and row ~= entry.row then b:endRow(); row = nil end
            -- Tree groups: an expandable header, then its children (entry.parent), which
            -- can be headers of their own. The screen reports the expanded state;
            -- collapsed headers list no children. Close groups until the entry's parent.
            while #groups > 0 and groups[#groups] ~= entry.parent do
                b:endGroup(); groups[#groups] = nil
            end
            if stop ~= entry.stop then stop, region = entry.stop, nil; b:beginStop(stop) end
            -- Regions are zones inside one stop: arrows run through them, Ctrl+Up/Down jumps.
            if region ~= entry.region then region = entry.region; b:setRegion(region) end
            local parts = { K.part(entry.label, "label") }
            if entry.value ~= nil then
                parts[#parts + 1] = K.part(spokenValue(entry.value), "value")
            end
            if entry.speechRole ~= false and roles[entry.role] then
                parts[#parts + 1] = K.part(host.translate("GraphRole" .. entry.role, roles[entry.role]), "role")
            end
            if entry.selected then parts[#parts + 1] = K.part(host.translate("h46206b54gae33g4546ga5dfg13de4a4c66aa", "selected"), "selected") end
            if entry.enabled == false then parts[#parts + 1] = K.part(host.translate("Unavailableba691ba0", "unavailable"), "enabled") end
            if entry.reason then parts[#parts + 1] = K.part(entry.reason, "reason") end
            -- A list the game virtualises realizes only some rows, and a grid lists its focused
            -- cell last: the screen knows the real place. A grid cell with a row and a column is
            -- placed by those alone; the running count adds nothing there.
            if entry.position then
                local place = entry.position
                parts[#parts + 1] = K.part(place.row and host.format("GridPlace", "row %s, column %s", place.row, place.column)
                    or host.format("PositionOf", "%s of %s", place.index, place.count), "position")
            end
            local vtable = { announcements = parts,
                speaksOwnPosition = entry.speechPosition == false or entry.position ~= nil,
                onTooltip = function() openTooltip(entry.key) end }
            if entry.row and not entry.expandable and row ~= entry.row then row = entry.row; b:beginRow(row) end
            if entry.expandable then
                b:beginGroup(entry.key, vtable, entry.expanded == true)
                groups[#groups + 1] = entry.key
            else
                b:add(entry.key, vtable)
            end
        end
        if row then b:endRow() end
        for _ = 1, #groups do b:endGroup() end
        -- The builder says why it refused a screen (a key made twice); the detach line carries it,
        -- where "empty graph" alone hid the keyboard book's two close buttons (2026-12-08).
        local render, problem = b:build()
        n.buildProblem = problem
        return render
    end

    local function entryFor(key)
        for _, entry in ipairs(n.snapshot.entries) do if entry.key == key then return entry end end
    end
    local function traceValue(entry)
        if entry and (entry.role == "ComboBox" or entry.role == "Slider") then
            trace("value screen=" .. n.snapshot.key .. " key=" .. entry.key .. " source=" .. tostring(entry.valueSource)
                .. " value=" .. tostring(entry.value))
        end
    end

    -- Of an item's marks (entry.marks) that changed, those it gained: "new, stolen" with the new
    -- gone once it was visited says nothing, as what is left was heard.
    local function gainedMarks(old, marks)
        local gained = {}
        for mark in (marks .. ", "):gmatch("(.-), ") do
            if not (", " .. (old or "") .. ", "):find(", " .. mark .. ", ", 1, true) then gained[#gained + 1] = mark end
        end
        return #gained > 0 and table.concat(gained, ", ") or nil
    end

    -- fromStop: the stop the player last heard, when its entry is gone (an item taken).
    local function announce(from, title, fromStop, queued)
        local key = n.state.curKey and n.state.curKey.key
        if not key then return end
        local line = K.compose(n.graph.render, from, key)
        local entry = entryFor(key)
        -- An entry with nothing to say (an empty radial slot, which the game marks with its own
        -- sound) is not said, its place in the list neither; a title still is.
        if entry and entry.label == "" and entry.value == nil then line = nil end
        -- A controller box with no focus of its own (MessageBox_c): its title already holds all of it.
        -- Where the game's cursor is not yet on anything listed (a container still filling), its
        -- first landing is said when it comes: the graph's own guess is not where the game is.
        if title and n.snapshot.follow and not n.snapshot.focusKey then
            line = nil
            n.focusUnheard = { stop = n.snapshot.titleStop }
        end
        -- A title that names one stop (the loot window names the container) says the stop the
        -- cursor opens on when it is another, such as the player's own bag beside it.
        local titleStop = n.snapshot.titleStop
        if title and line and entry and titleStop and entry.stop ~= titleStop then
            local group = n.snapshot.stopTitles and n.snapshot.stopTitles[entry.stop]
            if group and group ~= entry.label then line = group .. ". " .. line end
        end
        -- A title that already says the line the cursor opens on (a message box's whole text,
        -- opening on its first line) is said alone.
        if title and line and entry and n.snapshot.titleHoldsFocus and entry.label ~= ""
            and title:find(entry.label, 1, true) then line = title
        elseif title and line and (not entry or title ~= entry.label) then line = title .. ". " .. line
        elseif title and not line and n.snapshot.follow then line = title end
        local previous = from and entryFor(from)
        local previousStop = previous and previous.stop or fromStop
        -- A line that already opens with the group's or zone's name (a bag entered from outside
        -- says its owner's header first) is not given that name a second time.
        local function opens(name)
            return line == name or line:sub(1, #name + 1) == name .. "," or line:sub(1, #name + 1) == name .. "."
        end
        if not title and entry and previousStop and entry.stop ~= previousStop then
            -- Into a stop by Tab, a screen that asks for it (snapshot.zoneOnEntry) names the zone the
            -- cursor lands in after the stop: the level-up's chosen spells said only "Empty, 1 of 2"
            -- under "Choices", with no word that these are the slots for what is picked (2026-12-13).
            local zone = n.snapshot.zoneOnEntry and entry.region and n.snapshot.regionTitles
                and n.snapshot.regionTitles[entry.region]
            if zone and line and zone ~= entry.label and not opens(zone) then line = zone .. ". " .. line end
            local group = n.snapshot.stopTitles and n.snapshot.stopTitles[entry.stop]
            if group and line and group ~= entry.label and group ~= zone and not opens(group) then line = group .. ". " .. line end
        elseif not title and entry and previous and entry.region and entry.region ~= previous.region then
            local zone = n.snapshot.regionTitles and n.snapshot.regionTitles[entry.region]
            if zone and line and zone ~= entry.label and not opens(zone) then line = zone .. ". " .. line end
        end
        traceValue(entry)
        if line then host.speak(line, not queued) end
        n.lastKey = key
        n.lastText = K.leafText(n.graph:current())
    end

    n.reader = T.reader(K, {
        translate = host.translate, speak = host.speak, log = host.log, time = host.time,
        open = function(target) return host.tooltip(n.tooltipContext, n.tooltipKey, target) end,
    })
    local function renewContext()
        host.release()
        n.serial = n.serial + 1
        n.context = n.snapshot.context .. "/" .. n.serial
    end
    openTooltip = function(key, deadline)
        local page, reason
        if n.waitingFocus then reason = "pending"
        else
            local ok
            ok, page, reason = pcall(host.tooltip, n.snapshot.context, key)
            if not ok then host.log(page); page, reason = nil, nil end
        end
        if reason == "pending" and (not deadline or host.time() < deadline) then
            n.waitingTooltip = { key = key, context = n.snapshot.context, deadline = deadline or host.time() + 1000,
                requestedAt = host.time() }
            return
        end
        n.waitingTooltip = nil
        if host.playtest then
            local asked = entryFor(key)
            host.playtest("tooltip", { screen = n.snapshot.key, key = key, label = asked and asked.label,
                found = page ~= nil })
        end
        if page then
            n.tooltipContext, n.tooltipKey = n.snapshot.context, key
            if n.reader.push(page) then renewContext(); trace("tooltip open key=" .. key .. (reason and " last=" .. tostring(reason) or "")) end
        else
            -- Which row had none, and whether the card was asked for and never came ("pending"
            -- past its second) or was never there: the host's trace says why it did not open.
            local asked = key:match("^[^/]+/[^/]+") or key
            trace("tooltip none screen=" .. tostring(n.snapshot.key) .. " key=" .. key .. " last=" .. tostring(reason))
            if host.recordGap then pcall(host.recordGap, "no tooltip: " .. tostring(n.snapshot.key) .. " " .. asked, tostring(reason)) end
            host.speak(host.translate("NoTooltip", "No tooltip"), true)
        end
    end

    -- The d-pad keys that walk the graph's own cursor on a padBrowse screen.
    local function padBrowseKey(key)
        return key == "UP" or key == "DOWN" or (n.snapshot.padRows == true and (key == "LEFT" or key == "RIGHT"))
    end
    -- The row the game's buttons act on once the d-pad has walked the graph's own cursor past the
    -- game's, or nil while they stay the game's. Its "use", given the button, runs the game's own
    -- command for that button with that row: neither moving the game's cursor first worked (a
    -- wheel's SelectedIndex, 2026-12-12; the party line's native focus, 2026-12-21). On a wheel
    -- (padUse) the slot reached. On the party line (padPoint) the portrait of the character whose
    -- row it is, only when that is not the one the game's cursor is on: there the game's buttons
    -- stay, with what they alone know (a camp member shown, a reward checked, a held button).
    local function padUseKey()
        if not n.padBrowsed then return nil end
        local key = n.state.curKey and n.state.curKey.key
        if n.snapshot.padUse then return key end
        if not n.snapshot.padPoint then return nil end
        local entry = key and entryFor(key)
        local point = entry and entry.pointKey
        if point and point ~= n.snapshot.focusKey then return point end
        return nil
    end
    -- The buttons taken for it: A, or the screen's own list (padUseButtons, P.padButtons names).
    local function padUseButton(chord)
        if not (pad and P.padButtons) then return nil end
        for _, name in ipairs(n.snapshot.padUseButtons or { "A" }) do
            if P.padButtons[name] and P.padChord(name) == chord then return name end
        end
    end
    local function focusAndAnnounce(from, title, deadline, fromStop)
        local key = n.state.curKey.key
        -- On a controller screen the game has already put its focus there.
        if n.snapshot.follow then announce(from, title); return end
        local focused, reason = host.perform(n.snapshot.context, key, "focus", from)
        local entry = entryFor(key)
        if reason == "pending" or (entry and entry.ready == false) then
            n.waitingFocus = { key = key, from = from, title = title, deadline = deadline or host.time() + 1000, fromStop = fromStop }
            if not deadline then trace("realize key=" .. key) end
            return
        end
        n.waitingFocus = nil
        trace("focus key=" .. key .. " dispatched=" .. tostring(focused))
        announce(from, title, fromStop)
    end

    -- Only a context this graph published is ever reset: the world layer owns the pad otherwise.
    local function releasePad()
        if n.padContext then
            n.padContext = nil
            host.padRelease()
        end
    end

    -- Reasons that are not a screen the layer failed to read.
    local function benign(reason)
        return reason == "no supported screen" or reason == "stopped" or reason == "game window unfocused"
            or reason == "controller input" or reason == "native UI mappings unavailable" or reason == "map cursor"
            or reason:find("startup screen", 1, true) ~= nil
    end
    -- A screen the layer gives back to the game because it could not read it is silent for
    -- the player. Record each such reason that lasts more than 1.5 s, so a play session
    -- leaves a list of broken screens to fix (host.recordIssue writes A11y/graph-issues.json).
    local function noteIssue(reason)
        if not host.recordIssue or benign(reason) then n.issueReason = nil; return end
        local now = host.time()
        if n.issueReason ~= reason then n.issueReason, n.issueSince, n.issueSaved = reason, now, false; return end
        if not n.issueSaved and now - n.issueSince >= 1500 then
            n.issueSaved = true
            pcall(host.recordIssue, reason)
        end
    end

    -- Where the cursor stood in a screen is kept while the screen is only covered: n.open lists the
    -- screens each opened from the one before, so closing a menu, a split or a page of options is a
    -- return. A screen that was closed is opened anew, on its first entry (the player's wish,
    -- 2026-12-26: Examine opened on the row left in the last thing examined). Not closed is what
    -- the game still shows: the action bar left for the world, the steps of one level-up.
    local function forgetClosed()
        local covered = {}
        for _, key in ipairs(n.open) do covered[key] = true end
        for key in pairs(n.states) do
            if not covered[key] and not (host.stillOpen and host.stillOpen(n.widgetOf[key])) then
                n.states[key], n.stateContexts[key], n.widgetOf[key], n.scopes[key] = nil, nil, nil, nil
            end
        end
    end
    -- No screen at all is up: past the moment the game takes between two, all of them are closed.
    local function noteEmpty(reason)
        local loading = reason:find("startup screen", 1, true) ~= nil
        local empty = loading or reason == "no supported screen"
            or (reason == "controller input" and host.screenUp ~= nil and not host.screenUp())
        if not empty then n.emptySince = nil; return end
        n.emptySince = n.emptySince or host.time()
        if loading or host.time() - n.emptySince > EMPTY_GRACE then n.open = {}; forgetClosed() end
    end
    local function noteOpen(snapshot)
        n.emptySince = nil
        local at
        for i, key in ipairs(n.open) do if key == snapshot.key then at = i end end
        for i = #n.open, (at or #n.open) + 1, -1 do n.open[i] = nil end
        forgetClosed()
        if not at then n.open[#n.open + 1] = snapshot.key end
        n.widgetOf[snapshot.key] = snapshot.widgetId
    end

    -- What a press did to the pressed row itself waits this long: its page may be on its way out, and
    -- fades with the button already off ("unavailable" after Close and after Venture Forth). Escape
    -- presses Close from any row, and the row under the cursor goes grey with the page.
    local PRESS_FADE = 1000
    local function fading(current)
        local pressed = n.pressed
        n.turnedOff = current.enabled == false and pressed and (pressed.back or pressed.key == current.key)
            and host.time() - pressed.at < PRESS_FADE and { key = current.key, at = pressed.at + PRESS_FADE } or nil
        return n.turnedOff ~= nil
    end

    local function detach(reason)
        reason = reason or "stopped"
        noteIssue(reason)
        if n.active or reason ~= n.reason then
            trace("detach screen=" .. tostring(n.snapshot and n.snapshot.key) .. " reason=" .. reason)
            if host.blackbox then host.blackbox("detach", { screen = n.snapshot and n.snapshot.key, reason = reason }) end
        end
        clearTooltips()
        n.skillsOpening = nil
        host.release()
        releasePad()
        -- A search belongs to its screen: one left standing would keep Escape and Backspace.
        n.search = nil
        if n.snapshot then
            -- A prompt opens where its next press belongs each time it comes up (openFresh).
            if n.snapshot.openFresh then n.states[n.snapshot.key], n.stateContexts[n.snapshot.key] = nil, nil end
            n.lastScreen = { key = n.snapshot.key, follow = n.snapshot.follow == true, focus = n.lastKey, at = host.time(),
                state = n.states[n.snapshot.key], context = n.stateContexts[n.snapshot.key] }
        end
        noteEmpty(reason)
        n.active, n.snapshot, n.graph, n.lastKey, n.lastText = false, nil, nil, nil, nil
        n.waitingFocus = nil
        n.waitingTooltip = nil
        n.assigning = nil
        n.pendingAttach = nil
        n.pendingBrowse = nil
        n.focusUnheard = nil
        if reason == "no supported screen" or reason:find("startup screen", 1, true) or reason == "stopped" then
            n.passiveSpeech = {}
        end
        n.reader.clear()
        n.reason = reason
        n.pressed, n.turnedOff, n.closing = nil, nil, nil
    end

    -- The graph takes each stop as one run: a stop met again after another one left the whole
    -- screen unbuilt ("empty graph", the character sheet's tabs on 2026-12-03). Entries keep
    -- their order inside a stop and stops the order they first appear in; the adapter that
    -- split it is named once a session in the gaps.
    local function groupStops(snapshot)
        local order, byStop, last, again = {}, {}, nil, nil
        for _, entry in ipairs(snapshot.entries) do
            local stop = entry.stop or false
            if not byStop[stop] then byStop[stop] = {}; order[#order + 1] = stop
            elseif stop ~= last then again = again or stop end
            byStop[stop][#byStop[stop] + 1] = entry
            last = stop
        end
        if not again then return end
        local entries = {}
        for _, stop in ipairs(order) do
            for _, entry in ipairs(byStop[stop]) do entries[#entries + 1] = entry end
        end
        snapshot.entries = entries
        local gap = "stop met twice: " .. tostring(snapshot.key) .. "/" .. tostring(again)
        if host.recordGap and not n.gapsNoted[gap] then
            n.gapsNoted[gap] = true
            pcall(host.recordGap, gap)
        end
    end

    local function attach(snapshot)
        groupStops(snapshot)
        local changed = not n.snapshot or n.snapshot.context ~= snapshot.context
        if changed then n.leaving = nil end
        -- The screen that was up: the same one changed under the player's own press, or another.
        local previous = n.snapshot
        local landed = false
        if changed and previous and previous.key ~= snapshot.key and previous.openFresh then
            n.states[previous.key], n.stateContexts[previous.key] = nil, nil
        end
        if changed then n.search = nil end
        -- The other twin of the screen that was just up is the same screen in the other mode:
        -- no title again, and the entry only if the cursor is somewhere else.
        local before = changed and (n.snapshot and { key = n.snapshot.key, follow = n.snapshot.follow == true,
            focus = n.lastKey, at = host.time() } or n.lastScreen)
        local swap = before and before.key == snapshot.key and before.follow ~= (snapshot.follow == true)
            and host.time() - before.at <= TWIN_GRACE or false
        if changed then
            noteOpen(snapshot)
            if swap and before.state and not n.states[snapshot.key] then
                n.states[snapshot.key], n.stateContexts[snapshot.key] = before.state, before.context
            end
        end
        local fresh = changed and not n.states[snapshot.key]
        -- The same screen rebuilt in place (one roll with a bonus added): the cursor is kept.
        local rebuilt = changed and n.snapshot ~= nil and snapshot.rebuildScope ~= nil
            and n.snapshot.rebuildScope == snapshot.rebuildScope
        -- The same window with something in it changed: an item taken, a choice made, the Close button
        -- that comes a moment after the page (snapshot.scope: the window and what it shows). Its title
        -- is not said again, only what changed where the cursor stands.
        local inPlace = changed and not rebuilt and previous ~= nil and snapshot.scope ~= nil
            and previous.key == snapshot.key and previous.scope == snapshot.scope
        -- anew: what the window shows is another thing now (the next container, another letter), so it
        -- begins at its start, though it never closed.
        local reset = changed and not rebuilt and not inPlace
            and (snapshot.resetFocus and n.stateContexts[snapshot.key] ~= snapshot.context
                or snapshot.anew and n.scopes[snapshot.key] ~= nil and n.scopes[snapshot.key] ~= snapshot.scope)
        -- A prompt that opens fresh (openFresh) and comes up again while the last one is still on
        -- the screen, about something else (a new titleScope: a second reaction asked while the
        -- popup is up), is a new prompt: it opens on its own first choice. The cursor stayed on
        -- Confirm, greyed out with nothing chosen (blindadventurer, review of #3, 2026-12-19).
        reset = reset or (changed and not rebuilt and snapshot.openFresh and previous ~= nil
            and previous.key == snapshot.key and previous.titleScope ~= snapshot.titleScope)
        local oldKey = n.lastKey
        local oldEntry = n.snapshot and oldKey and entryFor(oldKey)
        local oldEntries = n.snapshot and n.snapshot.entries
        if changed then
            clearTooltips()
            if not n.skillsOpening or n.skillsOpening.scope ~= snapshot.respecSkillsScope then
                host.release()
            end
            n.waitingFocus = nil
            n.waitingTooltip = nil
            n.assigning = nil
            n.reader.clear()
            n.padBrowsed = nil
            n.focusUnheard = nil
            n.serial = n.serial + 1
            n.state = (not reset and n.states[snapshot.key]) or K.newState()
            n.states[snapshot.key] = n.state
            n.stateContexts[snapshot.key] = snapshot.context
            n.scopes[snapshot.key] = snapshot.scope
            n.graph = K.newGraph(makeRender, n.state)
            oldKey = nil
        end
        n.snapshot = snapshot
        n.context = snapshot.context .. "/" .. n.serial
        if not n.graph:rerender() or not n.graph:current() then
            detach(n.buildProblem and ("empty graph: " .. n.buildProblem) or "empty graph"); return
        end
        if snapshot.follow then
            -- The game owns the cursor on a controller screen; the graph sits where its focus is,
            -- unless the pad has walked the graph's own cursor on a screen with none (padBrowse).
            -- On a wheel the stick moved again takes the cursor back, and A goes to the game.
            -- The same on the party line (padPoint): the game's focus moved by anything else.
            if (snapshot.padUse or snapshot.padPoint) and snapshot.focusKey and snapshot.focusKey ~= n.followKey then
                n.padBrowsed = nil
            end
            if snapshot.focusKey and not n.padBrowsed then n.graph:focus(snapshot.focusKey) end
            n.pendingFocus = nil
            if changed or snapshot.focusKey ~= n.followKey then
                local focused = snapshot.focusKey and entryFor(snapshot.focusKey)
                local place = focused and focused.position
                trace("follow screen=" .. snapshot.key .. " key=" .. tostring(snapshot.focusKey)
                    .. " source=" .. tostring(snapshot.focusSource)
                    .. (place and (" place=" .. place.index .. "/" .. place.count
                        .. (place.row and (" row=" .. place.row .. " column=" .. place.column) or "")) or ""))
            end
            n.followKey = snapshot.focusKey
        else
            if (fresh or reset) and snapshot.initialKey then n.graph:focus(snapshot.initialKey) end
            if n.pendingFocus then
                n.graph:focus(n.pendingFocus)
                n.pendingFocus = nil
            end
            -- A screen that moves the player on as the game does (the action bar's variants deck:
            -- a click on Knowledge of the Ages puts its variants where the actions were) names the
            -- entry the cursor goes to, once: the cursor lands there when the entry is listed, and
            -- the player walks on from it. It is said as any move is.
            if snapshot.landKey and snapshot.landKey ~= n.landedKey and entryFor(snapshot.landKey) then
                n.graph:focus(snapshot.landKey)
                n.landedKey = snapshot.landKey
                landed = true
            elseif not snapshot.landKey then n.landedKey = nil end
        end
        n.active = true
        n.reason = nil
        local spoken
        if snapshot.passiveScope then
            local speech = snapshot.passiveSpeech
            -- Keep only the last record per screen family, so history/roll
            -- overlays do not make an unchanged conversation repeat on return.
            local previous = n.passiveSpeech[snapshot.key]
            if speech and (not previous or previous.scope ~= snapshot.passiveScope or previous.key ~= speech.key) then
                local line = speech.text
                -- A line told in parts (the roll's line, then its prompts) that kept its first part
                -- says only the parts it gained: a prompt the game shows a moment later.
                local said = previous and previous.scope == snapshot.passiveScope and previous.parts
                if speech.parts and said and said[1] == speech.parts[1] then
                    local known, gained = {}, {}
                    for _, part in ipairs(said) do known[part] = true end
                    for _, part in ipairs(speech.parts) do
                        if not known[part] then gained[#gained + 1] = part end
                    end
                    line = #gained > 0 and table.concat(gained, ". ") or nil
                end
                if line then host.speak(line, false); spoken = line end
                n.passiveSpeech[snapshot.key] = { scope = snapshot.passiveScope, key = speech.key, parts = speech.parts }
            elseif not speech then n.passiveSpeech[snapshot.key] = nil end
        end
        local key = n.state.curKey.key
        local currentText = K.leafText(n.graph:current())
        if n.reader.depth() > 0 then
            if key == n.tooltipKey then
                n.lastKey, n.lastText = key, currentText
                return -- the reader owns speech; the parent is only validated
            end
            n.reader.clear()
            renewContext()
        end
        -- In place, and the cursor on the row it was on: only what became of that row is said, further
        -- down, as of any row the cursor stays on.
        local stayed = inPlace and not swap and not snapshot.follow and oldEntry and oldEntry.key == key
            and oldEntry.label == entryFor(key).label
        if stayed then
            trace("in place screen=" .. snapshot.key .. " focus=" .. key)
            oldKey, n.titleScope = key, snapshot.titleScope
            host.perform(snapshot.context, key, "focus")
        end
        if changed and not stayed then
            if host.blackbox then host.blackbox("attach", { screen = snapshot.key, focus = key, entries = #snapshot.entries }) end
            local stopCounts, stopOrder = {}, {}
            for _, entry in ipairs(snapshot.entries) do
                local stop = tostring(entry.stop)
                if not stopCounts[stop] then stopCounts[stop] = 0; stopOrder[#stopOrder + 1] = stop end
                stopCounts[stop] = stopCounts[stop] + 1
            end
            for i, stop in ipairs(stopOrder) do stopOrder[i] = stop .. "=" .. stopCounts[stop] end
            trace("attach screen=" .. snapshot.key .. " focus=" .. key .. " stops=" .. table.concat(stopOrder, ",") .. " entries=" .. #snapshot.entries
                .. " options=" .. tostring(snapshot.optionCount) .. " realized=" .. tostring(snapshot.realizedCount))
            -- false: the screen has no title to say (a wheel whose page could not be named).
            local title = snapshot.title or (snapshot.settings and host.translate("h19d0ff4bgd4d3g4d93gbcdaga7e6a1b1f125", "Options") or host.translate("h7c03e707g0f8cg4bf2g8772g315774fc4fa4", "Main menu"))
            if snapshot.title == false then title = nil end
            -- What only informs is said as the screen opens (its title), not again each time the
            -- same screen changes under the player's own press: a trade's gold and prices after
            -- every buy, a reaction's event after choosing one. shortTitle stands in then; a
            -- new titleScope (another event, another reason the map refuses travel) is said whole.
            local again = previous ~= nil and previous.key == snapshot.key and n.titleScope == snapshot.titleScope
            if snapshot.shortTitleScope and previous and previous.shortTitleScope == snapshot.shortTitleScope
                and snapshot.shortTitle then
                title = snapshot.shortTitle ~= previous.shortTitle and snapshot.shortTitle or nil
            elseif snapshot.shortTitle and again then title = snapshot.shortTitle end
            n.titleScope = snapshot.titleScope
            -- A page the game goes on changing after one press (saidOncePerPress: a sale fills the
            -- trade's lists in up to three steps, 0.1 s apart, and each said the mode and the row
            -- again, 2026-12-28): once the press is answered, a step that leaves the cursor's row
            -- as it was is silent. The place in the list is no part of that: it moved from 80 to 81.
            local now = entryFor(key)
            local settling = again and snapshot.saidOncePerPress and not n.pressOwed and not snapshot.follow
                and previous.shortTitle == snapshot.shortTitle and oldEntry and now and oldEntry.key == key
                and oldEntry.stop == now.stop and oldEntry.label == now.label and oldEntry.value == now.value
                and oldEntry.reason == now.reason and oldEntry.enabled == now.enabled and oldEntry.selected == now.selected
            if settling then
                trace("settling screen=" .. snapshot.key .. " key=" .. key)
                n.lastKey, n.lastText = key, currentText
                -- The page is built fresh: put the game's hover back on the cursor.
                host.perform(snapshot.context, key, "focus")
            elseif swap then
                trace("twin screen=" .. snapshot.key .. " follow=" .. tostring(snapshot.follow == true)
                    .. " focus=" .. key .. " was=" .. tostring(before.focus))
                if key ~= before.focus then focusAndAnnounce(before.focus)
                else
                    n.lastKey, n.lastText = key, currentText
                    -- The keyboard twin is built fresh: put the game's hover back on the cursor.
                    if not snapshot.follow then host.perform(snapshot.context, key, "focus") end
                end
            elseif rebuilt and snapshot.quietRebuild then
                n.lastKey, n.lastText = key, currentText
            elseif rebuilt then
                -- Said only where the cursor now stands somewhere new: on the pad the game moved
                -- it (the bonus list opened or closed); on either device a bonus it rests on went
                -- from available to added. A row that vanished under the keyboard cursor (Roll
                -- Dice, once pressed) leaves the graph's guess unsaid.
                local now, was = entryFor(key), oldEntry and oldEntry.key
                -- On the keyboard the screen itself can move the cursor (landKey: the roll's
                -- result once it is in), and the new place is said as the pad's is.
                local moved = (snapshot.follow and snapshot.focusKey ~= nil or landed) and key ~= was
                local regrouped = key == was and now
                    and (oldEntry.stop ~= now.stop or oldEntry.label ~= now.label)
                -- A row that changed group away from the cursor is said with its new group: the
                -- bonus a press added while the game moved its cursor on. One row in and one out
                -- of the swap stop is a swap, said as one line (the roll's bonuses: one per party
                -- member, heard as a silent swap 2026-12-07).
                local stopOf, shifted, entered, left = {}, {}, {}, {}
                for _, entry in ipairs(oldEntries or {}) do stopOf[entry.key] = entry.stop end
                for _, entry in ipairs(snapshot.entries) do
                    local before = stopOf[entry.key]
                    if before and before ~= entry.stop and entry.label ~= "" then
                        if entry.stop == snapshot.swapStop then entered[#entered + 1] = entry
                        elseif before == snapshot.swapStop then left[#left + 1] = entry end
                        if entry.key ~= key then
                            local group = snapshot.stopTitles and snapshot.stopTitles[entry.stop]
                            shifted[#shifted + 1] = group and (group .. ". " .. entry.label) or entry.label
                        end
                    end
                end
                local swapped = #entered == 1 and #left == 1 and snapshot.swapFormat ~= nil
                    and host.format(snapshot.swapFormat[1], snapshot.swapFormat[2], left[1].label, entered[1].label)
                if swapped then shifted = {} end
                -- The passive line just said (the check, then its difficulty class) is not cut
                -- off by the cursor, nor said again where the cursor rests on it, or where the
                -- screen lands it there (the roll's result, said as it arrives).
                local heard = spoken and now and now.label ~= "" and spoken:find(now.label, 1, true)
                local said = (moved or regrouped) and not (heard and (landed or not moved))
                    and not (swapped and key == entered[1].key)
                if swapped then host.speak(swapped, not spoken) end
                if said then announce(nil, nil, oldEntry and oldEntry.stop, spoken ~= nil or swapped ~= false)
                else n.lastKey, n.lastText = key, currentText end
                if #shifted > 0 then host.speak(table.concat(shifted, ". "), not (said or spoken)) end
            elseif inPlace and not snapshot.follow then
                focusAndAnnounce(nil, nil, nil, oldEntry and oldEntry.stop)
            elseif snapshot.quietAttach then
                n.lastKey, n.lastText = key, currentText
                n.pendingBrowse = true
            else
                focusAndAnnounce(nil, title)
                -- A row still being realized is not said yet, so the press is not answered yet.
                if not n.waitingFocus then n.pressOwed = nil end
            end
        elseif n.waitingFocus then
            local pending = n.waitingFocus
            if pending.key ~= key then n.waitingFocus = nil
            elseif host.time() >= pending.deadline then
                n.waitingFocus = nil
                host.log("Timed out realizing setting: " .. key)
                host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
                n.lastKey, n.lastText = key, currentText
            else focusAndAnnounce(pending.from, pending.title, pending.deadline, pending.fromStop) end
        elseif n.focusUnheard and snapshot.follow and snapshot.focusKey then
            -- The game's cursor lands at last: said even where the graph already sat, with its
            -- stop when that is not the one the player last heard.
            local unheard = n.focusUnheard
            n.focusUnheard = nil
            announce(nil, nil, unheard.stop)
            -- The press that brought it back is answered: not weighed again as one that left the
            -- focus in place (2026-12-07: back on the cloak slot from the experience bar, said twice).
            if host.padNavPress then n.padPressSeen, n.padPressFrom = host.padNavPress(), nil end
        elseif n.focusUnheard and snapshot.follow and snapshot.titleStop then
            -- Still on nothing listed: the graph's own fallback entry is not the game's cursor,
            -- so neither its moves nor its state (a toggle turning "selected") are said. A screen
            -- that holds nothing (an empty container) says so after its title, once.
            local unheard = n.focusUnheard
            if snapshot.emptyText and not unheard.emptySaid then
                unheard.emptySaid = true
                host.speak(snapshot.emptyText, false)
            end
            n.lastKey, n.lastText = key, currentText
        elseif snapshot.quietUpdates then
            n.lastKey, n.lastText = key, currentText
        elseif n.leaving and n.leaving.context == snapshot.context and host.time() < n.leaving.deadline
            and oldKey == key and entryFor(key).enabled == false then
            -- The screen being closed (LEAVE_QUIET): its entry turning unavailable is not said as
            -- it goes. What was last said stays the measure, so past the wait it is compared again.
            n.leaving.unsaid = true
        elseif n.leaving and n.leaving.unsaid and oldKey == key and n.lastText ~= currentText
            and entryFor(key).enabled == false then
            -- Still up after the wait: the game did not close it, and its state is said after all.
            n.leaving = nil
            host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
            n.lastKey, n.lastText = key, currentText
        elseif oldKey == key and n.lastText ~= currentText and oldEntry
            and oldEntry.label == entryFor(key).label and oldEntry.role == entryFor(key).role then
            -- Staying on one control is state feedback, not a fresh landing.
            -- Compare semantic fields so surrounding labels/roles/positions do
            -- not repeat on each adjustment or native value update.
            local current, parts = entryFor(key), {}
            if oldEntry.value ~= current.value then parts[#parts + 1] = spokenValue(current.value) end
            if current.expandable and (oldEntry.expanded == true) ~= (current.expanded == true) then
                parts[#parts + 1] = K.hooks.expandedStateText(current.expanded == true)
            end
            if (oldEntry.selected == true) ~= (current.selected == true) then
                parts[#parts + 1] = (current.selected and host.translate("h46206b54gae33g4546ga5dfg13de4a4c66aa", "selected") or host.translate("NotSelected", "not selected"))
            end
            if (oldEntry.enabled ~= false) ~= (current.enabled ~= false) and not fading(current) then
                parts[#parts + 1] = (current.enabled == false and host.translate("Unavailableba691ba0", "unavailable") or host.translate("h76bfc212gcdd9g4c2ag899eg6bbeaf84f1e5", "available"))
            end
            if oldEntry.reason ~= current.reason and current.reason then
                parts[#parts + 1] = current.marks and gainedMarks(oldEntry.reason, current.reason)
                    or not current.marks and current.reason or nil
            end
            if #parts > 0 then host.speak(table.concat(parts, ", "), true) end
            traceValue(current)
            n.lastKey, n.lastText = key, currentText
            -- The game answered the press on this row (a carousel turns, its focus stays): no end
            -- of a list to say again. Weighed as one, it read the whole row a scan after its new
            -- value and cut it off, on every class and race (heard 2026-12-11).
            if snapshot.follow and host.padNavPress then n.padPressSeen, n.padPressFrom = host.padNavPress(), nil end
        elseif snapshot.follow and not snapshot.focusKey and oldKey ~= key and oldEntry and not entryFor(oldKey) then
            -- The entry under the game's cursor is gone (an item taken) and the game's focus is on
            -- nothing listed: the graph's fallback is a guess (an action prompt, the other side),
            -- so nothing is said until the game's cursor lands.
            n.focusUnheard = n.focusUnheard or { stop = oldEntry.stop }
            n.lastKey, n.lastText = key, currentText
        elseif oldKey ~= key or n.lastText ~= currentText then
            announce(oldKey)
        end
        -- A d-pad press the game answers without moving its focus (one element, an end it does
        -- not wrap past; it still clicks) says the element again. The press is weighed on the
        -- frame after the one that saw it, so a focus the game moves a frame late is a move.
        if snapshot.follow and host.padNavPress then
            local serial, button = host.padNavPress()
            if changed then n.padPressSeen, n.padPressFrom = serial, nil
            elseif serial ~= n.padPressSeen then
                n.padPressSeen, n.padPressFrom = serial, (oldKey == key) and key or nil
                n.padPressButton = button
            elseif n.padPressFrom then
                local from = n.padPressFrom
                n.padPressFrom = nil
                if from == key and oldKey == key and snapshot.focusElsewhere then
                    -- The game's cursor is on one of its own empty anchors, where it parks at a
                    -- screen's edge, not on the row the graph last said: repeating that row told the
                    -- player the cursor was still there (heard 2026-12-07 as a trap in the trade
                    -- window), and "no focus" there sounded like an empty field (heard the same
                    -- evening). It stays silent, as an edge does; its next landing is said with its group.
                    trace("pad press with the game's focus on nothing listed, key=" .. key)
                    local entry = entryFor(key)
                    n.focusUnheard = n.focusUnheard or { stop = entry and entry.stop }
                elseif from == key and oldKey == key then
                    trace("pad press left the focus on key=" .. key)
                    -- Up at the first row under a stop the game's cursor never reaches (the roll's
                    -- check and difficulty class, padHead) says that stop instead.
                    local head = {}
                    if n.padPressButton == "DPadUp" and snapshot.padHead then
                        local previous
                        for _, entry in ipairs(snapshot.entries) do
                            if entry.key == key then break end
                            previous = entry
                        end
                        if previous and previous.stop == snapshot.padHead then
                            for _, entry in ipairs(snapshot.entries) do
                                if entry.stop == snapshot.padHead and entry.label ~= "" then head[#head + 1] = entry.label end
                            end
                        end
                    end
                    if #head > 0 then host.speak(table.concat(head, ". "), true)
                    else announce(nil) end
                end
            end
        end
    end

    local function publish()
        if not n.active then return end
        -- A controller screen is driven by the game; the graph takes no keys there, nor on a
        -- keyboard screen up before the extender has seen a keyboard key (host.snapshot).
        if n.snapshot.follow or n.snapshot.awaitingKeys then return end
        local keys = {}
        local entry = entryFor(n.state.curKey.key)
        -- An entry that hands the keys to the world layer (the journal's map cursor, 2026-12-20):
        -- the graph keeps only Tab, which leaves it, and Escape, which closes the screen. Ctrl+F1
        -- goes too, so the world names its own keys there. The native tables ask the graph first,
        -- so whatever it does not hold here reaches the world's chords.
        if n.reader.depth() == 0 and entry and entry.worldKeys then
            local own = { "TAB" }
            if n.snapshot.back then own[#own + 1] = "ESCAPE" end
            n.typing = false
            if not host.publish(n.context, own, {}, false) then detach("input policy unavailable") end
            return
        end
        -- Some screens bind UILeft/UIRight to game-owned controls with their
        -- own pressed events and sounds. Let the real keys reach those handlers;
        -- the next snapshot reads and announces the resulting selection.
        local nativeAdjust = n.reader.depth() == 0 and entry and entry.nativeAdjust and entry.enabled ~= false
        local nativeEdit = n.reader.depth() == 0 and entry and entry.nativeEdit and entry.enabled ~= false
        local nativeSpace = n.reader.depth() == 0 and entry and entry.stop == "line" and n.snapshot.nativeSpace
        for _, key in ipairs(BASE_KEYS) do
            if (not nativeEdit or key == "TAB") and not (nativeAdjust and (key == "LEFT" or key == "RIGHT"))
                and not (nativeSpace and key == "SPACE") then
                keys[#keys + 1] = key
            end
        end
        -- Letters search the cursor's stop, except in a text field, in the tooltip reader and
        -- on a screen that keeps them (snapshot.noTypeAhead). While a search stands, Escape ends
        -- it, and Backspace right after a letter takes that letter back.
        local typing = canSearch() and n.reader.depth() == 0 and entry ~= nil and not nativeEdit
            and not n.snapshot.noTypeAhead
        local searching = typing and searchStands()
        if n.snapshot.back or n.reader.depth() > 0 or searching then keys[#keys + 1] = "ESCAPE" end
        if n.reader.depth() == 0 and entry and entry.assignKey and entry.enabled ~= false and not nativeEdit then
            for _, key in ipairs(ASSIGN_KEYS) do keys[#keys + 1] = key end
            -- While a key is being chosen, the number keys and Backspace are the graph's.
            if n.assigning and n.assigning.key == entry.key then
                for key in pairs(NUMBER_KEYS) do keys[#keys + 1] = key end
                if not entry.secondary then keys[#keys + 1] = "BACKSPACE" end
                if not n.snapshot.back then keys[#keys + 1] = "ESCAPE" end
            end
        end
        -- Backspace is the graph's right click: owned only where the entry has one.
        if searching or (n.reader.depth() == 0 and entry and entry.secondary and entry.enabled ~= false and not nativeEdit) then
            keys[#keys + 1] = "BACKSPACE"
        end
        n.typing = typing
        -- Ctrl+F1 names the keys; Ctrl+Up/Down is owned only where the current stop has zones to jump between.
        local ctrlKeys = { "F1" }
        -- Ctrl+Tab goes to the next open mod window (a11y-graph-imgui).
        if n.snapshot.switchKey and n.reader.depth() == 0 then ctrlKeys[#ctrlKeys + 1] = "TAB" end
        if n.reader.depth() == 0 and entry and entry.region and not nativeEdit then
            ctrlKeys[#ctrlKeys + 1] = "UP"; ctrlKeys[#ctrlKeys + 1] = "DOWN"
        end
        if not host.publish(n.context, keys, ctrlKeys, typing) then detach("input policy unavailable") end
    end

    -- The search by typing (2026-12-18), as Wrath Access has it. Each letter joins what was
    -- typed and the cursor goes to the best entry of its stop that it finds; the same letter
    -- again and again walks every entry it finds. While the search stands, Up and Down walk
    -- its hits and Escape ends it, said. Right after a letter (s.typing) Space is typed when
    -- the entry under the cursor still fits with a space, and Backspace takes the last letter
    -- back. Otherwise Space opens the hit's tooltip and the search stays, so Space, Down,
    -- Space reads hit after hit; and Backspace ends it without a word and does its own job,
    -- as any other key does (review of #2, 2026-12-20: after the end of a timed search,
    -- unheard, a Backspace meant for a letter opened the right-click menu).
    local function endSearch(said)
        if not n.search then return end
        n.search = nil
        if said then host.speak(host.translate("TypeAheadCleared", "Search cleared"), true) end
    end
    local function showHit(before)
        local key = n.search.hits[n.search.at]
        n.search.since = host.time()
        n.graph:focus(key)
        clearTooltips()
        n.waitingTooltip = nil
        n.pendingBrowse = nil
        focusAndAnnounce(n.state.curKey.key ~= before and before or nil)
        n.search.key = n.state.curKey.key
    end
    -- units: what was typed, one typed letter each ("ß" is one, folded to "ss"), so Backspace
    -- takes back a whole letter. keep: the entry to stay on when the search still finds it.
    local function search(units, before, stop, keep)
        local typed = table.concat(units)
        local hits = searchHits(typed, stop)
        if #hits == 0 then
            host.speak(host.format("TypeAheadNoMatch", "No match: %s", typed), true)
            return false
        end
        local at = 1
        for i, key in ipairs(hits) do if key == keep then at = i; break end end
        n.search = { typed = typed, units = units, hits = hits, at = at, stop = stop, context = n.snapshot.context,
            since = host.time() }
        showHit(before)
        return true
    end
    local function typeLetter(letter, before, entry, keep)
        local ok, folded = pcall(fold, letter)
        if not ok or folded == "" then return end
        local standing = n.search
        -- One letter over and over: the next entry it finds, round and round. What was typed
        -- stays that one letter. The hits are read again, as Up and Down read them: the list
        -- may have been rebuilt since the search began, and a letter kept on the old hits stuck
        -- on one entry and never reached a new one (review of #2, 2026-12-21).
        if standing and standing.letter == folded then
            standing.hits = searchHits(standing.typed, standing.stop)
            if #standing.hits == 0 then endSearch(true); return end
            local here = 0
            for i, hit in ipairs(standing.hits) do if hit == before then here = i; break end end
            standing.at = (here > 0 and here or standing.at) % #standing.hits + 1
            standing.since = host.time()
            showHit(before)
            standing.typing = true
            return
        end
        local units = {}
        -- After walking one letter's entries, another letter goes on from that one letter.
        if standing and standing.letter then units = { standing.letter }
        elseif standing then for i, unit in ipairs(standing.units) do units[i] = unit end end
        units[#units + 1] = folded
        -- A letter that finds nothing leaves the search as it stood, its walking letter too,
        -- and keeps it standing: the player is still typing.
        if search(units, before, entry.stop, keep) then
            if not standing then n.search.letter = folded end
            n.search.typing = true
        elseif standing then standing.since = host.time(); standing.typing = true end
    end

    local function readerKey(key)
        local depth = n.reader.depth()
        n.reader.key(key)
        if n.reader.depth() ~= depth then
            renewContext()
            if n.reader.depth() == 0 then
                clearTooltips()
                announce(nil)
            end
        end
    end

    -- Ctrl+F1: the keys that work on the current entry, from what the graph takes there. The
    -- arrows are left out: moving is the same everywhere.
    local function sayKeys()
        local lines = {}
        local function add(key, fallback) lines[#lines + 1] = host.translate(key, fallback) end
        if n.reader.depth() > 0 then
            add("KeysReader", "Space, follow the line's reference. Escape, back")
        else
            local entry = entryFor(n.state.curKey.key)
            local usable = entry and entry.enabled ~= false
            if usable and entry.nativeEdit then add("KeysEdit", "Typing goes to the field, Tab leaves it")
            else
                if usable and entry.activate then add("KeysEnter", "Enter, activate") end
                if usable and entry.secondary then add("KeysBackspace", "Backspace, right click") end
                if usable and entry.assignKey then
                    -- The key left of Enter, said as printed on the player's keyboard (a11y-lang).
                    local key = host.keyWord and host.keyWord("BACKSLASH", "KeyBackslash", "Backslash")
                        or host.translate("KeyBackslash", "Backslash")
                    lines[#lines + 1] = host.format("KeysNumberKey", "%s, put it on a number key", key)
                end
                if usable and (entry.adjust or entry.nativeAdjust) then add("KeysAdjust", "Left and Right, change the value") end
                if not (entry and entry.stop == "line" and n.snapshot.nativeSpace) then add("KeysSpace", "Space, tooltip") end
                if entry and entry.region then add("KeysZones", "Ctrl+Up and Ctrl+Down, jump between zones") end
            end
            if #n.graph:stopsOf() > 1 then add("KeysTab", "Tab and Shift+Tab, next and previous part of the screen") end
            if n.snapshot.back then add("KeysEscape", "Escape, back") end
            if n.typing then
                add("KeysLetters", "Letters, search this part of the screen. Escape ends the search")
            end
            if n.snapshot.switchKey then add("KeysSwitchWindow", "Ctrl+Tab, next mod window") end
        end
        host.speak(table.concat(lines, ". "), true)
    end

    -- The rows of a page, whatever state they are in, and whether a page has none but these: one
    -- that is closing only loses rows, another page brings its own.
    local CLOSING = 1000
    local function rowKeys(snapshot)
        local keys = {}
        for _, entry in ipairs(snapshot.entries) do keys[entry.key] = true end
        return keys
    end
    local function onlyThese(snapshot, keys)
        for _, entry in ipairs(snapshot.entries) do if not keys[entry.key] then return false end end
        return true
    end
    -- The page whose own Close was pressed, as it was before (closing), on its way out. One with another
    -- way back is no page fading: a panel over it was closed (the respec's Skills), and it goes on.
    local function goingOut(snapshot, closing)
        if snapshot.key ~= closing.key or not onlyThese(snapshot, closing.rows) then return false end
        if snapshot.back ~= nil and snapshot.back ~= closing.back then return false end
        return snapshot.context ~= closing.context or #snapshot.entries < closing.count
    end

    local function operate(key, shift, ctrl, letter)
        if ctrl and key == "F1" then sayKeys(); return false end
        if n.search and not searchStands() then n.search = nil end
        -- The tooltip reader opened on a hit takes the keys; the search waits behind it.
        if letter or (n.search and n.reader.depth() == 0) then
            local before = n.state.curKey.key
            local entry = entryFor(before)
            if letter then
                -- As any other key, it gives up choosing a number key.
                n.assigning = nil
                if entry and n.typing then typeLetter(letter, before, entry) end
                return false
            end
            if key == "ESCAPE" then endSearch(true); return false end
            -- Space is typed only when the entry under the cursor still fits with it, and the
            -- cursor stays there: a space found anywhere else ("з" on "Зелье лечения", then the
            -- "з " that ends "Глаз") jumped to another entry (review of #2, 2026-12-21).
            local s = n.search
            if key == "SPACE" and s.typing and entry then
                local fits = false
                for _, hit in ipairs(searchHits((s.letter or s.typed) .. " ", s.stop)) do
                    if hit == before then fits = true; break end
                end
                if fits then
                    typeLetter(" ", before, entry, before)
                    return false
                end
            end
            if key == "SPACE" then s.typing = false
            elseif key == "BACKSPACE" and s.typing then
                local units = {}
                for i = 1, #n.search.units - 1 do units[i] = n.search.units[i] end
                if #units == 0 then endSearch(true)
                else
                    -- The shorter search still finds the entry the cursor is on: it stays there.
                    local stop = n.search.stop
                    n.search = nil
                    search(units, before, stop, before)
                    if n.search then n.search.typing = true end
                end
                return false
            elseif (key == "UP" or key == "DOWN") and not ctrl then
                -- The hits are read again: the stop may have been rebuilt since (an item used up).
                local s = n.search
                s.hits = searchHits(s.typed, s.stop)
                if #s.hits == 0 then endSearch(true); return false end
                local here = 0
                for i, hit in ipairs(s.hits) do if hit == before then here = i; break end end
                local at = (here > 0 and here or s.at) + (key == "UP" and -1 or 1)
                s.at = math.max(1, math.min(#s.hits, at))
                s.letter = nil
                s.typing = false
                showHit(before)
                return false
            else endSearch(false) end
        end
        if n.reader.depth() > 0 then
            readerKey(key)
            return false
        end
        local before = n.state.curKey.key
        local entry = entryFor(before)
        if not entry then return end
        if key ~= "UP" and key ~= "DOWN" then n.pendingBrowse = nil end
        -- Choosing a number key for the entry: a number key places it, Backspace takes it off
        -- every number key, Escape gives up; any other key gives up and does what it does.
        local assigning = n.assigning
        n.assigning = nil
        if assigning and assigning.key == before and assigning.context == n.snapshot.context
            and host.time() < assigning.deadline then
            local number = NUMBER_KEYS[key]
            if number or key == "BACKSPACE" or key == "ESCAPE" then
                if key == "ESCAPE" then host.speak(host.translate("NumberKeyCancelled", "Cancelled"), true); return false end
                host.release()
                n.serial = n.serial + 1
                if not host.perform(n.snapshot.context, before, "assign", number or 0) then
                    host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
                end
                return true
            end
        end
        if (key == "BACKSLASH" or key == "NONUSHASH") and entry.assignKey and entry.enabled ~= false then
            n.assigning = { key = before, context = n.snapshot.context, deadline = host.time() + ASSIGN_WAIT }
            host.speak(host.translate("NumberKeyChoose", "Press a number key. Backspace takes it off its keys, Escape cancels"), true)
            return false
        end
        if entry.nativeEdit and entry.enabled ~= false and key ~= "TAB" and key ~= "ESCAPE" then return false end
        if ctrl and key == "TAB" and n.snapshot.switchKey then
            host.release()
            n.serial = n.serial + 1
            n.lastScan = -math.huge
            if not host.perform(n.snapshot.context, n.snapshot.switchKey, "activate") then
                host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
            end
            return true
        end
        if ctrl then
            if (key == "UP" or key == "DOWN") and entry.region then
                n.pendingBrowse = nil
                n.graph:moveRegion(key == "UP" and -1 or 1)
                if n.state.curKey.key ~= before then
                    clearTooltips()
                    n.waitingTooltip = nil
                    focusAndAnnounce(before)
                end
            end
            return false
        end
        local action, direction
        if key == "UP" or key == "DOWN" then
            if n.pendingBrowse then
                n.pendingBrowse = nil
                focusAndAnnounce(nil)
                return false
            end
            n.graph:move(key == "UP" and "up" or "down")
        elseif key == "LEFT" or key == "RIGHT" then
            if entry.nativeAdjust then return false end -- discard any formerly captured arrow
            direction = key == "LEFT" and -1 or 1
            if entry.expandable or entry.parent then
                -- Trees follow the screen's real state: Right on a collapsed header and
                -- Left on an expanded one press its control; otherwise descend/ascend.
                direction = nil
                if entry.expandable and entry.expanded ~= (key == "RIGHT") then
                    action = key == "RIGHT" and "expand" or "collapse"
                elseif key == "RIGHT" then n.graph:treeRight()
                else n.graph:treeLeft() end
            elseif entry.adjust and entry.enabled ~= false then action = "adjust"
            else
                n.graph:move(direction == -1 and "left" or "right")
                -- A locked list or slider: the press is answered, as Enter is.
                if entry.adjust and n.state.curKey.key == before then
                    host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
                end
            end
        elseif key == "HOME" or key == "END" then
            n.graph:moveToEdge(key == "HOME" and "up" or "down")
        elseif key == "TAB" then
            local stops, current = n.graph:stopsOf(), n.graph:currentStop()
            for i, stop in ipairs(stops) do
                if stop == current then
                    local nextIndex = ((i - 1 + (shift and -1 or 1)) % #stops) + 1
                    n.graph:focusStop(stops[nextIndex]); break
                end
            end
        elseif key == "RETURN" or key == "KP_ENTER" then
            -- The page that is open already: the game takes no press on its button.
            if entry.activate and entry.current then
                host.speak(host.translate("h46206b54gae33g4546ga5dfg13de4a4c66aa", "selected"), true)
            elseif entry.activate and entry.enabled ~= false then action = "activate"
            elseif entry.activate then
                -- The press is answered: silence sounded like a key that was not heard.
                host.speak(entry.selected and host.translate("h46206b54gae33g4546ga5dfg13de4a4c66aa", "selected")
                    or host.translate("Unavailableba691ba0", "unavailable"), true)
            end
        elseif key == "BACKSPACE" then
            if entry.secondary and entry.enabled ~= false then action = "secondary" end
        elseif key == "ESCAPE" and n.snapshot.back then
            before, action = n.snapshot.back, "activate"
        elseif key == "SPACE" then
            if n.snapshot.nativeSpace and entry.stop == "line" then return false end
            n.graph:tooltip()
        end
        if action then
            n.waitingTooltip = nil
            -- Consume the rest of this burst before entering a handler that can
            -- replace the UI. The next tick resolves fresh controls and state.
            n.serial = n.serial + 1
            local scope = n.snapshot.respecSkillsScope
            if scope and action == "activate" and before == "ability/editSkillsButton" then
                -- Discard the old key burst but keep Escape during the change to Skills.
                local context = n.snapshot.context .. "/skills-opening/" .. n.serial
                if host.publish(context, SKILLS_OPEN_KEYS) then
                    n.skillsOpening = { context = context, scope = scope, deadline = host.time() + SKILLS_OPEN_WAIT }
                else host.release() end
            else host.release() end
            if action == "activate" and entry.stop == "tabs" and before == entry.key then n.pendingFocus = before end
            local dispatched = host.perform(n.snapshot.context, before, action, direction, shift)
            n.pressOwed = dispatched and true or n.pressOwed
            if n.skillsOpening and not dispatched then
                n.skillsOpening = nil
                publish()
            end
            trace("action=" .. action .. " screen=" .. n.snapshot.key .. " key=" .. before
                .. " dispatched=" .. tostring(dispatched))
            n.closing = nil
            if dispatched then
                n.pressed = { key = before, back = before == n.snapshot.back, at = host.time() }
                if action == "activate" and n.pressed.back then
                    n.closing = { rows = rowKeys(n.snapshot), count = #n.snapshot.entries, context = n.snapshot.context,
                        key = n.snapshot.key, back = before, at = n.pressed.at }
                end
            end
            if dispatched and action == "activate" and before == n.snapshot.back then
                n.leaving = { context = n.snapshot.context, deadline = host.time() + LEAVE_QUIET }
            end
            -- The live test's journal: every press and whether the game took it (focus moves are
            -- not presses and are left out).
            if host.playtest and action ~= "focus" then
                local pressed = entryFor(before)
                host.playtest("activate", { screen = n.snapshot.key, key = before, action = action,
                    label = pressed and pressed.label, ok = dispatched and true or false })
            end
            n.lastScan = -math.huge
            if not dispatched then
                host.log("Action unavailable: " .. before)
                host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
            end
            return true
        end
        if n.state.curKey.key ~= before then
            clearTooltips()
            n.waitingTooltip = nil
            focusAndAnnounce(before)
        elseif n.snapshot.repeatNavigation and (key == "UP" or key == "DOWN" or key == "HOME" or key == "END" or key == "TAB") then
            focusAndAnnounce(nil)
        end
        return false
    end

    -- "What can I press": the entries whose value is a pad button, in screen order.
    local function promptLines()
        local said = {}
        for _, entry in ipairs(n.snapshot.entries) do
            if host.isPadButton(entry.value) then
                local line = host.format("PadPrompt", "%s, %s", entry.label, entry.value)
                if entry.enabled == false then line = line .. ", " .. host.translate("Unavailableba691ba0", "unavailable") end
                said[#said + 1] = line
            end
        end
        return said
    end
    local function sayPrompts()
        local said = promptLines()
        host.speak(#said > 0 and table.concat(said, ". ") or host.translate("NoPrompts", "No prompts"), true)
    end
    -- Both triggers: the prompts, then the layer's own buttons here (the reader's while it is open).
    local function sayPadKeys()
        local view = host.translate("PadView", "View button")
        local said
        if n.reader.depth() > 0 then
            said = { host.format("KeysPadReaderOpen", "%s, follow the line's reference. B, back", view) }
        else
            said = promptLines()
            said[#said + 1] = host.format("KeysPadReader", "%s, tooltip reader", view)
            said[#said + 1] = host.format("KeysPadGameBack", "%s + Y, the game's own %s", view, view)
        end
        host.speak(table.concat(said, ". "), true)
    end

    local function padOperate(chord)
        trace("pad chord=" .. chord .. " screen=" .. n.snapshot.key .. " reader=" .. n.reader.depth())
        if chord == pad.prompts then sayPrompts(); return end
        if chord == pad.keyHelp then sayPadKeys(); return end
        if chord == pad.gameBack then
            if pad.back and host.padTap then host.padTap(pad.back) end
            return
        end
        if n.reader.depth() > 0 then
            -- Back inside the reader follows the line's reference, as Space does.
            local key = chord == pad.open and "SPACE" or pad.keys[chord]
            if key then readerKey(READER_KEY[key] or key) end
            return
        end
        -- A screen whose tooltip the game shows better pinned (the radial, on R3) names that
        -- button, and Back presses it: Back stays the key for a tooltip, as on the game's pages.
        local pin = n.snapshot.padPin and P.padButtons and P.padButtons[n.snapshot.padPin]
        -- A slot the d-pad reached is not under the stick: the game has nothing to pin, so its
        -- description opens in the reader, as Space opens it on the keyboard bar.
        if chord == pad.open and pin and host.padTap and not n.padBrowsed then
            host.padTap(pin)
            return
        end
        if chord == pad.open then
            n.waitingTooltip = nil
            n.graph:tooltip()
            return
        end
        -- A wheel the stick turns (the quick menu): the d-pad steps it, up and left back, down and
        -- right on; the game's follow says the item it lands on.
        local key, entry = pad.keys[chord], entryFor(n.state.curKey.key)
        if n.snapshot.padStep and PAD_STEP[key] then
            host.perform(n.snapshot.context, n.snapshot.padStep, "step", PAD_STEP[key])
            return
        end
        -- A button on the row the d-pad reached: the game's own command for it with that row.
        local useButton = padUseButton(chord)
        local useKey = useButton and padUseKey()
        if useKey then
            trace("pad use key=" .. useKey .. " button=" .. useButton)
            if not host.perform(n.snapshot.context, useKey, "use", useButton) then
                host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
            end
            return
        end
        -- A screen with no cursor of its own (the dialogue history): the d-pad walks the graph's.
        -- On a wheel left and right step too, as up and down.
        -- A screen whose entries stand in rows (padRows, the party line) walks them with left and right.
        if n.snapshot.padUse and (key == "LEFT" or key == "RIGHT") then key = key == "LEFT" and "UP" or "DOWN" end
        if padBrowseKey(key) and entry and entry.stop == n.snapshot.padBrowse then
            local before = entry.key
            n.padBrowsed = true
            n.graph:move(key:lower())
            if n.state.curKey.key ~= before then announce(before)
            elseif n.snapshot.repeatNavigation then announce(nil) end
        end
    end

    -- Published only on a followed screen, and only while the chords are switched on.
    local function padPublish()
        if not (pad and n.active and n.snapshot.follow and host.padAvailable and host.padAvailable()) then
            releasePad()
            return
        end
        local chords = { pad.open, pad.gameBack, pad.prompts, pad.keyHelp }
        for chord, key in pairs(pad.keys) do
            if n.reader.depth() > 0 or (n.snapshot.padBrowse and padBrowseKey(key))
                or (n.snapshot.padStep and PAD_STEP[key]) or (n.snapshot.padUse and PAD_STEP[key]) then
                chords[#chords + 1] = chord
            end
        end
        if padUseKey() and P.padButtons then
            for _, name in ipairs(n.snapshot.padUseButtons or { "A" }) do
                if P.padButtons[name] then chords[#chords + 1] = P.padChord(name) end
            end
        end
        n.padContext = "graph/pad/" .. n.context
        if not host.padPublish(n.padContext, chords) then n.padContext = nil end
    end

    local function padDrain()
        local events = {}
        if not n.padContext then return events end
        for _ = 1, 32 do
            local context, chord = host.padPoll()
            if not context then break end
            events[#events + 1] = { context = context, chord = chord }
        end
        return events
    end

    function n.tick()
        local ok, err = pcall(function()
            local context, key, shift, ctrl, letter = host.poll()
            local pads = padDrain()
            local now = host.time()
            if key or #pads > 0 or now - n.lastScan >= 100 then
                -- A press reads the screen whole, now and while the game answers it (host.snapshot).
                if (key or #pads > 0) and host.inputSeen then host.inputSeen(now) end
                local snapshot, reason = host.snapshot()
                n.lastScan = now
                if not snapshot then detach(reason); return end
                local attachDelay = snapshot.attachDelay
                -- A page fades out after its own Close was pressed and shows its rows once more with
                -- that button disabled (Examine, 0.4 s): its context is another one by that, and the
                -- closing page was announced again (the player's log and live, 2026-12-25). One that
                -- stays open is announced after all.
                -- Its rows go one after the other too, and the cursor fell from one to the next, each
                -- said: the appearance page after Back, twice in the player's log of 2026-12-28.
                local closing = n.closing
                if closing and now - closing.at < CLOSING and goingOut(snapshot, closing) then
                    n.active = false
                    host.release()
                    releasePad()
                    return
                elseif closing and (now - closing.at >= CLOSING or snapshot.context ~= closing.context) then n.closing = nil end
                -- A dismissed confirmation can expose the old parent for a
                -- few frames before loading replaces it. Settle that parent
                -- before announcing it or claiming its input again.
                if n.snapshot and n.snapshot.modal and not snapshot.modal then
                    attachDelay = math.max(attachDelay or 0, 250)
                end
                if attachDelay and (not n.snapshot or n.snapshot.context ~= snapshot.context) then
                    local keys = {}
                    for _, entry in ipairs(snapshot.entries) do keys[#keys + 1] = entry.key end
                    local signature = snapshot.context .. "|" .. table.concat(keys, "|")
                    if not n.pendingAttach or n.pendingAttach.signature ~= signature then
                        n.pendingAttach = { signature = signature, since = now }
                    end
                    if now - n.pendingAttach.since < attachDelay then
                        n.active = false
                        host.release()
                        releasePad()
                        return
                    end
                end
                n.pendingAttach = nil
                attach(snapshot)
            end
            if not n.active then return end
            -- The page still stands: the button its own press turned off is told after all.
            local off = n.lastScan == now and n.turnedOff
            if off and now >= off.at then
                n.turnedOff = nil
                local entry = n.state.curKey.key == off.key and entryFor(off.key)
                if entry and entry.enabled == false then host.speak(host.translate("Unavailableba691ba0", "unavailable"), true) end
            end
            local opening = n.skillsOpening
            if opening then
                local sameRespec = n.snapshot.respecSkillsScope == opening.scope
                local hasSkills = sameRespec and n.snapshot.modal
                -- A press can arrive while the new panel is being read and focused.
                if not key and hasSkills then context, key = host.poll() end
                if not sameRespec or hasSkills or host.time() >= opening.deadline then n.skillsOpening = nil end
                if key == "ESCAPE" and context == opening.context and sameRespec then
                    trace("Escape during Respec Skills opening: " .. tostring(hasSkills and n.snapshot.back or "unavailable"))
                    if hasSkills and n.snapshot.back then
                        if operate(key, false, false) then return end
                    else
                        host.speak(host.translate("Unavailableba691ba0", "unavailable"), true)
                    end
                end
                if n.skillsOpening then
                    if not host.publish(opening.context, SKILLS_OPEN_KEYS) then detach("input policy unavailable") end
                    return
                end
            end
            if key and context == n.context then
                if operate(tostring(key), shift, ctrl, letter) then return end
            end
            for _, event in ipairs(pads) do
                -- A chord from before the reader opened or closed belongs to the old scope.
                if not n.active or event.context ~= n.padContext or n.padContext ~= "graph/pad/" .. n.context then break end
                padOperate(event.chord)
            end
            -- The wait for a number key lets the number keys go when its time is up.
            if n.assigning and now >= n.assigning.deadline then
                if n.snapshot and n.assigning.context == n.snapshot.context then
                    host.speak(host.translate("NumberKeyCancelled", "Cancelled"), true)
                end
                n.assigning = nil
            end
            local pending = n.waitingTooltip
            if pending then
                if pending.context ~= n.snapshot.context or pending.key ~= n.state.curKey.key then n.waitingTooltip = nil
                elseif now > pending.requestedAt then openTooltip(pending.key, pending.deadline) end
            end
            local depth = n.reader.depth()
            n.reader.tick()
            if n.reader.depth() ~= depth then renewContext() end
            publish()
            padPublish()
        end)
        -- The interface was held past the extender's wait (a mod's UI handler waiting on Lua,
        -- 2026-12-12): nothing is wrong with the screen; this update only skips it.
        if not ok and tostring(err):find("interface is busy", 1, true) then return end
        if not ok then
            detach("adapter error")
            if n.lastError ~= tostring(err) then host.log(err); n.lastError = tostring(err) end
        else n.lastError = nil end
    end
    function n.start()
        if n.subscription then return true end
        host.release()
        n.subscription = assert(host.subscribe(n.tick), "Graph Tick subscription failed")
        return true
    end
    function n.stop()
        if n.subscription then host.unsubscribe(n.subscription); n.subscription = nil end
        detach()
        n.states = {}
        n.stateContexts = {}
        n.open, n.widgetOf, n.scopes, n.emptySince = {}, {}, {}, nil
    end
    -- The focused entry when it hands the keys to the world (entry.worldKeys), else nil.
    function n.worldKeysEntry()
        if not n.active or not n.snapshot or n.snapshot.follow or n.reader.depth() ~= 0 or not n.state or not n.state.curKey then return nil end
        local entry = entryFor(n.state.curKey.key)
        return entry and entry.worldKeys and entry or nil
    end
    -- Escape's own action from outside the graph: the page's back entry, run as the key runs it.
    function n.back()
        if not n.active or not n.snapshot or n.snapshot.follow then return false, "no screen" end
        if not n.snapshot.back then return false, "no back" end
        host.release()
        local ok = host.perform(n.snapshot.context, n.snapshot.back, "activate")
        n.lastScan = -math.huge
        if ok then return true end
        return false, "refused"
    end
    -- An entry of the screen up, run as Enter runs it, for the world layer's map cursor (Enter on
    -- a waypoint travels by the waypoint row). Its refusal is a reason: no screen, no such row,
    -- a row the game greys out, or the row's own refusal.
    function n.activateWhere(test)
        if not n.active or not n.snapshot or n.snapshot.follow then return false, "no screen" end
        for _, entry in ipairs(n.snapshot.entries) do
            if test(entry) then
                if entry.enabled == false then return false, "disabled", entry end
                if not entry.activate then return false, "not activatable", entry end
                if host.perform(n.snapshot.context, entry.key, "activate") then return true, nil, entry end
                return false, "refused", entry
            end
        end
        return false, "missing"
    end
    function n.status()
        return { active = n.active, screen = n.snapshot and n.snapshot.key, follow = n.snapshot and n.snapshot.follow,
            focus = n.state and n.state.curKey and n.state.curKey.key, error = n.lastError, reason = n.reason,
            tooltipDepth = n.reader.depth(), tooltipFocus = n.reader.focus(), pad = n.padContext }
    end
    return n
end

local instance
function M.start()
    if not Ext.Graph then return false end
    if not instance then instance = M.new(_G.GraphHost, _G.GraphCore, nil, _G.WorldKeys) end
    return instance.start()
end
function M.stop() if instance then instance.stop(); instance = nil end end
-- Owns the keyboard: a keyboard screen. Speaks: any screen the graph reads, including one it
-- follows on the controller, where the legacy pad reader must stay quiet.
function M.owns()
    return instance and instance.active and not instance.snapshot.follow and Ext.Graph.IsKeyboardMode() or false
end
function M.speaks() return instance and instance.active or false end
-- The journal's map cursor (a11y-world map mode): the focused entry hands its keys to the world.
function M.mapFocus()
    return instance and Ext.Graph.IsKeyboardMode() and instance.worldKeysEntry() ~= nil or false
end
function M.back()
    if not instance then return false, "no screen" end
    return instance.back()
end
function M.activateWhere(test)
    if not instance then return false, "no screen" end
    return instance.activateWhere(test)
end
function M.status() return instance and instance.status() or { active = false } end
return M
