local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
InventoryGraph = assert(loadfile(root .. "/lua/a11y-graph-inventory.lua"))()
LootGraph = assert(loadfile(root .. "/lua/a11y-graph-loot.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Nav = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
-- The window's objects behave as the game's do (tests/game-fixture.lua): counted only by #, unequal
-- to texts, and dead once the update that read them is over. The collections are the game's
-- Noesis::BaseCollection (docs/graph-kernel.md); the other names are from Container.xaml and
-- Pickpocket.xaml, as listed at the head of a11y-graph-loot.lua.
local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local node = game.view
local function items(list) return game.list("Noesis::BaseCollection", list) end
local now, published, queue, spoken, interrupts = 0, nil, {}, {}, {}
local canvas = node("Canvas")
Ext = { Graph = game.graph(function() return canvas end), Loca = { GetTranslatedString = function(handle)
    return handle == "ha342f3ebg0f8fg40d7g821agd05c5cc7673c" and "[Sehr selten]" or handle end } }
Pad = { HUD_WIDGETS = { HotBar = true } }
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
function Ext.Graph.FocusControl() return true end
function Ext.Graph.Activate() error("loot must not click controls") end
function Host.time() return now end
function Host.speak(line, interrupt)
    spoken[#spoken + 1] = line
    interrupts[#spoken] = interrupt
end
function Host.log() end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
function Host.release() published, queue = nil, {} end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function tick(nav) now = now + 100; game.update(nav.tick) end
local function key(nav, value)
    check(published ~= nil, "input context published")
    queue[#queue + 1] = { context = published.context, key = value }
    tick(nav)
end

-- The host is asked from inside an update, as the navigator asks it.
local function snap() return game.update(Host.snapshot) end
local function perform(...) return game.update(Host.perform, ...) end

local executed = {}
local function command(name, refuse)
    local cmd = node("ls.DelegateCommand")
    function cmd:CanExecute(parameter) return not refuse end
    function cmd:Execute(parameter) executed[#executed + 1] = { name = name, parameter = game.behind(parameter) } end
    return node("ls.VMCommand", { ActionCommand = cmd })
end
local function item(name, extra)
    local props = { Name = name, Count = 1 }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMItem", props)
end
local potion = item("Potion of Healing", { Count = 3, EntityUUID = "p-1", Gold = 50,
    Description = "Drink to heal.", Stats = node("Stats", { Weight = node("W", { Value = 0.5 }) }) })
local dagger = item("Dagger", { EntityUUID = "d-1", IsStolen = true })
local slots = { node("ls.VMInventorySlot", { Index = 0, Object = potion }),
    node("ls.VMInventorySlot", { Index = 1, Object = game.none }),
    node("ls.VMInventorySlot", { Index = 2, Object = dagger }) }
local body = node("ls.Character", { Name = "Dead Imp", LootInventory = node("Inv", { Slots = items(slots) }) })
local bag = node("ls.Item", { Name = "Pouch", LootInventory = node("Inv", { Slots = items({}) }) })
local opened = { body }
local model = node("gui::DCContainerInventory", {
    CurrentPlayer = node("Player", { ContainerInventoryList = items(opened) }),
    TakeItemCommand = command("take"), TakeAllAndCloseCommand = command("all") })
local widget = node("ls.UIWidget", { Name = "ContainerWidget", ContextName = "ContainerInventory", DataContext = model })
local hotbar = node("ls.UIWidget", { Name = "HotBar" }, { node("ls.LSButton", { Name = "slot" }) })
canvas.children = { hotbar, widget }

local snapshot = assert(snap())
check(snapshot.key == "Loot" and snapshot.title == "Dead Imp", "loot window recognized over the HUD, titled by its container")
check(entry(snapshot, "item/1/p-1").label == "Potion of Healing, quantity 3", "stack count spoken")
check(entry(snapshot, "item/1/d-1").label == "Dagger, stolen", "stolen item marked")
_G.WorldUI = { host = { stealing = function(id) return id == "p-1" end } }
local marked = assert(snap())
check(entry(marked, "item/1/p-1").label == "Potion of Healing, quantity 3, steal", "an item someone else owns says steal")
check(entry(marked, "item/1/d-1").label == "Dagger, stolen", "one nobody else owns does not")
-- The game's EntityUUID is a value of its own, not a Lua string: asked by its text.
local uuidValue = game.raw(setmetatable({}, { __tostring = function() return "p-1" end }))
potion.props.EntityUUID = uuidValue
local asValue = assert(snap())
local stealLine
for _, e in ipairs(asValue.entries) do if e.label and e.label:find("Potion", 1, true) then stealLine = e.label end end
check(stealLine == "Potion of Healing, quantity 3, steal", "an EntityUUID that is no string is asked by its text: " .. tostring(stealLine))
potion.props.EntityUUID = "p-1"
_G.WorldUI = nil
check(#snapshot.entries == 3, "empty slots are skipped")
check(snapshot.initialKey == "item/1/p-1", "focus starts on the first item")
check(entry(snapshot, "takeAll").stop == "actions", "Take all is its own group")
local page = game.update(Host.tooltip, snapshot.context, "item/1/p-1")
local lines = {}
for _, line in ipairs(page and page.lines or {}) do lines[#lines + 1] = line.text end
local described = table.concat(lines, " ")
check(described:find("Drink to heal.", 1, true) and described:find("50", 1, true) and described:find("0.5", 1, true),
    "Space reads description, value and weight")

-- What the cell's picture tells: wares and the frame's colour (DataTemplates.xaml, Template.GameObject).
check(entry(snapshot, "item/1/d-1").reason == nil, "a common thing that is no ware has no more to say")
local function reread() now = now + 1000; return assert(snap()) end -- past the host's one-second reread
dagger.props.IsWare, dagger.props.Rarity = true, game.enum("ItemDataRarity", "VeryRare", 3)
check(entry(reread(), "item/1/d-1").reason == "Wares, Sehr selten",
    "wares and a rarity are said, without the brackets the German word has: " .. tostring(entry(reread(), "item/1/d-1").reason))
dagger.props.IsWare, dagger.props.Rarity = false, game.enum("ItemDataRarity", "Common", 0)
check(entry(reread(), "item/1/d-1").reason == nil, "common is not")
-- The slot's drawn cell carries the item's card: ListBoxItem (DataContext the slot), CellRoot (the
-- item), ToolTip an LSTooltip (DataTemplates.xaml, BaseInvContainerItemStyle), in the list
-- ContainerListBox inside the container's own row of MainList (Container.xaml).
local function drawn(slot, card)
    local cellRoot = node("ls.LSEntityObject", { Name = "CellRoot", DataContext = slot.props.Object })
    cellRoot.props.ToolTip = node("ls.LSTooltip", { PlacementTarget = cellRoot, IsOpen = true },
        { node("DockPanel", {}, card) })
    return node("ListBoxItem", { DataContext = slot }, { cellRoot })
end
local function words(s) return node("TextBlock", { Text = s }) end
local function cardText(context, key)
    local read = game.update(Host.tooltip, context, key)
    local out = {}
    for _, line in ipairs(read and read.lines or {}) do out[#out + 1] = line.text end
    return table.concat(out, " ")
end
dagger.props.Description = "A plain blade."
widget.children = { node("ListBox", { Name = "MainList" }, { node("ListBoxItem", { DataContext = body }, {
    node("ListBox", { Name = "ContainerListBox" }, { drawn(slots[3], { words("Dagger"), words("1d4 Piercing") }) }) }) }) }
check(cardText(snapshot.context, "item/1/d-1"):find("1d4 Piercing", 1, true), "Space reads the item's own card, damage and all")
check(cardText(snapshot.context, "item/1/p-1"):find("Drink to heal.", 1, true),
    "an item whose cell is not drawn keeps its description")
widget.children, dagger.props.Description = {}, nil
-- Weights as the cards of 2026-12-26 and 12-03 have them: a key, a goblin's scimitar.
local weight = potion.props.Stats.props.Weight.props
for value, said in pairs({ [0.05] = "Weight: 0.05 kg", [1.35] = "Weight: 1.35 kg", [2] = "Weight: 2 kg", [10] = "Weight: 10 kg" }) do
    weight.Value = value
    check(cardText(snapshot.context, "item/1/p-1"):find(said, 1, true), "a weight keeps two decimals: " .. said)
end
weight.Value = 0.5

check(perform(snapshot.context, "item/1/d-1", "focus"), "focusing an item needs no control")
check(#executed == 0, "browsing takes nothing")
check(perform(snapshot.context, "item/1/d-1", "activate"), "Enter takes the item")
check(executed[1].name == "take" and executed[1].parameter == dagger, "TakeItemCommand receives the item view model")
check(perform(snapshot.context, "takeAll", "activate") and executed[2].name == "all"
    and executed[2].parameter == nil, "Take all runs TakeAllAndCloseCommand")
model.props.TakeItemCommand = command("take", true)
snapshot = assert(snap())
check(not perform(snapshot.context, "item/1/p-1", "activate") and #executed == 2, "a refused command is not executed")
model.props.TakeItemCommand = command("take")
snapshot = assert(snap())
local stale = snapshot.context
slots[1].props.Object = game.none
check(not perform(stale, "item/1/p-1", "activate"), "a stale view is rejected after an item leaves")

opened[2] = bag
snapshot = assert(snap())
check(snapshot.title == "Loot" and snapshot.stopTitles["container/2"] == "Pouch", "several containers get their own groups")
check(entry(snapshot, "empty/2").label == "Empty", "an empty container says so")

-- What the navigator needs to open each container at its start (a11y-graph-nav, scope and anew).
local both = snapshot.scope
opened[2] = nil
slots[1].props.Object = potion
snapshot = assert(snap())
local full = snapshot.scope
check(snapshot.anew == true and full ~= nil and full ~= both, "the window says whose things it shows")
slots[1].props.Object = game.none
check(assert(snap()).scope == full, "an item taken leaves it the same window")
opened[1] = bag
snapshot = assert(snap())
check(snapshot.initialKey == "empty/1" and snapshot.scope ~= full, "an empty container opens on Empty, not on Take all")
opened[1] = body
slots[1].props.Object = potion
local nav = Nav.new(Host, K)
nav.start(); tick(nav)
check(spoken[#spoken]:find("Dead Imp", 1, true) and spoken[#spoken]:find("Potion of Healing", 1, true),
    "opening announces container and first item")
local keys = {}
for _, k in ipairs(published.keys) do keys[k] = true end
check(not keys.ESCAPE, "Escape stays with the game, which closes the window")
key(nav, "DOWN")
check(spoken[#spoken]:find("Dagger", 1, true), "Down moves to the next item")
key(nav, "RETURN")
check(executed[#executed].parameter == dagger, "Enter on the focused item takes it")
slots[3].props.Object = game.none
tick(nav)
check(not spoken[#spoken]:find("Dagger", 1, true), "focus moves off a taken item")
-- One refresh rule for both devices (a11y-graph-host H.snapshot). With no key for a while, a scan
-- whose mark (the item in each slot) is unchanged keeps the last read; a change the mark does not
-- cover waits for the reread a second after the last whole read; an item leaving, or a key, reads
-- the window whole at once.
for _ = 1, 12 do tick(nav) end
now = now + 1000
local whole = assert(snap())
now = now + 100
check(snap() == whole, "an unchanged window keeps its last read")
potion.props.Count = 4
now = now + 100
check(snap() == whole, "a count changed in place waits for the reread")
now = now + 900
local reread = assert(snap())
check(reread ~= whole and entry(reread, "item/1/p-1").label == "Potion of Healing, quantity 4", "and is heard within a second")
key(nav, "UP")
check(snap() ~= reread, "a key reads the window whole")
for _ = 1, 5 do tick(nav) end
local settled = assert(snap())
now = now + 100
check(snap() == settled, "and once the key has settled the read is kept again")
slots[1].props.Object = game.none
now = now + 100
check(not entry(assert(snap()), "item/1/p-1"), "an item taken by the game changes the mark and is read at once")
slots[1].props.Object = potion; potion.props.Count = 3

opened[1] = nil
check(not snap(), "a closed loot list releases input")
-- The keyboard pickpocket page selects the game's slot before using its Steal button.
local ring = item("Ring", { EntityUUID = "r-1" })
local ringSlot = node("ls.VMInventorySlot", { Index = 0, Object = ring })
local gold = item("Gold", { EntityUUID = "g-1", Count = 100 })
local goldSlot = node("ls.VMInventorySlot", { Index = 7, Object = gold })
local roll = node("Roll", { DifficultyCheck = 0, Chance = -1 })
local pickModel = node("ls.DCPickpocket", { Roll = roll,
    Container = node("ls.Character", { Name = "Mattis", Inventory = node("Inv", { Slots = items({ ringSlot, goldSlot }) }) }) })
local steal = node("ls.LSButton", { Name = "StealBtn", IsEnabled = false }, { node("TextBlock", { Text = "Steal" }) })
local close = node("ls.LSButton", { Name = "CloseBtn" })
local pickList = node("ListBox", { Name = "inventoryListBox" })
local pickPage = node("ls.UIWidget", { Name = "Pickpocket", ContextName = "Pickpocket", DataContext = pickModel },
    { pickList, steal, close })
local picked
function Ext.Graph.SetControlValue(control, property, slot)
    assert(game.behind(control) == pickList and property == "SelectedItem")
    pickList.props.SelectedItem = game.behind(slot)
    return true
end
function Ext.Graph.ScrollItemIntoView() return true end
function Ext.Graph.Activate(control)
    control = game.behind(control)
    if control == close then canvas.children = { hotbar }; return true end
    assert(control == steal and steal.props.IsEnabled and steal.props.CommandParameter == pickList.props.SelectedItem)
    picked = steal.props.CommandParameter
    return true
end
canvas.children = { hotbar, pickPage }
tick(nav)
key(nav, "DOWN")
check(spoken[#spoken]:find("Gold, quantity 100", 1, true) and not pickList.props.SelectedItem and not picked,
    "browsing reads the item without selecting or stealing it")

pickList.children = { drawn(goldSlot, { words("Gold"), words("Worth its weight.") }) }
check(cardText(assert(snap()).context, "item/g-1"):find("Worth its weight.", 1, true), "Space reads the card in a pocket too")
pickList.children = {}

local beforeSelection = #spoken
key(nav, "RETURN")
check(pickList.props.SelectedItem == goldSlot and not picked
    and #spoken == beforeSelection + 1 and spoken[#spoken] == "Selected item: Gold, quantity 100",
    "Enter selects the item and says its name once before the difficulty is ready")

steal.props.CommandParameter, steal.props.IsEnabled = ringSlot, true
roll.props.DifficultyCheck, roll.props.Chance = 15, 0.3
snapshot = assert(snap())
check(not snapshot.passiveSpeech and not perform(snapshot.context, "button/StealBtn", "activate") and not picked,
    "with several items, Steal rejects a stale target and the preview stays silent")

ringSlot.props.Object = game.none
steal.props.CommandParameter = goldSlot
tick(nav)
check(#spoken == beforeSelection + 2 and spoken[#spoken] == "Difficulty: 15" and interrupts[#spoken] == false,
    "the queued difficulty follows the selection without repeating the item")
key(nav, "TAB")
check(spoken[#spoken]:find("Steal 100 Gold. Difficulty 15.", 1, true) and not picked,
    "focusing Steal reads the stack and difficulty without starting a roll")
key(nav, "RETURN")
check(picked == goldSlot, "Enter on Steal uses the selected slot")

Host.speak("Sleight of Hand Successful", false)
local speechCount = #spoken
roll.props.Finished = true
goldSlot.props.Object = game.none
tick(nav)
check(#spoken == speechCount and entry(assert(snap()), "empty"),
    "the empty list refresh does not interrupt the result")
key(nav, "ESCAPE")
check(canvas.children[2] == nil, "Escape closes the native Pickpocket screen")
print("graph-loot: " .. checks .. " checks passed")
