-- The layer, started by the game.
--
-- Until now every module was typed into the SE console after each launch, and loading a save
-- - which wipes the client Lua state - meant typing them all again. As a mod none of that is
-- needed: the extender runs this file every time it builds the client state, including right
-- after that wipe, so the layer comes back on its own.
--
-- Every module exists in two copies. The packed ones travel inside the pak and are what a
-- plain install uses. The loose ones live in <Script Extender>/A11y/ - that is where
-- tools/push-lua.ps1 writes - and they win when present, so editing a file and reloading
-- stays a one-command loop with no repacking. A loose file that fails to compile is skipped
-- with a warning instead of taking the layer down with it.

local DEV = "A11y/"

-- Load order is a dependency order: a11y-nav and a11y-pad read _G.A11y at load time, so the
-- menu module has to be in place before them, and a11y-menu reads _G.Lang, so language comes
-- before everything.
-- The data modules are data, not code: they depend on nothing, everything that reads them
-- checks for nil first, and they are generated rather than written - so they load first and are
-- marked optional. A missing module normally takes the whole layer down with it, which is right
-- for code and wrong for a table: losing the journal index costs the quest pointer, losing the
-- place index costs the place names, losing the ready-check index costs the warning before a
-- point of no return - and losing the layer costs the game. A missing translation is the same
-- kind of loss: the layer then speaks English, which is the language it is written in.
--
-- Translations are loaded by BG3 from the module's Localization resources.
local ORDER = {
    { name = "a11y-lang",      global = "Lang",      optional = true },
    -- The live test's journal (playtest-<date>.jsonl); every module may record into it.
    { name = "a11y-playtest",  global = "Playtest",  optional = true },
    -- One way to log (A11y/log-<session>-<channel>-<part>.txt, nothing dropped); every module
    -- may write into it, and without it they print to the extender log alone.
    { name = "a11y-log",       global = "Log",       optional = true },
    -- Unused memory disposed of a little every frame; without it Lua does it in bursts.
    { name = "a11y-cleanup",   global = "Cleanup",   optional = true },
    { name = "a11y-questdata", global = "QuestData", optional = true },
    { name = "a11y-questtriggers", global = "QuestTriggers", optional = true },
    { name = "a11y-placedata", global = "PlaceData", optional = true },
    { name = "a11y-place-extras", global = "PlaceExtras", optional = true },
    { name = "a11y-portaldata", global = "PortalData", optional = true },
    { name = "a11y-rcdata",    global = "ReadyData",  optional = true },
    { name = "a11y-glossarydata", global = "GlossaryData", optional = true },
    -- What the layer remembers of a game, kept in the save through the server half.
    { name = "a11y-knowledge", global = "Knowledge" },
    { name = "a11y-menu",      global = "A11y"      },
    { name = "a11y-nav",       global = "Nav"       },
    { name = "a11y-pad",       global = "Pad"       },
    { name = "a11y-startup",   global = "StartupReader" },
    { name = "a11y-graph",     global = "GraphCore" },
    { name = "a11y-tooltips",  global = "Tooltips"  },
    { name = "a11y-tooltip-source", global = "TooltipSource" },
    { name = "a11y-glossary", global = "Glossary" },
    { name = "a11y-graph-new-game", global = "NewGameGraph" },
    { name = "a11y-graph-guardian", global = "GuardianGraph" },
    { name = "a11y-graph-abilities", global = "AbilitiesGraph" },
    { name = "a11y-graph-character-completion", global = "CharacterCompletionGraph" },
    { name = "a11y-graph-character", global = "CharacterGraph" },
    { name = "a11y-graph-dialogue", global = "DialogueGraph" },
    { name = "a11y-graph-loot", global = "LootGraph" },
    { name = "a11y-graph-tutorial", global = "TutorialGraph" },
    { name = "a11y-graph-saves", global = "SaveGraph" },
    { name = "a11y-graph-journal", global = "JournalGraph" },
    { name = "a11y-graph-camp", global = "CampGraph" },
    { name = "a11y-graph-inventory", global = "InventoryGraph" },
    { name = "a11y-reasons", global = "Reasons" },
    { name = "a11y-graph-combat", global = "CombatGraph" },
    { name = "a11y-graph-reaction", global = "ReactionGraph" },
    { name = "a11y-graph-panels", global = "PanelsGraph" },
    { name = "a11y-graph-imgui", global = "ImguiGraph" },
    { name = "a11y-graph-host", global = "GraphHost" },
    { name = "a11y-graph-nav", global = "GraphUI"   },
    { name = "a11y-notices", global = "Notices" },
    { name = "a11y-world-keys", global = "WorldKeys" },
    { name = "a11y-world-audio", global = "WorldAudio" },
    -- The game's small games in the world: what waits or runs, how it is played, its sounds.
    { name = "a11y-minigames", global = "Minigames" },
    { name = "a11y-world", global = "WorldCore" },
    { name = "a11y-shown", global = "Shown" },
    { name = "a11y-world-frontier", global = "WorldFrontier" },
    { name = "a11y-world-rooms", global = "WorldRooms" },
    { name = "a11y-world-radar", global = "WorldRadar" },
    { name = "a11y-world-jumps", global = "WorldJumps" },
    { name = "a11y-world-field", global = "WorldField" },
    { name = "a11y-world-host", global = "WorldHost" },
    { name = "a11y-combat", global = "CombatCore" },
    { name = "a11y-combat-host", global = "CombatHost" },
    { name = "a11y-world-ui", global = "WorldUI" },
}

local ENV = _ENV

local function P(fmt, ...)
    Ext.Utils.Print("[a11y] " .. string.format(fmt, ...))
end

local function soft(fn, ...)
    local ok, res = pcall(fn, ...)
    if ok then return res end
    return nil
end

-- Which table the modules hand each other over through.
--
-- They pass A11y/Nav/Pad to one another as `_G.X`, and inside a mod `_G` is not always the
-- real global table - the extender gives each mod its own environment and builds may or may
-- not let a write through to the globals underneath. So probe it once: write, read back, and
-- if the write did not stick, use the mod environment itself and pin `_G` to it. Either way
-- every module ends up reading and writing the same table.
local function pickGlobals()
    local g = rawget(ENV, "_G") or _G
    local ok = pcall(function() g.A11Y_PROBE = true end)
    if ok and rawget(g, "A11Y_PROBE") == true then
        g.A11Y_PROBE = nil
        return g
    end
    return ENV
end

local G = pickGlobals()
rawset(ENV, "_G", G)

-- The extender's `load` is not Lua's: the second argument is the environment table, where
-- stock Lua takes a chunk name. Passing a name there fails with "bad argument #2 to 'load'
-- (table expected, got string)" and every module falls through to the packed copy.
local function fromLoose(name)
    local src = soft(Ext.IO.LoadFile, DEV .. name .. ".lua")
    if type(src) ~= "string" or #src == 0 then return nil end
    local ok, chunk, err = pcall(load, src, ENV)
    if not ok or chunk == nil then
        Ext.Utils.PrintWarning("[a11y] loose " .. name .. " will not compile (" ..
            tostring(err or chunk) .. ") - falling back to the packed copy")
        return nil
    end
    local ran, mod = pcall(chunk)
    if not ran then
        Ext.Utils.PrintWarning("[a11y] loose " .. name .. " failed while loading (" ..
            tostring(mod) .. ") - falling back to the packed copy")
        return nil
    end
    return mod
end

local function fromPack(name)
    local ok, mod = pcall(Ext.Require, "A11y/" .. name .. ".lua")
    if not ok then
        Ext.Utils.PrintError("[a11y] packed " .. name .. " failed: " .. tostring(mod))
        return nil
    end
    return mod
end

-- A note left on disk for whoever asks from outside whether the mod came up.
--
-- The extender's console is the only other place this shows, and reading it means a window
-- that has to exist and be scraped; a small JSON file next to the speech bridge answers
-- "did it load, from where, and is the game listing the mod" with a single Get-Content.
local function report(state, extra)
    local out = {
        state = state,
        graph = G.GraphUI and G.GraphUI.status(),
        world = G.WorldUI and G.WorldUI.status(),
        speech = soft(function()
            local state, backend, err, pending = Ext.Speech.GetStatus()
            return { state = state, backend = backend, error = err, pending = pending }
        end),
        modules = extra and extra.modules or nil,
        error = extra and extra.error or nil,
        -- The game's language is also the language of native localization.
        lang = G.Lang ~= nil and G.Lang.lang or nil,
        gameLanguage = G.Lang ~= nil and G.Lang.language or nil,
        controllerMode = soft(function() return Ext.Utils.GetGlobalSwitches().ControllerMode end),
        extender = soft(Ext.Utils.Version),
        game = soft(Ext.Utils.GameVersion),
        listed = false,
    }
    -- Every module the game admits to, by name, and not just our own.
    --
    -- This used to count the load order and look for one name in it. Recording the whole list
    -- costs nothing and answers a question that a count cannot: *which* modules are loaded. That
    -- is how a mod that will not load gets diagnosed from outside the game - the same way the
    -- meta format was found, by holding our module up against one the game accepts - and it is
    -- the only readout there is for whether a mod the player installed actually took.
    local order = soft(Ext.Mod.GetLoadOrder)
    if type(order) == "table" then
        out.loadOrder = #order
        out.mods = {}
        for _, uuid in ipairs(order) do
            local m = soft(Ext.Mod.GetMod, uuid)
            local name = m and m.Info and m.Info.Name
            out.mods[#out.mods + 1] = name or tostring(uuid)
            if name == "BG3Access" then out.listed = true end
        end
    end
    soft(Ext.IO.SaveFile, DEV .. "boot.json", soft(Ext.Json.Stringify, out) or
        ('{"state":"' .. state .. '"}'))
end

local sources = nil

local function loadAll()
    local found = {}
    for _, m in ipairs(ORDER) do
        local mod, where = fromLoose(m.name), "loose"
        if mod == nil then mod, where = fromPack(m.name), "packed" end
        if mod == nil and m.optional then
            Ext.Utils.PrintWarning("[a11y] " .. m.name .. " did not load - going on without it")
            G[m.global] = nil
            found[#found + 1] = m.global .. ":missing"
        elseif mod == nil then
            Ext.Utils.PrintError("[a11y] " .. m.name ..
                " did not load at all - the layer stays down")
            report("modules-failed", { modules = found, error = m.name })
            return false
        else
            G[m.global] = mod
            found[#found + 1] = m.global .. ":" .. where
        end
    end
    sources = found
    P("modules %s", table.concat(found, " "))
    return true
end

local speechWatch, speechTicks, speechLast
-- Review of the multiplayer branch (2026-12-20): stopping left three listeners behind, and the
-- off switch stops through here. The server half sends ready checks and waypoints to every
-- player, and a player who had switched the layer off still heard "New waypoint" through the
-- world half's listener (Nav.listen, which Pad.start takes); the remembered knowledge kept
-- asking the server and filing batches; the world host's entity watches kept firing. Each is
-- dropped here now and taken again, once, by the start that took it.
local function stopLayer()
    if G.Cleanup then soft(G.Cleanup.stop) end
    if G.WorldUI then soft(G.WorldUI.stop) end
    if G.WorldHost and G.WorldHost.unwatch then soft(G.WorldHost.unwatch) end
    if G.Notices then soft(G.Notices.stop) end
    if G.GraphUI then soft(G.GraphUI.stop) end
    if G.StartupReader then soft(G.StartupReader.stop) end
    if speechWatch then
        soft(function() Ext.Events.Tick:Unsubscribe(speechWatch) end)
        speechWatch = nil
    end
    if G.Pad ~= nil and G.Pad.stop ~= nil then pcall(G.Pad.stop) end
    if G.Nav and G.Nav.unlisten then soft(G.Nav.unlisten) end
    if G.Knowledge and G.Knowledge.stop then soft(G.Knowledge.stop) end
    if Ext.Speech then soft(Ext.Speech.Stop) end
    if G.Log then soft(G.Log.flush, true) end
end

local function startLayer()
    if not Ext.Speech or not Ext.Speech.Speak then
        local err = "Native speech is unavailable: install the BG3Access SE build."
        Ext.Utils.PrintError("[a11y] " .. err)
        report("speech-missing", { modules = sources, error = err })
        return false
    end
    Ext.Speech.Refresh()
    if G.Cleanup then soft(G.Cleanup.start) end
    if G.Knowledge then
        local knowOk, knowError = pcall(G.Knowledge.start)
        if not knowOk then Ext.Utils.PrintError("[a11y] knowledge start: " .. tostring(knowError)) end
    end
    if G.StartupReader then
        local ok, result = pcall(G.StartupReader.start)
        if not ok or result ~= true then
            Ext.Utils.PrintError("[a11y] startup reader start: " .. tostring(result))
        end
    end
    if G.GraphUI then
        local graphOk, graphError = pcall(G.GraphUI.start)
        if not graphOk then Ext.Utils.PrintError("[a11y] graph start: " .. tostring(graphError)) end
    end
    if G.Notices then
        local noticesOk, noticesError = pcall(G.Notices.start)
        if not noticesOk then Ext.Utils.PrintError("[a11y] notices start: " .. tostring(noticesError)) end
    end
    if G.WorldUI then
        local worldOk, worldError = pcall(G.WorldUI.start)
        if not worldOk then Ext.Utils.PrintError("[a11y] world start: " .. tostring(worldError)) end
    end
    if G.Pad == nil or G.Pad.start == nil then return false end
    local ok, err = pcall(G.Pad.start)
    if not ok then
        Ext.Utils.PrintError("[a11y] Pad.start failed: " .. tostring(err))
        report("start-failed", { modules = sources, error = tostring(err) })
        return false
    end
    P("layer running")
    report("running", { modules = sources })
    if not speechWatch then
        speechTicks, speechLast = 0, nil
        speechWatch = Ext.Events.Tick:Subscribe(function()
            speechTicks = speechTicks + 1
            if speechTicks % 60 ~= 0 then return end
            local state, backend, err = Ext.Speech.GetStatus()
            local signature = state .. "|" .. backend .. "|" .. err
            if signature ~= speechLast then
                speechLast = signature
                if state == "error" then Ext.Utils.PrintError("[a11y] speech: " .. err)
                else P("speech %s (%s)", state, backend) end
                report("running", { modules = sources })
            end
        end)
    end
    -- Said out loud on purpose: after a save load the client state is rebuilt and everything
    -- here runs again, and hearing one short line is how the player knows the layer survived.
    --
    -- Queued rather than interrupting. This fires during the loading screen, and the loading
    -- screen carries the game's own tip - the one piece of writing there, and the layer used to
    -- cut it in half to say a line about itself.
    if G.A11y ~= nil and G.A11y.say ~= nil then
        local hello = "Accessibility on"
        if G.Lang ~= nil then hello = G.Lang.t("AccessibilityOn", hello) end
        pcall(G.A11y.say, hello, false)
    end
    return true
end

-- The off switch (2026-12-19): Ctrl+Shift+F11 turns the whole layer off and on again. In a
-- multiplayer game every player runs the mod, and a sighted player turns it off once. Off, the
-- layer is stopped as A11yBoot.stop stops it: every module's input is a lease of 500 ms, so
-- each key and pad button is the game's again within half a second, nothing speaks or sounds,
-- and nothing asks the server; the game's actions the installer moved to Ctrl get their plain
-- key back (MOVED below). Only this key stays. It is heard through Ext.Events.KeyInput,
-- which sees every key no one else took, so it works on every screen; nothing of the layer or
-- the game uses Ctrl+Shift+F11. It was Ctrl+Alt+A first, and on the player's computer another
-- program took that chord and the game's window with it, so the key never arrived (heard
-- 2026-12-19); Ctrl+Alt is AltGr on European keyboards too, where it types characters. Then
-- Ctrl+Shift+F12, which the Script Extender answers too: any Ctrl+F12 opens its console
-- (ScriptExtender.cpp, OnSDLEvent; heard the same day).
-- The choice is kept on this computer (A11y/layer-switch.json); the layer starts on by
-- default, also when speech falls back to Windows' own voices, so a blind player is never
-- left with a silent game.
local SWITCH_FILE = DEV .. "layer-switch.json"
local layerOff = false
local function savedOff()
    local body = soft(Ext.IO.LoadFile, SWITCH_FILE)
    local saved = type(body) == "string" and body ~= "" and soft(Ext.Json.Parse, body) or nil
    return type(saved) == "table" and saved.off == true
end
-- Said straight to the speech library: the layer that would say it is the one being stopped.
local function sayDirect(text)
    if Ext.Speech and Ext.Speech.Speak then soft(Ext.Speech.Speak, text, true) end
end
local function offLine()
    local fallback = "Accessibility off. Control Shift F11 turns it on."
    if G.Lang and G.Lang.t then return G.Lang.t("AccessibilityOff", fallback) end
    return fallback
end
-- The speech module refuses while the switch is off (a11y-menu, A11y.say): the last guard, for
-- a listener the stop above missed. Set again after every load of the modules.
local function silence()
    if G.A11y then G.A11y.off = layerOff or nil end
end
-- Review of the multiplayer branch (2026-12-20): switched on, the layer started even when its
-- modules had not loaded, which the first tick never does. The choice is kept, the layer
-- stays down, and the player hears why.
local function cannotStart()
    local fallback = "Accessibility could not start: part of the mod did not load."
    sayDirect(G.Lang and G.Lang.t and G.Lang.t("AccessibilityCannotStart", fallback) or fallback)
    Ext.Utils.PrintError("[a11y] layer switched on, but its modules did not load - it stays down (see A11y/boot.json)")
end
-- The game's plain keys, given back while the layer is off (2026-12-20). The installer may move
-- the game's actions on the keys the layer answers to Ctrl plus the same key, in the player's
-- binding file, which the game reads only at its start; so off, a sighted player pressed I and
-- got nothing. The game changes bindings live itself, in its Controls menu, through one setter
-- and one clearer on its binding table (the fork's Ext.Input.AddBinding / RemoveBinding call the
-- same two, and write no file: the game writes its file only when a binding is changed in that
-- menu and Options is closed). Off adds "key:c" beside "ctrl+key:c"; on takes it away again.
-- Only where the Ctrl move is there and the plain key is not bound already, so a key the player
-- placed themselves stays theirs; J, H and P keep their plain key beside Ctrl anyway
-- (tools/rebind-vanilla.ps1, the same list).
-- On takes away only what off added: the fork's RemoveBinding refuses a binding its AddBinding
-- did not add in this run of the game ("not added here"), and its file writer leaves those out
-- of the player's binding file (glos-access/bg3se#13), so a plain key the player bound, before or
-- after, stays theirs, and a start needs to take nothing away. Until the review of #11
-- (2026-12-21) one flag in the switch file said "keys were given" for all fifteen, and every
-- start with the layer on took the plain key off each of them, also one the player had bound.
local MOVED = { { "ToggleSneak", "c" }, { "ToggleMap", "m" }, { "UIToggleTadpolePowers", "b" },
    { "ToggleCharacterOverview", "n" }, { "Shove", "v" }, { "ToggleInventory", "i" }, { "ToggleSpells", "k" },
    { "Throw", "x" }, { "Jump", "z" }, { "ShortRest", "y" }, { "ToggleTacticalCamera", "o" },
    { "ToggleReactions", "l" }, { "TogglePartyCharacterView", "tab" }, { "ToggleDualWielding", "r" },
    { "ToggleCombatMode", "u" } }
local function saveSwitch(off)
    soft(Ext.IO.SaveFile, SWITCH_FILE, Ext.Json.Stringify({ off = off }))
end
-- Inside the client update only (the fork refuses the calls elsewhere). Says nothing: a refusal
-- is logged per action with the game's reason, and an extender without the calls once.
local function plainKeys(give)
    local input = Ext.Input
    if not (input and input.AddBinding and input.RemoveBinding and input.GetBindings) then
        P("bindings: this Script Extender build cannot change bindings live; the plain keys stay as the installer left them")
        return
    end
    for _, m in ipairs(MOVED) do
        local event, key = m[1], m[2]
        -- pcall, not soft: the game's reason is the second value, and soft keeps only the first
        -- (heard 2026-12-20: every line read "true nil").
        local read, list, why = pcall(input.GetBindings, event)
        if not read then list, why = nil, list end
        local moved, plain = false, false
        for _, b in ipairs(type(list) == "table" and list or {}) do
            if b == "ctrl+key:" .. key then moved = true end
            if b == "key:" .. key then plain = true end
        end
        local function call(fn)
            local called, ok, detail = pcall(fn, event, "key:" .. key)
            if not called then ok, detail = false, ok end
            P("binding %s %s key:%s: %s %s", give and "give" or "take", event, key, tostring(ok), tostring(detail))
            return ok
        end
        if not read then
            P("binding %s %s: unreadable (%s)", give and "give" or "take", event, tostring(why))
        elseif give and moved and not plain then
            call(input.AddBinding)
        elseif give then
            P("binding give %s: %s", event, plain and ("key:" .. key .. " is bound already, the player's") or ("no ctrl+key:" .. key .. " here"))
        elseif plain then
            -- The fork takes it only if off added it in this run; the player's own stays.
            call(input.RemoveBinding)
        end
    end
end
-- The switch itself runs in the client update, a tick after the key: the key arrives through
-- Ext.Events.KeyInput, outside it, and the layer's start reads the game's UI, which the fork
-- allows only inside it (heard 2026-12-20: switched on from the key, the world half failed with
-- "Ext.Graph UI access requires the client update callback" and the world keys stayed silent
-- until the next load). The bindings need the update too.
local function nextTick(fn)
    local sub
    sub = Ext.Events.Tick:Subscribe(function()
        soft(function() Ext.Events.Tick:Unsubscribe(sub) end)
        local ok, err = pcall(fn)
        if not ok then Ext.Utils.PrintError("[a11y] switch: " .. tostring(err)) end
    end)
end
local loaded
local function setOff(off)
    if off == layerOff then return end
    layerOff = off
    saveSwitch(off)
    if off then
        stopLayer()
        silence()
        sayDirect(offLine())
        P("layer switched off (Ctrl+Shift+F11)")
    else
        P("layer switched on (Ctrl+Shift+F11)")
        silence()
    end
    pcall(plainKeys, off)
    if not off then
        if loaded then startLayer() else cannotStart() end
    end
end
-- Ctrl and Shift are read from the event's own Modifiers, SDL's state of the modifier keys as
-- the key went down (KeyInputEventParams; tostring gives "SDLKeyModifier(LCtrl,LShift)").
-- Until the review of the multiplayer branch (2026-12-20) they were also followed from their
-- own key events, and one whose release never arrived here (taken by another handler, or
-- lifted while the game's window was away) stayed held, so F11 alone turned the layer off.
local function keyOf(e)
    local k = soft(function() return tostring(e.Key) end)
    return k and k:upper():gsub("^SDLK_", "") or nil
end
local function modifier(e, word)
    local m = soft(function() return tostring(e.Modifiers) end)
    return type(m) == "string" and m:upper():find(word, 1, true) ~= nil
end
local function onSwitchKey(e)
    if keyOf(e) ~= "F11" or soft(function() return e.Pressed end) ~= true then return end
    if soft(function() return e.Repeat end) == true then return end
    if not (modifier(e, "CTRL") and modifier(e, "SHIFT")) then return end
    soft(function() e:PreventAction() end)
    nextTick(function() setOff(not layerOff) end)
end
local function switchListen()
    if G.A11Y_SWITCH_KEY then soft(function() Ext.Events.KeyInput:Unsubscribe(G.A11Y_SWITCH_KEY) end) end
    G.A11Y_SWITCH_KEY = Ext.Events.KeyInput:Subscribe(onSwitchKey)
end

-- Loaded here, started a tick later.
--
-- The two halves cannot swap places. `Ext.Require` only works while the extender is running
-- this file - deferred to a Tick handler it fails with "called without a mod, but the current
-- mod UUID is not known", and the packed copies become unreachable. Starting, on the other
-- hand, wants the client to exist: this file runs while the state is still being built, with
-- no UI root and no input manager yet, and one tick is enough for both.
loaded = loadAll()

-- Review of the multiplayer branch (2026-12-20): the off line was said on every build of the
-- client state, so on every save load, and it cut into the loading screen each time. The
-- extender builds the state as the game reaches its main menu (at the start, and again when a
-- game is left) and as a save loads (ScriptExtenderClient.cpp, OnGameStateChanged:
-- LoadExtensionState after LoadModule and LoadMenu, and at LoadSession). The line is said only
-- when the first tick finds no game being loaded or played; a state that cannot be read
-- counts as the start, so the line is never lost.
local IN_GAME = { LoadSession = true, LoadLevel = true, SwapLevel = true, PrepareRunning = true, Running = true,
    Paused = true, StartLoading = true, StopLoading = true, Save = true, UnloadLevel = true, UnloadSession = true,
    BuildStory = true }
local function gameState()
    return soft(function() return tostring(Ext.Utils.GetGameState()) end)
end

local kick
kick = Ext.Events.Tick:Subscribe(function()
    if kick ~= nil then
        soft(function() Ext.Events.Tick:Unsubscribe(kick) end)
        kick = nil
    end
    switchListen()
    -- Off on this computer: the game stays the game's, and one line says how to come back.
    if savedOff() then
        layerOff = true
        silence()
        -- The game read its binding file again at its start: the plain keys are given again
        -- (on a save load they are still there, and nothing changes).
        pcall(plainKeys, true)
        local state = gameState()
        local atStart = not IN_GAME[state or ""]
        if atStart then sayDirect(offLine()) end
        P("layer off on this computer (A11y/layer-switch.json); Ctrl+Shift+F11 turns it on; game state %s, %s",
            tostring(state), atStart and "said" or "not said")
        return
    end
    if loaded then startLayer() end
end)

-- Console handle: `A11yBoot.reload()` re-reads the loose files and restarts the layer, which
-- is the whole hot-reload loop once tools/push-lua.ps1 has copied a file in. Loose files only
-- - by the time the console is typing, the packed fallback is out of reach for the same
-- reason the loading above happens at file scope.
G.A11yBoot = {
    reload = function()
        stopLayer()
        loaded = loadAll()
        if not loaded then return false end
        silence()
        if layerOff then return true end
        return startLayer()
    end,
    switch = function(off) nextTick(function() setOff(off == true) end) end,
    start = startLayer,
    stop  = stopLayer,
    globals = G,
    speechStatus = function()
        local state, backend, err, pending = Ext.Speech.GetStatus()
        P("speech %s, backend %s, pending %d, error %s", state, backend, pending, err)
        report("running", { modules = sources })
        return state, backend, err, pending
    end,
    graphStatus = function()
        local status = G.GraphUI and G.GraphUI.status() or { active = false }
        P("graph %s", Ext.Json.Stringify(status))
        return status
    end,

    -- The dev-only modules (a11y-mouse, a11y-model) are not part of the layer and are loaded
    -- on demand. They take their dependencies out of `_G`, which inside a mod is this table
    -- and not the console's global table - so `Ms = load(...)()` typed at the console builds
    -- a second, half-wired copy that cannot see A11y or Pad. This puts them where the rest of
    -- the layer lives: Mods.BG3Access.A11yBoot.loadDev("a11y-mouse", "Ms").
    loadDev = function(name, global)
        local mod = fromLoose(name)
        if mod == nil then return false end
        G[global] = mod
        P("dev module %s -> %s", name, global)
        return true
    end,
}
