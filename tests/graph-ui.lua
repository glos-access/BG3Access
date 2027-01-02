local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
local Navigator = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()

local checks = 0
local function check(ok, message)
    checks = checks + 1
    assert(ok, message)
end
local sequence = 0
local function node(kind, properties, children)
    if kind == "ls.LSButton" and properties and properties.Content and not children then
        children = { node("TextBlock", { Text = properties.Content }) }
    end
    sequence = sequence + 1
    local id = sequence
    local object = { Type = kind, props = properties or {}, children = children or {} }
    object.VisualChildrenCount = #object.children
    object.ChildrenCount = 0
    function object:VisualChild(i) return self.children[i] end
    function object:Child() return nil end
    function object:TypeInfo() return { Name = "FrameworkElement" } end
    return setmetatable(object, { __tostring = function() return kind .. ":" .. id end })
end

local mode, tick, published, queue, spoken, errors = "menu", 0, nil, {}, {}, {}
local calls, changes, writes = 0, 0, 0
local keyboardMode = true
local windowFocused, mappingsAvailable = true, true
local focusCalls, focused, hovered, traces = 0, nil, nil, {}
local widgetModel = node("ls.DCOptions", { ActiveOptionsID = "GameOptions" })
local setting = node("ls.VMTickBoxSetting", { ListItemType = "TickBox", OptionType = "Tutorials",
    Text = "Показывать обучение", Value = false, Enabled = true })
local toggle = node("ls.LSToggleButton", { Name = "TickBoxButton", DataContext = setting,
    IsChecked = false, IsEnabled = true, Command = true, CommandParameter = setting })
local row = node("ListBoxItem", { DataContext = setting }, { toggle })
local optionsParameter = node("Boxed<String>", { Text = "OpenOptions" })
local options = node("ls.LSButton", { Name = "OptionsButton", Content = "Параметры",
    IsEnabled = true, Command = true, CommandParameter = optionsParameter })
local newGame = node("ls.LSButton", { Name = "NewGameButton", Content = "Новая игра", IsEnabled = true })
local close = node("ls.LSButton", { Name = "CloseButtonBottom", Content = "Закрыть",
    IsEnabled = true, Command = true, CommandParameter = "CloseWidget" })
-- Close is Escape and no entry; Apply stands for the page's action group.
local apply = node("ls.LSButton", { Name = "ApplyButton", Content = "Применить", IsEnabled = true, Command = true })
local main = node("ls.UIWidget", { Name = "MainMenu", IsVisible = true }, { newGame, options })
local settings = node("ls.UIWidget", { Name = "GameOptions", IsVisible = true, DataContext = widgetModel }, { row, apply, close })
local modal = node("ls.UIWidget", { Name = "MessageBox", IsVisible = true }, {
    node("ls.LSButton", { Name = "Cancel", Content = "Отмена" }) })
local edit = node("ls.LSTextBox", { IsKeyboardFocused = true })
local canvas = node("Canvas")
local function rootNode()
    canvas.children = mode == "menu" and { main } or mode == "modal" and { settings, modal } or { settings }
    canvas.VisualChildrenCount = #canvas.children
    return canvas
end
Ext = {
    UI = { GetRoot = rootNode },
    Loca = { GetTranslatedString = function(s) return s end },
    Graph = {},
}
function Ext.Graph.Children(object) return object.children end
function Ext.Graph.IsKeyboardMode() return keyboardMode end
function Ext.Graph.CanOwnInput() return windowFocused and keyboardMode end
function Ext.Graph.IsAvailable() return mappingsAvailable end
function Ext.Graph.FocusControl(control, container, hover)
    focusCalls = focusCalls + 1
    focused, hovered = control, hover
    if container and container.Type == "ListBoxItem" then container.props.IsSelected = true end
    return true
end
function Ext.Graph.SelectTab(owner, item, event)
    item.props.IsSelected = true
    calls = calls + 1
    owner.props.ActiveOptionsID = event
    return true
end
function Ext.Graph.GetRoot() return rootNode() end
function Ext.Graph.Read(object, name)
    assert(object.props, "only live Noesis objects may be read")
    return object.props[name] ~= nil, object.props[name]
end
function Ext.Graph.Activate(control)
    calls = calls + 1
    if control == options then
        check(control.props.CommandParameter == optionsParameter, "boxed command parameter survives")
        mode = "settings"
    elseif control == close then mode = "menu"
    elseif control == toggle then
        setting.props.Value = not setting.props.Value
        toggle.props.IsChecked = setting.props.Value
        changes = changes + 1
    elseif control.onClick then control.onClick()
    else error("unexpected activation") end
    return true
end
function Ext.Graph.SetControlValue(control, property, value)
    writes = writes + 1
    control.props[property] = value
    if control == toggle and property == "IsChecked" then
        setting.props.Value = value
        if control.Type == "ls.LSTickBox" then changes = changes + 1 end
    elseif property == "Value" and control.props.DataContext then
        control.props.DataContext.props.Value = value
        changes = changes + 1
    elseif property == "SelectedIndex" and control.props.DataContext then
        local model = control.props.DataContext
        model.props.SelectedItem = model.props.ComboItems[value + 1]
        changes = changes + 1
    end
    return true
end
function Host.time() return tick end
function Host.publish(context, keys, _, text) published = { context = context, keys = keys, text = text }; return true end
function Ext.Graph.CanTypeLetters() return true end
function Host.release() published = nil; queue = {} end
function Host.poll()
    local event = table.remove(queue, 1)
    if event then return event.context, event.key, event.shift, event.ctrl, event.letter end
end
function Host.speak(line) spoken[#spoken + 1] = line end
local Fixture = assert(loadfile(root .. "/tests/localization-fixture.lua"))()
local localized = Fixture.install(root, "Russian",
    assert(loadfile(root .. "/tests/localization-game-fixture.lua"))())
function Host.translate(key, fallback) return localized.t(key, fallback) end
function Host.format(key, fallback, ...) return localized.f(key, fallback, ...) end
function Host.log(s) errors[#errors + 1] = s end
function Host.trace(s) traces[#traces + 1] = s end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local n = Navigator.new(Host, K)
local function step(key, shift)
    if key then
        assert(published, "keyboard must be owned before sending " .. key)
        queue[#queue + 1] = { context = published.context, key = key, shift = shift }
    end
    tick = tick + 100
    n.tick()
    if n.pendingAttach then tick = tick + 300; n.tick() end
end

n.start(); step()
check(n.active and n.status().focus == "button/NewGameButton", "main menu attaches")
check(focused == newGame and hovered == newGame, "attachment focuses the real button and requests its hover event")
check(spoken[1]:find("Главное меню", 1, true) ~= nil, "localized screen announcement")
-- The search by typing. The extender hands over each letter as the keyboard's layout types it,
-- lower case; the labels here are Russian, so the letters are Cyrillic.
do
    local function typed(letter)
        queue[#queue + 1] = { context = published.context, key = "A", letter = letter }
        tick = tick + 100; n.tick()
    end
    local function owns(key) for _, k in ipairs(published.keys) do if k == key then return true end end end
    check(published.text == true and not owns("ESCAPE") and not owns("BACKSPACE"),
        "the menu asks for typed letters, and leaves Escape and Backspace to the game while nothing is searched")
    typed("п")
    check(n.status().focus == "button/OptionsButton" and spoken[#spoken]:find("Параметры", 1, true),
        "a typed letter finds the entry that begins with it, whatever its case: " .. spoken[#spoken])
    step()
    check(owns("ESCAPE") and owns("BACKSPACE"), "while a search stands, Escape and Backspace are its own")
    typed("а")
    check(n.status().focus == "button/OptionsButton", "a second letter narrows the search")
    typed("я")
    check(spoken[#spoken] == localized.f("TypeAheadNoMatch", "No match: %s", "пая") and n.status().focus == "button/OptionsButton",
        "a letter that finds nothing says so and is not kept: " .. spoken[#spoken])
    step("BACKSPACE")
    check(n.status().focus == "button/OptionsButton", "Backspace takes the last letter back")
    step("ESCAPE")
    check(spoken[#spoken] == localized.t("TypeAheadCleared", "Search cleared") and mode == "menu",
        "Escape ends the search and does not close the screen")
    step()
    check(not owns("ESCAPE"), "with the search ended, Escape is the game's again")
    typed("и")
    check(n.status().focus == "button/NewGameButton", "a letter also finds a later word of a label (Новая игра)")
    step("ESCAPE")
    typed("п"); typed("п")
    check(n.status().focus == "button/OptionsButton", "one letter again walks its hits, round and round")
    step("UP")
    check(n.status().focus == "button/OptionsButton", "Up and Down walk the search's hits, and stop at its ends")
    step("HOME")
    check(n.status().focus == "button/NewGameButton", "any other key ends the search and does what it always does")
    step()
    check(not owns("ESCAPE"), "and the search is gone")
end
-- The search on a longer menu: three entries that begin with the same letter, one with a space,
-- Latin letters with marks, and a label that is not valid UTF-8.
do
    local function typed(letter)
        queue[#queue + 1] = { context = published.context, key = "A", letter = letter }
        tick = tick + 100; n.tick()
        if n.pendingAttach then tick = tick + 300; n.tick() end
    end
    local function owns(key) for _, k in ipairs(published.keys) do if k == key then return true end end end
    local function focus() return n.status().focus end
    local saved = main.children
    local profile = node("ls.LSButton", { Name = "ProfileButton", Content = "Профиль", IsEnabled = true })
    local help = node("ls.LSButton", { Name = "HelpButton", Content = "Помощь", IsEnabled = true })
    local ueber = node("ls.LSButton", { Name = "AboutButton", Content = "Über uns", IsEnabled = true })
    local tree = node("ls.LSButton", { Name = "TreeButton", Content = "Ёлка", IsEnabled = true })
    local snake = node("ls.LSButton", { Name = "SnakeButton", Content = "Wąż", IsEnabled = true })
    local street = node("ls.LSButton", { Name = "StreetButton", Content = "Straße", IsEnabled = true })
    local broken = node("ls.LSButton", { Name = "BrokenButton", Content = "\xff\xfeп", IsEnabled = true })
    local knives = node("ls.LSButton", { Name = "KnivesButton", Content = "Ножи", IsEnabled = true })
    local potion = node("ls.LSButton", { Name = "PotionButton", Content = "Зелье лечения", IsEnabled = true })
    local book = node("ls.LSButton", { Name = "BookButton", Content = "Книга «Жрецы»", IsEnabled = true })
    local eye = node("ls.LSButton", { Name = "EyeButton", Content = "Глаз бехолдера", IsEnabled = true })
    main.children = { newGame, options, profile, help, ueber, tree, snake, street, knives, potion, book, eye, broken }
    main.VisualChildrenCount = #main.children
    step(); step()
    typed("п")
    check(focus() == "button/OptionsButton", "the first of three entries that begin with the letter: " .. tostring(focus()))
    typed("п")
    check(focus() == "button/ProfileButton", "the same letter again goes to the second")
    typed("п")
    check(focus() == "button/HelpButton", "and to the third")
    typed("п")
    check(focus() == "button/OptionsButton", "and round to the first")
    -- Walking one letter keeps what was typed that letter: Backspace then ends the search.
    step("BACKSPACE")
    check(spoken[#spoken] == localized.t("TypeAheadCleared", "Search cleared"),
        "Backspace after walking one letter takes back that one letter: " .. tostring(spoken[#spoken]))
    step()
    typed("п"); typed("р")
    check(focus() == "button/ProfileButton", "a second letter narrows to the one entry it finds")
    -- Backspace keeps the cursor where the shorter search still finds it.
    step("BACKSPACE")
    check(focus() == "button/ProfileButton", "Backspace stays on an entry the shorter search still finds: " .. tostring(focus()))
    step("ESCAPE"); step()
    -- Up and Down walk the hits and stop at the ends.
    typed("п")
    step("DOWN")
    check(focus() == "button/ProfileButton", "Down goes to the next hit")
    step("DOWN"); step("DOWN")
    check(focus() == "button/HelpButton", "and stops at the last")
    step("UP")
    check(focus() == "button/ProfileButton", "Up goes back")
    step("ESCAPE"); step()
    -- A letter that finds nothing leaves the walking letter as it was.
    typed("п"); typed("ъ")
    check(spoken[#spoken] == localized.f("TypeAheadNoMatch", "No match: %s", "пъ"), "no match: " .. tostring(spoken[#spoken]))
    typed("п")
    check(focus() == "button/ProfileButton", "after a letter that found nothing, the first letter walks on: " .. tostring(focus()))
    step("ESCAPE"); step()
    -- Space is part of what is typed.
    typed("я"); step("SPACE"); typed("и")
    check(focus() == "button/NewGameButton", "Space joins the words of a label (Новая игра): " .. tostring(focus()))
    step("ESCAPE"); step()
    -- Letters with marks are found from their base letters.
    typed("u")
    check(focus() == "button/AboutButton", "u finds Über")
    step("ESCAPE"); step()
    typed("е")
    check(focus() == "button/TreeButton", "е finds Ёлка")
    step("ESCAPE"); step()
    typed("w"); typed("a"); typed("z")
    check(focus() == "button/SnakeButton", "waz finds Wąż")
    step("ESCAPE"); step()
    -- ß is one letter, though it is compared as "ss".
    typed("ß")
    check(focus() == "button/StreetButton", "ß finds Straße")
    step("BACKSPACE")
    check(spoken[#spoken] == localized.t("TypeAheadCleared", "Search cleared"), "Backspace takes back the whole ß")
    step()
    check(#errors == 0, "a label that is not valid UTF-8 is passed over: " .. tostring(errors[1]))
    -- A later word is found though an earlier word holds the letter (review of #2, 2026-12-19):
    -- "л" stands inside "Ёлка" and "Зелье" alike, but begins "лечения".
    typed("л")
    check(focus() == "button/PotionButton", "a word start anywhere in a label comes before a letter inside a word: " .. tostring(focus()))
    step("ESCAPE"); step()
    -- An opening quote begins a word: "ж" stands inside "Ножи", but begins "«Жрецы»".
    typed("ж")
    check(focus() == "button/BookButton", "a word after an opening quote is a word start: " .. tostring(focus()))
    step("ESCAPE"); step()
    -- The search has no time limit (review of #2, 2026-12-20): the same letter pressed again
    -- after listening to a name walks on to the next entry; it started anew on the first.
    local function pause() tick = tick + 5000; n.tick() end
    typed("п")
    check(focus() == "button/OptionsButton", "the first entry with the letter")
    pause()
    typed("п")
    check(focus() == "button/ProfileButton", "after a long pause the same letter walks on to the next: " .. tostring(focus()))
    pause()
    check(owns("ESCAPE") and owns("BACKSPACE"), "and the search still stands after a pause")
    step("ESCAPE"); step()
    -- After Up or Down, Space opens the hit's tooltip and the search stays: Space, Down, Space
    -- reads hit after hit.
    typed("п"); step("DOWN")
    check(focus() == "button/ProfileButton", "Down walks to the next hit")
    -- (The menu's buttons have none: the tooltip's own answer is "No tooltip".)
    step("SPACE"); step()
    check(spoken[#spoken] == localized.t("NoTooltip", "No tooltip") and owns("ESCAPE") and focus() == "button/ProfileButton",
        "after Down, Space goes to the tooltip, and the search still stands on its hit: " .. tostring(spoken[#spoken]))
    step("DOWN")
    check(focus() == "button/HelpButton", "Down then walks on among the hits: " .. tostring(focus()))
    step("ESCAPE"); step()
    -- Right after a letter, Space is a letter only while what was typed and a space find
    -- something; otherwise it opens the tooltip.
    typed("п")
    step("SPACE")
    check(spoken[#spoken] == localized.t("NoTooltip", "No tooltip"), "Space after a letter that finds nothing with a space goes to the tooltip: "
        .. tostring(spoken[#spoken]))
    step("ESCAPE"); step()
    typed("ь"); typed("е"); step("SPACE")
    check(spoken[#spoken] ~= localized.t("NoTooltip", "No tooltip") and focus() == "button/PotionButton",
        "Space after letters the entry under the cursor still fits with a space is typed, and the cursor stays")
    typed("л")
    check(focus() == "button/PotionButton", "and the search goes on with it (ье, space, л: Зелье лечения): " .. tostring(focus()))
    step("ESCAPE"); step()
    -- Another entry that fits with the space does not take the cursor (review of #2,
    -- 2026-12-21): "з" lands on "Зелье лечения", and "Глаз бехолдера" ends a word in "з ".
    typed("з")
    check(focus() == "button/PotionButton", "з lands on the entry that begins with it")
    step("SPACE"); step()
    check(focus() == "button/PotionButton" and spoken[#spoken] == localized.t("NoTooltip", "No tooltip"),
        "Space where only another entry fits with it opens the tooltip and stays: " .. tostring(focus()))
    step("ESCAPE"); step()
    -- The same letter reads its hits again (review of #2, 2026-12-21): an entry built while
    -- the search stands is reached; the hits kept from the first letter never reached it.
    typed("п")
    check(focus() == "button/OptionsButton", "the first entry with the letter, before the list grows")
    local belt = node("ls.LSButton", { Name = "BeltButton", Content = "Пояс", IsEnabled = true })
    main.children = { newGame, options, profile, help, belt, ueber, tree, snake, street, knives, potion, book, eye, broken }
    main.VisualChildrenCount = #main.children
    step(); step()
    typed("п"); typed("п"); typed("п")
    check(focus() == "button/BeltButton", "the same letter reaches an entry built after the search began: " .. tostring(focus()))
    main.children = { newGame, options, profile, help, ueber, tree, snake, street, knives, potion, book, eye, broken }
    main.VisualChildrenCount = #main.children
    step("ESCAPE"); step(); step()
    -- After Up or Down, Backspace ends the search without a word and does its own job.
    typed("п"); step("DOWN")
    local said = #spoken
    step("BACKSPACE"); step()
    check(not owns("ESCAPE") and spoken[#spoken] ~= localized.t("TypeAheadCleared", "Search cleared")
        and focus() == "button/ProfileButton", "after Down, Backspace ends the search silently: " .. tostring(spoken[#spoken]))
    -- Escape ends the search, said, and does not close the screen; a second Escape is the screen's.
    typed("п")
    step("ESCAPE")
    check(spoken[#spoken] == localized.t("TypeAheadCleared", "Search cleared") and mode == "menu",
        "the first Escape ends the search and says so")
    step()
    check(not owns("ESCAPE"), "and the second Escape is the screen's again")
    -- A search ends with its screen: back on the menu, Escape is not the search's.
    typed("п")
    step()
    check(owns("ESCAPE"), "a standing search owns Escape")
    mode = "modal"; step(); step()
    mode = "menu"; step(); step()
    check(not owns("ESCAPE") and not owns("BACKSPACE"), "after another screen, the search is gone and Escape is the game's again")
    -- Without the extender's typed letters, or without Lua's utf8, no letters are asked for.
    local canType = Ext.Graph.CanTypeLetters
    Ext.Graph.CanTypeLetters = nil
    step("HOME"); step()
    check(published.text ~= true, "an extender without typed letters is not asked for them")
    queue[#queue + 1] = { context = published.context, key = "F1", ctrl = true }
    step()
    check(not spoken[#spoken]:find(localized.t("KeysLetters", "Letters, search this part of the screen. Escape ends the search"), 1, true),
        "and Ctrl+F1 does not name the letters")
    Ext.Graph.CanTypeLetters = canType
    local library = utf8
    utf8 = nil
    step("END"); step()
    check(published.text ~= true, "without Lua's utf8 library no letters are asked for")
    local ok, built = pcall(Navigator.new, Host, K)
    check(ok and built ~= nil, "and the navigator is built without it: " .. tostring(built))
    utf8 = library
    step("HOME"); step()
    check(published.text == true, "with both, letters are asked for again")
    main.children = saved
    main.VisualChildrenCount = #main.children
    step(); step()
end
step("DOWN")
check(focused == options and hovered == options, "navigation follows real button focus")
check(n.status().focus == "button/OptionsButton", "graph moves independently of game focus")
local count = #spoken
step()
check(#spoken == count, "unchanged snapshot does not repeat speech")
-- The live test's journal sees every press and whether the game took it.
local journal = {}
Playtest = { record = function(kind, detail) journal[#journal + 1] = { kind = kind, detail = detail } end,
    error = function() end }
step("RETURN")
check(mode == "settings" and calls == 1 and not published, "activation releases old input context")
local pressed
for _, e in ipairs(journal) do if e.kind == "activate" then pressed = e.detail end end
check(pressed and pressed.ok == true and pressed.key == "button/OptionsButton" and pressed.label,
    "the journal records the press, its row and that the game took it")
Playtest = nil
step()
check(n.status().screen == "GameOptions/GameOptions", "settings attaches")
check(n.status().focus == "option/Tutorials", "setting uses stable semantic ID")
check(spoken[#spoken]:find("выключено", 1, true) ~= nil, "actual setting state announced")
step("RETURN"); step()
check(setting.props.Value == true and changes == 1, "toggle invokes its handler once")
check(spoken[#spoken] == "включено", "changed toggle speaks only its new state")
local unchangedSpeech = #spoken
step()
check(#spoken == unchangedSpeech, "state feedback is not repeated by the next snapshot")

-- Tooltip pages own navigation without activating/adjusting their parent.
setting.props.Description = "First paragraph.<br>Second paragraph."
local beforeTipCalls, beforeTipWrites = calls, writes
local originalContext = published.context
step("SPACE")
check(n.status().tooltipDepth == 1 and spoken[#spoken]:find("First paragraph.", 1, true),
    "Space opens the setting's game-authored description")
check(published.context ~= originalContext, "opening details invalidates queued parent input")
step("DOWN")
check(n.status().tooltipFocus == "line/2" and spoken[#spoken]:find("Second paragraph.", 1, true),
    "arrows read tooltip paragraphs")
step("RETURN"); step("RIGHT"); step("TAB")
check(calls == beforeTipCalls and writes == beforeTipWrites and n.status().focus == "option/Tutorials",
    "tooltip navigation never changes the setting underneath")
step("SPACE")
check(n.status().tooltipDepth == 1 and spoken[#spoken] == localized.t("NoTooltip", "No tooltip"), "plain line reports no nested tooltip")
step("ESCAPE")
check(n.status().tooltipDepth == 0 and mode == "settings" and n.status().focus == "option/Tutorials",
    "Escape restores the parent control without closing settings")
setting.props.Description = nil
step("SPACE")
check(n.status().tooltipDepth == 0 and spoken[#spoken] == localized.t("NoTooltip", "No tooltip"), "empty tooltip never takes ownership")

-- A previous setting's preview must never be used for the current row.
local otherSetting = node("ls.VMSetting", { Description = "Wrong description" })
local previewText = node("TextBlock", { Text = "Wrong description" })
local preview = node("StackPanel", { Name = "Preview", DataContext = otherSetting }, { previewText })
settings.children[#settings.children + 1] = preview
step("SPACE")
check(n.status().tooltipDepth == 0, "mismatched preview is ignored")
setting.props.Description = "Current description"
step("SPACE")
check(n.status().tooltipDepth == 1 and spoken[#spoken]:find("Current description", 1, true),
    "the focused model supplies its own description when the preview is stale")
step("ESCAPE")
preview.props.DataContext = setting
previewText.props.Text = "Rendered description with 42 points."
setting.props.Description = "Unresolved [1] points."
step("SPACE")
check(spoken[#spoken]:find("Rendered description with 42 points.", 1, true),
    "evaluated preview wins over unresolved model arguments")
mode = "modal"; step()
check(not n.active and n.status().tooltipDepth == 0, "a game modal closes the reader and releases its keys")
mode = "settings"; step()
settings.children[#settings.children] = nil
setting.props.Description = nil

-- Delayed formatter output is retried only for the same focused setting.
setting.props.Description = "ResStr_unresolved"
step("SPACE")
check(n.waitingTooltip and n.status().tooltipDepth == 0, "unresolved description waits for the game formatter")
step("TAB")
check(not n.waitingTooltip and n.status().tooltipDepth == 0, "moving focus cancels delayed tooltip speech")
step("TAB"); step("SPACE")
settings.children[#settings.children + 1] = preview
step()
check(n.status().tooltipDepth == 1 and spoken[#spoken]:find("Rendered description", 1, true),
    "a matching preview arriving later completes the original request")
step("ESCAPE")
settings.children[#settings.children] = nil
step("SPACE")
for _ = 1, 11 do step() end
check(not n.waitingTooltip and n.status().tooltipDepth == 0 and spoken[#spoken] == localized.t("NoTooltip", "No tooltip"),
    "unresolved content times out without speaking handles or placeholders")

setting.props.Description = "Readable even when disabled"
setting.props.Enabled, toggle.props.IsEnabled = false, false
step("SPACE")
check(n.status().tooltipDepth == 1 and spoken[#spoken]:find("Readable even when disabled", 1, true),
    "disabled controls retain their authored explanation")
windowFocused = false; step()
check(not n.active and not published and n.status().tooltipDepth == 0, "focus loss discards the entire tooltip stack")
windowFocused = true; step()
check(n.active and n.status().tooltipDepth == 0, "refocusing the game cannot resurrect stale tooltip pages")
setting.props.Enabled, toggle.props.IsEnabled = true, true
setting.props.Description = nil

setting.props.ComboItems = { node("ls.VMEnumData", { Name = "A", Description = "A explanation" }),
    node("ls.VMEnumData", { Name = "B", Description = "B explanation" }) }
setting.props.Description = "Choose an option"
setting.props.ShowComboItemsDescriptions = false
local tipPage = Host.tooltip(n.snapshot.context, n.status().focus)
check(#tipPage.lines == 1, "hidden per-choice explanations are not disclosed")
setting.props.ShowComboItemsDescriptions = true
tipPage = Host.tooltip(n.snapshot.context, n.status().focus)
check(#tipPage.lines == 5 and tipPage.lines[5].text == "B explanation",
    "authored per-choice explanations follow the main description in game order")
setting.props.ComboItems, setting.props.ShowComboItemsDescriptions, setting.props.Description = nil, nil, nil

-- Materialized inline tooltip references use the same reader and restore the
-- parent paragraph. The opener re-resolves the current UI through checked paths.
local childBody = node("TextBlock", { Text = "Current child explanation." })
local childTip = node("ls.LSTooltip", { Content = "Current child explanation." }, { childBody })
local inline = node("ls.LSSpan", { Text = "Linked term", TagTooltip = "Term", ToolTip = childTip })
previewText.props.Text, previewText.props.Inlines = "A Linked term in the description.", { inline }
settings.children[#settings.children + 1] = preview
step("SPACE")
check(n.status().tooltipDepth == 1, "rendered setting description opens as a page")
step("SPACE")
check(n.status().tooltipDepth == 2 and spoken[#spoken]:find("Current child explanation.", 1, true),
    "inline tooltip resolves through the host into a nested page")
step("ESCAPE")
check(n.status().tooltipDepth == 1 and n.status().tooltipFocus == "line/1",
    "nested Back restores the originating description line")
inline.props.TagTooltip = "RecycledTerm"
step("RETURN")
check(n.status().tooltipDepth == 1 and spoken[#spoken] == localized.t("NoTooltip", "No tooltip"),
    "a recycled native inline cannot resolve a previous reference")
step("ESCAPE")
settings.children[#settings.children] = nil

step("ESCAPE"); step()
check(mode == "menu" and n.status().focus == "button/OptionsButton", "return restores menu focus")

-- A rebuilt widget keeps focus by logical ID; no old UI object is retained.
main = node("ls.UIWidget", { Name = "MainMenu" }, { newGame, options })
step()
check(n.status().focus == "button/OptionsButton", "focus survives rebuilt root")
mode = "modal"; step()
check(not n.active and not published, "unmodeled modal releases ownership")
mode = "settings"; step()
settings.children[#settings.children + 1] = edit
settings.VisualChildrenCount = #settings.children
step()
check(not n.active and not published, "text editing releases all graph keys")
settings.children[#settings.children] = nil
settings.VisualChildrenCount = #settings.children
widgetModel.props.ActiveOptionsID = "KeybindingOptions"; step()
check(n.active, "keybindings page keeps graph navigation")
widgetModel.props.InputBindingVisible = true; step()
check(not n.active and n.status().reason == "keybinding capture", "only actual key binding capture is yielded")
widgetModel.props.InputBindingVisible = false
widgetModel.props.ActiveOptionsID = "GameOptions"; step()
check(n.active, "graph reattaches after capture")

-- Controller templates fire ValueChanged from Checked/Unchecked, without Command.
toggle.Type = "ls.LSTickBox"
toggle.props.Command = nil
local previousChanges, previousCalls = changes, calls
step("RETURN"); step()
check(changes == previousChanges + 1 and calls == previousCalls + 1, "controller checkbox uses one native click")

-- A stale command cannot activate an old screen, even when polled just as a modal opens.
local staleContext = published.context
mode = "modal"
queue = { { context = staleContext, key = "RETURN" } }
local beforeCalls = calls
step()
check(calls == beforeCalls and not n.active, "transition rejects queued activation")

mode = "settings"; step()
setting.props.Enabled = false; step()
local beforeWrites = writes
step("RETURN")
check(writes == beforeWrites, "disabled setting cannot be changed")
check(spoken[#spoken]:find("недоступно", 1, true) ~= nil, "disabled state is announced")

-- The same settings adapter drives sliders and choices through their UI setters.
setting.props.Enabled = true
local volume = node("ls.VMSliderSetting", { ListItemType = "Slider", OptionType = "Volume",
    Text = "Громкость", Value = 5, Enabled = true })
local slider = node("Slider", { Name = "element", DataContext = volume, Value = 5,
    Minimum = 0, Maximum = 10, SmallChange = 1, LargeChange = 3 })
local items = { node("Choice", { Name = "Метрическая" }), node("Choice", { Name = "Имперская" }) }
local units = node("ls.VMComboBoxSetting", { ListItemType = "ComboBox", OptionType = "Units",
    Text = "Единицы", SelectedItem = items[1], ComboItems = items, Enabled = true })
local combo = node("ls.LSComboBox", { Name = "comboBox", DataContext = units, SelectedIndex = 0 })
settings.children = { row, node("ListBoxItem", { DataContext = volume }, { slider }),
    node("ListBoxItem", { DataContext = units }, { combo }), apply, close }
settings.VisualChildrenCount = #settings.children
step(); step("DOWN")
check(n.status().focus == "option/Volume", "slider reachable in settings graph")
local changesBeforeSlider = changes
step("RIGHT"); step()
check(volume.props.Value == 6 and changes == changesBeforeSlider + 1, "slider small step uses one game change event")
step("RIGHT", true); step()
check(volume.props.Value == 9, "Shift uses game's large slider step")
step("RIGHT"); step()
check(volume.props.Value == 10, "slider clamps to game maximum")
check(not Host.perform(n.snapshot.context, "option/Volume", "adjust", 1, false), "slider edge cannot write beyond range")
step("DOWN"); step("RIGHT"); step()
check(units.props.SelectedItem == items[2], "choice selection updates real item")
check(spoken[#spoken]:find("Имперская", 1, true) ~= nil, "choice announces selected item only")
check(not Host.perform(n.snapshot.context, "option/Units", "adjust", 1, false), "choice edge stays within items")
step("TAB")
check(n.status().focus == "button/ApplyButton", "Tab reaches action group")
do
    -- Enter on a button the game has disabled is answered too.
    apply.props.IsEnabled = false; step(); local said, called = #spoken, calls
    step("RETURN")
    check(calls == called and #spoken > said and spoken[#spoken] == "недоступно", "Enter on a disabled button says so: " .. spoken[#spoken])
    apply.props.IsEnabled = true; step()
end
step("TAB", true)
check(n.status().focus == "option/Units", "Shift Tab restores group position")
do
    -- A list of one choice: the page greys the control out, the model still says it is enabled.
    combo.props.IsEnabled = false; step(); local said, before = #spoken, changes
    local locked
    for _, e in ipairs(n.snapshot.entries) do if e.key == "option/Units" then locked = e.enabled == false end end
    step("RIGHT")
    check(locked and changes == before and #spoken > said and spoken[#spoken] == "недоступно", "Right on a locked list says so: " .. spoken[#spoken])
    combo.props.IsEnabled = true; step()
end

-- Resolution and other dynamic names carry only ResStr handles in the model.
-- The real dropdown Text is already resolved with the current arguments.
items[2].props.Name = "ResStr_3455818087"
combo.props.Text = "1920 x 1080"; step()
check(spoken[#spoken]:find("1920 x 1080", 1, true) ~= nil
    and not spoken[#spoken]:find("ResStr", 1, true), "resolution speaks the dropdown display text instead of its runtime handle")
combo.props.Text = "2560 x 1440"; step()
check(spoken[#spoken]:find("2560 x 1440", 1, true) ~= nil, "changed display value is read even when the model handle is unchanged")
combo.props.Text = nil; step()
check(not spoken[#spoken]:find("ResStr", 1, true), "an unresolved fallback handle is never spoken")
items[2].props.Name = "Имперская"; step()
check(spoken[#spoken]:find("Имперская", 1, true) ~= nil, "ordinary localized model names remain a valid fallback")
local valueLabel = node("TextBlock", { Name = "PART_ValueLabel", Text = "50 %" })
slider.children = { valueLabel }; volume.props.Value = 0.5
step("UP")
check(spoken[#spoken]:find("50 %", 1, true) ~= nil and not spoken[#spoken]:find("0.5", 1, true),
    "slider uses the formatted visible label instead of its raw fractional value")
valueLabel.props.Text = "Средняя"; step()
check(spoken[#spoken]:find("Средняя", 1, true) ~= nil, "slider reads the game's named scale")
check(table.concat(traces, "\n"):find("source=control.Text value=1920 x 1080", 1, true) ~= nil
    and table.concat(traces, "\n"):find("source=PART_ValueLabel.Text value=50 %", 1, true) ~= nil,
    "value traces identify the actual display field and value")
step("DOWN")

keyboardMode = false; step()
check(not n.active and not published, "controller use hands ownership to existing reader")
keyboardMode = true; step()
check(n.active, "keyboard navigation can resume")
local originalRead = Ext.Graph.Read
Ext.Graph.Read = function() error("fixture getter failed") end
step()
check(not n.active and not published, "host failure releases keyboard ownership")
check(#errors == 1 and errors[1]:find("fixture getter failed", 1, true), "host failure logged once")
errors = {}
Ext.Graph.Read = originalRead; step()
check(n.active, "graph recovers after transient UI failure")

-- Real Video/Audio/Keyboard XAML roots have ContextName but no Name.
settings = node("ls.UIWidget", { ContextName = "VideoOptions", IsVisible = true, DataContext = widgetModel },
    { row, close })
widgetModel.props.ActiveOptionsID = "VideoOptions"; step()
check(n.active and n.status().screen == "VideoOptions/VideoOptions", "unnamed video screen stays attached")
step("ESCAPE"); step()
check(mode == "menu" and n.status().focus == "button/OptionsButton", "unnamed screen returns to remembered menu item")

-- Exercise actual tab activation and replacement, including the selected tab's focus.
local videoTab = node("ls.LSButton", { Name = "videoButton", Content = "Видео", Command = true })
local keyboardTab = node("ls.LSButton", { Name = "keybindingButton", Content = "Клавиатура", Command = true })
local bindingModel = node("ls.VMKeyBinding", { BindingString = "ResStr_3455818087" })
local keyRowModel = node("ls.VMKeybindingSetting", { ListItemType = "KeyBinding", Text = "Быстрое сохранение", Enabled = true })
local bindingText = node("TextBlock", { Text = "F5" })
local bindingButton = node("ls.LSButton", { Command = true, CommandParameter = bindingModel }, { bindingText })
local unboundModel = node("ls.VMKeyBinding", { BindingString = "" })
local unboundText = node("TextBlock", { Text = "" })
local unboundButton = node("ls.LSButton", { Command = true, CommandParameter = unboundModel }, { unboundText })
keyRowModel.props.Bindings = { bindingModel, unboundModel }
local keyRow = node("ListBoxItem", { DataContext = keyRowModel }, { bindingButton, unboundButton })
local function openTab(context)
    widgetModel.props.ActiveOptionsID = context
    videoTab.props.IsEnabled = context ~= "VideoOptions"
    keyboardTab.props.IsEnabled = context ~= "KeybindingOptions"
    settings = node("ls.UIWidget", { ContextName = context, DataContext = widgetModel },
        { videoTab, keyboardTab, context == "KeybindingOptions" and keyRow or row, close })
    mode = "settings"
end
videoTab.onClick = function() openTab("VideoOptions") end
keyboardTab.onClick = function() openTab("KeybindingOptions") end
bindingButton.onClick = function() widgetModel.props.InputBindingVisible = true end
openTab("GameOptions"); step()
for _ = 1, 3 do
    if n.graph:currentStop() == "tabs" then break end
    step("TAB")
end
check(n.status().focus == "button/videoButton", "tabs form the first navigation group")
step("RETURN"); step()
check(n.active and n.status().screen == "VideoOptions/VideoOptions", "tab command opens unnamed video widget")
check(n.status().focus == "button/videoButton", "activated tab retains graph focus after rebuild")
do
    -- The game disables the open page's button: it is said as the selected one, not as unavailable,
    -- and Enter on it is answered with that.
    local line, called = "", calls
    for _, row in ipairs(n.snapshot.entries) do if row.key == "button/videoButton" then line = tostring(row.selected) .. "/" .. tostring(row.enabled) end end
    check(line == "true/true", "the open page is selected and nothing else: " .. line)
    step("RETURN")
    check(calls == called and spoken[#spoken] == Host.translate("h46206b54gae33g4546ga5dfg13de4a4c66aa", "selected"), "Enter on it says so: " .. spoken[#spoken])
end
step("DOWN"); step("RETURN"); step()
check(n.active and n.status().focus == "button/keybindingButton", "keyboard tab activation retains focus")
step("TAB")
check(n.status().focus:find("/binding/1", 1, true) ~= nil, "unnamed binding button has a stable graph identity")
check(spoken[#spoken]:find("F5", 1, true) ~= nil, "keybinding reads the game's binding string")
local beforeBinding = calls
step("RETURN"); step()
check(calls == beforeBinding + 1 and not published, "binding request clicked once then releases all graph keys")
-- The game's window for the new key waits for a click no key reaches (2026-12-23): the player is
-- asked for the key, and once one was pressed and let go it is said with the window's buttons.
do
    local pressKey, gone
    Ext.Events = Ext.Events or {}
    local before = Ext.Events.KeyInput
    Ext.Events.KeyInput = { Subscribe = function(_, fn) pressKey = fn; return 7 end, Unsubscribe = function(_, id) gone = id end }
    local shown, applied, cancelled = node("TextBlock", { Text = "F5" }), 0, 0
    local clear = node("ls.LSButton", { Name = "KeybindClearBtn", Content = "Entfernen", Command = true })
    local cancel = node("ls.LSButton", { Name = "KeybindCancelBtn", Content = "Abbrechen", Command = true })
    local apply = node("ls.LSButton", { Name = "KeybindApplyBtn", Content = "Anwenden", Command = true })
    apply.onClick = function() applied = applied + 1; widgetModel.props.InputBindingVisible = false end
    cancel.onClick = function() cancelled = cancelled + 1; widgetModel.props.InputBindingVisible = false end
    settings.children[#settings.children + 1] = node("StackPanel", {}, { shown, node("TextBlock", { Text = "Schnellspeichern" }),
        node("StackPanel", {}, { clear, cancel, apply }) })
    settings.VisualChildrenCount = #settings.children
    widgetModel.props.InputBindingVisible = false; step(); widgetModel.props.InputBindingVisible = true; step()
    check(not published and spoken[#spoken]:find("Нажмите новую клавишу", 1, true), "the player is asked for the key: " .. spoken[#spoken])
    pressKey({ Key = "RETURN", Pressed = false }); step()
    check(not published, "letting go of the Enter that opened it is no key")
    pressKey({ Key = "LCTRL", Pressed = true }); pressKey({ Key = "U", Pressed = true }); shown.props.Text = "Strg + U"
    pressKey({ Key = "U", Pressed = false }); step()
    check(not published, "a chord is not over while a key is held")
    pressKey({ Key = "LCTRL", Pressed = false }); step()
    check(published and n.status().focus == "button/KeybindApplyBtn", "then the window's buttons are a list, on Apply")
    local all = table.concat(spoken, "\n", math.max(1, #spoken - 2))
    check(all:find("Schnellspeichern, Strg + U", 1, true) and all:find("Anwenden", 1, true), "the new key is said with its action: " .. all)
    step("RETURN"); step()
    check(applied == 1 and cancelled == 0 and gone == 7, "Enter applies it, and the key events are let go")
    widgetModel.props.InputBindingVisible = true; step()
    check(not published, "the next one is asked for anew")
    pressKey({ Key = "F6", Pressed = true }); pressKey({ Key = "F6", Pressed = false }); step()
    step("ESCAPE"); step()
    check(cancelled == 1 and applied == 1, "Escape there cancels")
    Ext.Events.KeyInput = before
end
widgetModel.props.InputBindingVisible = false; step()
check(n.active and n.status().focus:find("/binding/1", 1, true) ~= nil, "binding capture returns to same graph slot")
step("DOWN")
check(n.status().focus:find("/binding/2", 1, true) ~= nil
    and spoken[#spoken]:find("не назначено", 1, true) ~= nil, "unbound slot remains reachable and localized")
unboundModel.props.BindingString = "ResStr_3455818087"; unboundText.props.Text = "F6"; step()
check(n.status().focus:find("/binding/2", 1, true) ~= nil, "assigning a key preserves binding slot identity")
step("UP"); step("DOWN")
check(spoken[#spoken]:find("F6", 1, true) ~= nil, "assigned slot reads its current game value")

local beforeBackgroundFocus, beforeBackgroundSpeech = focusCalls, #spoken
windowFocused = false; step(); step()
check(not n.active and not published and focusCalls == beforeBackgroundFocus and #spoken == beforeBackgroundSpeech,
    "unfocused game cannot reattach, focus controls, or repeat speech")
windowFocused = true; step()
check(n.active, "window focus return reattaches")
mappingsAvailable = false; step()
check(not n.active and n.status().reason == "native UI mappings unavailable", "missing native mappings yield input explicitly")
mappingsAvailable = true; step()
check(n.active, "available native mappings permit attachment")
local controllerTab = node("ListBoxItem", { Content = "Звук", IsSelected = false,
    DataContext = node("ls.VMOptionInfo", { EventString = "AudioOptions" }) })
widgetModel.props.ActiveOptionsID = "GameOptions"
settings = node("ls.UIWidget", { Name = "Options_c", ContextName = "GameOptions", DataContext = widgetModel },
    { controllerTab, row, close })
step()
local controllerCalls = calls
-- The controller page is the game's to drive (tests/graph-follow-menus.lua): its tabs are read, never pressed.
check(n.snapshot.follow and not Host.perform(n.snapshot.context, "tab/AudioOptions", "activate"),
    "a controller tab is followed, not pressed")
step()
check(widgetModel.props.ActiveOptionsID == "GameOptions" and calls == controllerCalls,
    "the controller tab strip dispatches nothing from the graph")

-- Match the live page: 97 model rows, only 15 realized controls. Containers are
-- recycled, and ScrollIntoView is allowed to finish on a later client update.
local allOptions, virtualRows = {}, {}
local recycledToggle = node("ls.LSToggleButton", { Name = "TickBoxButton" })
local recycledRow = node("ListBoxItem", {}, { recycledToggle })
for i = 1, 97 do
    local dc = node("ls.VMTickBoxSetting", { ListItemType = "TickBox", OptionType = "Virtual" .. i,
        Text = "Setting " .. i, Value = i == 97, Enabled = true })
    allOptions[i] = dc
    if i <= 15 then virtualRows[i] = node("ListBoxItem", { DataContext = dc }, {
        node("ls.LSToggleButton", { Name = "TickBoxButton", DataContext = dc }) }) end
end
local virtualList = node("ListBox", { Name = "Options" }, virtualRows)
local requested, scrollCalls, virtualClicks = nil, 0, 0
function Ext.Graph.ScrollItemIntoView(list, item)
    assert(list == virtualList, "scroll must target the active options list")
    requested = item; scrollCalls = scrollCalls + 1
    return true
end
local function realizeRequested()
    recycledRow.props.DataContext = requested
    recycledToggle.props.DataContext = requested
    recycledToggle.onClick = function() virtualClicks = virtualClicks + 1 end
    virtualList.children = { recycledRow }
end
widgetModel.props.Options = allOptions
widgetModel.props.ActiveOptionsID = "VideoOptions"
settings = node("ls.UIWidget", { ContextName = "VideoOptions", DataContext = widgetModel }, { virtualList, close })
step()
check(n.snapshot.optionCount == 97 and n.snapshot.realizedCount == 15 and #n.snapshot.entries == 97
    and n.snapshot.back == "button/CloseButtonBottom",
    "full collection supplies every row while only fifteen controls exist; Close is Escape, not an entry")
allOptions[98] = node("ls.VMTickBoxSetting", { ListItemType = "TickBox", OptionType = "HOLD_TO_END_TURN",
    Text = "Controller-only hidden setting", Enabled = true })
allOptions[99] = node("ls.VMSliderSetting", { ListItemType = "Slider", OptionType = "UIScaling", Text = "Hidden scale" })
step()
check(#n.snapshot.entries == 97, "full collection preserves the keyboard XAML's collapsed option rules")
local virtualSpeech = #spoken
step("END")
check(n.status().focus == "option/Virtual97" and requested == allOptions[97], "End requests the real final model item")
check(#spoken == virtualSpeech, "unrealized focus waits for the real control before announcing")
realizeRequested(); step()
check(focused == recycledToggle and spoken[#spoken]:find("97", 1, true) ~= nil,
    "realized final row receives native focus and full-list position")
step("RETURN"); step()
check(virtualClicks == 1, "newly realized control activates exactly once")
step("UP")
check(n.status().focus == "option/Virtual96" and requested == allOptions[96], "recycled row retains model order and identity")
realizeRequested(); step()
check(focused == recycledToggle and n.status().focus == "option/Virtual96", "recycled control resolves to its new model")
step("HOME")
check(requested == allOptions[1], "Home returns to the full collection's first row")
realizeRequested(); step()
check(n.status().focus == "option/Virtual1", "realization does not change graph focus")
step("END")
local callsBeforeModal = calls
mode = "modal"; step()
check(not n.active and n.waitingFocus == nil and calls == callsBeforeModal,
    "modal transition cancels deferred focus without activating behind it")
mode = "settings"; widgetModel.props.Options = nil
settings = node("ls.UIWidget", { ContextName = "GameOptions", DataContext = widgetModel }, { row, close })
step()
check(n.active and n.waitingFocus == nil, "a new screen cannot reuse a pending virtual row")
-- Escape on the screen's Close: while the game takes the screen down its controls turn off, and
-- that is not said (heard 2026-12-21: "unavailable" alone after every close of the inventory).
do
    local activate = Ext.Graph.Activate
    function Ext.Graph.Activate(control)
        if control == close then calls = calls + 1; return true end
        return activate(control)
    end
    local focusKey, said = n.status().focus, #spoken
    step("ESCAPE")
    setting.props.Enabled, toggle.props.IsEnabled = false, false
    step()
    check(#spoken == said and n.status().focus == focusKey,
        "the screen Escape closes says nothing as its controls turn off: " .. tostring(spoken[#spoken]))
    -- The close did not happen: past a second the entry still unavailable is said, once, and the
    -- screen's changes are said again.
    for _ = 1, 10 do step() end
    check(#spoken == said + 1 and spoken[#spoken] == localized.t("Unavailableba691ba0", "unavailable"),
        "a screen that stays up says its entry is unavailable after the wait: " .. (#spoken - said) .. ", " .. tostring(spoken[#spoken]))
    setting.props.Enabled, toggle.props.IsEnabled = true, true
    step()
    check(spoken[#spoken] == localized.t("h76bfc212gcdd9g4c2ag899eg6bbeaf84f1e5", "available"),
        "a screen still up after the wait says its changes again: " .. tostring(spoken[#spoken]))
    -- Escape that stays on the screen and lands on another entry (a spell's variants closing on
    -- the action bar, review of #16, 2026-12-22): the landing is said at once.
    step("ESCAPE")
    said = #spoken
    row.props.Visibility = "Collapsed"
    step()
    check(#spoken > said and n.status().focus ~= focusKey, "a landing after Escape is said within the wait: " .. tostring(spoken[#spoken]))
    row.props.Visibility = nil
    for _ = 1, 12 do step() end
    if n.status().focus ~= focusKey then step("HOME") end
    -- Without Escape, a control turning off is said, as before.
    setting.props.Enabled, toggle.props.IsEnabled = false, false
    step()
    check(spoken[#spoken] == localized.t("Unavailableba691ba0", "unavailable"),
        "a control turning off under the cursor is still said: " .. tostring(spoken[#spoken]))
    setting.props.Enabled, toggle.props.IsEnabled = true, true
    step()
    Ext.Graph.Activate = activate
end

local arrowModel = node("ls.VMKeyBinding", { BindingString = "ResStr_3455818087" })
local forwardModel = node("ls.VMKeyBinding", { BindingString = "ResStr_3455818087" })
local forwardRowModel = node("ls.VMKeybindingSetting", { ListItemType = "KeyBinding", Text = "Камера вперед",
    Enabled = true, Bindings = { forwardModel, arrowModel } })
local forwardRow = node("ListBoxItem", { DataContext = forwardRowModel }, {
    node("ls.LSButton", { CommandParameter = forwardModel }, { node("TextBlock", { Text = "W" }) }),
    node("ls.LSButton", { CommandParameter = arrowModel }, { node("TextBlock", { Text = "Стрелка вверх" }) }) })
virtualList.children = { keyRow }
widgetModel.props.Options = { keyRowModel, forwardRowModel }
widgetModel.props.ActiveOptionsID = "KeybindingOptions"
settings = node("ls.UIWidget", { ContextName = "KeybindingOptions", DataContext = widgetModel }, { virtualList, close })
step(); step("END")
check(n.waitingFocus and requested == forwardRowModel, "offscreen binding slot requests its owning option row")
virtualList.children = { forwardRow }; step()
check(n.status().focus:find("/binding/2", 1, true) ~= nil
    and spoken[#spoken]:find("Стрелка вверх", 1, true) ~= nil, "realized secondary binding speaks its game's localized key name")
step("UP")
check(spoken[#spoken]:find("W", 1, true) ~= nil and not spoken[#spoken]:find("ResStr_", 1, true),
    "shared localization handles never replace distinct rendered key names")

-- Live Keyboard rows 3 and 16 have distinct authored text handles but the same
-- Russian caption. Only the first row is initially realized; the second belongs
-- to another command group. Labels must not merge their identities or actions.
local cameraHandles = { "h69a7a541gec68g4576ga8a0g54dcbbd9624c", "hea0c247ag0851g45b9g9a51gcc36e80cbce5" }
local cameraCaption, activatedCamera = "Камера назад", nil
local oldTranslate = Ext.Loca.GetTranslatedString
Ext.Loca.GetTranslatedString = function(s)
    if s == cameraHandles[1] or s == cameraHandles[2] then return cameraCaption end
    return oldTranslate(s)
end
local function cameraRow(handle, keyName)
    local slot = node("ls.VMKeyBinding", { BindingString = "ResStr_3455818087" })
    local model = node("ls.VMKeybindingSetting", { ListItemType = "KeyBinding", Text = handle,
        Enabled = true, Bindings = { slot } })
    local button = node("ls.LSButton", { CommandParameter = slot }, { node("TextBlock", { Text = keyName }) })
    button.onClick = function() activatedCamera = model end
    return model, node("ListBoxItem", { DataContext = model }, { button }), button
end
local camera1, cameraRow1, cameraButton1 = cameraRow(cameraHandles[1], "S")
local camera2, cameraRow2, cameraButton2 = cameraRow(cameraHandles[2], "Стрелка вниз")
widgetModel.props.Options = { camera1, camera2 }
virtualList.children = { cameraRow1 }
settings = node("ls.UIWidget", { ContextName = "KeybindingOptions", DataContext = widgetModel }, { virtualList, close })
step()
check(n.active, "equal translated captions do not detach the keyboard graph")
local cameraKey1, cameraKey2 = n.snapshot.entries[1].key, n.snapshot.entries[2].key
check(cameraKey1 ~= cameraKey2 and n.snapshot.entries[1].label == n.snapshot.entries[2].label,
    "distinct authored commands retain separate identities with the same spoken label")
for _ = 1, 3 do
    if n.graph:currentStop() == "options" then break end
    step("TAB")
end
step("HOME"); step("RETURN"); step()
check(activatedCamera == camera1 and focused == cameraButton1, "first equal-caption command targets its own button")
step("END")
check(n.status().focus == cameraKey2 and requested == camera2 and n.waitingFocus,
    "offscreen equal-caption command requests its own model")
virtualList.children = { cameraRow2 }; step()
check(n.status().focus == cameraKey2 and focused == cameraButton2
    and spoken[#spoken]:find("Стрелка вниз", 1, true) ~= nil,
    "virtualization preserves the second command's identity and binding speech")
step("RETURN"); step()
check(activatedCamera == camera2, "second equal-caption command activates independently")

-- Recreate both model objects and the root, as a tab rebuild does. Translation
-- may change; authored identity and remembered focus must survive both changes.
camera1, cameraRow1, cameraButton1 = cameraRow(cameraHandles[1], "S")
camera2, cameraRow2, cameraButton2 = cameraRow(cameraHandles[2], "Down")
widgetModel.props.Options = { camera1, camera2 }
virtualList.children = { cameraRow2 }
cameraCaption = "Camera backward"
settings = node("ls.UIWidget", { ContextName = "KeybindingOptions", DataContext = widgetModel }, { virtualList, close })
step()
check(n.active and n.status().focus == cameraKey2 and n.snapshot.entries[1].key == cameraKey1
    and n.snapshot.entries[2].key == cameraKey2, "model rebuild and translation changes preserve command identities and focus")
check(spoken[#spoken]:find("Camera backward", 1, true) ~= nil and spoken[#spoken]:find("Down", 1, true) ~= nil,
    "stable identities still speak the current localized label and rendered binding")
activatedCamera = nil; step("RETURN"); step()
check(activatedCamera == camera2, "rebuilt command resolves its new live model instead of a stale object")
-- A class mod's handles have shapes of their own (issue #45, 2026-12-13): they are translated
-- like Larian's, and one the game cannot translate is never read out as hex.
do
    local modded = { he49c8d7b6c5c4288b3e0ab938aaa92d3be73 = "Momentary Endeavour",
        h34aaa6ab55ac49d38f3b1d093710e717g997 = "Reveal Weak Spot" }
    Ext.Loca.GetTranslatedString = function(s) return modded[s] or s end
    local uiText = Host.ui().text
    check(uiText("he49c8d7b6c5c4288b3e0ab938aaa92d3be73") == "Momentary Endeavour"
        and uiText("h34aaa6ab55ac49d38f3b1d093710e717g997") == "Reveal Weak Spot", "a mod's own handle shapes are translated")
    check(uiText("ha658dc5ea6a546d299fb6337c57eb29da18g") == nil, "an untranslated handle is not read out")
    check(uiText("headache") == "headache" and uiText("Hold Person") == "Hold Person", "words that start with h stay words")
end
Ext.Loca.GetTranslatedString = oldTranslate
check(table.concat(traces, "\n"):find("reason=keybinding capture", 1, true) ~= nil
    and table.concat(traces, "\n"):find("action=activate", 1, true) ~= nil,
    "trace records actions and exact detach reasons")
n.stop()
check(not n.active and not published, "stop releases input")

-- Real MainMenu.xaml introduces the primary buttons every 100 ms, after the
-- account panel. Exercise raw ticks so the settling interval is not skipped.
mode = "menu"
local account = node("ls.LSButton", { Name = "LarianAccountBtn", Content = "Larian account" })
local loginText = node("TextBlock", { Name = "LogInTxt", Text = "Connect with friends" })
local createText = node("TextBlock", { Name = "CreateAccountTxt", Text = "Create an account" })
local version = node("TextBlock", { Name = "VersionString", Text = "v4.1.1" })
local legal = node("TextBlock", { Name = "LegalLine", Text = "Copyright" })
local feedback = node("TextBlock", { Name = "UserFeedback", Text = "Feedback notice" })
local primary = node("Control", { Name = "MainButtons", Opacity = 0 }, { newGame })
local warning = node("Grid", { Name = "SettingsHaveUnofficialModWarning", Visibility = "Hidden" })
main = node("ls.UIWidget", { Name = "MainMenu", IsVisible = true },
    { loginText, account, createText, version, legal, feedback, primary, warning })
local menuReader = Navigator.new(Host, K)
local function pulse(key, shift)
    if key then queue[#queue + 1] = { context = published.context, key = key, shift = shift } end
    tick = tick + 100
    menuReader.tick()
end
local speechBeforeMenu, focusBeforeMenu = #spoken, focusCalls
menuReader.start()
for _ = 1, 12 do pulse() end
check(not menuReader.active and not published and #spoken == speechBeforeMenu and focusCalls == focusBeforeMenu,
    "account and footer appearing first do not acquire input, speech or focus")
primary.props.Opacity = 1
pulse()
check(menuReader.pendingAttach and not menuReader.active, "primary menu waits for the staggered reveal")
primary.children = { newGame, options }; pulse()
local quit = node("ls.LSButton", { Name = "QuitGameButton", Content = "Quit" })
primary.children = { newGame, options, quit }; pulse()
pulse(); pulse()
check(not menuReader.active and #spoken == speechBeforeMenu, "each revealed button extends the settling interval")
pulse()
check(menuReader.active and menuReader.status().focus == "button/NewGameButton" and focused == newGame,
    "settled menu begins at the first primary action despite account-first tree order")
check(#spoken == speechBeforeMenu + 1, "opening animation produces a single complete menu announcement")
check(table.concat(menuReader.graph:stopsOf(), ",") == "menu,account,information",
    "main actions, account and footer have separate Tab groups")
pulse("END")
check(menuReader.status().focus == "button/QuitGameButton", "menu arrows and End exclude account and footer")
pulse("TAB")
check(menuReader.status().focus == "button/LarianAccountBtn", "account button is first in its own Tab group")
-- The panel's two lines are said with its one button, not as stops that sound like choices
-- (heard 2026-12-19: three entries, only one could be pressed).
check(spoken[#spoken]:find("Connect with friends",1,true) and spoken[#spoken]:find("Create an account",1,true),
    "the account explanation is said with the account button: " .. tostring(spoken[#spoken]))
pulse("DOWN")
check(menuReader.status().focus == "button/LarianAccountBtn", "the account group holds the button alone")
pulse("TAB")
check(menuReader.status().focus == "text/VersionString" and spoken[#spoken]:find("Информация",1,true),
    "footer group announces its purpose and actual game version")
pulse("DOWN"); check(menuReader.status().focus == "text/LegalLine", "legal notice is readable")
pulse("DOWN"); check(menuReader.status().focus == "text/UserFeedback", "visible feedback notice is readable")
feedback.props.Visibility = "Collapsed"; pulse()
local infoSnapshot = Host.snapshot()
local keys = {}; for _, e in ipairs(infoSnapshot.entries) do keys[e.key] = e end
check(not keys["text/UserFeedback"] and not keys["button/NewGameButton"].value,
    "hidden footer text and hidden warning icons stay silent")
local savedTranslate = Ext.Loca.GetTranslatedString
Ext.Loca.GetTranslatedString = function(s)
    if s == "h61df9aeag7c90g43cbgaac8g1c3d458ebcee" then return "Unofficial mods" end
    return savedTranslate(s)
end
warning.props.Visibility = "Visible"; pulse()
local warned = Host.snapshot()
check(warned.entries[1].value == "Unofficial mods", "visible New Game warning uses its authored localized meaning")
local continue = node("ls.LSButton", { Name = "ContinueButton", Content = "Continue" })
local savePreview = node("Grid", { Name = "CurrentGameInfo", Visibility = "Visible" }, {
    node("TextBlock", { Text = "Protagonist" }), node("TextBlock", { Text = "Tav" }),
    node("TextBlock", { Text = "Difficulty" }), node("TextBlock", { Text = "Honour" }),
    node("TextBlock", { Text = "Location" }), node("TextBlock", { Text = "Lower City" }),
    node("TextBlock", { Text = "Time played" }), node("TextBlock", { Text = "20 h" }) })
primary.children = { continue, newGame, options, quit, savePreview }
local withSave = Host.snapshot()
local savePage = Host.tooltip(withSave.context, "button/ContinueButton")
check(savePage and #savePage.lines == 8, "Continue exposes all rendered save-preview labels and values on Space")
savePreview.props.Visibility = "Collapsed"
check(Host.tooltip(withSave.context, "button/ContinueButton") == nil, "hidden save previews are not exposed")
account.props.Visibility = "Collapsed"; loginText.props.Visibility = "Collapsed"; createText.props.Visibility = "Collapsed"
main.children[#main.children+1] = node("ls.LSButton", { Name = "AccountManagementBtn" }, {
    node("TextBlock", { Name = "accountStateLabel", Text = "Signed in" }),
    node("TextBlock", { Name = "accountName", Text = "Player name" }) })
local signedIn = Host.snapshot(); local accountEntries = {}
for _, e in ipairs(signedIn.entries) do if e.stop == "account" then accountEntries[#accountEntries+1] = e end end
check(#accountEntries == 1 and accountEntries[1].key == "button/AccountManagementBtn"
    and accountEntries[1].label == "Signed in, Player name", "signed-in account exposes the current status and visible username once")
menuReader.stop()
local withSaveReader = Navigator.new(Host,K); withSaveReader.start()
tick=tick+100; withSaveReader.tick(); tick=tick+300; withSaveReader.tick()
check(withSaveReader.status().focus == "button/ContinueButton", "fresh menu with a save starts on Continue")
withSaveReader.stop()
Ext.Loca.GetTranslatedString = savedTranslate

-- The BG3Access tab: the world's own settings model (a11y-world n.settings) read as a page of
-- the Options, its pages opened with Enter, Escape back up and, from the top, the game's Back.
do
    local Keys = assert(loadfile(root .. "/lua/a11y-world-keys.lua"))()
    local Audio = assert(loadfile(root .. "/lua/a11y-world-audio.lua"))()
    local Core = assert(loadfile(root .. "/lua/a11y-world.lua"))()
    local clock, keyQueue, cues, saved, active = 0, {}, {}, nil, false
    local worldHost
    worldHost = { time = function() return clock end, context = function() return nil end,
        translate = function(_, fallback) return fallback end, format = function(_, fallback, ...) return string.format(fallback, ...) end,
        speak = function() end, loadConfig = function() return {} end, saveConfig = function(c) saved = c end,
        cue = function(name, gain, pan, pitch) cues[#cues + 1] = { name = name, at = clock, pan = pan, pitch = pitch }; return true end,
        audioActive = function(on) active = on end, stopAudio = function() end,
        publish = function(c) worldHost.published = c end, release = function() keyQueue = {} end,
        poll = function() local e = table.remove(keyQueue, 1); if e then return table.unpack(e) end end,
        held = function() return {} end }
    local world = Core.new(worldHost, Keys, Audio)
    WorldUI = { nav = world }
    mode = "settings"
    local function find(s, key) for _, e in ipairs(s.entries) do if e.key == key then return e end end end
    local s = Host.snapshot()
    check(find(s, "tab/BG3Access") and find(s, "button/CloseButtonBottom"), "the BG3Access tab joins the game's page")
    check(Host.perform(s.context, "tab/BG3Access", "activate"), "the tab is chosen")
    s = Host.snapshot()
    check(s.title == "BG3Access" and find(s, "tab/BG3Access").selected and not find(s, "button/CloseButtonBottom")
        and find(s, "mod/BG3Access/pages/navigation") and find(s, "mod/BG3Access/pages/keys")
        and find(s, "mod/BG3Access/pages/glossary") and s.back == "mod/back", "its page lists the three pages instead of the game's rows")
    Host.perform(s.context, "mod/BG3Access/pages/navigation", "activate")
    s = Host.snapshot()
    local primary = find(s, "mod/BG3Access/navigation/primary")
    check(s.title == "Navigation" and primary and primary.adjust and primary.value == "continuous", "Navigation holds the settings")
    check(Host.perform(s.context, primary.key, "adjust", 1) and saved and saved.primary == "steps"
        and find(Host.snapshot(), primary.key).value == "steps", "Right changes a setting and saves it")
    Host.perform(s.context, "mod/back", "activate")
    s = Host.snapshot()
    check(s.title == "BG3Access" and find(s, "mod/BG3Access/pages/keys"), "Escape goes back to the pages")
    Host.perform(s.context, "mod/BG3Access/pages/keys", "activate")
    s = Host.snapshot()
    local forward = find(s, "mod/BG3Access/keys/forward")
    check(s.title == "Key bindings" and forward and forward.value:find("^W") and find(s, "mod/BG3Access/keys/resetKeys"),
        "Key bindings lists the world keys and their own reset")
    Host.perform(s.context, forward.key, "activate")
    local waiting, why = Host.snapshot()
    check(waiting == nil and why == "keybinding capture", "a binding waiting for its key stands the graph aside")
    clock = clock + 0.02; world.tick()
    check(worldHost.published == "settings/capture/forward", "the world's input takes the new key")
    keyQueue[#keyQueue + 1] = { "settings/capture/forward", Keys.chord("D"), false }
    clock = clock + 0.02; world.tick()
    check(saved.bindings.forward == nil and Host.snapshot() == nil, "a key already in use is refused and the capture waits")
    keyQueue[#keyQueue + 1] = { "settings/capture/forward", Keys.chord("F9"), false }
    clock = clock + 0.02; world.tick()
    s = Host.snapshot()
    check(s and find(s, forward.key).value == "F9" and saved.bindings.forward, "a free key is bound and the page comes back")
    Host.perform(s.context, "mod/BG3Access/keys/resetKeys", "activate")
    check(find(Host.snapshot(), forward.key).value == forward.value and saved.primary == "steps", "the keys' reset leaves the settings alone")
    Host.perform(s.context, "mod/back", "activate")
    s = Host.snapshot()
    Host.perform(s.context, "mod/BG3Access/pages/glossary", "activate")
    s = Host.snapshot()
    check(s.title == "Audio glossary" and #s.entries == 1 + #Audio.GLOSSARY, "the glossary lists every sound")
    Host.perform(s.context, "mod/BG3Access/glossary/WallRight", "activate")
    clock = clock + 0.4; world.tick()
    check(#cues == 0, "the sound waits after Enter")
    clock = clock + 0.15; world.tick()
    check(#cues == 1 and cues[1].name == "walltones/1/east" and cues[1].pan == 1 and active, "then plays, panned as in play")
    Host.perform(s.context, "mod/back", "activate"); s = Host.snapshot()
    check(Host.perform(s.context, "mod/back", "activate") and mode == "menu", "Escape from the pages is the game's Back")
    mode = "settings"
    check(not Host.snapshot().title or Host.snapshot().title ~= "BG3Access", "the Options open on the game's page again")
    local reader = Navigator.new(Host, K); reader.start()
    local function settle() tick = tick + 100; reader.tick(); tick = tick + 300; reader.tick() end
    settle()
    s = Host.snapshot(); Host.perform(s.context, "tab/BG3Access", "activate")
    s = Host.snapshot(); Host.perform(s.context, "mod/BG3Access/pages/glossary", "activate")
    settle()
    check(reader.status().focus == "mod/BG3Access/glossary/Enemy", "a page opens on its first row: " .. tostring(reader.status().focus))
    s = Host.snapshot(); Host.perform(s.context, "mod/back", "activate"); s = Host.snapshot()
    Host.perform(s.context, "mod/BG3Access/pages/keys", "activate"); s = Host.snapshot()
    Host.perform(s.context, "mod/BG3Access/keys/forward", "activate")
    check(world.settings.listening(), "a binding waits for its key")
    mode = "menu"; settle()
    check(not world.settings.listening(), "leaving the Options drops a capture still waiting")
    reader.stop()
    WorldUI = nil
end
-- An Options page with tabs and Close alone: Close is still no entry (the tabs are there to
-- land on), and Escape still presses it.
do
    local saved, savedMode = settings, mode
    widgetModel.props.ActiveOptionsID = "GameOptions"
    settings = node("ls.UIWidget", { Name = "GameOptions", IsVisible = true, DataContext = widgetModel },
        { node("ls.LSButton", { Name = "videoButton", Content = "Видео", Command = true }), close })
    mode = "settings"
    local s = Host.snapshot()
    local listed = false
    for _, e in ipairs(s.entries) do if e.key == "button/CloseButtonBottom" then listed = true end end
    check(not listed and #s.entries > 0 and s.back == "button/CloseButtonBottom",
        "a page of tabs alone keeps Close off the list and on Escape")
    settings, mode = saved, savedMode
end
-- An action on a number key (an entry with assignKey, the action bar's actions): Backslash, then
-- a number key, places it; Backspace takes it off every number key; Escape gives up; any other key
-- gives up and does what it always does. The number keys and Backspace are the graph's only while
-- a key is being chosen.
do
    local now, said, owned, events, performed = 0, {}, {}, {}, {}
    local screen = { key = "Bar", context = "bar", title = "Action bar", entries = {
        { key = "slot/jump", label = "Jump", stop = "actions", activate = true, assignKey = true },
        { key = "slot/bolt", label = "Fire Bolt", stop = "actions", activate = true, assignKey = true, secondary = true },
        { key = "turn", label = "End turn", stop = "turn", activate = true } } }
    local host = {
        time = function() return now end,
        speak = function(line) said[#said + 1] = line end,
        log = function(s) error(s) end, trace = function() end,
        translate = function(_, fallback) return fallback end,
        format = function(_, fallback, ...) return string.format(fallback, ...) end,
        keyWord = function() return "#" end,
        snapshot = function() return screen end,
        perform = function(context, key, action, direction)
            if action == "assign" then performed[#performed + 1] = { key = key, action = action, direction = direction } end
            return true end,
        publish = function(context, keys) owned = { context = context }; for _, k in ipairs(keys) do owned[k] = true end; return true end,
        poll = function() local e = table.remove(events, 1); if e then return e[1], e[2], e[3], e[4], e[5] end end,
        canType = function() return true end,
        release = function() events = {}; owned = {} end,
        subscribe = function() return 1 end, unsubscribe = function() end,
        tooltip = function() end,
    }
    local bar = Navigator.new(host, K)
    local function tick() now = now + 100; bar.tick() end
    local function press(key)
        if not owned.context then tick() end
        events[#events + 1] = { owned.context, key }; tick()
        if not owned.context then tick() end
    end
    bar.start(); now = now + 100; bar.tick()
    check(bar.active and bar.status().focus == "slot/jump", "the bar opens on its first action")
    check(owned.BACKSLASH and owned.NONUSHASH and not owned.NUM_1 and not owned.BACKSPACE,
        "an assignable action owns Backslash, not yet the number keys or Backspace")
    press("BACKSLASH")
    check(said[#said]:find("Press a number key", 1, true) and owned.NUM_1 and owned.EQUALS and owned.BACKSPACE and owned.ESCAPE,
        "Backslash asks for the key and takes the number keys and Backspace: " .. tostring(said[#said]))
    press("NUM_3")
    check(performed[#performed] and performed[#performed].action == "assign" and performed[#performed].direction == 3
        and performed[#performed].key == "slot/jump", "a number key places the action on that key")
    check(not owned.NUM_1, "and the number keys are the game's again")
    press("BACKSLASH"); press("MINUS")
    check(performed[#performed].direction == 11, "Minus is key 11")
    press("BACKSLASH"); press("BACKSPACE")
    check(performed[#performed].direction == 0, "Backspace takes it off every number key")
    local count = #performed
    press("BACKSLASH"); press("ESCAPE")
    check(#performed == count and said[#said] == "Cancelled" and bar.active, "Escape gives up and keeps the screen")
    press("BACKSLASH"); press("DOWN")
    check(#performed == count and bar.status().focus == "slot/bolt", "another key gives up and does what it does")
    press("NUM_2")
    check(#performed == count, "a number key with no Backslash before it is not taken")
    check(owned.BACKSPACE, "an action with its own right click keeps Backspace")
    -- A letter is another key too (review of #2): searched away and back again, the number placed
    -- the action, though nothing had been asked for since.
    local function typed(letter)
        events[#events + 1] = { owned.context, letter:upper(), false, false, letter }; tick()
    end
    press("UP")
    press("BACKSLASH"); typed("i")
    check(bar.status().focus == "slot/bolt" and not owned.NUM_1, "a letter gives up choosing and searches: " .. tostring(bar.status().focus))
    press("ESCAPE"); typed("j")
    check(bar.status().focus == "slot/jump", "and the search comes back to the action")
    events[#events + 1] = { owned.context, "NUM_3" }; tick()
    check(#performed == count, "where a number key places nothing")
    press("ESCAPE"); press("DOWN")
    press("BACKSLASH")
    check(owned.ESCAPE, "and Escape is taken while choosing")
    press("BACKSPACE")
    check(performed[#performed].direction == 0 and performed[#performed].key == "slot/bolt",
        "while choosing, Backspace takes off rather than right-clicking")
    press("TAB"); tick()
    check(bar.status().focus == "turn" and not owned.BACKSLASH, "an entry that cannot be assigned does not own Backslash")
    -- The wait has an end: after ten seconds the number keys are the game's again, said as
    -- "Cancelled", and a late number places nothing (review of #5: ten minutes later it still
    -- took the next one; five seconds left little once the prompt was heard out).
    press("TAB")
    check(bar.status().focus:find("^slot/"), "back on an action: " .. tostring(bar.status().focus))
    count = #performed
    press("BACKSLASH")
    check(owned.NUM_1, "choosing a key takes the number keys")
    for _ = 1, 50 do tick() end
    check(owned.NUM_1, "after five seconds the number keys are still held")
    for _ = 1, 51 do tick() end
    check(not owned.NUM_1 and not owned.ESCAPE and owned.BACKSLASH and said[#said] == "Cancelled",
        "after ten seconds the wait ends, says so, and the number keys are let go: " .. tostring(said[#said]))
    events[#events + 1] = { owned.context, "NUM_4" }; tick()
    check(#performed == count, "a number key after the wait places nothing")
    -- A change of character with the wait open (the bar's context names the character) ends it.
    press("BACKSLASH")
    check(owned.NUM_1, "choosing again")
    screen = { key = screen.key, context = "bar/gale", title = screen.title, entries = screen.entries }
    tick()
    check(not owned.NUM_1, "a change of character ends the wait")
    events[#events + 1] = { owned.context, "NUM_4" }; tick()
    check(#performed == count, "and the new character's bar takes no number from it")
    bar.stop()
end
check(#errors == 0, table.concat(errors, "\n"))

-- An entry that hands its keys to the world layer (the journal's map cursor, 2026-12-20): the
-- graph keeps only Tab and Escape there, and says so to the world.
do
    local performed = {}
    local mapSnapshot = { key = "JournalMap", title = "Map", context = "map-screen", stopTitles = { map = "Map", waypoints = "Waypoints" },
        initialKey = "map", back = "button/CloseButton",
        entries = { { key = "map", label = "Map cursor", stop = "map", role = "Text", worldKeys = true },
            { key = "waypoint/grove", label = "Emerald Grove", stop = "waypoints", role = "Button", activate = true },
            { key = "waypoint/ruins", label = "Overgrown Ruins", stop = "waypoints", role = "Button", activate = true, enabled = false } } }
    local stub = setmetatable({
        snapshot = function() return mapSnapshot end,
        perform = function(context, key, action) performed[#performed + 1] = key .. ":" .. action; return true end,
    }, { __index = Host })
    local mapReader = Navigator.new(stub, K)
    mode = "menu"
    mapReader.start()
    for _ = 1, 3 do tick = tick + 100; mapReader.tick() end
    local function owns(key) for _, k in ipairs(published and published.keys or {}) do if k == key then return true end end end
    check(mapReader.active and mapReader.status().focus == "map", "the map page opens on the map cursor")
    check(owns("TAB") and owns("ESCAPE") and not owns("UP") and not owns("RETURN") and not owns("HOME") and published.text ~= true,
        "on the map cursor the graph holds only Tab and Escape, and no letters")
    check(mapReader.worldKeysEntry() and mapReader.worldKeysEntry().key == "map", "the world is told the keys are its own")
    local ok, travelWhy = mapReader.activateWhere(function(e) return e.label == "Emerald Grove" end)
    check(ok and performed[#performed] == "waypoint/grove:activate", "a waypoint row runs for the map cursor's Enter")
    check(travelWhy == nil, "a travel that ran gives no refusal reason")
    local refused, why = mapReader.activateWhere(function(e) return e.label == "Overgrown Ruins" end)
    check(not refused and why == "disabled", "a greyed-out waypoint is refused with its reason")
    local _, missing = mapReader.activateWhere(function(e) return e.label == "Nowhere" end)
    check(missing == "missing", "a waypoint the page does not list is refused")
    queue[#queue + 1] = { context = published.context, key = "TAB" }
    tick = tick + 100; mapReader.tick()
    check(mapReader.status().focus == "waypoint/grove" and owns("UP") and not mapReader.worldKeysEntry(),
        "Tab leaves the map cursor, and the graph's keys are its own again")
    -- The map cursor's Enter closes the map with Escape's own entry, the page's Close button.
    local closed = mapReader.back()
    check(closed and performed[#performed] == "button/CloseButton:activate", "back runs the page's back entry, as Escape does")
    mapReader.stop()
end
assert(loadfile(root .. "/BG3Access/Mods/BG3Access/ScriptExtender/Lua/BootstrapClient.lua"))
assert(loadfile(root .. "/lua/a11y-pad.lua"))
-- A page that fades out after its Close was pressed shows its rows once more with that button
-- disabled, so with another context (Examine, live 2026-12-25): it is not announced again. One
-- that is still there after a moment is, and so is another page behind the same name at once.
do
    local clock, said, pressed, keys = 0, {}, 0, {}
    local function page(enabled, extra)
        local entries = { { key = "text/1", label = "High Elf", stop = "content", role = "Text", enabled = true },
            { key = "button/Close", label = "Close", stop = "actions", role = "Button", enabled = enabled, activate = true } }
        if extra then table.insert(entries, 2, { key = extra, label = extra, stop = "content", role = "Text", enabled = true }) end
        return { key = "Examine", title = "Myrana", context = "Examine" .. tostring(enabled) .. tostring(extra), back = "button/Close",
            initialKey = "text/1", entries = entries }
    end
    local shown = page(true)
    local fake = setmetatable({ time = function() return clock end, speak = function(line) said[#said + 1] = line end,
        snapshot = function() return shown, not shown and "no supported screen" or nil end, publish = function() return true end,
        release = function() end, perform = function(_, key) if key == "button/Close" then pressed = pressed + 1 end return true end,
        poll = function() local key = table.remove(keys, 1); if key then return key[1], key[2], false, false end end,
        padPoll = function() end, padPublish = function() return false end, padAvailable = function() return false end,
        inputSeen = function() end, clearTooltips = function() end, blackbox = function() end, playtest = function() end }, { __index = Host })
    local nav = Navigator.new(fake, assert(loadfile(root .. "/lua/a11y-graph.lua"))(), Tooltips)
    local function tick(ms) clock = clock + (ms or 100); nav.tick() end
    tick(); tick()
    check(#said == 1 and said[1]:find("Myrana", 1, true), "the page is announced: " .. tostring(said[1]))
    local function escape() keys[1] = { nav.context, "ESCAPE" }; tick() end
    escape(); check(pressed == 1, "Escape presses its Close")
    shown = page(false); tick(); tick(); tick()
    check(#said == 1, "the closing page says nothing more: " .. tostring(said[2]))
    shown = nil; tick(); check(#said == 1 and not nav.active, "and is gone")
    shown = page(true); tick(); check(#said == 2, "opened again it is announced")
    escape(); shown = page(false); for _ = 1, 12 do tick() end
    check(#said == 3, "a page that stays open after all is announced after a moment")
    shown = page(true); tick(); escape(); local before = #said; shown = page(true, "text/2"); tick()
    check(#said == before + 1, "another page under the same name is announced at once")
    -- Rows that vanish one after the other under the cursor are the same closing page (the appearance
    -- page after Back, 2026-12-28), and so is the button its own press turned off (the character panel).
    before = #said
    escape()
    shown = page(true, "text/2"); table.remove(shown.entries, 1); tick()
    table.remove(shown.entries, 1); tick()
    check(#said == before, "a closing page that loses its rows says none of them: " .. tostring(said[#said]))
    shown = nil; tick()
    shown = page(true); tick(); keys[1] = { nav.context, "TAB" }; tick()
    check(said[#said] == "Close", "on its Close button: " .. tostring(said[#said]))
    -- So is a row under the cursor that goes grey while Escape closes the page (the character panel,
    -- live 2026-12-28).
    do
        local held = page(true); shown = held; tick()
        keys[1] = { nav.context, "TAB" }; tick()
        if nav.state.curKey.key ~= "text/1" then keys[1] = { nav.context, "TAB" }; tick() end
        check(nav.state.curKey.key == "text/1", "on a row that is not Close")
        local lines = #said
        escape()
        local grey = page(true); grey.entries[1].enabled = false; shown = grey; tick(); tick()
        check(#said == lines, "a row that goes grey with its page is not told: " .. tostring(said[#said]))
        shown = nil; tick(); shown = page(true); tick()
        if nav.state.curKey.key ~= "button/Close" then keys[1] = { nav.context, "TAB" }; tick() end
    end
    -- The same page with its button off, as a new reading of it (the context leaves such states out).
    local function off() local p = page(false); p.context = page(true).context; return p end
    before = #said; keys[1] = { nav.context, "RETURN" }; tick()
    shown = off(); tick(); tick(); tick()
    check(#said == before, "Close turned off by its own press is not told as unavailable: " .. tostring(said[#said]))
    shown = nil; tick(); check(#said == before, "and the page is gone")
    shown = page(true); tick()
    check(nav.state.curKey.key == "button/Close", "an ordinary page keeps its place")
    before = #said; keys[1] = { nav.context, "RETURN" }; tick()
    shown = off(); for _ = 1, 12 do tick() end
    check(#said == before + 1 and said[#said] == Host.translate("Unavailableba691ba0", "unavailable"), "while a page that stays says so after a second: " .. tostring(said[#said]))
    shown = page(true); tick(); before = #said
    shown = off(); tick()
    check(#said == before + 1 and said[#said] == Host.translate("Unavailableba691ba0", "unavailable"), "and what no press did is told at once: " .. tostring(said[#said]))
end
-- Windows that show another thing each time they open begin at their start then, and keep the place
-- while something in them changes (the player's sessions of 26 to 28 December 2026: every container
-- opened on "Take all", a letter at its last line, each equipment slot at "Close").
do
    local clock, said, keys = 0, {}, {}
    local function loot(name, items, late)
        local entries = {}
        for _, item in ipairs(items) do entries[#entries + 1] = { key = "item/" .. item, label = item, stop = "container", role = "Button", enabled = true, activate = true } end
        if #items == 0 then entries[1] = { key = "empty", label = "Empty", stop = "container", role = "Text", enabled = true } end
        if not late then entries[#entries + 1] = { key = "takeAll", label = "Take all", stop = "actions", role = "Button", enabled = true, activate = true } end
        return { key = "Loot", title = name, context = name .. table.concat(items, ",") .. tostring(late), scope = "window " .. name, anew = true,
            entries = entries, stopTitles = { container = name, actions = "Actions" }, initialKey = entries[1].key }
    end
    local shown
    local fake = setmetatable({ time = function() return clock end, speak = function(line) said[#said + 1] = line end,
        snapshot = function() return shown, not shown and "no supported screen" or nil end, publish = function() return true end,
        release = function() end, perform = function() return true end, trace = function() end,
        poll = function() local key = table.remove(keys, 1); if key then return key[1], key[2], key[3], false end end,
        padPoll = function() end, padPublish = function() return false end, padAvailable = function() return false end,
        inputSeen = function() end, clearTooltips = function() end, blackbox = function() end, playtest = function() end }, { __index = Host })
    local nav = Navigator.new(fake, assert(loadfile(root .. "/lua/a11y-graph.lua"))(), Tooltips)
    local function ticks(count) for _ = 1, count or 1 do clock = clock + 100; nav.tick() end end
    local function key(name, shift) keys[1] = { nav.context, name, shift }; ticks() end
    local function last() return said[#said] end
    -- A row's place in its list follows it.
    local function starts(text) return last() == text or last():sub(1, #text + 1) == text .. "," end
    shown = loot("Barrel", { "Rope", "Gold" }); ticks()
    check(starts("Barrel. Rope"), "a container opens on its first item: " .. last())
    key("TAB"); check(starts("Actions. Take all"), "on to Take all: " .. last())
    -- Everything taken: the window is rebuilt under the cursor and closes. Nothing is said twice.
    local before = #said
    key("RETURN"); shown = loot("Barrel", {}); ticks(3)
    check(#said == before, "Take all is not said again while the window goes: " .. last())
    shown = nil; ticks(12)
    shown = loot("Barrel", { "Candle" }); ticks()
    check(starts("Barrel. Candle"), "the next container opens on its first item, by the same name too: " .. last())
    key("TAB"); shown = nil; ticks(12)
    shown = loot("Crate", {}); ticks()
    check(starts("Crate. Empty"), "and an empty one says so: " .. last())
    -- One item taken: only the row the cursor comes to, without the title.
    shown = nil; ticks(12); shown = loot("Chest", { "Rope", "Gold", "Shell" }); ticks()
    key("DOWN"); check(starts("Gold"), "on the second item: " .. last())
    key("RETURN"); shown = loot("Chest", { "Rope", "Shell" }); ticks()
    check((starts("Shell") or starts("Rope")), "a taken item leaves the next one, without the title: " .. last())
    -- A menu or Examine over it closes nothing: the place is kept, but the title is said again.
    local place = nav.state.curKey.key
    shown = { key = "Menu", title = "Menu", context = "menu", entries = { { key = "menu/1", label = "Examine", stop = "menu", role = "Button", enabled = true, activate = true } } }
    ticks()
    shown = nil; ticks(2)
    shown = loot("Chest", { "Rope", "Shell" }); ticks()
    check(nav.state.curKey.key == place, "a menu over it leaves the place: " .. tostring(nav.state.curKey.key))
    -- Opened from a page and closed onto it, the next one starts anew, another scope or not.
    local function panel() return { key = "Inventory", title = "Panel", context = "panel", entries = { { key = "slot/1", label = "Helmet", stop = "slots", role = "Button", enabled = true, activate = true } } } end
    shown = nil; ticks(12); shown = panel(); ticks()
    shown = loot("Bag", { "Ring", "Gem" }); ticks(); key("TAB")
    check(nav.state.curKey.key == "takeAll", "at the end of what opened from the panel")
    shown = panel(); ticks(); shown = loot("Bag", { "Ring", "Gem" }); ticks()
    check(starts("Bag. Ring"), "back from the panel it begins at its start: " .. last())
    -- Its Close button comes a moment after the page: nothing more to say (a book's title and first line).
    shown = nil; ticks(12); shown = loot("Letter", { "Dear friend" }, true); ticks()
    before = #said; shown = loot("Letter", { "Dear friend" }); ticks()
    check(#said == before, "a button that comes late repeats nothing: " .. last())
    shown = nil; ticks(12); shown = loot("Letter", { "Dear friend" }); ticks(); before = #said
    -- A choice made on the page: its new state alone.
    shown = loot("Letter", { "Dear friend" }); shown.context = "chosen"; shown.entries[1].selected = true; ticks()
    check(#said == before + 1 and last() == Host.translate("h46206b54gae33g4546ga5dfg13de4a4c66aa", "selected"), "a choice that rebuilds the page is told once: " .. last())
end

print(string.format("%d graph host and navigation checks passed", checks))
