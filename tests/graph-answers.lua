-- What the graph answers to a press or a link, on screens too small for a test file of their own.
-- The objects behave as the game's do (tests/game-fixture.lua); each part says where its shape is from.
local root = assert(arg[1])
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
local node = game.view
local canvas = node("Canvas")
local LOCA = {}
assert(loadfile(root .. "/tests/localization-fixture.lua"))().install(root, "English", LOCA)
Ext.Graph = game.graph(function() return canvas end)
Ext.Utils.MonotonicTime = function() return 0 end
_P = function() end
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
Pad = assert(loadfile(root .. "/lua/a11y-pad.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
Glossary = assert(loadfile(root .. "/lua/a11y-glossary.lua"))()
GlossaryData = assert(loadfile(root .. "/lua/a11y-glossarydata.lua"))()
NewGameGraph = assert(loadfile(root .. "/lua/a11y-graph-new-game.lua"))()
CharacterGraph = assert(loadfile(root .. "/lua/a11y-graph-character.lua"))()
SaveGraph = assert(loadfile(root .. "/lua/a11y-graph-saves.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Kernel = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
local Navigator = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()

-- A navigator over the canvas: the clock, the keys and the speech are the test's.
local now, published, queue, spoken = 0, nil, {}, {}
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
function Host.time() return now end
function Host.speak(line) spoken[#spoken + 1] = line end
function Host.log() end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.release() published, queue = nil, {} end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local function tick(nav, ms) now = now + (ms or 100); game.update(nav.tick) end
local function key(nav, name)
    check(published ~= nil, "the screen holds the keys before " .. name)
    queue[#queue + 1] = { context = published.context, key = name }
    tick(nav, 10)
end
local function said(from) return table.concat(spoken, " | ", from + 1) end
local function words(value) return node("TextBlock", { Text = value }) end
local function button(name, label, extra)
    local props = { Name = name, IsEnabled = true }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.LSButton", props, { words(label) })
end
-- MainMenu.xaml: the main buttons, each by its x:Name.
local mainMenu = node("ls.UIWidget", { Name = "MainMenu" },
    { button("ContinueButton", "Continue"), button("LoadGameButton", "Load Game") })

-- A link to a condition whose text has gaps. Names, handles and parameters are the game's
-- (Status_KNOCKED_DOWN.txt, Status_BOOST.txt), the texts those of english.xml, shortened.
do
    LOCA.hf436e702gfa14g45aagabaeg6fa3d54c1061 = "Prone"
    LOCA.hfe0869e3g3954g4eb1g915agd39ade42ecde = "Attacks against a Prone creature have <LSTag Tooltip=\"Advantage\">"
        .. "Advantage</LSTag> if they're made within [1] of the creature."
    LOCA.h978e1507gf90eg49b5ga5f8g5b1c0548d77f = "Burning"
    LOCA.h749103c1g241dg4d07g923eg977717a2d981 = "Takes [1] per turn."
    LOCA.hb5a027a4g2934g40bfga5e1g7cb821264ea9 = "Raging"
    LOCA.h87a4cfdbg2ba1g4a61gbbe7g540a2571f03b = "Deals an additional [1] damage."
    local stats = {
        PRONE = { "hf436e702gfa14g45aagabaeg6fa3d54c1061;1", "hfe0869e3g3954g4eb1g915agd39ade42ecde;3", "Distance(3)" },
        BURNING = { "h978e1507gf90eg49b5ga5f8g5b1c0548d77f;1", "h749103c1g241dg4d07g923eg977717a2d981;4", "DealDamage(1d4,Fire)" },
        RAGE = { "hb5a027a4g2934g40bfga5e1g7cb821264ea9;2", "h87a4cfdbg2ba1g4a61gbbe7g540a2571f03b;14", "LevelMapValue(RageDamage)" },
    }
    Ext.Stats = { Get = function(name)
        local s = stats[name]
        return s and game.hand(game.struct("stats::Object", { DisplayName = s[1], Description = s[2], DescriptionParams = s[3] }))
    end }
    local function follow(name)
        return game.update(Host.tooltip, "any", "any", { glossary = true, tag = name, tagType = "Status", label = name })
    end
    local prone = follow("PRONE")
    check(prone and prone.title == "Prone" and prone.lines[1].text
        == "Attacks against a Prone creature have Advantage if they're made within 3 m of the creature.",
        "a link to Prone reads its text with the distance in it: " .. tostring(prone and prone.lines[1].text))
    check(#prone.lines[1].refs == 1 and prone.lines[1].refs[1].target.tag == "Advantage", "a filled text keeps its own links")
    local burning = follow("BURNING")
    check(burning and burning.lines[1].text:find("1d4", 1, true) and burning.lines[1].text:find("per turn", 1, true),
        "a link to Burning reads its damage: " .. tostring(burning and burning.lines[1].text))
    check(follow("RAGE") == nil, "a value that depends on the character leaves the text unsaid, never with a hole")
    check(Pad.paramWord("-3") == "-3" and Pad.paramWord("-1d4") == "-1d4", "a penalty is a number too")
    check(Pad.paramWord("DealDamage(1d4+WisdomModifier, Psychic)") == nil,
        "damage that needs the character's modifier is not called the weapon's")
    check(Pad.paramWord("DealDamage(MainMeleeWeapon/2, MainMeleeWeaponDamageType)") == "half melee weapon damage",
        "the weapon's own damage still is")
end

-- Loading from the main menu (LoadGame.xaml, as in tests/graph-saves.lua; the order of the screens
-- is the log's of 2026-12-28 01-36, 508088.332 on): the list closes, the menu shows through for
-- about half a second, then the loading screen comes.
do
    local save = node("ls.VMSavegame", { Title = "Before the fight", LevelName = "Blighted Village",
        TimeString = "23/9/2026 18:30", Validity = "Valid" })
    local tav = node("ls.VMPlaythrough", { ProtagonistName = "Tav", PlaythroughString = "tav-1",
        Saves = game.list("Array", { save }) })
    local model = node("ls.DCSavegames", { ExistingPlaythroughs = game.list("Array", { tav }), SelectedSave = save })
    local row = node("ListBoxItem", { DataContext = save }, {})
    local expander = node("Expander", { DataContext = tav, IsExpanded = true }, {
        node("ls.LSListBox", { Name = "PlaythroughSavegames" }, { row }),
        node("ls.LSButton", { CommandParameter = tav }, { words("Tav") }) })
    local load = button("LoadSaveBtn", "Load game")
    local list = node("ls.UIWidget", { Name = "LoadGame", ContextName = "LoadSaveGames", DataContext = model }, {
        node("ListBox", { Name = "PlaythroughHolder" }, { node("ListBoxItem", { DataContext = tav }, { expander }) }),
        node("StackPanel", { Name = "ButtonsContainer" },
            { button("CloseBtn", "Cancel", { CommandParameter = "CloseWidget" }), load }) })
    local loadingScreen = node("ls.UIWidget", { Name = "LoadingScreen" })
    local missingMods = node("ls.UIWidget", { Name = "Dialog_box", ContextName = "MessageBox",
        DataContext = node("ls.DCMessageBox") }, { words("Mods are missing."), button("Ok", "OK") })
    function Ext.Graph.FocusControl() return true end
    function Ext.Graph.Activate(control)
        if game.behind(control) == load then canvas.children = { mainMenu } end
        return true
    end
    local function choose()
        canvas.children = { mainMenu, list }
        local nav = Navigator.new(Host, Kernel)
        nav.start(); tick(nav)
        check(nav.status().focus == "save/tav-1/Before the fight", "the list opens on the game's selected save: "
            .. tostring(nav.status().focus) .. " " .. tostring(nav.status().reason))
        local before = #spoken
        key(nav, "RETURN")
        return nav, before
    end
    local nav, before = choose()
    for _ = 1, 6 do tick(nav) end
    check(#spoken == before, "the menu under the list is not read while the save loads: " .. said(before))
    canvas.children = { loadingScreen }
    tick(nav)
    canvas.children = { mainMenu }
    for _ = 1, 4 do tick(nav) end
    check(said(before):find("Load Game", 1, true) or said(before):find("Continue", 1, true),
        "after the loading screen the menu is read as ever")
    nav, before = choose()
    for _ = 1, 30 do tick(nav) end
    check(nav.active and #spoken > before, "without a loading screen the menu is read after the wait")
    nav, before = choose()
    canvas.children = { mainMenu, missingMods }
    for _ = 1, 4 do tick(nav) end
    check(said(before):find("Mods are missing.", 1, true) ~= nil, "a message that comes instead is read at once: " .. said(before))
    -- The neighbour: Escape out of the list reads the menu as quickly as before.
    canvas.children = { mainMenu, list }
    nav = Navigator.new(Host, Kernel)
    nav.start(); tick(nav)
    before = #spoken
    canvas.children = { mainMenu }
    for _ = 1, 4 do tick(nav) end
    check(#spoken > before, "a list left without loading gives the menu back after its usual quarter second")
    Ext.Graph.FocusControl, Ext.Graph.Activate = nil, nil
end

-- Two controls of one name on a page: the level-up (CharacterLevelUp.xaml:731,
-- leftBtn of the class carousel, met twice in the log of 2026-12-26, 385734).
do
    LOCA.h6fefa28bg2149g4cacga071gd95b236b2d0b = "Close"
    local gaps, pressed = {}, nil
    local recordGap = Host.recordGap
    function Host.recordGap(what) gaps[#gaps + 1] = what end
    function Ext.Graph.FocusControl() return true end
    function Ext.Graph.Activate(control) pressed = game.behind(control); return true end
    local first, second = node("ls.LSButton", { Name = "leftBtn" }), node("ls.LSButton", { Name = "leftBtn" })
    local tab = node("ListBoxItem", { Name = "levelupTab", IsSelected = true }, {
        node("TextBlock", { Name = "label", Text = "New level" }), node("TextBlock", { Name = "selection", Text = "Fighter" }) })
    canvas.children = { node("ls.UIWidget", { Name = "CharacterLevelUp", ContextName = "CharacterLevelUp",
        DataContext = node("ls.DCCharacterLevelUp", { IsLevelUpComplete = false }) }, {
        node("Grid", { Name = "levelUp" }, { node("ListBox", { Name = "gameplayTabs" }, { tab }),
            node("Control", { Name = "gameplayPanel" }), first, second,
            node("ls.LSButton", { Name = "CloseLevelUpButton", CommandParameter = "CloseWidget" }) }) }) }
    local levelUp, reason = game.update(Host.snapshot)
    check(levelUp, "a page with one name twice is still read: " .. tostring(reason))
    local count = 0
    for _, e in ipairs(levelUp.entries) do if e.key == "button/leftBtn" then count = count + 1 end end
    check(count == 1, "one of the two is offered: " .. count)
    check(game.update(Host.perform, levelUp.context, "button/leftBtn", "activate") and pressed == first,
        "and Enter presses that one, never the one left out")
    game.update(Host.snapshot)
    check(#gaps == 1 and gaps[1]:find("character creation/button/leftBtn", 1, true),
        "the gap names page and control, once: " .. table.concat(gaps, "; "))

    -- What an adapter without a check hands over: two entries, and the binding of the later one.
    gaps = {}
    local taken
    local snapshot, perform = Host.snapshot, Host.perform
    function Host.snapshot()
        local s, bindings = { key = "Shelf", context = "shelf", title = "Shelf", entries = {} }, {}
        for _, name in ipairs({ "Rope", "Torch" }) do
            s.entries[#s.entries + 1], bindings["item/same"] = { key = "item/same", label = name, stop = "items", activate = true }, name
        end
        s.entries[#s.entries + 1] = { key = "takeAll", label = "Take all", stop = "actions", activate = true }
        Host.perform = function(_, wanted, action) if action == "activate" then taken = bindings[wanted] end return true end
        return s
    end
    local nav, before = Navigator.new(Host, Kernel), #spoken
    nav.start(); tick(nav)
    check(nav.active, "nor does an unchecked key leave the screen silent: " .. tostring(nav.status().reason))
    key(nav, "RETURN")
    check(taken == "Torch" and said(before):find("Torch", 1, true) and not said(before):find("Rope", 1, true),
        "what was read is what Enter takes: " .. said(before) .. " / " .. tostring(taken))
    tick(nav); tick(nav)
    check(#gaps == 1 and gaps[1] == "control met twice: Shelf/item/same", "that gap is noted once too: " .. table.concat(gaps, "; "))
    Host.snapshot, Host.perform = snapshot, perform
    Host.recordGap = recordGap
    Ext.Graph.FocusControl, Ext.Graph.Activate = nil, nil
end

-- The end of a slider and of a list (OptionTemplates.xaml; the numbers are those of a volume slider,
-- 0 to 100 in steps of 3, as measured 2026-12-12). A control the game switched off keeps its word.
do
    local volume = node("ls.VMSliderSetting", { ListItemType = "Slider", OptionType = "MasterVolume", Text = "Master volume",
        Value = 3, Enabled = true })
    local modes = { node("ls.VMComboItem", { Name = "Fullscreen" }), node("ls.VMComboItem", { Name = "Windowed" }) }
    local display = node("ls.VMComboBoxSetting", { ListItemType = "ComboBox", OptionType = "DisplayMode", Text = "Display mode",
        ComboItems = game.list("Array", modes), SelectedItem = modes[1], Enabled = true })
    local slider = node("ls.LSSlider", { DataContext = volume, Value = 3, Minimum = 0, Maximum = 100, SmallChange = 3, LargeChange = 10,
        IsEnabled = true })
    local combo = node("ls.LSComboBox", { DataContext = display, SelectedIndex = 0, Text = "Fullscreen", IsEnabled = true })
    canvas.children = { node("ls.UIWidget", { Name = "AudioOptions", DataContext = node("ls.DCOptions", { ActiveOptionsID = "AudioOptions" }) }, {
        node("ListBoxItem", { DataContext = volume }, { slider }), node("ListBoxItem", { DataContext = display }, { combo }) }) }
    local refuse = false
    function Ext.Graph.FocusControl() return true end
    function Ext.Graph.SetControlValue(control, property, value)
        if refuse then return false end
        control = game.behind(control)
        control.props[property] = value
        if control == slider then volume.props.Value = value end
        if control == combo then display.props.SelectedItem = modes[value + 1]; combo.props.Text = modes[value + 1].props.Name end
        return true
    end
    local nav = Navigator.new(Host, Kernel)
    nav.start(); tick(nav)
    check(nav.status().focus == "option/MasterVolume", "the page opens on its slider: " .. tostring(nav.status().focus) .. " " .. tostring(nav.status().reason) .. tostring(nav.status().error))
    key(nav, "LEFT"); tick(nav)
    check(slider.props.Value == 0, "Left turns the volume down")
    local before = #spoken
    key(nav, "LEFT"); tick(nav)
    check(said(before) == "0", "at the end the value is said again: " .. said(before))
    refuse, before = true, #spoken
    key(nav, "RIGHT"); tick(nav)
    check(said(before) == "unavailable", "a change the game refuses is still unavailable: " .. said(before))
    refuse = false
    key(nav, "DOWN"); tick(nav)
    before = #spoken
    key(nav, "LEFT"); tick(nav)
    check(said(before) == "Fullscreen", "nor is the first entry of a list unavailable: " .. said(before))
    combo.props.IsEnabled = false; tick(nav)
    before = #spoken
    key(nav, "LEFT"); tick(nav)
    check(not said(before):find("Fullscreen", 1, true), "a list switched off does not answer with its value: " .. said(before))
    Ext.Graph.FocusControl, Ext.Graph.SetControlValue = nil, nil
end

-- The game menu (GameMenu.xaml): its buttons sit in PanelButtons, whose opacity is 0 until 100 ms
-- after loading; then all of them are there.
do
    local resume = button("ResumeButton", "Resume", { CommandParameter = "CloseGameMenu" })
    local panel = node("StackPanel", { Name = "PanelButtons", Opacity = 0 }, { resume, button("OptionsButton", "Options") })
    canvas.children = { node("ls.UIWidget", { Name = "GameMenu" }, { panel }) }
    function Ext.Graph.FocusControl() return true end
    local nav, before = Navigator.new(Host, Kernel), #spoken
    nav.start(); tick(nav)
    check(not nav.active and #spoken == before, "the menu that is still opening is not read")
    panel.props.Opacity = 1
    tick(nav)
    check(nav.active and said(before):find("Game menu. Resume", 1, true), "its buttons are read as soon as they are shown: " .. said(before))
    canvas.children = { mainMenu }
    nav, before = Navigator.new(Host, Kernel), #spoken
    nav.start(); tick(nav); tick(nav)
    check(not nav.active and #spoken == before, "the main menu, whose buttons come one by one, still waits")
    tick(nav); tick(nav)
    check(nav.active and #spoken > before, "and is read once they stand still")
    Ext.Graph.FocusControl = nil
end

-- The game's actions on a key, for a key given to the mod. The events with their ids, categories and
-- names are those the game registers (read in bg3_dx11.exe, 2026-12-28; a category's own name there is
-- not known, "Controls" stands for it), the bindings the defaults of inputconfig_p1.json, written as
-- the extender's GetBindings writes them.
do
    LOCA.hb5a2f0c1g0001g4000g8000g000000000001 = "Camera Left"
    LOCA.hb5a2f0c1g0002g4000g8000g000000000002 = "Toggle Weapon Set"
    LOCA.hb5a2f0c1g0003g4000g8000g000000000003 = "End Turn"
    LOCA.hb5a2f0c1g0004g4000g8000g000000000004 = "Cancel End Turn"
    LOCA.hb5a2f0c1g0005g4000g8000g000000000005 = "Take All Items from Container"
    local bindings, events = {}, {}
    local function event(id, name, category, handle, ...)
        bindings[name] = { ... }
        events[id] = game.struct("input::InputEventDesc", { EventID = id, EventName = name, CategoryName = category,
            EventDesc = game.struct("TranslatedString", { Handle = game.struct("RuntimeStringHandle", { Handle = handle, Version = 1 }) }) })
    end
    event(0x65, "CameraLeft", "Controls", "hb5a2f0c1g0001g4000g8000g000000000001", "key:a", "key:left", "c:leftstick_xneg")
    event(0x72, "FreeCameraMoveLeft", "", "", "key:a", "")
    event(0x89, "PhotoModeCameraLeft", "Controls", "hb5a2f0c1g0001g4000g8000g000000000001", "key:a", "key:left")
    event(0xbb, "ToggleWeaponSet", "Controls", "hb5a2f0c1g0002g4000g8000g000000000002", "key:f")
    event(0xe2, "UITakeAll", "Controls", "hb5a2f0c1g0005g4000g8000g000000000005", "key:space", "c:y")
    event(0xe4, "UICancelEndTurn", "Controls", "hb5a2f0c1g0004g4000g8000g000000000004", "key:space")
    event(0xe3, "UIEndTurn", "Controls", "hb5a2f0c1g0003g4000g8000g000000000003", "key:space")
    event(0x10c, "UITabNext", "", "", "key:u")
    Ext.Input = {
        GetInputManager = function() return game.hand(game.struct("input::InputManager",
            { InputDefinitions = game.map("Map<int32, input::InputEventDesc>", events) })) end,
        GetBindings = function(name) return bindings[name] end,
    }
    local worldHost = assert(loadfile(root .. "/lua/a11y-world-host.lua"))().new()
    local function on(binding) return table.concat(game.update(worldHost.gameActions, binding), "|") end
    check(on("key:a") == "Camera Left", "an action of the world is named, its photo mode twin and the free camera are not: " .. on("key:a"))
    check(on("key:space") == "End Turn|Cancel End Turn", "every action of the key is named, a container's is not: " .. on("key:space"))
    check(on("ctrl+key:f") == "", "the same key with Ctrl is another one")
    check(on("key:u") == "", "a key only the game's own screens use is lost nowhere")
    check(#game.update(worldHost.gameActions, nil) == 0, "a key the game has no name for is no error")
    Ext.Input = nil
    check(on("key:a") == "", "an extender without the calls names nothing")
end

-- The mark on a level-up tab where a choice is missing. The tabs are CCLib_k.xaml's
-- gameplayTabTemplate (label, selection, tick and cross, the sub-tabs in lists inside the tab) and
-- its spell and equipment sub-tabs; one of tick and cross is always collapsed.
do
    LOCA.h6fefa28bg2149g4cacga071gd95b236b2d0b = "Close"
    local function marks(done)
        return node("Image", { Name = "tick", Visibility = done and "Visible" or "Collapsed" }),
            node("Image", { Name = "cross", Visibility = done and "Collapsed" or "Visible" })
    end
    local function tab(name, label, done, selected, ...)
        local tick, cross = marks(done)
        return node("ListBoxItem", { Name = name, IsSelected = selected }, { node("StackPanel", {}, {
            node("StackPanel", { Name = "mainTab" }, { node("Grid", {}, { tick, cross }),
                node("TextBlock", { Name = "label", Text = label }), node("TextBlock", { Name = "selection", Text = "" }) }),
            node("Grid", { Name = "subTabs" }, { ... }) }) })
    end
    local function subtab(label, count, done)
        local tick, cross = marks(done)
        return node("ListBoxItem", { DataContext = node("ls.VMSelector", { Id = label }) }, { tick, cross,
            node("TextBlock", { Name = "label", Text = label }), count and node("TextBlock", { Name = "selection", Text = count }) or nil })
    end
    local feat = tab("featTab", "Feat", false, true)
    local class = tab("classTab", "Class", true, false, node("ListBox", { Name = "subTabsSpellsList" }, { subtab("Cantrips", "0/1", false) }),
        node("ListBox", { Name = "subTabsEquipmentList" }, { subtab("Equipment", nil, false) }))
    canvas.children = { node("ls.UIWidget", { Name = "CharacterLevelUp", ContextName = "CharacterLevelUp",
        DataContext = node("ls.DCCharacterLevelUp", { IsLevelUpComplete = false }) }, {
        node("Grid", { Name = "levelUp" }, { node("ListBox", { Name = "gameplayTabs" }, { class, feat }),
            node("Control", { Name = "gameplayPanel" }),
            node("ls.LSButton", { Name = "CloseLevelUpButton", CommandParameter = "CloseWidget" }) }) }) }
    local function reasons()
        local s, why = game.update(Host.snapshot)
        check(s, "the level-up is read: " .. tostring(why))
        local found = {}
        for _, e in ipairs(s.entries) do found[e.label] = e.reason or "none" end
        return found
    end
    local found = reasons()
    check(found.Feat == "a choice is needed", "the tab with the red mark says that a choice is missing: " .. tostring(found.Feat))
    check(found.Class == "none", "a finished tab does not, whatever its sub-tabs lack: " .. tostring(found.Class))
    check(found.Cantrips == "none" and found.Equipment == "a choice is needed",
        "a sub-tab says it only where no count does: " .. tostring(found.Cantrips) .. ", " .. tostring(found.Equipment))
    feat.children[1].children[1].children[1].children[1].props.Visibility = "Visible"
    feat.children[1].children[1].children[1].children[2].props.Visibility = "Collapsed"
    check(reasons().Feat == "none", "chosen, the tab says nothing more")
end

-- A screen that cannot be read (the reasons and their lengths are the logs': "adapter error" for 9.3 s
-- on 2026-12-26, "overlay: Minimap" for 1.6 s, pages "opening" up to a second or two).
do
    local snapshot, record, keyboard = Host.snapshot, Host.recordIssue, Ext.Graph.IsKeyboardMode
    local reason, records = nil, 0
    local page = { key = "Shelf", context = "shelf", title = "Shelf", entries = { { key = "rope", label = "Rope", stop = "items" } } }
    function Host.recordIssue() records = records + 1 end
    function Host.snapshot()
        if reason == "adapter error" then error("Param 1: got ls.LSButton whose lifetime has expired") end
        if reason then return nil, reason end
        return page
    end
    local nav = Navigator.new(Host, Kernel)
    nav.start()
    local function lasting(why, ticks)
        reason = nil; tick(nav)
        local before = #spoken
        reason = why
        for _ = 1, ticks do tick(nav) end
        return said(before)
    end
    local sentence = "This screen is not supported. Escape may close it."
    check(lasting("adapter error", 14) == "", "nothing is said of a screen lost for a moment")
    check(lasting("adapter error", 60) == sentence, "one that stays unreadable is said to be unsupported, once: " .. lasting("adapter error", 60))
    check(records == 2, "each case is recorded: " .. records)
    check(lasting("unmapped guardian button: ls.LSButton/x", 20) == sentence, "a control nobody taught the adapter is such a case")
    for _, quiet in ipairs({ "overlay: Minimap", "character section opening", "character selection label not ready",
        "text editing", "keybinding capture", "radial empty", "no supported screen", "startup screen: LoadingScreen" }) do
        check(lasting(quiet, 60) == "", "nothing is said for: " .. quiet)
    end
    function Ext.Graph.IsKeyboardMode() return false end
    check(lasting("adapter error", 20) == "This screen is not supported. B may close it.", "on the pad the hint names its button")
    Host.snapshot, Host.recordIssue, Ext.Graph.IsKeyboardMode = snapshot, record, keyboard
end

print(string.format("%d answer checks passed", checks))
