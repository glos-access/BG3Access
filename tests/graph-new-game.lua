local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
NewGameGraph = assert(loadfile(root .. "/lua/a11y-graph-new-game.lua"))()
CharacterGraph = assert(loadfile(root .. "/lua/a11y-graph-character.lua"))()
GuardianGraph = assert(loadfile(root .. "/lua/a11y-graph-guardian.lua"))()
AbilitiesGraph = assert(loadfile(root .. "/lua/a11y-graph-abilities.lua"))()
CharacterCompletionGraph = assert(loadfile(root .. "/lua/a11y-graph-character-completion.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Navigator = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local checks, serial = 0, 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    if kind == "ls.LSButton" and props and props.Content and not children then
        children = { node("TextBlock", { Text = props.Content }) }
    end
    serial = serial + 1
    local id = serial
    return setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
end
local function button(name, label, fn, extra)
    local props = extra or {}; props.Name, props.Content = name, label
    local object = node("ls.LSButton", props); object.click = fn
    return object
end
local function str(s) return node("ls.LocaString", { Str = s }) end
local easy = node("ls.VMPreset", { Title = str("Explorer"), Description = str("Story focused.") })
local honour = node("ls.VMPreset", { Title = str("Honour"), Description = str("A single save.") })
local custom = node("ls.VMPreset", { Title = str("Custom"), Description = str("Choose your rules.") })
local model = node("ls.DCDMSettings", { Presets = { easy, honour, custom }, IsInCustomMode = false })
local itemsWrapper = setmetatable(node("ls.Collection", { Count = 3 }), {
    __len = function() error("ItemsSource is a BaseComponent, not an indexed collection") end,
    __index = function(_, key) if type(key) == "number" then error("BaseComponent has no numeric indexing") end end,
})
local presetList = node("ListBox", { Name = "PresetList", ItemsSource = itemsWrapper, SelectedIndex = 0 })
local main = node("ls.UIWidget", { Name = "MainMenu" }, { button("NewGameButton", "New game") })
local dm = node("ls.UIWidget", { Name = "DMSettings", DataContext = model })
local info = node("ls.UIWidget", { Name = "DMSettingsMoreInfo" })
local canvas = node("Canvas", {}, { main, dm })
local writes, clicks, focusContainer, focused, now = 0, 0, nil, nil, 0
local spoken, queue, published, errors = {}, {}, nil, {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(s) return s end } }
function Ext.Graph.GetRoot() return canvas end
local propertyReads = {}
function Ext.Graph.Read(o, p)
    assert(o.props, "only current UI objects")
    assert(not (o.Type == "ls.LSButton" and p == "Content"), "native LocaString Content is unreadable")
    propertyReads[o] = propertyReads[o] or {}
    propertyReads[o][p] = (propertyReads[o][p] or 0) + 1
    return o.props[p] ~= nil, o.props[p]
end
function Ext.Graph.Children(o) return o.children end
-- An attached property as its owner stamps it on a child (DockPanel.Dock).
function Ext.Graph.ReadAttached(o, owner, name)
    local value = o.props[owner.Type:match("[^.]+$") .. "." .. name]
    return value ~= nil, value
end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
function Ext.Graph.FocusControl(control, container)
    focused, focusContainer = control, container
    if container then container.props.IsSelected = true end
    return true
end
function Ext.Graph.Activate(control)
    clicks = clicks + 1
    assert(control.props.IsEnabled ~= false, "disabled native control must not activate")
    if control.click then control.click() end
    return true
end
function Ext.Graph.SetControlValue(control, property, value)
    writes = writes + 1
    control.props[property] = value
    if property == "IsSelected" and control.onSelected then control.onSelected() end
    local dc = control.props.DataContext
    if dc and property == "SelectedIndex" then
        dc.props.SelectedValue = dc.props.Options[value + 1]
        control.props.Text = dc.props.SelectedValue.props.Name
    elseif dc and property == "Value" then dc.props.Value = value end
    return true
end
function Host.time() return now end
function Host.speak(line) spoken[#spoken + 1] = line end
function Host.translate(key, fallback) return fallback or key end
function Host.log(s) errors[#errors + 1] = s end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.release() published = nil; queue = {} end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key, e.shift end end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local confirm = button("ConfirmBtn", "Start", function() model.props.IsInCustomMode = true end)
local cancel = button("CancelBtn", "Back", function() model.props.IsInCustomMode = false end)
local more = button("MoreInfoButton", "More information", function() canvas.children = { info, dm, main } end)
local close = button("CancelBtn", "Close", function() canvas.children = { main, dm } end,
    { CommandParameter = "CloseWidget" })
info.children = { node("TextBlock", { Text = "Honour rules" }), node("TextBlock", { Text = "Death ends the run." }), close }
dm.children = { node("Control", { Name = "TitleText", Tag = "Choose difficulty" }), presetList, more, confirm, cancel }
local function entry(snapshot, key)
    for _, e in ipairs(snapshot.entries) do if e.key == key then return e end end
end
local snapshot = assert(Host.snapshot())
check(snapshot.key == "DMSettings/presets", "difficulty takes priority over Main Menu")
check(entry(snapshot, "preset").value == "Explorer", "preset uses game localized Title.Str")
check(entry(snapshot, "preset/description").label == "Story focused.", "description is independently readable")
check(entry(snapshot, "preset/description").stop == "actions" and entry(snapshot, "button/ConfirmBtn").stop == "actions",
    "the description is the row above the buttons, in their stop")
check(entry(snapshot, "button/ConfirmBtn").position.count == 3, "the buttons keep their own count: "
    .. tostring(entry(snapshot, "button/ConfirmBtn").position.count))
local crossplay = node("ls.LSToggleButton", { Name = "CrossplayBtn", DataContext = model }, {
    node("TextBlock", { Text = "Crossplay" }) })
dm.children[#dm.children + 1] = crossplay; model.props.Crossplay = false
check(entry(Host.snapshot(), "button/CrossplayBtn").value == false, "crossplay reads its authored binding without Nullable Bool")
model.props.Crossplay = true
check(entry(Host.snapshot(), "button/CrossplayBtn").value == true, "crossplay state refreshes from the model")
dm.children[#dm.children] = nil
local page = Host.tooltip(snapshot.context, "preset")
check(page and page.lines[1].text == "Story focused.", "Space opens selected preset description")
check(Host.perform(snapshot.context, "preset", "focus"), "preset can be focused")
check(focused == presetList and focusContainer == nil and writes == 0, "browsing does not select a list container")
check(not Host.perform(snapshot.context, "preset", "adjust", -1)
    and not Host.perform(snapshot.context, "preset", "adjust", 1) and writes == 0,
    "graph cannot replace native preset key handling with a property write")
presetList.props.SelectedIndex = 1 -- selection reported after the game handles its real key
snapshot = Host.snapshot()
check(entry(snapshot, "preset").value == "Honour", "new selected value is read back")
-- Details sits on the Honour preset's card, which the carousel draws beside the selected one.
more.props.DataContext = model.props.Presets[2]
presetList.props.SelectedIndex = 0
check(not entry(Host.snapshot(), "button/MoreInfoButton"), "Details is not offered from another preset's card")
presetList.props.SelectedIndex = 1
snapshot = Host.snapshot()
check(entry(snapshot, "button/MoreInfoButton") ~= nil, "Details is offered on the preset whose card holds it")
more.props.DataContext = nil
check(Host.perform(snapshot.context, "button/MoreInfoButton", "activate"), "Honour information invokes real button")
local modalSnapshot = Host.snapshot()
check(modalSnapshot.key:find("DMSettingsMoreInfo", 1, true) == 1, "modal wins regardless of widget traversal order")
check(not Host.perform(snapshot.context, "button/ConfirmBtn", "activate"), "parent context cannot start a game behind a modal")
check(#modalSnapshot.entries == 3 and modalSnapshot.back == "button/1", "modal exposes text and its real close action")
check(Host.perform(modalSnapshot.context, modalSnapshot.back, "activate"), "modal closes through the game button")
confirm.props.IsEnabled = false
local beforeClicks = clicks
check(not Host.perform(snapshot.context, "button/ConfirmBtn", "activate") and clicks == beforeClicks,
    "disabled confirmation never reaches the native click handler")
confirm.props.IsEnabled = true

local choices = { node("ls.Option", { Name = "Balanced" }), node("ls.Option", { Name = "Tactician" }) }
local choiceModel = node("ls.Setting", { Text = "Enemy aggression", ListItemType = "ComboBox",
    Options = choices, SelectedValue = choices[1] })
local toggleModel = node("ls.Setting", { Text = "Single save", ListItemType = "TickBox", Value = false })
local sliderModel = node("ls.Setting", { Text = "Camp cost", ListItemType = "Slider", Value = 2 })
local choiceControl = node("ls.LSComboBox", { DataContext = choiceModel, Text = "Balanced", SelectedIndex = 0 })
local toggleControl = node("ls.LSToggleButton", { DataContext = toggleModel, IsChecked = false })
toggleControl.click = function() toggleModel.props.Value = not toggleModel.props.Value end
local sliderControl = node("Slider", { DataContext = sliderModel, Value = 2, Minimum = 1, Maximum = 5,
    SmallChange = 1, LargeChange = 3 })
local choiceRow = node("ListBoxItem", { DataContext = choiceModel }, { choiceControl })
local toggleRow = node("ListBoxItem", { DataContext = toggleModel }, { toggleControl })
local sliderRow = node("ListBoxItem", { DataContext = sliderModel }, { sliderControl })
local optionsList = node("ListBox", { Name = "Options" }, { choiceRow, toggleRow, sliderRow })
model.props.CustomSettings = { choiceModel, toggleModel, sliderModel }
local preview = node("StackPanel", { Name = "SelectedItemDescription", DataContext = choiceModel }, {
    node("TextBlock", { Text = "Enemy tactics and aggression." }) })
dm.children[#dm.children + 1] = optionsList
dm.children[#dm.children + 1] = preview
model.props.IsInCustomMode = true
snapshot = Host.snapshot()
local choiceKey, toggleKey, sliderKey = "option/ComboBox/Enemy aggression", "option/TickBox/Single save", "option/Slider/Camp cost"
check(snapshot.key == "DMSettings/custom" and not entry(snapshot, "preset"), "custom page has its own navigation state")
check(entry(snapshot, toggleKey).value == false, "unchecked custom setting stays false")
check(Host.perform(snapshot.context, choiceKey, "adjust", 1), "custom choice uses Options collection")
check(choiceModel.props.SelectedValue == choices[2] and entry(Host.snapshot(), choiceKey).value == "Tactician",
    "custom choice reports SelectedValue and rendered Text")
check(Host.perform(snapshot.context, toggleKey, "activate") and toggleModel.props.Value,
    "toggle follows native click instead of writing model")
check(Host.perform(snapshot.context, sliderKey, "adjust", 1, true) and sliderModel.props.Value == 5,
    "large slider step clamps to actual maximum")
check(not Host.perform(snapshot.context, sliderKey, "adjust", 1), "slider upper bound is respected")
check(Host.perform(snapshot.context, sliderKey, "adjust", -1) and sliderModel.props.Value == 4,
    "small slider adjustment uses the real control step")
choiceControl.props.IsEnabled = false
check(entry(Host.snapshot(), choiceKey).enabled == false and not Host.perform(snapshot.context, choiceKey, "adjust", -1),
    "disabled custom choice remains readable but cannot change")
choiceControl.props.IsEnabled = true
page = Host.tooltip(snapshot.context, choiceKey)
check(page and page.lines[1].text == "Enemy tactics and aggression.", "custom choice reads only matching preview")
optionsList.children = { toggleRow, sliderRow }
local scrolled = 0
function Ext.Graph.ScrollItemIntoView(list, item)
    assert(list == optionsList and item == choiceModel)
    scrolled = scrolled + 1; optionsList.children = { choiceRow, toggleRow, sliderRow }; return true
end
check(not entry(Host.snapshot(), choiceKey).ready, "unrealized custom option remains in graph")
local ok, reason = Host.perform(snapshot.context, choiceKey, "focus")
check(not ok and reason == "pending" and scrolled == 1, "unrealized custom option requests native realization")
check(Host.perform(snapshot.context, choiceKey, "focus"), "realized option resolves fresh and focuses")

-- Existing navigator provides per-page cursor restoration and discards queued
-- actions when the topmost snapshot changes, including modal replacement.
model.props.IsInCustomMode = false
local nav = Navigator.new(Host, K); nav.start()
local function step(key, shift)
    if key then assert(published); queue[#queue + 1] = { context = published.context, key = key, shift = shift } end
    now = now + 100; nav.tick()
end
local function owns(key)
    for _, k in ipairs(published.keys) do if k == key then return true end end
    return false
end
step()
check(not owns("LEFT") and not owns("RIGHT") and owns("TAB") and owns("RETURN"),
    "only horizontal preset keys pass to the game's original handlers")
local beforeWrites, beforeNativeClicks = writes, clicks
presetList.props.SelectedIndex = 0; step()
check(spoken[#spoken] == "Explorer" and writes == beforeWrites and clicks == beforeNativeClicks,
    "native selection changes are announced without a second action")
step("RIGHT") -- a formerly captured key must not become a second adjustment
check(presetList.props.SelectedIndex == 0 and writes == beforeWrites, "stale captured preset arrow has no side effect")
step("SPACE")
check(nav.status().tooltipDepth == 1 and owns("LEFT") and owns("RIGHT"),
    "tooltip reader captures arrows even when opened from native-adjust selector")
step("ESCAPE")
check(nav.status().tooltipDepth == 0 and not owns("LEFT"), "closing tooltip restores native preset input")
step("TAB")
check(nav.status().focus == "preset/description" and owns("LEFT") and owns("RIGHT"),
    "first Tab lands on the description above the buttons and prevents difficulty changes from there")
check(spoken[#spoken]:find("Story focused.", 1, true), "the description is said on entry: " .. tostring(spoken[#spoken]))
step("TAB", true)
check(nav.status().focus == "preset" and not owns("LEFT"), "Shift Tab returns to native difficulty selector")
check(spoken[#spoken] == "Difficulty, Explorer", "returning to difficulty speaks its short label and value without list role")
step("TAB"); step("DOWN")
check(nav.status().focus == "button/MoreInfoButton", "Down from the description reaches the difficulty actions")
step("RETURN"); step()
check(nav.status().screen:find("DMSettingsMoreInfo", 1, true) == 1, "navigator attaches to information modal")
step("ESCAPE"); step()
check(not published, "dismissed modal waits for the parent to settle")
now = now + 250; nav.tick()
check(nav.status().focus == "button/MoreInfoButton", "closing modal restores its invoking control")
step("DOWN"); step("RETURN"); step()
check(nav.status().screen == "DMSettings/custom", "confirm transition attaches custom page")
check(owns("LEFT") and owns("RIGHT"), "custom settings keep graph-owned horizontal adjustments")
step("ESCAPE"); step()
check(nav.status().screen == "DMSettings/presets" and nav.status().focus == "button/ConfirmBtn",
    "custom Back restores preset-page cursor")
nav.stop()

local msgModel = node("ls.DCMessageBox", { Context = "ConfirmNewGame" })
local accept = button("Btn", "Yes", nil, { BoundEvent = "UIAccept" })
local reject = button("Btn", "No", nil, { BoundEvent = "UICancel" })
local message = node("ls.UIWidget", { Name = "Dialog_box", ContextName = "MessageBox", DataContext = msgModel }, {
    node("TextBlock", { Name = "Title", Text = "Confirm" }), node("TextBlock", { Name = "Message", Text = "Start with these rules?" }),
    accept, reject })
local formattedMessage = message.children[2]
formattedMessage.props.Text = "[ForceUpdate]"
formattedMessage.props.Inlines = { node("Run", { Text = "Start with " }),
    node("Span", { Inlines = { node("Run", { Text = "these rules?" }) } }) }
canvas.children = { dm, message }
snapshot = Host.snapshot()
check(snapshot.back == "button/2" and #snapshot.entries == 4, "repeated message-box button names have distinct actions")
check(entry(snapshot, "text/2").label == "Start with these rules?", "popup reads formatted runs instead of ForceUpdate sentinel")
check(snapshot.title == "Confirm. Start with these rules?" and snapshot.initialKey == "text/2",
    "a question says all its text and opens on its message, not on its title or an answer: "
    .. tostring(snapshot.title) .. " " .. tostring(snapshot.initialKey))
check(entry(snapshot, "text/1").stop == "actions" and entry(snapshot, "button/2").stop == "actions",
    "its lines sit above the answers in one stop, with no Tab between them")
local tutorialModel = node("ls.DCMessageBox", { CheckBoxLabelProperty = "Enable tutorials", CheckBoxValueProperty = true })
local tutorialCheck = node("ls.LSToggleButton", { Name = "CheckBox", DataContext = tutorialModel })
tutorialCheck.click = function() tutorialModel.props.CheckBoxValueProperty = not tutorialModel.props.CheckBoxValueProperty end
local tutorialRow = node("StackPanel", {}, { tutorialCheck, node("TextBlock", { Text = "Enable tutorials" }) })
-- MessageBoxTemplates draws the checkbox with the text, above the answers (DialogBoxItemsControl).
table.insert(message.children, 3, tutorialRow)
local tutorialSnapshot = Host.snapshot()
local tutorialKey = "button/1"
check(entry(tutorialSnapshot, tutorialKey).role == "TickBox" and entry(tutorialSnapshot, tutorialKey).value == true
    and not entry(tutorialSnapshot, "text/3"), "icon-only tutorial checkbox uses its sibling label binding and real value once")
do
    local order = {}
    for i, row in ipairs(tutorialSnapshot.entries) do order[i] = row.key end
    check(table.concat(order, ",") == "text/1,text/2,button/1,button/2,button/3" and tutorialSnapshot.initialKey == "text/2",
        "the new game box: its text, then the tutorials choice, then Yes and No, opening on the message: " .. table.concat(order, ","))
    -- Walked as the player walks it: the text said whole, Down to the choice said with its
    -- state, Down to Yes. Enter on the message presses nothing.
    local boxNav = Navigator.new(Host, K); boxNav.start(); now = now + 100; boxNav.tick()
    check(spoken[#spoken] == "Confirm. Start with these rules?" and boxNav.status().focus == "text/2",
        "the box opens on its message, said whole and once: " .. tostring(spoken[#spoken]))
    local function press(k)
        queue[#queue + 1] = { context = published.context, key = k }
        now = now + 100; boxNav.tick()
    end
    local before = clicks
    press("RETURN"); press("RETURN")
    check(clicks == before and boxNav.status().focus == "text/2", "Enter on the message, even twice quickly, presses nothing")
    press("DOWN")
    check(boxNav.status().focus == "button/1" and spoken[#spoken]:find("Enable tutorials", 1, true)
        and spoken[#spoken]:find("Enable tutorials, on", 1, true),
        "Down reaches the tutorials choice, said with its state: " .. tostring(spoken[#spoken]))
    press("DOWN")
    check(boxNav.status().focus == "button/2" and spoken[#spoken]:find("Yes", 1, true), "and Down again reaches Yes")
    boxNav.stop()
end
check(Host.perform(tutorialSnapshot.context, tutorialKey, "activate")
    and entry(Host.snapshot(), tutorialKey).value == false, "tutorial checkbox clicks its native control and reports off")
tutorialCheck.props.IsEnabled = false
check(not Host.perform(tutorialSnapshot.context, tutorialKey, "activate"), "disabled tutorial checkbox cannot toggle")
table.remove(message.children, 3)
check(Host.perform(snapshot.context, "button/2", "activate"), "cancel action is independently invokable")
message.children[2].props.Text = "A different question"
check(not Host.perform(snapshot.context, "button/1", "activate"), "changed dialog body rejects stale queued confirmation")
message.children[#message.children + 1] = node("ls.LSTextBox", { Name = "Input", Text = "Camp" })
local named = Host.snapshot()
check(named and entry(named, "field").nativeEdit and entry(named, "field").value == "Camp" and named.initialKey == "field",
    "a text-entry dialog is typed into as the save name popup is, starting in its field")
message.children[#message.children] = nil
canvas.children = { dm, node("ls.UIWidget", { Name = "UnknownModal" }, { button("Go", "Go") }) }
check(Host.snapshot() == nil, "unknown interactive overlay still blocks new game actions")
canvas.children = { dm, node("ls.UIWidget", { Name = "LoadingScreen" }) }
check(Host.snapshot() == nil, "loading yields to passive reader")
canvas.children = { dm }; dm.props.Name, dm.props.ContextName = "DMSettings_c", "DMSettings"
check(Host.snapshot() == nil, "controller template is not driven as keyboard controls")
dm.props.Name = "DMSettings"
dm.children = { presetList, button("StartGameButton", "Start game"), button("CancelButton", "Back") }
local followed = Host.snapshot()
check(followed and followed.follow and not entry(followed, "button/StartGameButton").activate,
    "the shared-root controller layout is told by its authored controls and followed, never pressed")

-- Character creation uses selection controls, not settings containers. Browsing
-- must not call the native focus helper with a selectable container or target.
local customOrigin = node("ls.VMSelectableOrigin", { Id = "custom", Name = "Custom", IsCustom = true })
local storyOrigin = node("ls.VMSelectableOrigin", { Id = "story", Name = "Story hero", IsCustom = false })
local lockedOrigin = node("ls.VMSelectableOrigin", { Id = "locked", Name = "Taken hero", IsCustom = false,
    Enabled = false, DisableReason = "Another player chose this origin" })
local ccModel = node("ls.DCCharacterCreation", { CharacterCreationStep = "Origin",
    SelectableOrigins = { customOrigin, storyOrigin, lockedOrigin }, SelectedOrigin = customOrigin })
local function ccChoice(dc, selected)
    return node("ListBoxItem", { DataContext = dc, IsSelected = selected, IsEnabled = dc.props.Enabled ~= false }, {
        node("StackPanel", { Name = "base" }, { node("TextBlock", { Text = dc.props.Name }) }) })
end
local customItem, storyItem, lockedItem = ccChoice(customOrigin, true), ccChoice(storyOrigin, false), ccChoice(lockedOrigin, false)
local originList = node("ListBox", { Name = "customOrigins" }, { customItem })
local storyList = node("ListBox", { Name = "presetOrigins" }, { storyItem, lockedItem })
storyItem.onSelected = function()
    customItem.props.IsSelected = false; ccModel.props.SelectedOrigin = storyOrigin
end
local function ccTab(id, label, selected)
    return node("ListBoxItem", { Name = id, Tag = "internal_not_a_label", IsSelected = selected }, {
        node("TextBlock", { Name = "label", Text = label }), node("TextBlock", { Name = "selection", Text = "" }) })
end
local originTab, raceTab, abilityTab = ccTab("originTab", "Origin", true), ccTab("raceTab", "Race", false), ccTab("abilityTab", "Abilities", false)
local tabList = node("ListBox", { Name = "gameplayTabs" }, { originTab, raceTab, abilityTab })
local originPanel = node("StackPanel", { Name = "originPanel" }, {
    originList, storyList, node("TextBlock", { Text = "Choose a hero or create your own." }),
    node("TextBlock", { Text = "Hidden text", IsVisible = false }) })
local ccBack = button("ExitCC", "Leave creation")
local ccContinue = button("GameplayProceedButton", "Continue", nil, { IsEnabled = false })
local gameplay = node("Control", { Name = "gamePlayPage" }, { tabList, originPanel, ccContinue, ccBack })
local cc = node("ls.UIWidget", { Name = "CharacterCreation", ContextName = "CharacterCreation", DataContext = ccModel }, { gameplay })
canvas.children = { cc }
snapshot = assert(Host.snapshot())
local customId, storyId, lockedId = "choice/customOrigins/custom", "choice/presetOrigins/story", "choice/presetOrigins/locked"
check(snapshot.initialKey == customId and entry(snapshot, customId).selected, "creation starts on selected origin")
check(entry(snapshot, "tab/originTab").label == "Origin", "tab reads rendered caption, never internal Tag")
check(entry(snapshot, "text/originPanel/1").label == "Choose a hero or create your own."
    and not entry(snapshot, "text/originPanel/2"), "description excludes choice captions and hidden text")
check(not entry(snapshot, lockedId).enabled and entry(snapshot, lockedId).reason == "Another player chose this origin",
    "locked origin exposes its real disabled reason")
function Ext.Graph.ScrollItemIntoView() return true end
local realFocus = Ext.Graph.FocusControl
function Ext.Graph.FocusControl(control, container, ...)
    if control.Type == "ListBoxItem" then control.props.IsSelected = true end
    return realFocus(control, container, ...)
end
check(Host.perform(snapshot.context, storyId, "focus") and focused == cc and focusContainer == nil
    and not storyItem.props.IsSelected and ccModel.props.SelectedOrigin == customOrigin,
    "browsing a character choice does not commit it or focus its selectable container")
check(Host.perform(snapshot.context, storyId, "activate") and ccModel.props.SelectedOrigin == storyOrigin,
    "Enter selects through the live IsSelected dependency property")
check(not Host.perform(snapshot.context, lockedId, "activate"), "locked origin cannot be selected")
-- The game hangs the reason on a locked origin's portrait as its tooltip (OriginPortraitTemplate,
-- CCLib_k). Space says the reason, then what the origin is (review of #4, 2026-12-19).
do
    local base = lockedItem.children[1]
    base.props.ToolTip = "Another player chose this origin"
    lockedOrigin.props.Description = "A hero of the story."
    local page = Host.tooltip(Host.snapshot().context, lockedId)
    check(page and page.lines[1].text == "Another player chose this origin" and page.lines[2]
        and page.lines[2].text == "A hero of the story.",
        "Space on a locked origin says why it is locked, then what it is: " .. tostring(page and page.lines[1].text))
    base.props.ToolTip, lockedOrigin.props.Description = nil, nil
    snapshot = Host.snapshot()
end
check(not Host.perform(snapshot.context, "button/GameplayProceedButton", "activate"), "incomplete character cannot continue")
local ccReader = Navigator.new(Host, K); ccReader.start()
local function ccStep(key)
    if key then assert(published); queue[#queue + 1] = { context = published.context, key = key } end
    now = now + 100; ccReader.tick()
end
ccStep()
check(ccReader.status().focus == storyId, "creation navigator lands on actual selected origin")
ccStep("TAB")
check(ccReader.status().focus == "text/originPanel/1", "creation descriptions have a separate Tab zone")
ccStep("TAB")
check(ccReader.status().focus == "button/GameplayProceedButton", "disabled Continue remains reachable for explanation")
ccReader.stop()
local elf = node("ls.VMSelectable", { Id = "elf", Name = "Elf" })
ccModel.props.SelectableRaces = { elf }
local elfItem = ccChoice(elf, true)
local raceList = node("ListBox", { Name = "raceListBox" }, { elfItem })
local racePanel = node("StackPanel", { Name = "racePanel" }, { raceList, node("TextBlock", { Text = "Elven traits." }) })
racePanel.props.IsVisible = false
gameplay.children[#gameplay.children + 1] = racePanel
raceTab.onSelected = function()
    originTab.props.IsSelected = false; originPanel.props.IsVisible = false; racePanel.props.IsVisible = true
end
snapshot = Host.snapshot()
check(Host.perform(snapshot.context, "tab/raceTab", "focus") and not raceTab.props.IsSelected,
    "browsing a section does not open it")
check(Host.perform(snapshot.context, "tab/raceTab", "activate"), "section selection uses real IsSelected path")
local raceSnapshot = assert(Host.snapshot())
check(raceSnapshot.key ~= snapshot.key and entry(raceSnapshot, "choice/raceListBox/elf")
    and not entry(raceSnapshot, customId), "section transition replaces old choices and context")
check(not Host.perform(snapshot.context, storyId, "activate"), "old origin action is rejected after a tab transition")
raceList.children = {}
function Ext.Graph.ScrollItemIntoView(list, dc)
    assert(list == raceList and dc == elf); raceList.children = { elfItem }; return true
end
ok, reason = Host.perform(raceSnapshot.context, "choice/raceListBox/elf", "focus")
check(not ok and reason == "pending", "unrealized character choice uses bounded native realization")
check(Host.perform(raceSnapshot.context, "choice/raceListBox/elf", "focus"), "realized choice is re-resolved on next operation")
-- Space on a choice reads that choice's own record, chosen or not: the page beside the list
-- describes only the chosen one. A background's passive is the sentence naming its skills.
do
    local acolyte = node("ls.VMSelectable", { Id = "acolyte", Name = "Acolyte", Guid = "bg-acolyte" })
    -- The model's own text still holds the formatter's argument: the record's is read instead.
    local soldier = node("ls.VMSelectable", { Id = "soldier", Name = "Soldier", Guid = "bg-soldier", Description = "You fought in [1]." })
    -- Cannot be picked: the game's reason first, then what it is.
    local noble = node("ls.VMSelectable", { Id = "noble", Name = "Noble", Guid = "bg-noble", Enabled = false,
        DisableReason = "Not with this origin." })
    -- No record for its Guid: the model's own text.
    local sage = node("ls.VMSelectable", { Id = "sage", Name = "Sage", Guid = "bg-missing", Description = "You studied." })
    ccModel.props.SelectableBackgrounds = { acolyte, soldier, noble, sage }
    racePanel.children[#racePanel.children + 1] = node("ListBox", { Name = "backgroundListBox" }, {
        ccChoice(acolyte, false), ccChoice(soldier, false), ccChoice(noble, false), ccChoice(sage, false) })
    local words = { h11111111g1111g1111g1111g111111111111 = "You served in a temple.",
        h33333333g3333g3333g3333g333333333333 = "You served in an army.",
        h22222222g2222g2222g2222g222222222222 = "You have Proficiency in Insight and Religion." }
    local translate = Ext.Loca.GetTranslatedString
    function Ext.Loca.GetTranslatedString(handle) return words[handle] or handle end
    Ext.StaticData = { Get = function(guid, kind)
        if guid == "bg-acolyte" and kind == "Background" then
            return { Description = { Handle = { Handle = "h11111111g1111g1111g1111g111111111111" } }, Passives = "Background_Acolyte" }
        end
        if (guid == "bg-soldier" or guid == "bg-noble") and kind == "Background" then
            return { Description = { Handle = { Handle = "h33333333g3333g3333g3333g333333333333" } } }
        end
        if guid == "bg-missing" then error("no such resource") end
    end }
    Ext.Stats = { Get = function(name)
        return name == "Background_Acolyte" and { Description = "h22222222g2222g2222g2222g222222222222;2" } or nil
    end }
    local s = assert(Host.snapshot())
    local page = Host.tooltip(s.context, "choice/backgroundListBox/acolyte")
    check(page and page.lines[1].text == "You served in a temple."
        and page.lines[2].text == "You have Proficiency in Insight and Religion.",
        "Space on an unchosen background reads its own description and the skills it gives")
    check(Host.tooltip(s.context, "choice/raceListBox/elf") == nil, "a choice with no record of its own gets no page made up for it")
    page = Host.tooltip(s.context, "choice/backgroundListBox/soldier")
    check(page and page.lines[1].text == "You served in an army.",
        "text still holding the game's [1] is passed over for the record's: " .. tostring(page and page.lines[1].text))
    page = Host.tooltip(s.context, "choice/backgroundListBox/noble")
    check(page and page.lines[1].text == "Not with this origin." and page.lines[2] and page.lines[2].text == "You served in an army.",
        "a choice that cannot be picked says why, then what it is")
    page = Host.tooltip(s.context, "choice/backgroundListBox/sage")
    check(page and page.lines[1].text == "You studied.", "a record not found leaves the model's own text")
    Ext.Loca.GetTranslatedString, Ext.StaticData, Ext.Stats = translate, nil, nil
    racePanel.children[#racePanel.children] = nil
    ccModel.props.SelectableBackgrounds = nil
end
canvas.children = { cc, message }; message.children[#message.children] = nil
check(Host.snapshot().key:find("MessageBox", 1, true) == 1, "character creation confirmation takes priority over parent")
canvas.children = { cc }
ccModel.props.CharacterCreationStep = "Naming"
check(Host.snapshot() == nil, "name-entry stage yields rather than claiming an unfinished editor")
ccModel.props.CharacterCreationStep = "Origin"
racePanel.props.IsVisible = false; raceTab.props.IsSelected = false; abilityTab.props.IsSelected = true
check(entry(Host.snapshot(), "pending-section") ~= nil, "unfinished section keeps tabs accessible and states its limitation")

-- Character documents keep inline links, including a card which Noesis must
-- materialize after the request. Every link is resolved from fresh UI objects.
local managedTip = node("ls.LSTooltip", { Inline = false, IsOpen = false, Content = node("ls.TooltipData") })
local term = node("ls.LSSpan", { Text = "Saving Throws", TagTooltip = "SavingThrow", ToolTip = managedTip })
local richText = node("TextBlock", { Text = "Wisdom helps Saving Throws.", Inlines = { term } })
local abilityTip = node("ls.LSTooltip", { PlacementTarget = false, IsOpen = false, Content = node("ls.VMAbility") })
local abilityName = node("Control", { Name = "AbilityName", ToolTip = abilityTip }, {
    node("TextBlock", { Text = "Wisdom" }) })
local proficiency = node("StackPanel", { Name = "ProficiencyBonus", ToolTip = "Add this bonus to proficient rolls." }, {
    node("TextBlock", { Text = "Proficiency bonus" }), node("TextBlock", { Text = "+2" }) })
local spell = node("ls.VMSpell", { Name = "Fire Bolt" })
local spellIcon = node("Grid", { Name = "base", DataContext = spell, ToolTip = "Deal fire damage." }, {
    node("TextBlock", { Text = "I" }) })
local spellButton = button("SpellPreview", nil)
spellButton.children = { spellIcon }
local abilityPanel = node("Grid", { Name = "abilityPanel" }, { richText, abilityName, proficiency, spellButton })
gameplay.children[#gameplay.children + 1] = abilityPanel
local function entryLabel(s, label)
    for _, e in ipairs(s.entries) do if e.label == label then return e end end
end
snapshot = assert(Host.snapshot())
local richEntry = assert(entryLabel(snapshot, "Wisdom helps Saving Throws."))
page = assert(Host.tooltip(snapshot.context, richEntry.key))
check(#page.lines[1].refs == 1, "character description retains its inline tooltip link")
local termTarget = page.lines[1].refs[1].target
local pendingPage, pendingReason = Host.tooltip(snapshot.context, richEntry.key, termTarget)
check(not pendingPage and pendingReason == "pending" and managedTip.props.Inline == term and managedTip.props.IsOpen,
    "following an unopened inline card requests its real owner and waits for rendering")
managedTip.children = { node("TextBlock", { Text = "Resist an effect." }) }
page = assert(Host.tooltip(snapshot.context, richEntry.key, termTarget))
check(page.lines[1].text == "Resist an effect.", "requested inline tooltip reads the game's rendered card")
Host.clearTooltips()
check(managedTip.props.IsOpen == false, "closing reader closes only the tooltip it opened")
local abilityEntry = assert(entryLabel(snapshot, "Wisdom"))
pendingPage, pendingReason = Host.tooltip(snapshot.context, abilityEntry.key)
check(not pendingPage and pendingReason == "pending" and abilityTip.props.PlacementTarget == abilityName,
    "ability tooltip is requested from its visible control")
abilityTip.children = { node("TextBlock", { Text = "Awareness and intuition." }) }
page = assert(Host.tooltip(snapshot.context, abilityEntry.key))
check(page.lines[1].text == "Awareness and intuition.", "ability card reads after native layout")
Host.clearTooltips()
check(not abilityTip.props.IsOpen, "ability popup closes with its reader")
local profEntry = assert(entryLabel(snapshot, "Proficiency bonus"))
check(profEntry.value == "+2", "tooltip owner keeps the visible proficiency value with its label")
check(Host.tooltip(snapshot.context, profEntry.key).lines[1].text == "Add this bonus to proficient rolls.",
    "proficiency tooltip is reachable in description zone")
local spellEntry = assert(entryLabel(snapshot, "Fire Bolt"))
local oldClicks = clicks
check(Host.perform(snapshot.context, spellEntry.key, "focus") and not Host.perform(snapshot.context, spellEntry.key, "activate")
    and clicks == oldClicks, "browsing a spell explanation does not select or cast it")
check(Host.tooltip(snapshot.context, spellEntry.key).lines[1].text == "Deal fire damage.",
    "icon-only spell tooltip uses the visible spell's name, not its level number")
local hiddenTip = node("Control", { IsVisible = false, ToolTip = "Secret", DataContext = node("ls.VMSpell", { Name = "Hidden spell" }) })
abilityPanel.children[#abilityPanel.children + 1] = hiddenTip
check(not entryLabel(Host.snapshot(), "Hidden spell"), "hidden tooltip owners are excluded")
-- The game names a feature only by NameCTS, a translated string object with its words on Text.
local featureIcon = node("Grid", { DataContext = node("ls.VMFeatureBoost", {
    NameCTS = node("ls.TranslatedString", { Text = "Darkvision" }) }), ToolTip = "See in the dark." })
-- Anything else that carries a NameCTS too keeps the name the game shows for it.
local details = node("ContentPresenter", { Name = "DetailsSection" }, { featureIcon,
    node("Grid", { DataContext = node("ls.VMSpell", { DisplayName = "Shield",
        NameCTS = node("ls.TranslatedString", { Text = "Shield of the context" }) }), ToolTip = "Raise a ward." }),
    -- A context string with a gap the game fills from its parameters as it draws it.
    node("Grid", { DataContext = node("ls.VMFeatureBoost", { NameCTS = node("ls.VMContextTransString", {
        Text = "Level [2] spell slots unlocked", Params = { node("ls.VMContextTransStringParam", { Text = "x" }),
            node("ls.VMContextTransStringParam", { Text = "1" }) } }) }), ToolTip = "Two slots." }) })
local summary = node("Control", { Name = "Summary" }, { node("StackPanel", { ToolTip = "Your initiative bonus." }, {
    node("TextBlock", { Text = "Initiative" }) }) })
gameplay.children[#gameplay.children + 1] = details
cc.children[#cc.children + 1] = summary
local detailsSnapshot = Host.snapshot()
local featureEntry = assert(entryLabel(detailsSnapshot, "Darkvision"))
check(Host.tooltip(detailsSnapshot.context, featureEntry.key).lines[1].text == "See in the dark.",
    "class details include icon-only feature tooltips")
check(entryLabel(detailsSnapshot, "Shield") and not entryLabel(detailsSnapshot, "Shield of the context"),
    "only a feature boost is named by NameCTS first; a spell keeps the name the game shows")
check(entryLabel(detailsSnapshot, "Level 1 spell slots unlocked"), "a context string's gap is filled from its parameter")
local summaryEntry = assert(entryLabel(detailsSnapshot, "Initiative"))
check(Host.tooltip(detailsSnapshot.context, summaryEntry.key).lines[1].text == "Your initiative bonus.",
    "visible character summary tooltips remain reachable")
check(summaryEntry.stop == "sheet" and featureEntry.stop == "description"
    and detailsSnapshot.stopTitles.sheet == "Character sheet",
    "the character sheet is a stop of its own, apart from the description of the choice")
do
    local sheetAt, descriptionAt
    for i, e in ipairs(detailsSnapshot.entries) do
        if e.stop == "sheet" and not sheetAt then sheetAt = i end
        if e.stop == "description" then descriptionAt = i end
    end
    check(sheetAt and descriptionAt and descriptionAt < sheetAt, "the character sheet comes after the description")
end
local countWisdom = 0
for _, e in ipairs(detailsSnapshot.entries) do if e.label == "Wisdom" then countWisdom = countWisdom + 1 end end
check(countWisdom == 1, "tooltip owner and its caption do not become duplicate description entries")
do -- The class's icon-only "Details" button opens its proficiencies pop-out.
    local loca = Ext.Loca.GetTranslatedString
    Ext.Loca.GetTranslatedString = function(s)
        if s == "hed33453fg7adfg4057g98c8g7ed6447c7475" then return "Details" end
        return loca(s)
    end
    local opened = false
    local detailsButton = node("ls.LSButton", { Name = "ClassDetailsButton" }); detailsButton.click = function() opened = true end
    gameplay.children[#gameplay.children + 1] = detailsButton
    local s = Host.snapshot()
    check(entry(s, "button/ClassDetailsButton") and entry(s, "button/ClassDetailsButton").label == "Details"
        and Host.perform(s.context, "button/ClassDetailsButton", "activate") and opened,
        "the class Details button is an action that opens the pop-out")
    table.remove(gameplay.children)
    Ext.Loca.GetTranslatedString = loca
end
richText.props.Inlines = { node("ls.LSSpan", { Text = "Saving Throws", TagTooltip = "SavingThrow", ToolTip = managedTip }) }
check(not Host.tooltip(snapshot.context, richEntry.key, termTarget), "rebuilt description rejects the old inline reference")

-- The main tab's visible selector lists are real ListBoxItems. Reading their
-- feature/spell subpages must not require mouse navigation or auto-selection.
local subItem = node("ListBoxItem", { DataContext = node("ls.VMSpellSelector", { Id = "cantrips" }), IsSelected = false }, {
    node("TextBlock", { Name = "label", Text = "Cantrips" }), node("TextBlock", { Name = "selection", Text = "1/2" }) })
local subList = node("ListBox", { Name = "subTabsSpellsList" }, { subItem })
abilityTab.children[#abilityTab.children + 1] = subList
local subPanel = node("ContentControl", { Name = "gameplaySubPanel", Tag = "ability" }, {
    node("TextBlock", { Text = "Choose cantrips." }), spellButton })
subPanel.props.IsVisible = false
gameplay.children[#gameplay.children + 1] = subPanel
subItem.onSelected = function()
    abilityTab.props.IsSelected = false; abilityPanel.props.IsVisible = false; subPanel.props.IsVisible = true
end
snapshot = Host.snapshot()
local subKey = "subtab/abilityTab/subTabsSpellsList/cantrips"
check(entry(snapshot, subKey).value == "1/2", "spell subtab exposes the game selection count")
check(Host.perform(snapshot.context, subKey, "focus") and not subItem.props.IsSelected,
    "browsing a nested tab does not select it")
check(Host.perform(snapshot.context, subKey, "activate"), "Enter opens the native spell subtab")
local subSnapshot = assert(Host.snapshot())
check(subSnapshot.context ~= snapshot.context and entryLabel(subSnapshot, "Choose cantrips.")
    and entryLabel(subSnapshot, "Fire Bolt"), "subtab context exposes its text and spell tooltip owners")
check(not Host.tooltip(snapshot.context, richEntry.key, termTarget), "subtab change rejects tooltip from previous section")

-- An action's authored tooltip is independent of its visible button caption.
ccBack.props.ToolTip = "Return to the main menu."
check(Host.tooltip(subSnapshot.context, "button/ExitCC").lines[1].text == "Return to the main menu.",
    "character action buttons use their actual tooltip")

-- Reproduce the summaryPanelContents and boostList templates: ability names
-- and scores share a tooltip owner; the three main stats have only icons.
local localized = {
    hfb735304g4b35g49e2gbabeg05b183cb6de1 = "Wisdom",
    h8c8cc7e3gdaf7g46d2g9d3bg04a31d8f0599 = "Initiative",
    hc410bc67g130dg4ccdgbb36g42bb0a72c08e = "Hit Points",
    hb827daf0gcc2eg4d22g99b8g23e9219cfca1 = "Movement Speed",
    h6836c376g7c23g42fbgb5ceg5b1cbf054975 = "Primary ability",
}
function Ext.Loca.GetTranslatedString(s) return localized[s] or s end
local score = node("TextBlock", { Name = "value", Text = "16" })
local primary = node("Image", { Name = "primary", ToolTip = "Primary ability" })
local abilityStat = node("StackPanel", { Name = "base", ToolTip = "Wisdom explanation",
    DataContext = node("ls.VMAbility", { Ability = "Wisdom", Value = 16 }) }, {
    primary, node("Control", { Name = "attrName" }, { node("TextBlock", { Text = "WIS" }) }), score })
primary.props.DataContext = abilityStat.props.DataContext
local function stat(id, value)
    return node("Grid", { Name = id, ToolTip = "Stat explanation" }, { node("TextBlock", { Text = value }) })
end
local initiative, health, movement = stat("statInitiative", "+1"), stat("statHealth", "12"), stat("statMovement", "9 m")
local simpleWeapon = node("TextBlock", { Name = "text", Text = "Simple weapons", ToolTip = "Simple weapon training." })
local weaponList = node("ItemsControl", { Name = "itemsControl" }, {
    node("StackPanel", { Name = "item" }, {
        node("Control", { Name = "label" }, { node("TextBlock", { Text = "Weapons - " }) }),
        simpleWeapon, node("TextBlock", { Name = "separator", Text = ", " }) }),
    node("StackPanel", { Name = "item" }, {
        node("Control", { Name = "label", IsVisible = false }, { node("TextBlock", { Text = "Weapons - " }) }),
        node("TextBlock", { Name = "text", Text = "Martial weapons", ToolTip = "Martial weapon training." }) }) })
summary.children = { abilityStat, initiative, health, movement, weaponList }
propertyReads = {}
local summarySnapshot = assert(Host.snapshot())
check(entryLabel(summarySnapshot, "Wisdom").value == "16, primary ability",
    "summary reads full localized ability name and rendered score, the primary mark joined: " .. tostring(entryLabel(summarySnapshot, "Wisdom").value))
-- The primary ability's icon is a mark on its ability, not a row of its own (heard 2026-12-13).
check(not entryLabel(summarySnapshot, "Primary ability"), "the primary ability mark is no separate row")
check(entryLabel(summarySnapshot, "Initiative").value == "+1", "initiative icon gains game-localized name and signed value")
check(entryLabel(summarySnapshot, "Hit Points").value == "12", "health icon gains game-localized name and maximum")
check(entryLabel(summarySnapshot, "Movement Speed").value == "9 m", "movement preserves rendered distance units")
check(not entryLabel(summarySnapshot, "16") and not entryLabel(summarySnapshot, "+1")
    and not entryLabel(summarySnapshot, "WIS") and not entryLabel(summarySnapshot, ", "),
    "summary excludes duplicate abbreviations, detached scores, and separators")
local weaponsEntry = assert(entryLabel(summarySnapshot, "Weapons: Simple weapons, Martial weapons"))
local weaponsPage = assert(Host.tooltip(summarySnapshot.context, weaponsEntry.key))
local weaponTarget
for _, line in ipairs(weaponsPage.lines) do
    check(line.text ~= ",", "proficiency document skips separator-only text")
    for _, ref in ipairs(line.refs or {}) do if ref.label == "Simple weapons" then weaponTarget = ref.target end end
end
check(weaponTarget and Host.tooltip(summarySnapshot.context, weaponsEntry.key, weaponTarget).lines[1].text == "Simple weapon training.",
    "grouping proficiencies retains each item's real tooltip link")
propertyReads = {}; Host.snapshot()
check(propertyReads[score].Text == 1 and propertyReads[score].Visibility == 1,
    "overlapping inspection walks read each native property only once")
score.props.Text = "18"
check(entryLabel(Host.snapshot(), "Wisdom").value == "18, primary ability", "the next snapshot never reuses cached property values")

-- CCLib skillProgressions (a background's or a race's skills): each skill is a SkillDisplayName
-- Control with its tooltip, on an ls.VMSkill that also names the Ability the skill uses. The
-- line is the skill, as the game draws it, then that ability (heard 2026-12-14: Outlander's
-- Athletics and Survival were said as "Strength" and "Wisdom" alone).
do
    localized.hc8c67074g3c19g44d1g8b7bg9e5a8d06d87f = "Strength"
    local summaryChildren = summary.children
    local athletics = node("Control", { ToolTip = "Athletics explanation",
        DataContext = node("ls.VMSkill", { Skill = "Athletics", Ability = "Strength", IsProficient = true }) },
        { node("TextBlock", { Text = "Athletics" }) })
    summary.children = { abilityStat, node("TextBlock", { Name = "label", Text = "Skills - " }), athletics }
    local skillSnapshot = assert(Host.snapshot())
    local athleticsEntry = entryLabel(skillSnapshot, "Athletics")
    check(athleticsEntry and athleticsEntry.value == "Strength" and not entryLabel(skillSnapshot, "Strength"),
        "a skill's line says the skill, then the ability it uses: " .. tostring(athleticsEntry and athleticsEntry.value))
    check(entryLabel(skillSnapshot, "Wisdom").value == "18, primary ability", "an ability's line still says the ability")
    -- A skill with expertise: the game draws "(×2)" beside it, said with the skill.
    local function skillItem(skill, ability, name, expert)
        return node("StackPanel", { Name = "item" }, {
            node("Control", { ToolTip = name .. " explanation",
                DataContext = node("ls.VMSkill", { Skill = skill, Ability = ability, IsExpert = expert }) },
                { node("TextBlock", { Text = name }) }),
            node("TextBlock", { Text = "(×2)", IsVisible = expert }),
            node("TextBlock", { Name = "separator", Text = ", " }) })
    end
    summary.children = { abilityStat, node("ItemsControl", {}, {
        skillItem("Stealth", "Dexterity", "Stealth", false), skillItem("Survival", "Wisdom", "Survival", true) }) }
    skillSnapshot = assert(Host.snapshot())
    check(entryLabel(skillSnapshot, "Survival (×2)") and not entryLabel(skillSnapshot, "(×2)"),
        "a skill's expertise mark is said with the skill, not as a line alone")
    check(entryLabel(skillSnapshot, "Stealth"), "a skill without expertise keeps its plain name")
    check(Host.tooltip(skillSnapshot.context, entryLabel(skillSnapshot, "Survival (×2)").key).lines[1].text == "Survival explanation",
        "a skill with expertise keeps its own tooltip")
    summary.children = summaryChildren
end

-- Quit confirmation is the same game-owned MessageBox, even without CC or
-- difficulty underneath it. Closing any modal must not announce a dying parent.
canvas.children = { main, message }
-- A box whose answers are all greyed out (the game still busy) opens on a line, not on nothing.
accept.props.IsEnabled, reject.props.IsEnabled = false, false
do
    local s = assert(Host.snapshot())
    local opens = s.initialKey and entry(s, s.initialKey)
    check(opens and opens.enabled ~= false, "with no answer to give the box opens on its text: " .. tostring(s.initialKey))
end
accept.props.IsEnabled, reject.props.IsEnabled = nil, nil
local quitSnapshot = assert(Host.snapshot())
check(quitSnapshot.modal and quitSnapshot.key:find("MessageBox", 1, true) == 1,
    "main-menu confirmation takes priority and exposes its actual controls")
local dialogNav = Navigator.new(Host, K); dialogNav.start(); now = now + 100; dialogNav.tick()
check(not spoken[#spoken]:find("Confirm. Confirm", 1, true), "dialog title is not repeated on its first text line")
check(spoken[#spoken] == quitSnapshot.title and #quitSnapshot.title > #"Confirm" and not spoken[#spoken]:find("Yes", 1, true)
    and dialogNav.status().focus == "text/2", "the question is heard whole, and the cursor opens on its message: " .. tostring(spoken[#spoken]))
local beforeDismiss = #spoken
canvas.children = { cc }; now = now + 100; dialogNav.tick()
check(not dialogNav.active and not published and #spoken == beforeDismiss,
    "briefly exposed character screen neither speaks nor captures input after confirmation")
canvas.children = { cc, node("ls.UIWidget", { Name = "LoadingScreen" }) }
now = now + 100; dialogNav.tick()
check(#spoken == beforeDismiss and not dialogNav.active, "loading cancels pending parent announcement")
dialogNav.stop()
-- Every box opens on its own text: a box that replaces another with the same title, and the
-- same box met again, never keep the cursor where the last one was left (review of #3).
do
    local function box(question, countdown)
        local children = { node("TextBlock", { Text = "Confirm" }), node("TextBlock", { Text = question }) }
        if countdown then children[#children + 1] = node("TextBlock", { Name = "CountdownTimer", Text = countdown }) end
        children[#children + 1] = button("Btn", "Yes", nil, { BoundEvent = "UIAccept" })
        children[#children + 1] = button("Btn", "No", nil, { BoundEvent = "UICancel" })
        return node("ls.UIWidget", { Name = "Dialog_box", ContextName = "MessageBox",
            DataContext = node("ls.DCMessageBox", {}) }, children)
    end
    local boxNav = Navigator.new(Host, K)
    local function press(k)
        queue[#queue + 1] = { context = published.context, key = k }
        now = now + 100; boxNav.tick()
    end
    canvas.children = { main, box("Delete this save?") }
    boxNav.start(); now = now + 100; boxNav.tick()
    press("DOWN"); press("DOWN")
    check(boxNav.status().focus == "button/1", "the player walks down to Yes")
    canvas.children = { main, box("Overwrite this save?") }; now = now + 100; boxNav.tick()
    check(boxNav.status().focus == "text/1" and spoken[#spoken] == "Confirm. Overwrite this save?",
        "a box replacing another opens on its own text and says it whole: " .. tostring(boxNav.status().focus)
        .. " " .. tostring(spoken[#spoken]))
    press("DOWN"); press("DOWN")
    canvas.children = { main }; now = now + 100; boxNav.tick()
    canvas.children = { main, box("Overwrite this save?") }; now = now + 100; boxNav.tick()
    check(boxNav.status().focus == "text/1", "the same box met again opens on its text: " .. tostring(boxNav.status().focus))
    -- A countdown (keep these display settings): the question once, then each new number alone.
    local timed = box("Keep these display settings?", "10")
    canvas.children = { main, timed }; now = now + 100; boxNav.tick()
    check(spoken[#spoken] == "Confirm. Keep these display settings? 10" and boxNav.status().focus == "text/1",
        "the countdown box says its question and the seconds left as it opens: " .. tostring(spoken[#spoken]))
    press("DOWN"); press("DOWN"); press("DOWN")
    check(boxNav.status().focus == "button/1", "Down passes the seconds and reaches Yes: " .. tostring(boxNav.status().focus))
    local before = #spoken
    timed.children[3].props.Text = "9"; now = now + 100; boxNav.tick()
    check(#spoken == before + 1 and spoken[#spoken] == "9" and boxNav.status().focus == "button/1",
        "each second says only the new number and keeps the cursor: " .. tostring(spoken[#spoken]))
    timed.children[3].props.Text = "8"; now = now + 100; boxNav.tick()
    check(#spoken == before + 2 and spoken[#spoken] == "8", "and again the next second")
    boxNav.stop()
end
canvas.children = { main, message }
local quitClicks = clicks
accept.click = function() canvas.children = {} end
check(Host.perform(quitSnapshot.context, "button/1", "activate") and clicks == quitClicks + 1,
    "confirmation Enter dispatches the real native button once")
canvas.children = { cc }
cc.props.Name = "CharacterCreation_c"
-- The controller root is followed (tests/graph-follow-character.lua), never driven by the keyboard recipe.
local padSnapshot = Host.snapshot()
check(padSnapshot ~= nil and (padSnapshot.follow and not padSnapshot.key:find("choice/", 1, true)
    and not Host.perform(padSnapshot.context, padSnapshot.entries[1].key, "activate")),
    "controller character creation is not driven through keyboard recipes")

-- Guardian shares the appearance editor, but its tabs and unnamed race list
-- must never resolve to the hidden player-character controls.
local guardianTabs, guardianPanel, generalBase
local function checkGuardianAppearance()
cc.props.Name = "CharacterCreation"
ccModel.props.CharacterCreationStep = "Companion"
function Ext.Graph.ScrollItemIntoView() return true end
local guardianRace = ccTab("raceTab", "Race", true)
local guardianGeneral = ccTab("generalTab", "General", false)
guardianTabs = node("ListBox", { Name = "appearanceTabs" }, { guardianRace, guardianGeneral })
local guardianElf, guardianHuman = node("ls.VMRace", { Name = "Elf", Guid = "elf", Description = "Elven guardian." }),
    node("ls.VMRace", { Name = "Human", Guid = "human" })
ccModel.props.SelectableRaces = { guardianElf, guardianHuman }; ccModel.props.SelectedRace = guardianElf
ccModel.props.BodyTypeAndShape = "Female"
local elfGuardianItem, humanGuardianItem = ccChoice(guardianElf, true), ccChoice(guardianHuman, false)
humanGuardianItem.onSelected = function() elfGuardianItem.props.IsSelected = false; ccModel.props.SelectedRace = guardianHuman end
local guardianRaceList = node("ListBox", {}, { elfGuardianItem, humanGuardianItem })
guardianPanel = node("Control", { Name = "appearancePanel" }, {
    node("TextBlock", { Text = "Race" }), guardianRaceList, node("TextBlock", { Text = "Elven guardian." }) })
local guardianBack = button("avatarGameplay", "Back", function() ccModel.props.CharacterCreationStep = "Origin" end)
local guardianFinish = button("ventureForth", "Venture forth", function() ccModel.props.CharacterCreationStep = "Finish" end)
local body1 = node("ls.LSRadioButton", { Name = "femaleBtn" }, { node("TextBlock", { Text = "1" }) })
local body2 = node("ls.LSRadioButton", { Name = "maleBtn" }, { node("TextBlock", { Text = "2" }) })
body2.click = function() ccModel.props.BodyTypeAndShape = "Male" end
local guardianPage = node("Control", { Name = "appearancePage" }, {
    node("Grid", { Name = "companionHeader" }, { node("TextBlock", { Text = "Choose your guardian." }) }),
    guardianPanel, guardianTabs, body1, body2, button("randomNew", "Random appearance"),
    node("Grid", {}, { button("randomCarouselPrev", nil, nil, { DataContext = ccModel }), button("randomCarouselNext", nil),
        node("TextBlock", { Name = "randomCarouselText", Text = "Random 3" }) }) })
gameplay.props.IsVisible = false
ccModel.props.RandomAppearanceIndex, ccModel.props.RandomAppearanceCount = 2, 5
cc.children = { gameplay, guardianPage, guardianBack, guardianFinish }
snapshot = assert(Host.snapshot())
check(snapshot.key == "Guardian/raceTab" and snapshot.title == "Choose your guardian.", "guardian uses its own live stage and title")
check(snapshot.initialKey == "choice/list1/elf" and not entry(snapshot, customId), "guardian lands on selected race and excludes avatar origin choices")
local beforeGuardianWrites, beforeGuardianClicks = writes, clicks
check(Host.perform(snapshot.context, "choice/list1/human", "focus") and ccModel.props.SelectedRace == guardianElf
    and writes == beforeGuardianWrites and clicks == beforeGuardianClicks, "browsing guardians does not commit appearance")
check(Host.tooltip(snapshot.context, "choice/list1/elf").lines[1].text == "Elven guardian.", "guardian race has its own model description")
check(Host.perform(snapshot.context, "choice/list1/human", "activate") and ccModel.props.SelectedRace == guardianHuman,
    "guardian race selection invokes the real ListBoxItem selection")
check(not Host.perform(snapshot.context, "button/ventureForth", "activate"), "race change invalidates previously queued completion")
-- A race the game has not built a row for yet waits for its row instead of stopping the screen.
local guardianDwarf = node("ls.VMRace", { Name = "Dwarf", Guid = "dwarf" })
ccModel.props.SelectableRaces = { guardianElf, guardianHuman, guardianDwarf }
snapshot = Host.snapshot()
check(snapshot and entry(snapshot, "choice/list1/dwarf") and entry(snapshot, "choice/list1/dwarf").ready == false
    and entry(snapshot, "choice/list1/human").ready ~= false, "a guardian choice without its row waits, and the screen still reads")
ccModel.props.SelectableRaces = { guardianElf, guardianHuman }
snapshot = Host.snapshot()
check(entry(snapshot, "button/femaleBtn").selected
    and entry(snapshot, "button/femaleBtn").label == "Body type 1: feminine figure, slender and of average height"
    and entry(snapshot, "button/maleBtn").label == "Body type 2: masculine figure, slender and of average height",
    "guardian body buttons read displayed numbers and model selected state without Nullable Bool")
check(entry(snapshot, "button/femaleBtn").stop == "body" and entry(snapshot, "button/maleBtn").stop == "body"
    and snapshot.stopTitles.body ~= nil and entry(snapshot, "button/randomNew").stop == "actions",
    "the guardian's body types are a stop of their own, named, apart from the page's actions")
check(Host.perform(snapshot.context, "button/maleBtn", "activate") and ccModel.props.BodyTypeAndShape == "Male",
    "body type invokes its native radio button handler")
local generalHeader = node("ContentControl", {}, { node("TextBlock", { Text = "Piercing" }) })
local carouselText = node("TextBlock", { Name = "cTxt", Text = "None" })
local carouselPrevious = button("leftBtn", nil, function() carouselText.props.Text = "None" end)
local carouselNext = button("rightBtn", nil, function() carouselText.props.Text = "Ring" end)
-- Its items are a Noesis collection: a Count, no length.
local guardianCarousel = node("ListBox", { Name = "SelectablePiercingsListBox", SelectedIndex = 0,
    ItemsSource = node("Collection", { Count = 4 }) }, { carouselPrevious, carouselNext, carouselText })
local ageModel = node("ls.VMScalar", { Value = 0.2 })
local ageSlider = node("Slider", { DataContext = ageModel, Value = 0.2, Minimum = 0, Maximum = 1, SmallChange = 0.025, LargeChange = 0.1 })
local swatch = node("ls.LSToggleButton", { Name = "swatchSkinColourButton" }, { node("TextBlock", { Text = "Warm 1" }) })
-- CCSliderStyle rounds Maximum/40 for its step: a slider from 0 to 1 gets a step of 0.
local looks = { frecklesModel = node("ls.VMScalar", { Value = 0 }) }
looks.frecklesSlider = node("Slider", { DataContext = looks.frecklesModel, Value = 0, Minimum = 0, Maximum = 1, SmallChange = 0, LargeChange = 0 })
-- The beard greying picker's colours (ColorSwatchStyle): buttons named btn, the colour only in the model.
looks.greyButton = node("ls.LSButton", { Name = "btn", DataContext = node("ls.VMColour", { Name = "Grey 1", Id = "grey1" }) })
generalBase = node("StackPanel", { Name = "basePanel" }, { generalHeader, guardianCarousel,
    node("StackPanel", { Name = "Age" }, { node("ContentControl", {}, { node("TextBlock", { Text = "Maturity" }) }), ageSlider }),
    node("StackPanel", { Name = "Freckles" }, { node("ContentControl", {}, { node("TextBlock", { Text = "Freckle Quantity" }) }), looks.frecklesSlider }),
    node("ContentControl", {}, { node("TextBlock", { Text = "Greying" }) }), node("ItemsControl", {}, { looks.greyButton }),
    node("ContentControl", {}, { node("TextBlock", { Text = "Skin colour" }) }), swatch })
local head1, head2 = node("ls.VMHead", { Guid = "", Id = "", Name = "" }), node("ls.VMHead", { Guid = "", Id = "", Name = "" })
ccModel.props.SelectableHeads = { head1, head2 }
local heads = node("ListBox", { Name = "SelectableHeadsListBox", SelectedIndex = 0, SelectedItem = head1 }, {
    node("ListBoxItem", { DataContext = head1 }, { node("TextBlock", { Name = "label", Text = "Head 1" }) }),
    node("ListBoxItem", { DataContext = head2 }, { node("TextBlock", { Name = "label", Text = "Head 2" }) }) })
generalBase.children[#generalBase.children + 1] = heads
-- The identity: two buttons around its value (CarouselButtonTemplate), under its header.
looks.identityText = node("TextBlock", { Name = "IdentityTxt", Text = "Male" })
looks.identityNext = button("NextIdentity", nil, function() looks.identityText.props.Text = "Female" end)
generalBase.children[#generalBase.children + 1] = node("ContentControl", {}, { node("TextBlock", { Text = "Identity" }) })
generalBase.children[#generalBase.children + 1] = node("Grid", { Name = "IdentityContainer" }, {
    button("PrevIdentity", nil, nil, { DataContext = ccModel }), looks.identityNext, looks.identityText })
ccModel.props.SelectedIdentity = "Male"
-- The hair tab's layout: the colour buttons docked below the style grid, listed before it.
looks.hairA = node("ls.VMHair", { Name = "Braids", Id = "braids" })
ccModel.props.SelectableHair = { looks.hairA }
generalBase.children[#generalBase.children + 1] = node("DockPanel", {}, {
    node("StackPanel", { ["DockPanel.Dock"] = "Top" }, { node("TextBlock", { Text = "Hair" }) }),
    node("StackPanel", { Name = "colorSwatches", ["DockPanel.Dock"] = "Bottom" }, {
        node("ContentControl", {}, { node("TextBlock", { Text = "Hair colour" }) }),
        node("ls.LSToggleButton", { Name = "swatchHairButton" }, { node("TextBlock", { Text = "Ash" }) }) }),
    node("DockPanel", {}, { node("ContentControl", {}, { node("TextBlock", { Text = "Hairstyle" }) }),
        node("ListBox", { Name = "SelectableHairListBox", SelectedIndex = 0, SelectedItem = looks.hairA }, {
            node("ListBoxItem", { DataContext = looks.hairA }, { node("TextBlock", { Name = "label", Text = "Braids" }) }) }) }) })
guardianGeneral.onSelected = function()
    guardianRace.props.IsSelected = false; guardianPanel.children = { generalBase }
end
snapshot = Host.snapshot()
check(Host.perform(snapshot.context, "tab/generalTab", "focus") and not guardianGeneral.props.IsSelected,
    "guardian section browsing does not switch tabs")
check(Host.perform(snapshot.context, "tab/generalTab", "activate"), "guardian tabs open through native selection")
snapshot = assert(Host.snapshot())
check(entry(snapshot, "field/SelectablePiercingsListBox").value == "None, 1 of 4",
    "a list the game steps with its own buttons speaks its rendered value and its place")
-- A style list is one row the arrows step, saying the chosen style and its place.
check(entry(snapshot, "field/SelectableHeadsListBox").value == "Head 1, 1 of 2" and entry(snapshot, "field/SelectableHeadsListBox").role == "ComboBox"
    and not entry(snapshot, "choice/SelectableHeadsListBox/1"), "a style list is one list row, named by its rendered style even without native IDs")
check(Host.perform(snapshot.context, "field/SelectableHeadsListBox", "adjust", 1) and heads.props.SelectedIndex == 1
    and entry(assert(Host.snapshot()), "field/SelectableHeadsListBox").value == "Head 2, 2 of 2", "the arrows step the game's own selection")
check(not Host.perform(snapshot.context, "field/SelectableHeadsListBox", "adjust", 1) and heads.props.SelectedIndex == 1,
    "the last style does not step past the end")
heads.props.SelectedIndex, heads.props.SelectedItem = 0, head1
snapshot = assert(Host.snapshot())
local oldGuardianClicks = clicks
check(Host.perform(snapshot.context, "field/SelectablePiercingsListBox", "adjust", 1)
    and clicks == oldGuardianClicks + 1 and carouselText.props.Text == "Ring", "carousel uses real arrow button with game sound and handler")
check(Host.perform(snapshot.context, "slider/Age", "adjust", 1) and math.abs(ageModel.props.Value - 0.225) < 0.0001,
    "guardian slider retains native step and value binding")
check(entry(snapshot, "field/swatchSkinColourButton").label == "Skin colour"
    and entry(snapshot, "field/swatchSkinColourButton").value == "Warm 1", "colour picker opener speaks heading and selected colour")
-- Each header the game draws is a group of its own, its rows counted in it alone.
do
local piercing, age, skin = entry(snapshot, "field/SelectablePiercingsListBox"), entry(snapshot, "slider/Age"),
    entry(snapshot, "field/swatchSkinColourButton")
local head = entry(snapshot, "field/SelectableHeadsListBox")
check(snapshot.regionTitles[piercing.region] == "Piercing" and snapshot.regionTitles[age.region] == "Maturity"
    and piercing.region ~= age.region and head.region == skin.region and head.position.count == 2
    and age.speechPosition == false, "appearance rows are grouped under the headers the game draws")
check(piercing.role == "ComboBox" and age.role == "Slider", "a left/right carousel says it is a list, a slider a slider")
check(age.value == "20 percent", "a slider says its place in percent, not a fraction: " .. tostring(age.value))
check(Host.perform(snapshot.context, "slider/Freckles", "adjust", 1) and math.abs(looks.frecklesModel.props.Value - 0.01) < 0.0001,
    "a slider whose game step rounds to 0 still moves, by one percent of its range")
check(entry(snapshot, "choice/swatch/grey1") and entry(snapshot, "choice/swatch/grey1").label == "Grey 1",
    "a greying colour button is a choice named by its colour, and the page stays readable")
local identity = entry(snapshot, "field/identity")
check(identity and identity.label == "Identity" and identity.value == "Male, 1 of 3" and identity.role == "ComboBox"
    and Host.perform(snapshot.context, "field/identity", "adjust", 1) and looks.identityText.props.Text == "Female",
    "the identity is one list under its header, stepped by the game's own buttons")
local random = entry(snapshot, "field/randomCarousel")
check(random and random.label == "Random appearance" and random.value == "Random 3, 3 of 5" and random.stop == "actions"
    and not entry(snapshot, "button/randomCarouselPrev"), "the random look is one list saying which look it shows")
ccModel.props.RandomAppearanceCount = 0
check(entry(assert(Host.snapshot()), "field/randomCarousel").enabled == false, "and its arrows, which do nothing then, are answered as unavailable")
check(entry(assert(Host.snapshot()), "field/randomCarousel").value == "none made yet",
    "with no random look made yet the random look is empty, not the game's dash")
ccModel.props.RandomAppearanceCount = 5
local place = {}
for i, row in ipairs(snapshot.entries) do place[row.key] = i end
check(place["field/SelectableHairListBox"] and place["field/swatchHairButton"]
    and place["field/SelectableHairListBox"] < place["field/swatchHairButton"],
    "colour buttons docked below the style grid are read after it, as drawn")
end
localized.h5ec59419gbcbag4572gbf24g259ad7f261f2 = "Confirm"
local skin1, skin2 = node("ls.VMColour", { Name = "Warm 1" }), node("ls.VMColour", { Name = "Warm 2" })
ccModel.props.SelectableSkinColours = { skin1, skin2 }
local pickerConfirm = node("ls.LSToggleButton", {}, { node("TextBlock", { Text = "Confirm" }) })
-- The picker's header, its colours, then an intensity slider whose caption comes last in the walk.
looks.intensity = node("Slider", { DataContext = node("ls.VMSliderSetting", { Text = "Intensity" }), Value = 0.5, Minimum = 0, Maximum = 1 })
local picker = node("Grid", { IsVisible = false }, {
    node("ContentControl", {}, { node("TextBlock", { Text = "Skin colour" }) }),
    node("ListBox", {}, { ccChoice(skin1, true), ccChoice(skin2, false) }),
    node("StackPanel", {}, { node("TextBlock", { Text = "Intensity" }), looks.intensity }), pickerConfirm })
guardianPanel.children[#guardianPanel.children + 1] = picker
-- Closed, the picker's colour list still holds the button's colour: the arrows step it.
swatch.props.DataContext = skin1
picker.children[2].props.SelectedIndex, picker.children[2].props.SelectedItem = 0, skin1
-- The game's collection has a Count and no length: "#" on it stopped every scan of the page (2026-12-11).
picker.children[2].props.ItemsSource = setmetatable(node("ls.Collection", { Count = 2 }),
    { __len = function() error("attempt to get length of a userdata value") end })
snapshot = assert(Host.snapshot())
check(entry(snapshot, "field/swatchSkinColourButton").value == "Warm 1, 1 of 2" and entry(snapshot, "field/swatchSkinColourButton").role == "ComboBox"
    and Host.perform(snapshot.context, "field/swatchSkinColourButton", "adjust", 1) and picker.children[2].props.SelectedIndex == 1
    and not picker.props.IsVisible, "a colour button steps its colour in the closed picker's list")
picker.children[2].props.SelectedIndex = 0
swatch.click = function() picker.props.IsVisible = true; generalBase.props.IsEnabled = false end
pickerConfirm.click = function() picker.props.IsVisible = false; generalBase.props.IsEnabled = true end
check(Host.perform(snapshot.context, "field/swatchSkinColourButton", "activate"), "colour opener invokes the native toggle")
local pickerSnapshot = assert(Host.snapshot())
check(pickerSnapshot.modal and pickerSnapshot.back == "button/confirm" and #pickerSnapshot.entries == 4,
    "colour picker confines navigation to colours, its slider and its own confirm control")
check(pickerSnapshot.title == "Skin colour", "a picker is titled by its own header, not its last slider: " .. tostring(pickerSnapshot.title))
check(not Host.perform(snapshot.context, "button/ventureForth", "activate"), "open palette rejects stale completion action")
check(Host.perform(pickerSnapshot.context, pickerSnapshot.back, "activate") and not picker.props.IsVisible,
    "palette Escape can close through native Confirm toggle")
snapshot = Host.snapshot(); guardianFinish.props.IsEnabled = false
check(not Host.perform(snapshot.context, "button/ventureForth", "activate"), "incomplete guardian cannot finish")
guardianFinish.props.IsEnabled = true
check(Host.perform(snapshot.context, "button/ventureForth", "activate") and ccModel.props.CharacterCreationStep == "Finish",
    "Venture forth invokes real completion only on explicit activation")
end
checkGuardianAppearance()
-- Ability point buy and bonuses dispatch only their authored buttons.
local function checkRemainingCreation()
ccModel.props.CharacterCreationStep = "Origin"
gameplay.props.IsVisible = true; abilityPanel.props.IsVisible = true
local score = node("ls.VMAbility", { Ability = "Strength", Value = 8 })
local scoreText = node("TextBlock", { Name = "value", Text = "8" })
local points = node("TextBlock", { Name = "AssignAbilityPointsValue", Text = "27" })
local reduce = button("ReduceAbility", nil, function() scoreText.props.Text = "8" end, { IsEnabled = false })
local increase = button("AddAbility", nil, function() scoreText.props.Text = "9"; points.props.Text = "26" end)
local scoreName = node("Control", { Name = "AbilityName", ToolTip = "Strength description." }, {
    node("TextBlock", { Text = "Strength" }) })
-- Live layout (2026-11-27): the AbilityRoot Grid reads no DataContext; its TemplatedParent,
-- the item's ContentPresenter, carries ls.VMAbility (the host read follows it).
local abilityRow = node("Grid", { Name = "AbilityRoot",
    TemplatedParent = node("ContentPresenter", { DataContext = score }) }, {
    scoreName, reduce, scoreText, increase })
-- A bonus column: one button per ability; pressing one moves the bonus there, pressing the one
-- that holds it takes it off (DeselectAbilityBonus). The first, Strength, is switched off here.
local bonusModels, bonusButtons = {}, {}
for i, ability in ipairs({ "Strength", "Dexterity", "Constitution" }) do
    local model = node("ls.VMAbility", { Ability = ability, Improvement = 0 })
    bonusModels[i] = model
    bonusButtons[i] = button("button", nil, function()
        local held = model.props.Improvement > 0
        for _, other in ipairs(bonusModels) do other.props.Improvement = 0 end
        if not held then model.props.Improvement = 2 end
    end, { DataContext = model, IsEnabled = i ~= 1 })
end
local bonusColumn = node("StackPanel", { Name = "BonusColumn" }, {
    node("TextBlock", { Name = "AbilityBonusTitle", Text = "+2" }), bonusButtons[1], bonusButtons[2], bonusButtons[3] })
local bonusPanel = node("StackPanel", { Name = "abilityBonusSelector" }, {
    node("TextBlock", { Name = "AbilityBonusSectionTitle", Text = "Assign Bonus" }), bonusColumn })
local recommended = button("Recommend", "Recommended", function() scoreText.props.Text = "10" end)
local reset = button("Reset", "Reset", function() scoreText.props.Text = "8" end)
local editSkills = node("ls.LSToggleButton", { Name = "editSkillsButton" }, { node("TextBlock", { Text = "Edit skills" }) })
local skillsPopup = node("Grid", { Name = "skillsOverPanel", IsVisible = false })
abilityPanel.children = { abilityRow, bonusPanel, points,
    node("TextBlock", { Name = "AssignAbilityPointsTitle", Text = "Assign points" }), recommended, reset, editSkills, skillsPopup }
gameplay.children = { abilityTab, abilityPanel }
cc.children = { gameplay }; canvas.children = { cc }
snapshot = assert(Host.snapshot())
check(entry(snapshot, "ability/Strength").value == "8, ability points available, 27" and entry(snapshot, "ability/Strength").adjust,
    "ability row exposes its displayed score for horizontal adjustment, with the points left: "
    .. tostring(entry(snapshot, "ability/Strength").value))
beforeClicks = clicks
check(Host.perform(snapshot.context, "ability/Strength", "focus") and clicks == beforeClicks,
    "focusing ability score never spends points")
check(not Host.perform(snapshot.context, "ability/Strength", "adjust", -1) and clicks == beforeClicks,
    "point-buy lower bound is enforced by the game button")
check(Host.perform(snapshot.context, "ability/Strength", "adjust", 1), "point buy uses real increase button")
snapshot = Host.snapshot()
check(entry(snapshot, "ability/Strength").value == "9, ability points available, 26" and not entry(snapshot, "ability/points"),
    "score and remaining budget are read back together after native action, with no row of the points alone")
check(Host.tooltip(snapshot.context, "ability/Strength").lines[1].text == "Strength description.",
    "score tooltip opens its real label owner")
local bonusRow = "bonus/1/+2"
check(entry(snapshot, bonusRow) and entry(snapshot, bonusRow).adjust and entry(snapshot, bonusRow).value == "empty"
    and entry(snapshot, bonusRow).label == "Assign Bonus +2",
    "a bonus is one row named by the section and the bonus, with the ability that holds it as its value")
-- Enter on an empty bonus presses nothing and says how to place it (review of #4, 2026-12-19).
beforeClicks = clicks
check(entry(snapshot, bonusRow).activate and Host.perform(snapshot.context, bonusRow, "activate")
    and spoken[#spoken] == "Empty. Left and Right place it." and clicks == beforeClicks
    and bonusModels[2].props.Improvement == 0 and bonusModels[3].props.Improvement == 0,
    "Enter on an empty bonus says how to place it and presses nothing: " .. tostring(spoken[#spoken]))
check(Host.perform(snapshot.context, bonusRow, "adjust", 1) and entry(Host.snapshot(), bonusRow).value == "Dexterity",
    "Right on an empty bonus reaches the first ability the game allows, though the first of all is switched off")
snapshot = Host.snapshot()
check(not Host.perform(snapshot.context, bonusRow, "adjust", -1) and bonusModels[2].props.Improvement == 2,
    "Left passes over a switched-off ability, and with none before it the bonus stays")
check(Host.perform(snapshot.context, bonusRow, "adjust", 1) and entry(Host.snapshot(), bonusRow).value == "Constitution",
    "Right moves the bonus on to the next ability")
snapshot = Host.snapshot()
check(Host.perform(snapshot.context, bonusRow, "adjust", -1) and entry(Host.snapshot(), bonusRow).value == "Dexterity",
    "Left moves it back")
snapshot = Host.snapshot()
check(entry(snapshot, bonusRow).activate and Host.perform(snapshot.context, bonusRow, "activate")
    and entry(Host.snapshot(), bonusRow).value == "empty", "Enter on a held bonus takes it off with the game's own button")
-- Only the ability holding the bonus is on: Left and Right have nowhere to go, Enter still frees it.
bonusModels[2].props.Improvement = 2; bonusButtons[3].props.IsEnabled = false
snapshot = Host.snapshot()
check(not Host.perform(snapshot.context, bonusRow, "adjust", 1) and not Host.perform(snapshot.context, bonusRow, "adjust", -1)
    and Host.perform(snapshot.context, bonusRow, "activate") and bonusModels[2].props.Improvement == 0,
    "a bonus that cannot move can still be taken off")
bonusButtons[3].props.IsEnabled = true
-- A second bonus, +1, holding Dexterity: the +2 passes over the ability that holds it, as over
-- one switched off, whatever the game would do with the press (review of #4, 2026-12-19).
local plusOneModels, plusOneButtons = {}, {}
for i, ability in ipairs({ "Strength", "Dexterity", "Constitution" }) do
    local model = node("ls.VMAbility", { Ability = ability, Improvement = i == 2 and 1 or 0 })
    plusOneModels[i] = model
    plusOneButtons[i] = button("button", nil, function()
        for _, other in ipairs(plusOneModels) do other.props.Improvement = 0 end
        model.props.Improvement = 1
    end, { DataContext = model })
end
local plusOneColumn = node("StackPanel", { Name = "BonusColumn" }, {
    node("TextBlock", { Name = "AbilityBonusTitle", Text = "+1" }), plusOneButtons[1], plusOneButtons[2], plusOneButtons[3] })
bonusPanel.children[#bonusPanel.children + 1] = plusOneColumn
snapshot = Host.snapshot()
check(entry(snapshot, "bonus/2/+1").value == "Dexterity", "the second bonus is its own row: " .. tostring(entry(snapshot, "bonus/2/+1").value))
check(Host.perform(snapshot.context, bonusRow, "adjust", 1) and bonusModels[3].props.Improvement == 2
    and plusOneModels[2].props.Improvement == 1,
    "Right on the +2 passes over the ability that holds the +1 and leaves the +1 where it is")
snapshot = Host.snapshot()
check(not Host.perform(snapshot.context, bonusRow, "adjust", -1) and bonusModels[3].props.Improvement == 2,
    "Left on the +2 does not land on the ability that holds the +1")
check(not Host.perform(snapshot.context, "bonus/2/+1", "adjust", 1) and plusOneModels[2].props.Improvement == 1,
    "the +1 passes over the ability that holds the +2 the same way")
check(Host.perform(snapshot.context, "bonus/2/+1", "adjust", -1) and plusOneModels[1].props.Improvement == 1,
    "the +1 still moves to an ability no other bonus holds")
table.remove(bonusPanel.children)
for _, model in ipairs(bonusModels) do model.props.Improvement = 0 end
snapshot = Host.snapshot()
check(entry(snapshot, "ability/Recommend").stop == "choices" and entry(snapshot, "ability/Recommend").label == "Assign points, Recommended"
    and entry(snapshot, "ability/editSkillsButton").stop == "choices",
    "the buttons that act on the abilities and skills stand after them, named for what they act on: "
    .. tostring(entry(snapshot, "ability/Recommend").label))
check(Host.perform(snapshot.context, "ability/Recommend", "activate") and scoreText.props.Text == "10",
    "recommended scores invoke the game action")
check(Host.perform(snapshot.context, "ability/Reset", "activate") and scoreText.props.Text == "8", "reset invokes the game action")
local skill = node("ls.VMSkill", { Skill = "Athletics", Selected = false, Enabled = true })
local fixedSkill = node("ls.VMSkill", { Skill = "History", Selected = true, Enabled = false })
local skillName = node("Control", { Name = "text", DataContext = skill, ToolTip = "Climbing and jumping." }, {
    node("TextBlock", { Text = "Athletics" }) })
local fixedName = node("Control", { Name = "text", DataContext = fixedSkill, ToolTip = "Remember history." }, {
    node("TextBlock", { Text = "History" }) })
-- Live layout (2026-11-27): the checkBox Grid reads no DataContext; its images carry ls.VMSkill.
local checkbox = node("Grid", { Name = "checkBox" }, {
    node("Image", { Name = "checkHolder", DataContext = skill }), node("Image", { Name = "checkMark", DataContext = skill }) })
local hiddenCheckbox = node("Grid", { Name = "checkBox", DataContext = fixedSkill, Visibility = "Hidden" })
local skillCount = node("TextBlock", { Name = "ClassSkillsTitle", Text = "0/2" })
local skillConfirm = node("ls.LSToggleButton", {}, { node("TextBlock", { Text = "Confirm" }) })
skillsPopup.children = { node("TextBlock", { Name = "skillsTitle", Text = "Skills" }),
    node("ItemsControl", { Name = "skillInfo" }, { skillName, fixedName }),
    node("ItemsControl", { Name = "rollBonuses" }, { node("TextBlock", { DataContext = skill, Text = "+0" }),
        node("TextBlock", { DataContext = fixedSkill, Text = "+2" }) }),
    skillCount, node("ItemsControl", { Name = "selectableClassCheckboxes" }, { checkbox, hiddenCheckbox }), skillConfirm }
editSkills.click = function() skillsPopup.props.IsVisible = true end
skillConfirm.click = function() skillsPopup.props.IsVisible = false end
local routedClicks = 0
function Ext.Graph.ClickControl(control)
    routedClicks = routedClicks + 1
    assert(control == checkbox or control.mouseClick, "only authored interaction owners accept routed clicks")
    if control.mouseClick then control.mouseClick() else
        skill.props.Selected = not skill.props.Selected; skillCount.props.Text = skill.props.Selected and "1/2" or "0/2"
    end
    return true
end
check(Host.perform(snapshot.context, "ability/editSkillsButton", "activate"), "edit skills opens native toggle")
local skillSnapshot = assert(Host.snapshot())
check(skillSnapshot.modal and not entry(skillSnapshot, "ability/Strength") and skillSnapshot.back == "skills/confirm",
    "skills modal excludes parent controls and has its own close action")
check(not Host.perform(snapshot.context, "ability/Recommend", "activate"), "stale parent cannot change scores behind skills popup")
check(entry(skillSnapshot, "skills/Class/count").value == "0/2" and entry(skillSnapshot, "skills/info/History"),
    "skill limit and non-editable granted proficiency remain readable")
check(not entry(skillSnapshot, "skills/Class/History"), "hidden granted checkbox is not offered as editable")
check(Host.perform(skillSnapshot.context, "skills/Class/Athletics", "focus") and routedClicks == 0,
    "skill focus does not toggle")
check(Host.perform(skillSnapshot.context, "skills/Class/Athletics", "activate") and routedClicks == 1,
    "skill activation dispatches actual grid mouse handlers")
check(entry(Host.snapshot(), "skills/Class/count").value == "1/2" and entry(Host.snapshot(), "skills/Class/Athletics").selected,
    "selected skill and selection count refresh")
skill.props.Enabled = false
check(not Host.perform(skillSnapshot.context, "skills/Class/Athletics", "activate") and routedClicks == 1,
    "disabled model blocks mouse dispatch even when grid IsEnabled stays true")
check(Host.tooltip(skillSnapshot.context, "skills/Class/Athletics").lines[1].text == "Climbing and jumping.",
    "skill checkbox shares the correct skill-name tooltip")
check(Host.perform(skillSnapshot.context, skillSnapshot.back, "activate") and not skillsPopup.props.IsVisible,
    "skills Escape uses the actual Confirm toggle")

-- Class-specific spell, passive and equipment selections.
local selectableSpell = node("ls.VMSpellReference", { Spell = spell, Selected = false })
local selectSpell = button("SelectAvailableSpell", nil, function() selectableSpell.props.Selected = true end,
    { DataContext = selectableSpell, ToolTip = "Deal fire damage." })
local passiveModel = node("ls.VMCharacterCreationPassive", { Name = "Defense", Value = 0, Enabled = true })
local passiveOwner = node("ContentControl", { DataContext = passiveModel }, {
    node("TextBlock", { Name = "text", Text = "Defense", ToolTip = "Armor bonus." }) })
passiveOwner.mouseClick = function() passiveModel.props.Value = 1 end
local equipmentModel = node("ls.VMCharacterCreationEquipment", { Name = "Instrument", Value = 0, Enabled = true })
local equipmentOwner = node("ContentControl", { DataContext = equipmentModel }, {
    node("TextBlock", { Name = "text", Text = "Instrument", ToolTip = "Choose an instrument." }) })
equipmentOwner.mouseClick = function() equipmentModel.props.Value = 1 end
-- The chosen list keeps one empty slot per pick still to make (a reference with no spell).
local emptySlots = { button("DeselectAddedSpell", nil, nil, { DataContext = node("ls.VMSpellReference", {}) }),
    button("DeselectAddedSpell", nil, nil, { DataContext = node("ls.VMSpellReference", {}) }) }
subPanel.props.DataContext = node("ls.VMSpellSelector", { Id = "spells" })
-- The selector's caption is drawn again over each list, once with the game's tooltip, and
-- each list has its own header (live 2026-12-13: "Spells" four times, then "Selected").
subPanel.children = { node("TextBlock", { Text = "Spells" }), node("TextBlock", { Text = "Spells" }),
    node("TextBlock", { Text = "Spells", ToolTip = "Spells you know." }), node("TextBlock", { Text = "Selected" }),
    emptySlots[1], emptySlots[2], node("TextBlock", { Text = "Available" }), selectSpell, passiveOwner, equipmentOwner }
gameplay.children = { abilityTab, subPanel }
snapshot = assert(Host.snapshot())
local captions = {}
for _, e in ipairs(snapshot.entries) do
    if e.stop == "description" and (e.label == "Spells" or e.label == "Selected" or e.label == "Available") then
        captions[#captions + 1] = e.label
    end
end
check(#captions == 1 and captions[1] == "Spells",
    "the selector's caption is said once, and the lists' headers are left to the zones they name")
local spellsCaption
for _, e in ipairs(snapshot.entries) do if e.stop == "description" and e.label == "Spells" then spellsCaption = e end end
local captionTip = Host.tooltip(snapshot.context, spellsCaption.key)
check(captionTip and captionTip.lines and captionTip.lines[1] and captionTip.lines[1].text == "Spells you know.",
    "the dropped copy's tooltip opens on the caption kept")
local empties = {}
for _, e in ipairs(snapshot.entries) do
    if e.key:find("selection/DeselectAddedSpell/", 1, true) == 1 then empties[#empties + 1] = e end
end
check(#empties == 2 and empties[1].label == "empty" and empties[2].label == "empty"
    and not empties[1].selected and empties[1].key ~= empties[2].key,
    "empty chosen-spell slots are read as empty, not chosen, and keep the page readable")
local offered = entry(snapshot, "selection/SelectAvailableSpell/Fire Bolt")
check(empties[1].region == "spells/chosen" and empties[2].position.index == 2 and empties[2].position.count == 2
    and offered.region == "spells/available" and offered.position.index == 1 and offered.position.count == 1
    and snapshot.regionTitles["spells/chosen"] == "Selected" and snapshot.regionTitles["spells/available"] == "Available",
    "chosen and offered spells are two named lists, each counting its own places")
check(empties[1].key == "selection/DeselectAddedSpell/empty/1" and empties[2].key == "selection/DeselectAddedSpell/empty/2",
    "an empty slot is keyed by its place among the empty ones, not by the page's running number")
local unloaded = button("SelectAvailableSpell", nil, nil, { DataContext = node("ls.VMSpellReference", {}) })
subPanel.children = { emptySlots[1], emptySlots[2], unloaded, selectSpell, passiveOwner, equipmentOwner }
check(Host.snapshot() == nil, "an offered spell the game has not loaded yet waits a scan instead of being said empty")
subPanel.children = { emptySlots[1], emptySlots[2], selectSpell, passiveOwner, equipmentOwner }
snapshot = assert(Host.snapshot())
check(Host.perform(snapshot.context, "selection/SelectAvailableSpell/Fire Bolt", "activate")
    and selectableSpell.props.Selected, "spell selection invokes native button")
check(Host.perform(snapshot.context, "selection/ls.VMCharacterCreationPassive/Defense", "activate")
    and passiveModel.props.Value == 1, "passive invokes its authored ContentControl mouse handler")
check(Host.perform(snapshot.context, "selection/ls.VMCharacterCreationEquipment/Instrument", "activate")
    and equipmentModel.props.Value == 1, "equipment invokes its authored ContentControl mouse handler")
passiveModel.props.Enabled = false
check(not Host.perform(snapshot.context, "selection/ls.VMCharacterCreationPassive/Defense", "activate"),
    "locked passive cannot dispatch")
subPanel.props.DataContext = node("ls.VMSpellSelector", { Id = "other-spells" })
check(not Host.perform(snapshot.context, "selection/SelectAvailableSpell/Fire Bolt", "activate"),
    "replaced selector model rejects old actions even if labels and tab remain unchanged")

-- Appearance and Naming can be UI-local transitions while the model says Origin.
ccModel.props.CharacterCreationStep = "Origin"
guardianPanel.children = { generalBase }
cc.children = { node("Control", { Name = "appearancePage" }, { guardianTabs, guardianPanel }),
    button("backToGameplayPage", "Back"), button("toNamingPage", "Proceed") }
snapshot = assert(Host.snapshot())
check(snapshot.key:find("Appearance/", 1, true) == 1 and snapshot.back == "button/backToGameplayPage",
    "player appearance reuses real editor independently of the model's Origin stage")
local nameField = node("ls.LSTextBox", { Name = "characterName", Text = "Tav" })
ccModel.props.Validity = node("ls.VMValidity", { Name = true })
local namingContent = node("StackPanel", { Name = "NamingContent" }, { nameField })
local continueName = button("namingToCompanion", "Proceed", function() ccModel.props.CharacterCreationStep = "Companion" end)
cc.children = { node("Control", { Name = "namingPage" }, { namingContent }),
    button("namingToGameplay", "Back"), continueName }
snapshot = assert(Host.snapshot())
check(snapshot.key == "CharacterCreation/Naming" and entry(snapshot, "name").nativeEdit, "visible naming page wins over Origin model state")
nav = Navigator.new(Host, K); nav.start(); step()
check(nav.status().focus == "name" and focused == nameField, "name field receives native text focus")
check(owns("TAB") and owns("ESCAPE") and not owns("LEFT") and not owns("SPACE") and not owns("RETURN")
    and not owns("HOME"), "editing preserves cursor, text, whitespace and native Enter keys")
nameField.props.Text = "New name"; step()
check(entry(Host.snapshot(), "name").value == "New name", "native edited name is read back")
step("TAB")
check(nav.status().focus == "button/namingToCompanion" and owns("RETURN") and owns("LEFT"),
    "one Tab leaves editing and lands on the button that goes on: " .. tostring(nav.status().focus))
ccModel.props.Validity.props.Name = false; continueName.props.IsEnabled = false
check(entry(Host.snapshot(), "name").reason == "Invalid name"
    and not Host.perform(snapshot.context, "button/namingToCompanion", "activate"), "invalid name is announced and native continuation stays disabled")
nav.stop()
ccModel.props.CharacterCreationStep = "Finish"
cc.children = { node("Control", { Name = "readyInfoPage" }, { node("TextBlock", { Name = "waitingMessage", Text = "Waiting for other players" }) }),
    button("CancelReady", "Back", function() ccModel.props.CharacterCreationStep = "Origin" end) }
snapshot = assert(Host.snapshot())
check(snapshot.key == "CharacterCreation/Finish" and snapshot.back == "button/CancelReady"
    and entryLabel(snapshot, "Waiting for other players"), "ready stage exposes real waiting text and CancelReady")
check(Host.perform(snapshot.context, snapshot.back, "activate") and ccModel.props.CharacterCreationStep == "Origin",
    "ready cancellation invokes the native action")
end
checkRemainingCreation()
local function checkEscapeMenu()
    localized.h5bacb1e0geecag4473g9aa1g3f3ed207377e = "Invite player"
    local resumed = 0
    local resume = button("ResumeButton", "Resume", function() resumed = resumed + 1; canvas.children = {} end,
        { CommandParameter = "CloseGameMenu" })
    local save = button("SaveGameButton", "Save game", nil,
        { IsEnabled = false, ToolTip = "Cannot save during character creation." })
    local load = button("LoadGameButton", "Load game", nil, { ToolTip = "Cannot load now." })
    local optionPage = node("ls.UIWidget", { Name = "GameOptions" }, { button("Close", "Close", nil, { CommandParameter = "CloseWidget" }) })
    local optionsButton = button("OptionsButton", "Options")
    local pause = node("ls.UIWidget", { Name = "GameMenu" }, { resume, save, load, optionsButton,
        button("MainMenuButton", "Main menu", function() canvas.children = { message } end),
        button("QuitButton", "Quit", function() canvas.children = { message } end),
        button("inviteButton", nil), button("inviteButton", nil), button("inviteButton", nil),
        node("TextBlock", { Name = "VersionString", Text = "1.2.3" }) })
    optionsButton.click = function() canvas.children = { optionPage, pause } end
    canvas.children = { cc, pause }
    local s = assert(Host.snapshot())
    check(s.key == "GameMenu/GameMenu" and s.title == "Game menu" and s.initialKey == "button/ResumeButton",
        "Escape menu takes priority over character creation and begins on Resume")
    check(s.back == "button/ResumeButton", "Escape returns through native CloseGameMenu")
    check(not entry(s, "button/SaveGameButton").enabled and not Host.perform(s.context, "button/SaveGameButton", "activate"),
        "unavailable Save remains readable but cannot execute")
    check(Host.tooltip(s.context, "button/SaveGameButton").lines[1].text == "Cannot save during character creation.",
        "disabled Save exposes its real explanation on Space")
    check(not Host.tooltip(s.context, "button/LoadGameButton"), "enabled Load does not expose its disabled-only tooltip")
    check(entry(s, "button/inviteButton/1") and entry(s, "button/inviteButton/2") and entry(s, "button/inviteButton/3"),
        "repeated invite controls retain separate identities")
    check(entry(s, "button/inviteButton/1").stop == "multiplayer" and entry(s, "text/VersionString").stop == "information",
        "multiplayer slots and version information have separate Tab zones")
    local callsBefore = clicks
    check(Host.perform(s.context, "button/QuitButton", "focus") and clicks == callsBefore,
        "browsing Quit cannot execute its action")
    check(Host.perform(s.context, "button/OptionsButton", "activate"), "Options opens with native action")
    check(Host.snapshot().key == "GameOptions/GameOptions" and not Host.perform(s.context, s.back, "activate"),
        "settings own navigation above a still-visible Escape menu")
    canvas.children = { pause, message }
    check(Host.snapshot().key:find("MessageBox", 1, true) and not Host.perform(s.context, "button/QuitButton", "activate"),
        "confirmation dialog blocks stale Escape-menu actions")
    canvas.children = { pause }
    check(Host.perform(s.context, s.back, "activate") and resumed == 1 and Host.snapshot() == nil,
        "Resume dispatches once and releases the closed menu")
end
checkEscapeMenu()

-- Keyboard level-up (CharacterLevelUp.xaml + CCLib_k.xaml, Game.pak 2026-11-28): the same
-- tab, sub-panel and list shapes as character creation, read by the same adapter.
local function checkLevelUp()
    local loca = Ext.Loca.GetTranslatedString
    local handles = { h6fefa28bg2149g4cacga071gd95b236b2d0b = "Close", hcbc3c9a8g9e80g4139g952bga971015c1f41 = "Add class",
        h7f2fb117g1f87g4849ga4b8gd864068066b8 = "Health increased", h7ba895aaga020g4cf0g9ec0g6a98f5eaaa3c = "Actions" }
    Ext.Loca.GetTranslatedString = function(s) return handles[s] or loca(s) end
    local tough = node("ls.VMSelectableFeat", { Id = "tough", Name = "Tough" })
    local alert = node("ls.VMSelectableFeat", { Id = "alert", Name = "Alert" })
    local lvModel = node("ls.DCCharacterLevelUp", { IsLevelUpComplete = false, SelectableFeats = { tough, alert } })
    local levelupTab = ccTab("levelupTab", "New level", true)
    levelupTab.children[2].props.Text = "Fighter"
    local featTab = ccTab("featTab", "Feat", false)
    local tabs = node("ListBox", { Name = "gameplayTabs" }, { levelupTab, featTab })
    -- The HP strip (CharacterLevelUp.xaml): its caption, the old and the new maximum; then the
    -- actions the level gives under their caption.
    local hpStrip = node("StackPanel", { ToolTip = "HP explanation" }, { node("TextBlock", { Text = "Health increased" }),
        node("StackPanel", {}, { node("TextBlock", { Text = "28" }), node("TextBlock", { Text = "37" }) }) })
    local actions = node("StackPanel", { Name = "Actions" }, { node("TextBlock", { Text = "Actions" }),
        node("TextBlock", { Text = "Reckless Attack", ToolTip = "Reckless Attack explanation" }) })
    local features = node("ls.LSToggleButton", { Name = "ToggleFeaturesButton", ToolTip = "Character features" },
        { node("TextBlock", { Text = "Character features" }) })
    local summary = node("StackPanel", { Name = "basePanel" }, { node("TextBlock", { Text = "Hit points +7" }), hpStrip, actions, features })
    local editSkills = node("ls.LSToggleButton", { Name = "editSkillsButton" }, { node("TextBlock", { Text = "Choose expertise" }) })
    local panel = node("Control", { Name = "gameplayPanel" }, { summary, editSkills })
    local accepted = false
    local finish = button("finishLevelUpButton", "Accept", function() accepted = true end, { IsEnabled = false })
    local close = node("ls.LSButton", { Name = "CloseLevelUpButton", CommandParameter = "CloseWidget" })
    local prevClass = node("ls.LSButton", { Name = "leftBtn" })
    local missing = node("Control", { Name = "MissingRequirementsError" }, { node("TextBlock", { Text = "Not every choice is made" }) })
    local intro = node("StackPanel", { Name = "LevelUpIntroPanel" }, { node("TextBlock", { Text = "Level!" }) })
    local grid = node("Grid", { Name = "levelUp" }, { tabs, panel, node("ContentControl", { Name = "gameplaySubPanel" }),
        missing, finish, close, prevClass })
    local widget = node("ls.UIWidget", { Name = "CharacterLevelUp", ContextName = "CharacterLevelUp", DataContext = lvModel },
        { grid, intro })
    canvas.children = { widget }
    local s = assert(Host.snapshot())
    check(s.key:find("CharacterLevelUp/", 1, true) == 1 and s.title == "Level up", "keyboard level-up is its own graph screen")
    check(entry(s, "tab/levelupTab").label == "New level" and entry(s, "tab/levelupTab").value == "Fighter",
        "level-up tab reads its rendered label and the class it raises")
    local texts = {}
    for _, e in ipairs(s.entries) do texts[#texts + 1] = e.label end
    local all = table.concat(texts, "|")
    check(all:find("Hit points +7", 1, true) and all:find("Not every choice is made", 1, true),
        "the gains and the game's missing-requirements text are readable")
    check(not all:find("Level!", 1, true), "the intro banner is not a stop")
    local hp, heading
    for _, e in ipairs(s.entries) do
        if e.label == "Health increased" then hp = e end
        if e.label == "Actions" then heading = e end
        if e.label == "Character features" then features = e end
    end
    check(hp and hp.value == "from 28 to 37", "the new hit points are said from the old to the new: " .. tostring(hp and hp.value))
    check(heading and heading.role == "String", "a section caption is a heading, not a row to press")
    check(features and features.role == "String", "the features list's toggle heads the list: " .. tostring(features and features.role))
    check(not entry(s, "pending-section"), "a read-only summary is not reported as unsupported")
    check(entry(s, "button/CloseLevelUpButton").label == "Close" and s.back == "button/CloseLevelUpButton",
        "the icon-only close button uses the game's Close and is Escape")
    check(entry(s, "button/AddClassButton") == nil and entry(s, "button/leftBtn").label == "Previous class",
        "the class carousel arrow has a spoken name")
    check(entry(s, "ability/editSkillsButton") and entry(s, "ability/editSkillsButton").label == "Choose expertise",
        "the expertise editor opens from the level-up summary")
    check(not entry(s, "button/finishLevelUpButton").enabled and not Host.perform(s.context, "button/finishLevelUpButton", "activate"),
        "Accept cannot run while choices are missing")
    check(not entry(s, "levelup/complete"), "completion is not claimed early")
    lvModel.props.IsLevelUpComplete = true; finish.props.IsEnabled = true
    grid.children = { tabs, panel, node("ContentControl", { Name = "gameplaySubPanel" }), finish, close, prevClass }
    s = assert(Host.snapshot())
    check(entry(s, "levelup/complete") and entry(s, "levelup/complete").stop == "actions", "completion is said beside Accept")
    check(Host.perform(s.context, "button/finishLevelUpButton", "activate") and accepted, "Accept runs the game's own button")
    -- Feat page: CCLib_k featsPanel, an already taken feat is disabled by the item style.
    local toughItem = ccChoice(tough, false)
    local alertItem = ccChoice(alert, false); alertItem.props.IsEnabled = false
    local featPanel = node("StackPanel", { Name = "featListPanel" }, { node("TextBlock", { Text = "Select a feat" }),
        node("ListBox", { Name = "featsList" }, { toughItem, alertItem }) })
    levelupTab.props.IsSelected, featTab.props.IsSelected = false, true
    panel.children = { featPanel }
    s = assert(Host.snapshot())
    check(entry(s, "choice/featsList/tough") and entry(s, "choice/featsList/tough").enabled, "feats are choices")
    check(not entry(s, "choice/featsList/alert").enabled, "a taken feat stays readable but cannot be chosen")
    check(Host.perform(s.context, "choice/featsList/tough", "activate") and toughItem.props.IsSelected, "a feat is chosen by Enter")
    -- The chosen feat's own page beside the list (featsPanel): every ability row has a leftBtn and
    -- a rightBtn, the names of the class arrows, and six of the same name stopped the whole screen
    -- (heard 2026-12-26: Ability Improvement chosen, then nothing).
    local function label(name, words) return node("TextBlock", { Name = name, Text = words }) end
    local used, scores, pluses = 0, { Strength = 8, Charisma = 17 }, {}
    local counter = label("AbilitySelectionValue", "0/2")
    local function abilityRow(name)
        local dc = node("ls.VMAbility", { Ability = name })
        local score = label("value", tostring(scores[name]))
        local minus = button("leftBtn", nil, nil, { DataContext = dc, IsEnabled = false })
        local plus = button("rightBtn", nil, nil, { DataContext = dc })
        pluses[#pluses + 1] = plus
        local gained = 0
        local function spend(by)
            used, gained, scores[name] = used + by, gained + by, scores[name] + by
            score.props.Text, counter.props.Text = tostring(scores[name]), used .. "/2"
            minus.props.IsEnabled = gained > 0 -- the page's triggers: minus by the row, every plus by the total
            for _, other in ipairs(pluses) do other.props.IsEnabled = used < 2 end
        end
        minus.click, plus.click = function() spend(-1) end, function() spend(1) end
        return node("Grid", {}, { node("Control", { ToolTip = name .. " explanation" }, { label("ShortText", name) }),
            node("Grid", {}, { minus, node("Grid", {}, { score }), plus }) })
    end
    local points = node("StackPanel", { Name = "abilitySelection" }, { label("AbilitySelectionTitle", "Points assigned:"), counter,
        node("ItemsControl", {}, { abilityRow("Strength"), abilityRow("Charisma") }) })
    local stealthModel = node("ls.VMCharacterCreationSkill", { Skill = "Stealth", Enabled = true, Selected = false })
    local stealthRow = node("Grid", { DataContext = stealthModel }, {
        node("Control", { Name = "skillName", DataContext = stealthModel }, { label("ShortText", "Stealth") }), label("skillRollBonus", "+1") })
    stealthRow.mouseClick = function() stealthModel.props.Selected = true end
    local skills = node("StackPanel", { Name = "skillSelection", IsVisible = false }, { label("SkillSelectionTitle", "Select feat skills"),
        label("SkillSelectionValue", "0/3"), node("ItemsControl", {}, { stealthRow }) })
    local toggles, selectors = {}, {}
    for i, name in ipairs({ "Cantrips (0/2)", "Spells (0/1)" }) do
        local toggle = node("ls.LSToggleButton", { Name = "editSpellSelectorBtn", IsChecked = false }, { label(nil, "Change Spell") })
        toggle.click = function() toggle.props.IsChecked = not toggle.props.IsChecked end
        toggles[i], selectors[i] = toggle, node("ls.LSNineSliceImage", { Name = "spellSelector" }, { label(nil, name), toggle })
    end
    local spellChoices = node("ItemsControl", { Name = "Spells", IsVisible = false }, selectors)
    featPanel.children[1].props.Name = "featsTitle"; featPanel.children[1].props.Text = "Select a Feat (1/1)"
    panel.children = { node("Grid", {}, { featPanel, node("StackPanel", {}, { points, skills, spellChoices }) }) }
    s = assert(Host.snapshot())
    check(s.stopTitles.choices == "Select a Feat (1/1)", "the feats are headed by the game's own count of how many to choose")
    check(s.stopTitles.feat == "Tough" and entry(s, "feat/ability/Strength").stop == "feat", "what the feat gives is a stop after the feats")
    check(entry(s, "feat/ability/Strength").value == "8, ability points available, 2", "a feat's ability says its score and the points left")
    check(entry(s, "button/leftBtn").label == "Previous class", "the class arrows keep their own row")
    check(not Host.perform(s.context, "feat/ability/Strength", "adjust", -1), "nothing to take back yet")
    check(Host.perform(s.context, "feat/ability/Strength", "adjust", 1) and Host.perform(s.context, "feat/ability/Charisma", "adjust", 1),
        "Right spends a feat's point on each of two abilities")
    s = assert(Host.snapshot())
    check(entry(s, "feat/ability/Charisma").value == "18, ability points available, 0", "the last point spent is said")
    check(not Host.perform(s.context, "feat/ability/Strength", "adjust", 1) and scores.Strength == 9, "no third point")
    points.props.IsVisible, skills.props.IsVisible = false, true
    s = assert(Host.snapshot())
    check(entry(s, "feat/skills/count").value == "0/3" and entry(s, "feat/skill/Stealth").value == "+1", "a feat's skills and their count")
    check(Host.perform(s.context, "feat/skill/Stealth", "activate") and entry(Host.snapshot(), "feat/skill/Stealth").selected,
        "Enter picks a feat's skill")
    skills.props.IsVisible, spellChoices.props.IsVisible = false, true
    s = assert(Host.snapshot())
    check(entry(s, "feat/spells/1").label == "Cantrips (0/2)" and entry(s, "feat/spells/2").value == "Change Spell",
        "each of a feat's spell choices has its caption and count")
    check(s.back == "button/CloseLevelUpButton" and Host.perform(s.context, "feat/spells/2", "activate")
        and Host.snapshot().back == "feat/spells/2", "Escape closes an open spell choice before the level-up")
    -- CharacterLevelUp.xaml: both lists use unnamed spell buttons and a Confirm toggle.
    handles.hd19b7627gc9c3g4ff4ga827g5d68b0ce1409 = "Out"
    handles.h19bc3d6bg4c93g413fga949g4db364084cf4 = "In"
    featTab.props.IsSelected = false
    tabs.children = { ccTab("spellReplaceTab", "Replace Spell", true) }
    local details = node("ls.Progression", {})
    lvModel.props.ClassProgressionDetails = details
    panel.children = {}
    local applied = {}
    for _, side in ipairs({ "Out", "In" }) do
        local id = "edit" .. side .. "SpellButton"
        local ref = node("ls.VMSpellReference", {})
        details.props[side .. "SpellReplacement"] = ref
        local name = side == "Out" and "Cloud of Daggers" or "Misty Step"
        local offer = node("ls.VMSpellReference", { Spell = node("ls.VMSpell", { Name = name }) })
        local pick = button(nil, nil, function() ref.props.Spell = offer.props.Spell end,
            { DataContext = offer, ToolTip = "Spell details" })
        local unavailable = button(nil, nil, nil, { DataContext = node("ls.VMSpellReference", {
            Spell = spell, NotAvailable = true }) })
        local confirm = node("ls.LSToggleButton", {}, { label(nil, "Confirm") })
        local popup = node("Grid", { Name = side:lower() .. "SpellOverPanel", IsVisible = false }, {
            button(nil, nil, nil, { DataContext = ref }), node("ItemsControl", {}, { unavailable, pick }), confirm })
        local change = node("ls.LSToggleButton", { Name = id }, { label(nil, "Change") })
        change.click = function() popup.props.IsVisible = not popup.props.IsVisible end
        confirm.click = function()
            applied[#applied + 1] = ref.props.Spell.props.Name
            popup.props.IsVisible = false
        end
        table.insert(panel.children, change)
        table.insert(panel.children, popup)
        s = assert(Host.snapshot())
        local key = "button/" .. id
        check(entry(s, key).label == side .. ", Change" and Host.perform(s.context, key, "activate"),
            "the two Change buttons identify the spell to remove or add")
        s = assert(Host.snapshot())
        local choice = "selection/ReplacementSpell/" .. name
        local slot = entry(s, "selection/ReplacementSlot/empty/1")
        check(s.modal and s.back == key and not entry(s, "button/finishLevelUpButton")
            and not Host.perform(s.context, "button/finishLevelUpButton", "activate"),
            "only the open replacement list takes input")
        check(slot.region == "spells/chosen" and not slot.selected and entry(s, choice).region == "spells/available"
            and entry(s, choice).position.index == 2 and entry(s, choice).position.count == 2,
            "the empty slot is separate from the numbered spell choices")
        check(not Host.perform(s.context, "selection/ReplacementSpell/Fire Bolt", "activate"),
            "an unavailable spell cannot be selected")
        check(Host.tooltip(s.context, choice).lines[1].text == "Spell details", "the spell has its own tooltip")
        check(Host.perform(s.context, choice, "activate") and ref.props.Spell == offer.props.Spell,
            "Enter selects the offered spell through the native button")
        s = assert(Host.snapshot())
        check(entry(s, "selection/ReplacementSlot/" .. name).selected
            and Host.perform(s.context, "button/ConfirmReplacement", "activate"), "Confirm applies the selected spell")
        s = assert(Host.snapshot())
        check(entry(s, key).value == name and Host.perform(s.context, key, "activate"),
            "the replacement page reports the new selection")
        s = assert(Host.snapshot())
        check(Host.perform(s.context, s.back, "activate") and not popup.props.IsVisible,
            "Escape closes only the open spell list")
    end
    check(table.concat(applied, ", ") == "Cloud of Daggers, Misty Step", "each Confirm applies its own spell once")
    Ext.Loca.GetTranslatedString = loca
    canvas.children = { cc }
end
checkLevelUp()

local function checkRespec()
    local function text(value, name)
        return node("TextBlock", { Name = name, Text = value })
    end
    local oldTranslate = Ext.Loca.GetTranslatedString
    local handles = {
        h50b79597gbe64g4accgb4dfg531edf56b0f2 = "Cancel",
        h7a174735g0099g4ca9ga1f7ga53ad66b1aa4 = "Confirm",
        h0bb0adf7g2b3ag4094gba80gf78d6a5337df = "Clear",
        h44d84d6fg14d8g4606gb563gf458f155defa = "Use Recommended",
    }
    Ext.Loca.GetTranslatedString = function(handle) return handles[handle] or oldTranslate(handle) end
    local exited, confirmed = false, false
    local exit = button(nil, nil, function() exited = true; canvas.children = {} end, { ToolTip = "Cancel" })
    local confirm = button("proceedButton", "CONFIRM", function() confirmed = true end, { IsEnabled = false })
    local points = text("1", "AssignAbilityPointsValue")
    local score = text("10", "value")
    local minus = button(nil, nil, function() score.props.Text = "10"; points.props.Text = "1" end)
    local plus = button(nil, nil, function() score.props.Text = "11"; points.props.Text = "0" end)
    local clear = button(nil, "Clear", function() score.props.Text = "8" end)
    local recommend = button(nil, "Use Recommended", function() score.props.Text = "12" end)
    local editSkills = node("ls.LSToggleButton", { Name = "editSkillsButton" }, { text("Change") })
    local skillsClose = node("ls.LSToggleButton", {}, { text("Confirm") })
    local skills = node("Grid", { Name = "skillsOverPanel", IsVisible = false },
        { text("Skills", "skillsTitle"), skillsClose })
    editSkills.click = function() skills.props.IsVisible = true end
    skillsClose.click = function() skills.props.IsVisible = false end
    local ability = node("ls.VMAbility", { Ability = "Strength" })
    local row = node("Grid", { Name = "AbilityRoot", DataContext = ability }, {
        node("Control", { Name = "AbilityName" }, { text("Strength") }),
        node("Grid", {}, { minus, node("Grid", {}, { score }), plus }),
    })
    local bonus = node("ls.VMAbility", { Ability = "Strength", Improvement = 0 })
    local bonusPanel = node("StackPanel", { Name = "abilityBonusSelector" }, {
        node("StackPanel", { Name = "BonusColumn" }, {
            text("+2", "AbilityBonusTitle"),
            button("button", nil, function() bonus.props.Improvement = 2 end, { DataContext = bonus }),
        }),
    })
    local tab = node("ListBoxItem", { Name = "abilityTab", IsSelected = true }, { text("Abilities", "label") })
    local classTab = node("ListBoxItem", { Name = "classTab", IsSelected = false }, { text("Class", "label") })
    local selector = node("ContentControl", { Name = "gameplaySubPanel" })
    local content = node("Control", { Name = "gamePlayPage" }, {
        classTab, tab, selector, confirm, node("Grid", { Name = "summary" }, { text("Forest Gnome") }),
        node("Control", { Name = "gameplayPanel" }, {
            row, bonusPanel, text("Ability Points", "AssignAbilityPointsTitle"), points, clear, recommend, editSkills, skills,
        }),
    })
    local detailsClose = button("OpenClassDetailsButton", "Close details")
    local details = node("ContentPresenter", { Name = "DetailsSection", IsVisible = false }, { detailsClose })
    detailsClose.click = function() details.props.IsVisible = false end
    content.children[#content.children + 1] = details
    local outer = node("Grid", {}, { content, exit })
    local respec = node("ls.UIWidget", {
        Name = "CharacterRespec", ContextName = "CharacterCreation", DataContext = ccModel,
    }, { outer })
    canvas.children = { respec }
    local s = assert(Host.snapshot())
    check(s.key == "CharacterRespec/abilityTab/" and s.back == "button/ExitRespec",
        "keyboard respec has its own screen and Escape target despite sharing the context")
    check(entry(s, "text/summary/1").stop == "sheet", "the respec summary has its own keyboard stop")
    check(not entry(s, "button/proceedButton").enabled
        and not Host.perform(s.context, "button/proceedButton", "activate") and not confirmed,
        "Confirm respects the game's completion check")
    check(Host.perform(s.context, "ability/Strength", "adjust", 1) and score.props.Text == "11"
        and entry(Host.snapshot(), "ability/Strength").value == "11, ability points available, 0", "respec right arrow uses the unnamed plus button")
    check(Host.perform(s.context, "ability/Strength", "adjust", -1) and score.props.Text == "10",
        "respec left arrow uses the unnamed minus button")
    check(Host.perform(s.context, "bonus/1/+2", "adjust", 1)
        and entry(Host.snapshot(), "bonus/1/+2").value == "Strength", "respec ability bonus uses the native button")
    check(Host.perform(s.context, "ability/Reset", "activate") and score.props.Text == "8",
        "respec clear activates the game's unnamed button")
    check(Host.perform(s.context, "ability/Recommend", "activate") and score.props.Text == "12",
        "respec recommended scores activate the game's unnamed button")
    local respecNav = Navigator.new(Host, K); respecNav.start()
    local function step(key)
        if key then queue[#queue + 1] = { context = assert(published).context, key = key } end
        now = now + 100; respecNav.tick()
    end
    step()
    check(spoken[#spoken]:find("Respec", 1, true) == 1, "opening respec announces its screen title")
    local function expectTab(name)
        local line = spoken[#spoken]
        check(line:find(name, 1, true) and not line:find("Respec", 1, true),
            "a respec page announces its tab without repeating the screen title: " .. line)
    end
    tab.props.IsSelected, classTab.props.IsSelected = false, true
    step()
    expectTab("Class")
    tab.props.IsSelected, classTab.props.IsSelected = true, false
    step()
    expectTab("Abilities")
    selector.props.DataContext = node("ls.VMSpellSelector", {})
    step()
    check(not spoken[#spoken]:find("Respec", 1, true), "rebuilding the same respec tab does not repeat the title")
    s = assert(Host.snapshot())
    skills.children[2] = nil
    check(Host.perform(s.context, "ability/editSkillsButton", "activate"), "respec Change opens the shared skill editor")
    step()
    check(spoken[#spoken]:find("Skills", 1, true) == 1, "the skills panel announces its own title")
    step("ESCAPE")
    check(skills.props.IsVisible and not exited and spoken[#spoken] == "unavailable"
        and table.remove(errors) == "Action unavailable: skills/close-pending",
        "Escape stays in Skills and reports unavailable while its Close control is missing")
    skills.children[2] = skillsClose
    skills.children[3] = node("Grid", { Name = "selectableClassCheckboxes" }, { node("Grid", { Name = "checkBox" }) })
    step()
    step("ESCAPE")
    check(not skills.props.IsVisible and not exited, "Escape closes only Skills once Close is ready, even if a row is pending")
    details.props.IsVisible = true
    check(Host.snapshot().back == "button/OpenClassDetailsButton", "class details take priority over respec exit")
    step()
    now = now + 250
    step()
    expectTab("Abilities")
    step("ESCAPE")
    check(not details.props.IsVisible and not exited, "Escape closes class details before respec")
    confirm.props.IsEnabled = true
    check(Host.perform(s.context, "button/proceedButton", "activate") and confirmed, "respec Confirm activates its native button")
    confirmed = false
    step()
    step("ESCAPE")
    check(exited and not confirmed, "Escape activates the game's X and never applies respec")
    step()
    canvas.children = { respec }
    step()
    check(spoken[#spoken]:find("Respec", 1, true) == 1, "reopening the same respec announces its title again")
    respecNav.stop()
    row.children[2].children[3] = nil
    check(Host.snapshot().back == "button/ExitRespec", "a missing ability control leaves respec Escape available")
    row.children[2].children[3] = plus
    outer.children[3] = button(nil, nil, function() error("Ambiguous sibling must never run") end)
    check(not Host.snapshot().back, "ambiguous exit siblings are not wired to Escape")
    outer.children[3] = nil
    respec.props.Name = "CharacterCreation"
    s = assert(Host.snapshot())
    check(not s.shortTitleScope and not s.back and not entry(s, "button/proceedButton") and not entry(s, "ability/Strength"),
        "respec-specific controls never leak into the creation reader")
    canvas.children = { cc }
    Ext.Loca.GetTranslatedString = oldTranslate
end
checkRespec()
check(#errors == 0, table.concat(errors, "\n"))
print(string.format("%d new game graph checks passed", checks))
