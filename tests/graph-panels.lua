-- Keyboard panels added 2026-11-28 from the game's XAML (Game.pak): the reaction prompt and
-- the panels after it. Fixtures follow the authored names; nothing here ran in the game.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
ReactionGraph = assert(loadfile(root .. "/lua/a11y-graph-reaction.lua"))()
PanelsGraph = assert(loadfile(root .. "/lua/a11y-graph-panels.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local checks, serial = 0, 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    serial = serial + 1
    local id = serial
    return setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
end
local function textBlock(s, name) return node("TextBlock", { Text = s, Name = name }) end
local clicks = {}
local function button(name, label, extra, kind)
    local props = extra or {}; props.Name = name
    return node(kind or "ls.LSButton", props, label and { textBlock(label) } or {})
end
local loca = {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(h) return loca[h] or h end } }
local canvas = node("Canvas")
Pad = { HUD_WIDGETS = { HotBar = true, Overlay = true } }
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name) return o.props[name] ~= nil, o.props[name] end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
function Ext.Graph.FocusControl() return true end
function Ext.Graph.Activate(control)
    assert(control.props.IsEnabled ~= false, "disabled control must not run")
    clicks[#clicks + 1] = control.props.Name
    if control.click then control.click() end
    return true
end
function Ext.Graph.SetControlValue(control, property, value)
    control.props[property] = value
    if control.onSet then control.onSet(property, value) end
    return true
end
function Host.time() return 0 end
function Host.speak() end
function Host.log() end
function Host.trace() end
function Host.translate(key, fallback) return fallback or key end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function labels(s)
    local out = {}
    for _, row in ipairs(s.entries) do out[#out + 1] = row.label end
    return table.concat(out, "|")
end

-- Reaction prompt (ReactionDecisionPopup.xaml) ------------------------------------------
loca.hb49a2b0ag17d5g4171g9060gffc9684f2189 = "Choose a reaction."
local shadowheart = node("ls.Character", { Name = "Shadowheart" })
local shieldDc = node("ls.VMInterruptDecision", { Id = "Shield", Name = "Shield", Enabled = true })
local rebukeDc = node("ls.VMInterruptDecision", { Id = "Rebuke", Name = "Hellish Rebuke", Enabled = false })
local shield = button("ReactButton", nil, { DataContext = shieldDc, IsChecked = false }, "ToggleButton")
shield.children = { textBlock("Shield", "Name"), textBlock("1st level slot") }
local rebuke = button("ReactButton", nil, { DataContext = rebukeDc, IsEnabled = false }, "ToggleButton")
rebuke.children = { textBlock("Hellish Rebuke", "Name"), textBlock("Spell not prepared.", "AvailableMsg") }
local person = node("StackPanel", { Name = "InterruptorRoot", DataContext = node("VM", { Character = shadowheart }) },
    { shield, rebuke })
local event = node("Grid", { Name = "InterruptEventRoot" }, {
    node("StackPanel", {}, { textBlock("Imp attacks Shadowheart: 14 to hit."), textBlock("Choose a reaction.", "ReactCTA") }),
    node("ScrollViewer", {}, { person }) })
local accept = button("AcceptReactButton", "Confirm")
local decline = button("DoNotReactButton", "Do not react")
local popup = node("Border", { Name = "InterruptPopup" }, { event, accept, decline })
local reaction = node("ls.UIWidget", { Name = "ReactionDecisionPopup", ContextName = "ReactionDecision" }, { popup })
local hotbar = node("ls.UIWidget", { Name = "HotBar", ContextName = "HotBar" })
popup.props.Visibility = "Collapsed"
canvas.children = { hotbar, reaction }
check(Host.snapshot() == nil, "a hidden reaction prompt claims nothing")
popup.props.Visibility = "Visible"
local s = assert(Host.snapshot())
check(s.key == "Reaction" and s.modal and s.title == "Imp attacks Shadowheart: 14 to hit. Choose a reaction.",
    "the prompt is a modal screen that says what happens, then the game's call to choose: " .. tostring(s.title))
do
    local stops = {}
    for _, row in ipairs(s.entries) do stops[row.stop] = true end
    check(stops.choices and not stops.event and not stops.actions, "the keyboard prompt is one stop, with no Tab between choosing and confirming")
end
check(labels(s):find("Imp attacks Shadowheart: 14 to hit.", 1, true) == 1, "the event's own sentence comes first")
local shieldKey, rebukeKey = "react/1/1/Shield", "react/1/1/Rebuke"
check(entry(s, shieldKey).label == "Shadowheart: Shield" and entry(s, shieldKey).value == "1st level slot",
    "a reaction names who reacts, with what, and its cost")
check(s.initialKey == shieldKey, "the cursor starts on the first usable reaction")
-- The slot level the option draws as a roman numeral, twice, is no name (2026-12-09).
shield.children = { textBlock("II"), textBlock("Shield", "Name"), textBlock("II") }
s = assert(Host.snapshot())
check(entry(s, shieldKey).label == "Shadowheart: Shield" and entry(s, shieldKey).value == "level 2 spell",
    "the slot level is said once, after the name: " .. tostring(entry(s, shieldKey).value))
shield.children = { textBlock("Shield", "Name"), textBlock("1st level slot") }
s = assert(Host.snapshot())
check(not entry(s, rebukeKey).enabled and entry(s, rebukeKey).value == "Spell not prepared.",
    "an unusable reaction says why")
shield.click = function() shield.props.IsChecked = true end
check(Host.perform(s.context, shieldKey, "activate") and shield.props.IsChecked, "Enter chooses through the game's toggle")
s = assert(Host.snapshot())
check(entry(s, shieldKey).selected, "the chosen reaction reads as chosen")
check(not Host.perform(s.context, rebukeKey, "activate"), "an unusable reaction is not pressed")
check(entry(s, "button/AcceptReactButton").label == "Confirm" and entry(s, "button/DoNotReactButton").label == "Do not react",
    "confirm and decline are the game's buttons")
check(Host.perform(s.context, "button/DoNotReactButton", "activate") and clicks[#clicks] == "DoNotReactButton",
    "declining presses the game's own button")
popup.props.Visibility = "Collapsed"
canvas.children = {}

-- Model commands as the SE Noesis binding exposes them (ActionCommand holder).
local executed = {}
local function command(name, refuse)
    local cmd = node("ls.DelegateCommand")
    function cmd:CanExecute() return not refuse end
    function cmd:Execute(parameter) executed[#executed + 1] = { name = name, parameter = parameter } end
    return node("ls.VMCommand", { ActionCommand = cmd })
end
local function last() return executed[#executed] or {} end

-- Trade (Trade.xaml) -------------------------------------------------------------------
local function item(name, extra)
    local props = { Name = name, Count = 1 }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMItem", props)
end
local function slots(items)
    local out = {}
    for i, it in ipairs(items) do out[i] = node("ls.VMInventorySlot", { Index = i - 1, Object = it }) end
    return node("ls.VMInventory", { Slots = out })
end
local sword = item("Longsword", { EntityUUID = "sw", Gold = 30 })
local potions = item("Potion of Healing", { EntityUUID = "po", Count = 2, Gold = 50 })
local bag = item("Pouch", { EntityUUID = "bag", Inventories = { node("Inv") } })
local tradeModel = node("ls.DCTrade", { Mode = "Trade", TradePartyGold = 120, TraderInventoryGold = 900,
    PriceModifierPercentage = 110, TraderInventory = slots({ sword }),
    PartyCharacterInventories = { node("ls.VMCharacter", { Name = "Tav", Inventory = slots({ potions, bag }) }) },
    CharacterOffer = slots({}), TraderOffer = slots({}),
    TradeItemCommand = command("TradeItemCommand"), MoveTradeItem = command("MoveTradeItem"),
    UseGameObject = command("UseGameObject") })
local toggle = button("TradeBarterToggleBtn", nil, {}, "ls.LSToggleButton")
toggle.children = { textBlock("Trade"), textBlock("Barter") }
local closeTrade = button("TradeCloseBtn", nil, {})
loca.h6fefa28bg2149g4cacga071gd95b236b2d0b = "Close"
local finishBarter = button("BarterBtn", "Barter", { Visibility = "Collapsed" })
local tradeWidget = node("ls.UIWidget", { Name = "Trade", ContextName = "Trade", DataContext = tradeModel },
    { toggle, closeTrade, finishBarter, button("WaresButton", "Sell wares") })
canvas.children = { hotbar, tradeWidget }
s = assert(Host.snapshot())
check(s.key == "Trade" and s.initialKey == "trader/sw", "trade opens on the trader's goods")
check(entry(s, "trader/sw").label == "Longsword, 30 gold", "a trader's item says its price")
check(s.title:find("Party gold: 120", 1, true) and s.title:find("Prices: 110%", 1, true)
    and not entry(s, "gold/party") and not entry(s, "prices") and not entry(s, "mode"),
    "gold and the price modifier are said as the window opens, and are no stop of text: " .. tostring(s.title))
check(entry(s, "party/1/po").label == "Potion of Healing, quantity 2, 50 gold" and s.stopTitles["party/1"] == "Tav, Party gold: 120",
    "each party member's goods are their own stop")
-- The game's model for a member (CharacterSheetTemplates_k): the name on OwnerObject, the goods
-- in TradeInventories, merged; Name and Inventory are not there (heard 2026-12-18: every member
-- "Party", "Empty").
do
    local saved = tradeModel.props.PartyCharacterInventories
    local dagger = item("Dagger", { EntityUUID = "dg", Gold = 4 })
    tradeModel.props.PartyCharacterInventories = { node("ls.VMPartyInventory", {
        OwnerObject = node("ls.Character", { Name = "Lae'zel" }),
        TradeInventories = { slots({ potions }), slots({ dagger }) } }) }
    local t = assert(Host.snapshot())
    check(t.stopTitles["party/1"] == "Lae'zel, Party gold: 120" and entry(t, "party/1/po") and entry(t, "party/1/dg"),
        "a member is named from its OwnerObject and its goods merged from TradeInventories: " .. tostring(t.stopTitles["party/1"]))
    tradeModel.props.PartyCharacterInventories = saved
end
-- A pile of gold says its amount once, recognised by the game's stats entry OBJ_GoldPile.
do
    local savedEntity, savedInv = Ext.Entity, tradeModel.props.TraderInventory
    Ext.Entity = { Get = function(uuid) return uuid == "gp" and { Data = { StatsId = "OBJ_GoldPile" } } or { Data = { StatsId = "WPN_Longsword" } } end }
    tradeModel.props.TraderInventory = slots({ item("Gold", { EntityUUID = "gp", Count = 720, Gold = 720 }), sword })
    local t = assert(Host.snapshot())
    check(entry(t, "trader/gp").label == "Gold, 720" and entry(t, "trader/sw").label == "Longsword, 30 gold",
        "a gold pile says its amount alone, other goods their price: " .. tostring(entry(t, "trader/gp").label))
    Ext.Entity, tradeModel.props.TraderInventory = savedEntity, savedInv
end
-- The opening names the trader, so the goods the cursor opens on are known to be theirs.
do
    tradeModel.props.Trader = node("ls.Character", { Name = "Grat" })
    local t = assert(Host.snapshot())
    check(t.title:find("Grat, Trader's gold: 900", 1, true), "the opening names the trader and their gold: " .. tostring(t.title))
    tradeModel.props.Trader = nil
end
-- A page whose model is not filled yet (modifier 0, no goods) is not read when it opens, so
-- nothing is said with zeros; the reading comes once the model is filled.
do
    local empty = node("ls.DCTrade", { Mode = "Trade", TradePartyGold = 0, TraderInventoryGold = 0,
        PriceModifierPercentage = 0, TraderInventory = slots({}), PartyCharacterInventories = {} })
    local fresh = node("ls.UIWidget", { Name = "Trade", ContextName = "Trade", DataContext = empty },
        { button("TradeCloseBtn", nil, {}) })
    local savedChildren = canvas.children
    canvas.children = { hotbar, fresh }
    local t = Host.snapshot()
    check(not t or t.key ~= "Trade", "a trade page not filled yet is not read: " .. tostring(t and t.title))
    empty.props.PriceModifierPercentage = 100; empty.props.TraderInventory = slots({ sword })
    empty.props.PartyCharacterInventories = { node("ls.VMCharacter", { Name = "Tav", Inventory = slots({}) }) }
    -- The party's list comes before the gold: both sums still 0 is not filled yet (heard
    -- 2026-12-20, "Trader's gold: 0. Party gold: 0", review of #3).
    t = Host.snapshot()
    check(not t or t.key ~= "Trade", "the list without the gold is not read yet: " .. tostring(t and t.title))
    empty.props.TradePartyGold, empty.props.TraderInventoryGold = 120, 553
    t = Host.snapshot()
    check(t and t.key == "Trade" and t.title:find("Prices: 100%", 1, true) and t.title:find("553", 1, true),
        "and is read once it is filled, gold and all")
    -- A trader with nothing to sell at 0%: the model is filled (the party's goods are there), and
    -- the page is read. It waited for goods or a modifier that never came (review of #3).
    local bare = node("ls.DCTrade", { Mode = "Trade", TradePartyGold = 50, TraderInventoryGold = 0,
        PriceModifierPercentage = 0, TraderInventory = slots({}),
        PartyCharacterInventories = { node("ls.VMCharacter", { Name = "Tav", Inventory = slots({ potions }) }) } })
    canvas.children = { hotbar, node("ls.UIWidget", { Name = "Trade", ContextName = "Trade", DataContext = bare },
        { button("TradeCloseBtn", nil, {}) }) }
    t = Host.snapshot()
    check(t and t.key == "Trade" and t.title:find("Prices: 0%", 1, true) and entry(t, "trader/empty")
        and t.initialKey == "trader/empty", "a trader with no goods at 0% is read at once: " .. tostring(t and t.title))
    -- Should the party's list never come, the page is read as it stands after a second.
    local savedTime, clock = Host.time, 5000
    function Host.time() return clock end
    -- The graph reads an open page every 100 ms (graph-nav's scan); time passes in those steps.
    local function pass(ms)
        local t
        for _ = 1, ms // 100 do clock = clock + 100; t = Host.snapshot() end
        return t
    end
    local hollow = node("ls.DCTrade", { Mode = "Trade", TradePartyGold = 0, TraderInventoryGold = 0,
        PriceModifierPercentage = 0, TraderInventory = slots({}), PartyCharacterInventories = {} })
    canvas.children = { hotbar, node("ls.UIWidget", { Name = "Trade", ContextName = "Trade", DataContext = hollow },
        { button("TradeCloseBtn", nil, {}) }) }
    t = Host.snapshot()
    check(not t or t.key ~= "Trade", "an unfilled page waits")
    t = pass(900)
    check(not t or t.key ~= "Trade", "still within its second")
    t = pass(200)
    check(t and t.key == "Trade", "and after a second it is read as it stands")
    -- A window closed before its second and opened again (the same model) waits afresh: it was
    -- read at once, with zeros (review of #3).
    local again = node("ls.DCTrade", { Mode = "Trade", TradePartyGold = 0, TraderInventoryGold = 0,
        PriceModifierPercentage = 0, TraderInventory = slots({}), PartyCharacterInventories = {} })
    local againPage = node("ls.UIWidget", { Name = "Trade", ContextName = "Trade", DataContext = again },
        { button("TradeCloseBtn", nil, {}) })
    canvas.children = { hotbar, againPage }
    clock = clock + 100
    t = Host.snapshot()
    check(not t or t.key ~= "Trade", "a new page waits")
    canvas.children = { hotbar }
    clock = clock + 1500
    Host.snapshot()
    canvas.children = { hotbar, againPage }
    t = Host.snapshot()
    check(not t or t.key ~= "Trade", "opened again after closing, it waits afresh: " .. tostring(t and t.title))
    t = pass(800)
    check(not t or t.key ~= "Trade", "still within its own second")
    t = pass(300)
    check(t and t.key == "Trade", "and is read after its own second")
    t = pass(2000)
    check(t and t.key == "Trade", "and stays read while open, its sums of 0 and all")
    Host.time = savedTime
    canvas.children = savedChildren
end
check(Host.perform(s.context, "trader/sw", "activate") and last().name == "TradeItemCommand" and last().parameter == sword,
    "in trade mode Enter buys or sells as the double click does")
check(Host.perform(s.context, "party/1/bag", "activate") and last().name == "UseGameObject", "a bag opens instead of selling")
check(entry(s, "button/TradeBarterToggleBtn").label == "Switch to barter", "the mode toggle says what it does")
check(not entry(s, "button/BarterBtn") and entry(s, "button/WaresButton").label == "Sell wares",
    "hidden barter buttons are left out, Sell wares is offered")
check(s.back == "button/TradeCloseBtn" and not entry(s, "button/TradeCloseBtn"), "Escape closes through the game's button, which is no entry")
tradeModel.props.Mode = "Barter"
tradeModel.props.CharacterOffer = slots({ potions }); tradeModel.props.CharacterOfferGold = 10
finishBarter.props.Visibility = "Visible"
s = assert(Host.snapshot())
check(entry(s, "offer/po") and s.stopTitles.offer == "Your offer, Your gold offered: 10" and not entry(s, "gold/offer"),
    "barter lists our offer, headed by its gold: " .. tostring(s.stopTitles.offer))
check(Host.perform(s.context, "trader/sw", "activate") and last().name == "MoveTradeItem", "in barter mode Enter moves an item to the offer")
check(entry(s, "button/BarterBtn").label == "Barter", "barter can be concluded")
canvas.children = {}

-- Donate (Donate.xaml): the magic items a companion can be fed (Gale's hunger). Rows are the
-- cells the page shows, per member; Enter feeds the item as the pad's A does; Escape presses
-- Close, which the game's keyboard state leaves to the mouse.
loca.h5a5655c8geaa1g4455g8534g7a7ac2f7815d = "Consumable Items"
local ring = item("Ring of Protection", { EntityUUID = "ring" })
local amulet = item("Amulet of Misty Step", { EntityUUID = "amulet" })
local function donor(name, items)
    local cells = {}
    for i, it in ipairs(items) do
        cells[i] = node("ListBoxItem", { DataContext = node("ls.VMInventorySlot", { Object = it }) },
            { node("ContentPresenter", { Name = "Presenter", ToolTip = node("ls.LSTooltip") }) })
    end
    return node("ListBoxItem", {}, { node("StackPanel", { Name = "rootElement",
        DataContext = node("ls.VMDonateSource", { OwnerObject = node("ls.Character", { Name = name }) }) }, {
        textBlock(name), node("ListBox", { Name = "Inventory" }, cells) }) })
end
local donateModel = node("ls.DCDonate", { DonateItemsCommand = command("DonateItemsCommand") })
local donors = node("ListBox", { Name = "InventoryContainer" }, { donor("Tav", { ring, amulet }), donor("Gale", {}) })
local donateWidget = node("ls.UIWidget", { Name = "Donate", ContextName = "Donate", DataContext = donateModel }, {
    textBlock("Consumable Items"), button("CloseBtn", nil, {}), donors,
    button("DonateBtn", "Donate", { IsEnabled = false }) })
local built = donors.children
donors.children = {}
canvas.children = { hotbar, donateWidget }
check((Host.snapshot() or {}).key ~= "Donate", "a donate page whose lists are not built yet is not read")
donors.children = built
s = assert(Host.snapshot())
check(s.key == "Donate" and s.title == "Consumable Items" and s.initialKey == "party/1/ring",
    "the page opens on its first item, under the game's title")
check(entry(s, "party/1/amulet").label == "Amulet of Misty Step" and s.stopTitles["party/1"] == "Tav",
    "each member's items are their own stop")
check(entry(s, "party/2/empty").label == "Empty" and s.stopTitles["party/2"] == "Gale", "a member with nothing to give says so")
check(not entry(s, "button/DonateBtn") and not entry(s, "button/CloseBtn"),
    "neither the selection's Donate nor Close is an entry")
check(s.back == "button/CloseBtn" and Host.perform(s.context, s.back, "activate") and clicks[#clicks] == "CloseBtn",
    "Escape closes through the game's Close")
-- What Enter gave is said once the game has taken it, with the title as the page is read again;
-- an item still there after a second is said as not given (heard 2026-12-20: nothing was said).
local clock, quietTime = 0, Host.time
function Host.time() return clock end
local tavList = built[1].children[1].children[2]
local ringCell = tavList.children[1]
check(Host.perform(s.context, "party/1/amulet", "activate") and last().name == "DonateItemsCommand" and last().parameter == amulet,
    "Enter feeds the item, as the pad's A does")
local fed = s.context
s = assert(Host.snapshot())
check(s.title == "Consumable Items" and s.context == fed, "nothing is said before the game has taken it")
tavList.children = { ringCell }
s = assert(Host.snapshot())
check(s.title == "Given: Amulet of Misty Step. Consumable Items" and s.context ~= fed,
    "the item gone from the page is said as given, as the changed page is read: " .. s.title)
local given = s.context
s = assert(Host.snapshot())
check(s.title == "Given: Amulet of Misty Step. Consumable Items" and s.context == given,
    "a later read of the same page keeps it and is no new screen")
-- The rows changing for another reason while the notice is up is one new screen, not two: the
-- notice's number stays in the context (review of #12, 2026-12-21: the title came once more).
local galeList = built[2].children[1].children[2]
local cloak = item("Cloak of Displacement", { EntityUUID = "cloak" })
galeList.children = { node("ListBoxItem", { DataContext = node("ls.VMInventorySlot", { Object = cloak }) },
    { node("ContentPresenter", { Name = "Presenter", ToolTip = node("ls.LSTooltip") }) }) }
s = assert(Host.snapshot())
local moved = s.context
check(moved ~= given and s.title == "Consumable Items", "rows changed for another reason are a changed page, without the notice")
s = assert(Host.snapshot())
check(s.context == moved and s.title == "Consumable Items", "and the next read of the same rows is no new screen: " .. s.context)
-- Two items gone before one read are both said, in the labels' order (review of #12, 2026-12-21).
local cloakCell = galeList.children[1]
check(Host.perform(s.context, "party/2/cloak", "activate") and Host.perform(s.context, "party/1/ring", "activate"),
    "two items are fed one after the other")
galeList.children = {}; tavList.children = {}
s = assert(Host.snapshot())
check(s.title == "Given: Cloak of Displacement. Given: Ring of Protection. Consumable Items",
    "both are said as given: " .. s.title)
galeList.children = {}; tavList.children = { ringCell }
s = assert(Host.snapshot()); given = s.context
check(Host.perform(s.context, "party/1/ring", "activate"), "the ring is fed")
clock = 900
s = assert(Host.snapshot())
check(s.context == given, "within a second the game may still take it")
clock = 1000
s = assert(Host.snapshot())
check(s.title == "Not given: Ring of Protection. Consumable Items" and s.context ~= given,
    "an item still there after a second is said as not given: " .. s.title)
donateModel.props.DonateItemsCommand = command("DonateItemsCommand", true)
local count = #executed
check(not Host.perform(s.context, "party/1/ring", "activate") and #executed == count, "a refused donation is not run")
-- Another opening of the page has nothing waiting from the last.
donateModel.props.DonateItemsCommand = command("DonateItemsCommand")
s = assert(Host.snapshot())
check(Host.perform(s.context, "party/1/ring", "activate"), "the ring is fed again")
donateWidget.props.DataContext = node("ls.DCDonate", { DonateItemsCommand = command("DonateItemsCommand") })
tavList.children = {}
s = assert(Host.snapshot())
check(s.title == "Consumable Items", "a new opening says nothing of what the last one was given: " .. s.title)
Host.time = quietTime
canvas.children = {}

-- Camp supplies (MakeCamp.xaml) -----------------------------------------------------------
loca.h54a9edbag9cf2g4f2egb188g1431d56c3159 = "Long rest"
local bread = item("Bread", { EntityUUID = "br", Count = 3 })
local apple = item("Apple", { EntityUUID = "ap" })
local breadSlot = node("ls.VMCampInventorySlot", { Object = bread, SelectedAmount = 3 })
local appleSlot = node("ls.VMCampInventorySlot", { Object = apple, SelectedAmount = 0 })
local campModel = node("ls.DCMakeCamp", { SelectedSuppliesAmount = 12,
    CurrentPlayer = node("ls.Player", { RequiredPartySupplies = 40 }),
    PartyCampSupplies = node("ls.VMInventory", { Slots = { breadSlot, appleSlot } }),
    CancelCampCommand = command("CancelCampCommand") })
local breadItem = node("ListBoxItem", { DataContext = breadSlot, IsSelected = true })
local appleItem = node("ListBoxItem", { DataContext = appleSlot, IsSelected = false },
    { node("Grid", {}, { node("ls.LSEntityObject", { ToolTip = "Apple. Restores 1 hit point." }) }) })
local campWidget = node("ls.UIWidget", { Name = "MakeCamp", ContextName = "MakeCamp", DataContext = campModel }, {
    node("ls.LSListBox", { Name = "SuppliesView" }, { breadItem, appleItem }),
    button("AutoSelectBtn", "Auto-select"), button("StartRestBtn", "Partial rest") })
canvas.children = { hotbar, campWidget }
s = assert(Host.snapshot())
check(s.key == "MakeCamp" and s.title:find("Long rest. ", 1, true) == 1 and s.initialKey == "button/AutoSelectBtn", "the camp opens on Auto-select")
check(entry(s, "button/StartRestBtn").value == "Supplies chosen: 12 of 40, not enough for a long rest",
    "the button that starts the rest says how much is chosen")
check(s.title:find("Supplies chosen: 12 of 40, not enough for a long rest", 1, true) and not entry(s, "supplies")
    and s.stopTitles.supplies:find("Supplies chosen: 12 of 40", 1, true),
    "how much is chosen against the need, and what it buys: said on opening and heading the supplies: " .. tostring(s.title))
check(entry(s, "supply/br").label == "Bread, quantity 3, using 3" and entry(s, "supply/br").selected, "a chosen supply says so")
local appleTip = Host.tooltip(s.context, "supply/ap")
check(appleTip and #appleTip.lines > 0, "Space on a supply reads the game's own item tooltip")
check(Host.perform(s.context, "supply/ap", "activate") and appleItem.props.IsSelected, "Enter adds a supply through the list's own selection")
check(Host.perform(s.context, "button/StartRestBtn", "activate") and clicks[#clicks] == "StartRestBtn", "rest starts by the game's button")
check(entry(s, "button/StartRestBtn").label == "Partial rest", "the button says whether the rest is partial")
check(s.back == "cancel" and not entry(s, "cancel") and Host.perform(s.context, "cancel", "activate")
    and last().name == "CancelCampCommand", "Escape cancels the camp through its own command, which is no entry")
check(s.shortTitle == "Long rest", "a supply chosen says the rest's name again, not the count: " .. tostring(s.shortTitle))
canvas.children = {}

-- Map and fast travel (JournalMap.xaml) ----------------------------------------------------
loca.h7b064d66g5d48g4f9dg93c7g020e32c40def = "Map"
loca.h70f42b48g6d94g4fadga21egd28627f404d6 = "Quests"
local grove = button("WaypointEntryButton", "Emerald Grove", { DataContext = node("ls.VMWaypoint", { Id = "grove" }) })
local ruins = button("WaypointEntryButton", "Overgrown Ruins", { DataContext = node("ls.VMWaypoint", { Id = "ruins" }), IsEnabled = false })
local mapModel = node("ls.JournalMap", { CurrentPlayer = node("ls.Player", { TravelError = "None" }) })
local mapWidget = node("ls.UIWidget", { Name = "JournalMap", ContextName = "JournalMap", DataContext = mapModel }, {
    button("MapButton", "Map"), button("QuestsButton", "Quests"),
    node("TextBlock", { Name = "ZoneName", Text = "Wilderness" }),
    node("ItemsControl", { Name = "Waypoints" }, { node("StackPanel", {}, { textBlock("Shattered Sanctum region"),
        node("ItemsControl", { Name = "RegionWaypoints" }, { grove, ruins }) }) }),
    button("CloseButton", nil) })
loca.h6fefa28bg2149g4cacga071gd95b236b2d0b = "Close"
canvas.children = { hotbar, mapWidget }
s = assert(Host.snapshot())
check(s.key == "JournalMap" and s.initialKey == "waypoint/grove", "the map opens on the first waypoint it can travel to")
check(entry(s, "waypoint/grove").label == "Emerald Grove" and s.stopTitles[entry(s, "waypoint/grove").stop] == "Shattered Sanctum region",
    "waypoints are grouped under their region")
check(not entry(s, "waypoint/ruins").enabled, "a waypoint that cannot be used now stays readable")
check(s.title:find("Wilderness", 1, true) and not entry(s, "zone") and entry(s, "tab/MapButton").selected and entry(s, "tab/QuestsButton").activate,
    "the region is said with the map's name and the journal's other pages are reachable: " .. tostring(s.title))
check(Host.perform(s.context, "waypoint/grove", "activate") and clicks[#clicks] == "WaypointEntryButton",
    "Enter travels through the waypoint's own button")
mapModel.props.CurrentPlayer.props.TravelError = "InCombat"
s = assert(Host.snapshot())
local openContext = s.context
check(s.title:find("Fast travel is not possible now: InCombat", 1, true) and not entry(s, "travelError"),
    "a refused travel says so as the map opens: " .. tostring(s.title))
check(s.stopTitles[entry(s, "waypoint/grove").stop]:find("Fast travel is not possible now: InCombat", 1, true),
    "and heads the waypoints, where it can be heard again: " .. tostring(s.stopTitles[entry(s, "waypoint/grove").stop]))
check(s.titleScope == "InCombat" and s.shortTitle == "Map", "another reason is said whole, the same one is not")
mapModel.props.CurrentPlayer.props.TravelError = "PartyNotTogether"
s = assert(Host.snapshot())
check(s.context ~= openContext and s.titleScope == "PartyNotTogether", "a changed reason changes the screen, so it is said")
check(s.back == "button/CloseButton" and not entry(s, "button/CloseButton"), "Escape closes the map, and Close is no entry")
local mapController = node("ls.UIWidget", { Name = "JournalMap_c", ContextName = "JournalMap" }, {})
canvas.children = { hotbar, mapController }
local none, reason = Host.snapshot()
check(none == nil and reason == "map opening", "the controller map page is followed (graph-follow-panels.lua), and empty it waits")
canvas.children = {}

-- Quest reward (RewardPanel.xaml) ----------------------------------------------------------
local ring = item("Ring of Protection", { EntityUUID = "ring" })
local amulet = item("Amulet", { EntityUUID = "amu" })
local rewardModel = node("ls.DCReward", { QuestName = "Rescue the Grand Duke", QuestDescription = "Duke Ravengard is safe.",
    ReceiverCharacter = node("ls.Character", { Name = "Tav" }),
    MandatoryItems = slots({ item("Gold", { EntityUUID = "gold", Count = 200 }) }),
    OptionalItems = { node("VMOptional", { Object = ring }), node("VMOptional", { Object = amulet }) },
    -- The chosen ones, as RewardPanel.xaml reads them (CollectionContainsItemBehavior).
    SelectedItems = { amulet },
    ToggleOptionalItemCommand = command("ToggleOptionalItemCommand"), GetRewardsAndClose = command("GetRewardsAndClose") })
local rewardWidget = node("ls.UIWidget", { Name = "RewardPanel", ContextName = "RewardPanel", DataContext = rewardModel },
    { button("CloseButton", "Accept") })
canvas.children = { hotbar, rewardWidget }
s = assert(Host.snapshot())
check(s.title == "Rescue the Grand Duke. Duke Ravengard is safe. For Tav. You receive: Gold, quantity 200"
    and s.initialKey == "choose/amu", "the reward says itself whole and opens on the chosen item: " .. tostring(s.title))
check(s.shortTitle == "Rescue the Grand Duke" and s.openFresh, "a choice says the quest's name again; each reward opens fresh")
check(entry(s, "accept").stop == "choose" and s.entries[#s.entries].key == "accept" and entry(s, "choose/ring").position.count == 2,
    "the button that takes the reward is the last row under the choices, and is not counted among them")
check(entry(s, "given/gold").label == "Gold, quantity 200" and s.stopTitles.given == "You receive, For Tav"
    and not entry(s, "receiver") and not entry(s, "quest"), "what is given and to whom: " .. tostring(s.stopTitles.given))
check(Host.perform(s.context, "choose/ring", "activate") and last().name == "ToggleOptionalItemCommand" and last().parameter == ring,
    "Enter picks an optional reward as its click does")
check(entry(s, "accept").label == "Accept" and Host.perform(s.context, "accept", "activate") and clicks[#clicks] == "CloseButton",
    "the reward is taken through its own button")

-- Generic panels: split a stack (SplitItem.xaml) over the trade window.
local slider = node("Slider", { Name = "Slider", Value = 3, Minimum = 1, Maximum = 5, SmallChange = 1, LargeChange = 2 })
local split = node("ls.UIWidget", { Name = "SplitItem" }, { textBlock("Potion of Healing"), textBlock("/5"), slider,
    button("ConfirmSplitButton", "Confirm"), button("CancelButton", "Cancel") })
canvas.children = { hotbar, tradeWidget, split }
s = assert(Host.snapshot())
check(s.key == "SplitItem" and s.initialKey == "slider/Slider" and entry(s, "slider/Slider").value == "3",
    "splitting a stack sits above the trade window and starts on the amount")
check(Host.perform(s.context, "slider/Slider", "adjust", 1) and slider.props.Value == 4, "Right raises the amount by the slider's own step")
s = assert(Host.snapshot())
check(entry(s, "slider/Slider").value == "4", "the new amount is read back")
check(Host.perform(s.context, "button/ConfirmSplitButton", "activate") and clicks[#clicks] == "ConfirmSplitButton", "the split is confirmed by its button")
-- Learning from scrolls: rows of a multi-select list.
-- Its tooltip hangs on an element inside the row, as the game's list templates do.
local scroll = node("ListBoxItem", { IsSelected = false }, { textBlock("Magic Missile"), textBlock("1"), textBlock("50"),
    node("Border", { ToolTip = "Three glowing darts." }) })
local learn = node("ls.UIWidget", { Name = "LearnSpells", ContextName = "LearnSpellsContext" }, {
    node("ListBox", { Name = "ScrollList" }, { scroll }), button("TranscribeButton", "Learn"), button("CloseButton", nil) })
canvas.children = { hotbar, learn }
s = assert(Host.snapshot())
check(entry(s, "row/1").label == "Magic Missile, 1, 50" and s.back == "button/CloseButton" and not entry(s, "button/CloseButton"),
    "a scroll row says its name, level and cost; Close is Escape, not an entry")
check(Host.perform(s.context, "row/1", "activate") and scroll.props.IsSelected, "Enter selects a scroll as a click does")
s = assert(Host.snapshot())
local scrollTip = Host.tooltip(s.context, "row/1")
check(scrollTip and #scrollTip.lines > 0, "Space finds the tooltip on an element inside the row (2026-11-30: \"No tooltip\")")
check(Host.perform(s.context, "button/TranscribeButton", "activate") and clicks[#clicks] == "TranscribeButton", "Learn runs its button")
-- Lines before a Close that is no entry stay the page's description, even with a control after
-- it: they do not become that control's heading (the 2026-12-04 Examine regression).
learn.children = { textBlock("Scrolls teach spells for gold."), button("CloseButton", nil), button("TranscribeButton", "Learn") }
s = assert(Host.snapshot())
check(not entry(s, "button/CloseButton") and entry(s, "text/1") and entry(s, "text/1").stop == "content",
    "the line before Close stays in the description: " .. tostring(entry(s, "text/1") and entry(s, "text/1").stop))
canvas.children = {}

-- The in-game mod manager: the installed list with its page tabs lent by Home.
local toggleMod = button("modEnableToggle", nil, { IsChecked = false }, "ls.LSToggleButton")
local home = node("ls.UIWidget", { Name = "ModBrowserHome", ContextName = "ModBrowserHome" }, { button("BrowseTab", "Browse"), button("InstalledTab", "Installed") })
local installed = node("ls.UIWidget", { Name = "ModBrowserInstalled", ContextName = "ModBrowserInstalled" }, {
    node("ListBox", { Name = "ModList" }, { node("ListBoxItem", {}, { textBlock("Trials of Tav"), textBlock("2.1"), toggleMod }) }), button("modEnableAllToggle", "Enable all", {}, "ls.LSToggleButton") })
canvas.children = { home, installed }
s = assert(Host.snapshot())
local modRow
for _, row in ipairs(s.entries) do if row.label == "Trials of Tav, 2.1" then modRow = row end end
check(s.key == "ModBrowserInstalled" and entry(s, "button/BrowseTab") and modRow and modRow.value == false and modRow.stop == "rows",
    "the installed mods page names each mod's switch by its row and keeps Home's tabs")
check(Host.perform(s.context, modRow.key, "activate") and clicks[#clicks] == "modEnableToggle", "a mod is switched by its own toggle")
-- As the game draws it (live 2026-11-29): the switch is a plain LSButton, its state the row's model.
local modModel = node("Noesis::BaseComponent", { Name = "Expansion", EnabledCurrent = true })
local liveRow = node("ListBoxItem", { DataContext = modModel }, { textBlock("Expansion"), textBlock("4"), button("modEnableCheckBox", nil) })
installed.children[1].children = { liveRow }
canvas.children = { home, installed }
s = assert(Host.snapshot())
local expRow
for _, row in ipairs(s.entries) do if row.label == "Expansion, 4" then expRow = row end end
check(expRow and expRow.value == true and expRow.role == "TickBox", "an installed mod says whether it is on, from its model")
check(Host.perform(s.context, expRow.key, "activate") and clicks[#clicks] == "modEnableCheckBox", "Enter presses the row's own switch")
local splash = node("ls.UIWidget", { Name = "ModBrowserSplashScreen", ContextName = "ModBrowserHome" }, { textBlock("Mods policy"), button("AcceptButton", "Accept") })
canvas.children = { splash }
s = assert(Host.snapshot())
check(s.key == "ModBrowserSplashScreen" and entry(s, "button/AcceptButton"), "the policy page is told from Home by its x:Name")
-- The browse page: lines of text between buttons (memory used, filter headings). The graph
-- refuses a stop met twice, so stops must come out as one run each (live, 2026-11-29).
local browse = node("ls.UIWidget", { Name = "ModBrowser", ContextName = "ModBrowserDownload" }, {
    textBlock("Memory used:"), button("installedButton", "Installed"), textBlock("Search filters"),
    button("ClearFilters", "Clear filters"), textBlock("Type"), button("TagButton", "Spells", { IsChecked = false }, "ls.LSToggleButton"),
    node("ListBox", { Name = "ModList" }, { node("ListBoxItem", {}, { textBlock("Some mod") }) }), textBlock("Pick a mod") })
canvas.children = { browse }
s = assert(Host.snapshot())
local seen, runs, prev = {}, true, nil
for _, row in ipairs(s.entries) do
    if row.stop ~= prev then
        if seen[row.stop] then runs = false end
        seen[row.stop], prev = true, row.stop
    end
end
local tag = entry(s, "button/TagButton")
local heading = entry(s, "text/5")
check(runs, "every stop of a generic page is one run, so the graph builds")
check(heading and heading.label == "Type" and heading.stop == "actions" and tag and tag.region == heading.key,
    "a heading joins the buttons after it and starts their region")
check(entry(s, "text/1").stop == "actions" and entry(s, "text/8").stop == "content", "a line before controls joins them, a line after stays the description")
-- Its search box (ModBrowser.xaml SearchText) is no field: only the pages that list their fields
-- take text boxes as fields (review of the multiplayer branch, 2026-12-20).
browse.children[#browse.children + 1] = node("ls.LSTextBox", { Name = "SearchText", Text = "goblin" })
s = assert(Host.snapshot())
do
    local fields = 0
    for _, row in ipairs(s.entries) do if row.role == "Edit" or row.key:find("^field/") then fields = fields + 1 end end
    check(fields == 0 and not labels(s):find("goblin", 1, true), "the mod browser's search box is read as before, no field")
end
table.remove(browse.children)
canvas.children = {}

-- The first start (Mods/MainUI/GUI/Pages, Game.pak 2026-12-04): the licence page, the content
-- choice and gamma, as their XAML lays them out. The mod said nothing on them (a tester, 2026-12-04).
loca.hf21c0f1egd4a5g440fgb099gb721c5997f5a = "EULA"
loca.ha1984b50g30d8g4260ga883g62741ba046fc = "Explicit Content"
loca.h9cf496a5gae80g41f4g9e8ag47703135a6a0 = "Gamma Correction"
local header = function(s) return node("Control", {}, { textBlock(s) }) end
local eula = node("ls.UIWidget", { Name = "Eula" }, { header("EULA"),
    node("ScrollViewer", { Name = "ContentScrollViewer" }, { textBlock("End User License Agreement", "Message") }),
    node("StackPanel", { Name = "AcceptPart" }, { textBlock("By accepting, you agree to these terms and conditions.") }),
    button("ToSButton", "Terms of Service"), button("PrivacyButton", "Privacy Policy"), button("AcceptBtn", "Accept") })
canvas.children = { eula }
s = assert(Host.snapshot())
check(s.key == "Eula" and s.title == "EULA" and s.initialKey == "button/AcceptBtn", "the licence page is read and starts on Accept")
check(labels(s) == "EULA|End User License Agreement|By accepting, you agree to these terms and conditions.|Terms of Service|Privacy Policy|Accept",
    "the licence page reads its lines and its three buttons in order")
check(Host.perform(s.context, "button/AcceptBtn", "activate") and clicks[#clicks] == "AcceptBtn", "Accept presses the game's own button")
local explicitModel = node("ls.VMTickBoxSetting", { ListItemType = "TickBox", OptionType = "ExplicitContent",
    Text = "Explicit Content", Value = true, Enabled = true })
local explicitToggle = node("ls.LSToggleButton", { Name = "TickBoxButton", DataContext = explicitModel, IsChecked = true })
local sensitive = node("ls.UIWidget", { Name = "SensitiveSettings", ContextName = "FirstTimeSetup", DataContext = node("ls.DCSensitiveSettings", { Options = { explicitModel } }) }, {
    header("Explicit Content"), textBlock("This adventure contains mature and sensitive subject matter."),
    node("ListBox", { Name = "Options" }, { node("ListBoxItem", { DataContext = explicitModel }, { explicitToggle }) }),
    button("NextButton", "Continue", { CommandParameter = "OpenGammaCalibration" }) })
canvas.children = { sensitive }
s = assert(Host.snapshot())
check(s.title == "Explicit Content" and labels(s) == "This adventure contains mature and sensitive subject matter.|Explicit Content|Continue",
    "the content choice reads its explanation, its switch and Continue, the header once as the title")
check(entry(s, "option/ExplicitContent").role == "TickBox" and entry(s, "option/ExplicitContent").value == true, "the switch says it is on")
check(Host.perform(s.context, "option/ExplicitContent", "activate") and clicks[#clicks] == "TickBoxButton", "Enter flips the switch by its own button")
check(Host.perform(s.context, "button/NextButton", "activate") and clicks[#clicks] == "NextButton", "Continue goes on")
local gamma = node("Slider", { Value = 1, Minimum = 0.5, Maximum = 1.5, SmallChange = 0.01, LargeChange = 0.01 })
local gammaPage = node("ls.UIWidget", { Name = "GammaCalibration" }, { header("Gamma Correction"),
    textBlock("Barely visible"), textBlock("Visible"), textBlock("Clearly visible"),
    textBlock("Set the slider so that the symbols' visibility matches their description."), gamma,
    button("CancelButton", "Cancel", { Visibility = "Collapsed" }), button("AcceptButton", "Accept"),
    button("ResetButtonFirstTimeSetup", "Reset Gamma") })
canvas.children = { gammaPage }
s = assert(Host.snapshot())
local gammaRow
for _, row in ipairs(s.entries) do if row.role == "Slider" then gammaRow = row end end
check(s.initialKey == "button/AcceptButton" and gammaRow and gammaRow.label == "Gamma correction" and gammaRow.value == "1"
    and not entry(s, "button/CancelButton"), "gamma starts on Accept, names its slider and hides the collapsed Cancel")
check(Host.perform(s.context, gammaRow.key, "adjust", 1) and math.abs(gamma.props.Value - 1.01) < 1e-9, "Right moves gamma by its own step")
s = assert(Host.snapshot())
for _, row in ipairs(s.entries) do if row.role == "Slider" then gammaRow = row end end
check(gammaRow.value == "1.01", "every gamma step is heard, not rounded back to 1.0")
gamma.props.Value = 0.5
s = assert(Host.snapshot())
for _, row in ipairs(s.entries) do if row.role == "Slider" then gammaRow = row end end
check(gammaRow.value == "0.5", "a round gamma value drops its trailing zero")
-- HDRCalibration.xaml's root has no x:Name, only its ContextName; its second phase names each
-- slider by the line before it.
local paperwhite = node("Slider", { Value = 200, Minimum = 80, Maximum = 400, SmallChange = 10 })
local contrast = node("Slider", { Value = 1, Minimum = 0.5, Maximum = 2, SmallChange = 0.05 })
local hdrPage = node("ls.UIWidget", { ContextName = "HDRCalibration" }, {
    textBlock("Adjust until the logo is barely visible."),
    node("StackPanel", {}, { textBlock("Paper white"), paperwhite, textBlock("200") }),
    node("StackPanel", {}, { textBlock("Contrast"), contrast }),
    button("CancelButton", "Cancel", { Visibility = "Collapsed" }), button("AcceptButton", "Accept") })
canvas.children = { hdrPage }
s = assert(Host.snapshot())
check(s.key == "HDRCalibration" and s.initialKey == "button/AcceptButton", "the HDR page is read by its ContextName and starts on Accept")
local hdrSliders = {}
for _, row in ipairs(s.entries) do if row.role == "Slider" then hdrSliders[#hdrSliders + 1] = row end end
check(#hdrSliders == 2 and hdrSliders[1].label == "Paper white" and hdrSliders[1].value == "200"
    and hdrSliders[2].label == "Contrast" and hdrSliders[2].value == "1", "each HDR slider is named by the line before it")
-- The mod check before a save loads (ModVerification.xaml): a modal over the menus and the load
-- list, the mods read as rows, Escape is Cancel.
local modRow = node("ListBoxItem", {}, { textBlock("Some Mod") })
local verification = node("ls.UIWidget", { Name = "ModVerification", ContextName = "ModVerification" }, {
    textBlock("Mods changed", "Title"), textBlock("This save uses different mods.", "SubTitle"),
    node("ListBox", { Name = "ModList" }, { modRow }),
    button("StartGameButton", "Continue"), button("CancelButton", "Cancel") })
local home = node("ls.UIWidget", { Name = "ModBrowserHome", ContextName = "ModBrowserHome" }, { button("BrowseButton", "Browse") })
canvas.children = { verification, home }
s = assert(Host.snapshot())
check(s.key == "ModVerification" and s.modal, "the mod check is a modal in front of the mod manager")
check(labels(s):find("Some Mod", 1, true) and labels(s):find("This save uses different mods.", 1, true),
    "its explanation and the mods are read")
check(entry(s, "button/StartGameButton").label == "Continue" and s.back == "button/CancelButton",
    "Continue and Cancel are its actions, and Escape is Cancel")
canvas.children = {}

-- The navigator over these screens (review of 2026-12-19). What only informs is said as a screen
-- opens, not after each press that changes it; a prompt opens where its next press belongs each
-- time it comes up, not where the last one was left.
do
    local Nav = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
    local saved = { time = Host.time, speak = Host.speak, publish = Host.publish, poll = Host.poll,
        release = Host.release, subscribe = Host.subscribe, unsubscribe = Host.unsubscribe }
    local now, said, published, queue = 0, {}, nil, {}
    function Host.time() return now end
    function Host.speak(line) said[#said + 1] = line end
    function Host.publish(context) published = { context = context }; return true end
    function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
    function Host.release() queue = {} end
    function Host.subscribe() return 1 end
    function Host.unsubscribe() end
    local nav = Nav.new(Host, K)
    local function tick() now = now + 100; nav.tick() end
    local function press(key) queue[#queue + 1] = { context = published and published.context, key = key }; tick(); tick() end
    local function saidSince(from, text)
        for i = from + 1, #said do if said[i]:find(text, 1, true) then return true end end
        return false
    end
    local function prompt(eventText)
        local dc = node("ls.VMInterruptDecision", { Id = "Shield", Name = "Shield", Enabled = true })
        local choice = button("ReactButton", nil, { DataContext = dc, IsChecked = false }, "ToggleButton")
        choice.children = { textBlock("Shield", "Name") }
        local who = node("StackPanel", { Name = "InterruptorRoot",
            DataContext = node("VM", { Character = node("ls.Character", { Name = "Shadowheart" }) }) }, { choice })
        local body = node("Grid", { Name = "InterruptEventRoot" }, {
            node("StackPanel", {}, { textBlock(eventText), textBlock("Choose a reaction.", "ReactCTA") }),
            node("ScrollViewer", {}, { who }) })
        local confirm = button("AcceptReactButton", "Confirm", { IsEnabled = false })
        choice.click = function() choice.props.IsChecked = true; confirm.props.IsEnabled = true end
        return node("ls.UIWidget", { Name = "ReactionDecisionPopup", ContextName = "ReactionDecision" },
            { node("Border", { Name = "InterruptPopup" }, { body, confirm, button("DoNotReactButton", "Do not react") }) })
    end
    nav.start()
    canvas.children = { hotbar, prompt("Imp attacks Shadowheart: 14 to hit.") }; tick(); tick()
    check(nav.status().focus == "react/1/1/Shield" and saidSince(0, "Imp attacks Shadowheart"),
        "the prompt opens on its first reaction, its event said: " .. tostring(said[#said]))
    local mark = #said
    press("RETURN")
    check(not saidSince(mark, "Imp attacks"), "choosing a reaction does not say the event again: " .. tostring(said[#said]))
    press("DOWN")
    check(nav.status().focus ~= "react/1/1/Shield", "the cursor moved on in the first prompt")
    canvas.children = { hotbar }; tick(); tick()
    canvas.children = { hotbar, prompt("Goblin attacks Lae'zel: 12 to hit.") }; tick(); tick()
    check(nav.status().focus == "react/1/1/Shield" and saidSince(mark, "Goblin attacks"),
        "the next prompt opens on its first reaction again, not where the last one was left: " .. tostring(nav.status().focus))
    -- A second reaction asked while the popup is still up: the same widget, another event. It
    -- opens on its own first reaction, said whole, not on Confirm greyed out (review of #3).
    press("RETURN"); press("DOWN")
    check(nav.status().focus == "button/AcceptReactButton", "the player stands on Confirm: " .. tostring(nav.status().focus))
    mark = #said
    do
        local up = canvas.children[2]
        up.children = prompt("Wolf bites Astarion: 11 to hit.").children
    end
    tick(); tick()
    check(nav.status().focus == "react/1/1/Shield" and saidSince(mark, "Wolf bites Astarion")
        and not saidSince(mark, "unavailable"),
        "a second reaction while the popup is up opens on its reaction: " .. tostring(nav.status().focus) .. " " .. tostring(said[#said]))
    canvas.children = { hotbar }; tick(); tick()
    -- Trade: a sale says the mode again, not the gold and the prices.
    tradeModel.props.Mode = "Trade"; tradeModel.props.TradePartyGold = 120
    tradeModel.props.TraderInventory = slots({ sword })
    canvas.children = { hotbar, tradeWidget }; tick(); tick()
    check(saidSince(mark, "Party gold: 120"), "the trade opens with its gold")
    mark = #said
    tradeModel.props.TraderInventory = slots({}); tradeModel.props.TradePartyGold = 90; tick(); tick()
    check(not saidSince(mark, "Party gold") and not saidSince(mark, "Prices"),
        "a buy does not say the gold and the prices again: " .. tostring(said[#said]))
    canvas.children = { hotbar }; tick(); tick()
    -- Camp: a supply chosen says the rest's name again, not the count in the title.
    canvas.children = { hotbar, campWidget }; tick(); tick()
    mark = #said
    campModel.props.SelectedSuppliesAmount = 20; tick(); tick()
    check(not saidSince(mark, "Long rest. Supplies chosen"), "a supply chosen does not say the opening again: " .. tostring(said[#said]))
    canvas.children = {}; tick(); tick()
    for k, v in pairs(saved) do Host[k] = v end
end

-- Multiplayer (2026-12-19): the lobby and the character assignment are read from their models,
-- on the keyboard page and on the pad twin; the server list is a generic page with a ListView
-- and a text box. From the Patch 8 hotfix 10 XAML; nothing here ran in the game.
do
    local readyCommand, inviteCommand, kickCommand = node("Cmd"), node("Cmd"), node("Cmd")
    local me = node("VMPlayer", { Name = "Fabian", IsLocalPLayer = true })
    local alex = node("VMPlayer", { Name = "Alex" })
    local hostSlot = node("VMSlot", { SlotIndex = 1, State = "Taken", IsHost = true, IsReady = false, Player = me })
    local guestSlot = node("VMSlot", { SlotIndex = 2, State = "Taken", IsReady = true, Player = alex })
    local openSlot = node("VMSlot", { SlotIndex = 3, State = "Open" })
    local difficulty = node("VMOption", { Text = "Difficulty", ComboItems = { node("I"), node("I"), node("I") },
        SelectedItem = node("I", { Name = "Balanced" }), Enabled = true })
    local combo = node("ls.LSComboBox", { Name = "comboBox", Text = "Balanced", SelectedIndex = 1, DataContext = difficulty })
    local model = node("VMLobby", { LobbyTitle = "Fabian's game", IsHost = true, PlayerSlots = { hostSlot, guestSlot, openSlot },
        ReadyPressed = readyCommand, InvitePlayer = inviteCommand, KickPlayer = kickCommand, DirectConnectionID = "ABC-123" })
    local function slotTemplate(slot)
        return node("Grid", { DataContext = slot }, {
            button("emptyIcon", nil, { DataContext = slot, Command = inviteCommand }),
            button(nil, "Ready", { DataContext = slot, CommandParameter = slot.props.SlotIndex }),
            button("btnKick", nil, { DataContext = slot, Command = kickCommand, CommandParameter = slot.props.SlotIndex }) })
    end
    local lobbyPage = node("ls.UIWidget", { Name = "Lobby", ContextName = "Lobby", DataContext = model }, {
        node("ItemsControl", { Name = "PlayerSlotsSection" }, { slotTemplate(hostSlot), slotTemplate(guestSlot), slotTemplate(openSlot) }),
        node("ListBox", { Name = "LobbyOptions", DataContext = model }, {
            node("ListBoxItem", { DataContext = difficulty }, { textBlock("Difficulty", "label"), combo }) }),
        button("BackBtn", "Main menu"), button("OptionsBtn", "Settings") })
    canvas.children = { hotbar, lobbyPage }
    s = assert(Host.snapshot())
    check(s.title == "Fabian's game" and entry(s, "slot/1").label == "Player 1: Fabian, host, you, not ready"
        and entry(s, "slot/2").label == "Player 2: Alex, ready" and entry(s, "slot/3").label == "Player 3: open, Invite",
        "each player slot says who sits there, host, you and ready: " .. labels(s))
    check(entry(s, "slot/3").activate and not entry(s, "slot/3/invite") and not entry(s, "slot/1").activate,
        "an open slot is its invite, one stop; a taken one is not")
    check(entry(s, "slot/1/ready") and not entry(s, "slot/2/ready"), "only the player's own slot has the ready button")
    check(entry(s, "slot/2/kick") and entry(s, "slot/2/kick").label == "Kick Alex" and not entry(s, "slot/1/kick"),
        "the host may kick a guest, never the host")
    check(Host.perform(s.context, "slot/3", "activate") and clicks[#clicks] == "emptyIcon", "Enter on an open slot runs the game's invite")
    -- A guest's lobby: the game greys the invite icon out (Lobby.xaml), and so does the slot
    -- (review of the multiplayer branch, 2026-12-20).
    do
        local icon = lobbyPage.children[1].children[3].children[1]
        icon.props.IsEnabled = false
        s = assert(Host.snapshot())
        check(entry(s, "slot/3").enabled == false and not Host.perform(s.context, "slot/3", "activate"),
            "an invite the game greys out is unavailable, not pressed")
        icon.props.IsEnabled = nil
        s = assert(Host.snapshot())
    end
    local option = entry(s, "option/" .. tostring(difficulty))
    check(option and option.role == "ComboBox" and option.value == "Balanced" and option.label == "Difficulty",
        "a session setting is a list with its value")
    check(Host.perform(s.context, option.key, "adjust", 1) and combo.props.SelectedIndex == 2, "right steps the setting through the game's box")
    check(entry(s, "code") and entry(s, "code").value == "ABC-123", "the direct-connection code is said")
    check(s.back == "button/BackBtn" and entry(s, "button/OptionsBtn"), "the page's buttons are actions, Back is Escape")

    -- The pad twin: the game's focus on a slot's portrait, its prompts acting on it.
    local portrait = node("Control", { Name = "PlayerImage", DataContext = guestSlot })
    local padLobby = node("ls.UIWidget", { Name = "Lobby_c", ContextName = "Lobby", DataContext = model, FocusedElement = portrait }, {
        node("ItemsControl", { Name = "Slots" }, { node("Grid", { DataContext = hostSlot }, { node("Control", { Name = "PlayerImage", DataContext = hostSlot }) }),
            node("Grid", { DataContext = guestSlot }, { portrait }) }),
        button("InviteBtn", "Invite", { BoundEvent = "UICreate" }), button("BackCancelBtn", "Back", { BoundEvent = "UICancel" }) })
    canvas.children = { hotbar, padLobby }
    s = assert(Host.snapshot())
    check(entry(s, "slot/2") and s.focusKey == "slot/2", "on the pad the game's focus on a slot is that slot: " .. tostring(s.focusKey))
    check(entry(s, "button/InviteBtn") and not (entry(s, "slot/3") or {}).activate, "on the pad the prompts are listed, not the keyboard's buttons")
    check(not Host.perform(s.context, "button/InviteBtn", "activate"), "the graph presses nothing on the pad")

    -- Character assignment: each player with the characters they play, moved by the arrows.
    local tav, gale = node("VMCharacter", { Name = "Tav" }), node("VMCharacter", { Name = "Gale" })
    local tavSlot, galeSlot = node("VMAssigned", { Character = tav }), node("VMAssigned", { Character = gale })
    -- As CharacterAssign.xaml binds them: the slot says HasPlayer and IsCurrentPlayer; its player
    -- carries no IsLocalPlayer, and an empty column may still hold a player with no name.
    local meHere, alexHere = node("VMPlayer", { Name = "Fabian" }), node("VMPlayer", { Name = "Alex" })
    local mine = node("VMCharacterAssignPlayerSlot", { SlotIndex = 1, Player = meHere, HasPlayer = true, IsCurrentPlayer = true,
        IsHost = true, AssignedCharacters = { tavSlot, galeSlot } })
    local theirs = node("VMCharacterAssignPlayerSlot", { SlotIndex = 2, Player = alexHere, HasPlayer = true, IsCurrentPlayer = false,
        AssignedCharacters = {} })
    local empty = node("VMCharacterAssignPlayerSlot", { SlotIndex = 3, Player = node("VMPlayer", { Name = "" }), HasPlayer = false,
        IsCurrentPlayer = false, AssignedCharacters = {} })
    local assignModel = node("VMAssign", { IsHost = true, PlayerSlots = { mine, theirs, empty }, InvitePlayer = inviteCommand, KickPlayer = kickCommand })
    local function character(assigned)
        return node("Grid", { DataContext = assigned }, { button("BtnMoveLeft", nil, { DataContext = assigned, IsEnabled = false }),
            button("BtnMoveRight", nil, { DataContext = assigned }) })
    end
    local assignPage = node("ls.UIWidget", { Name = "CharacterAssign", ContextName = "CharacterAssign", DataContext = assignModel }, {
        node("ItemsControl", { Name = "PlayerSlots" }, {
            node("Grid", { DataContext = mine }, { character(tavSlot), character(galeSlot) }),
            node("Grid", { DataContext = theirs }, { button("btnKick", nil, { DataContext = theirs, Command = kickCommand }) }),
            node("Grid", { DataContext = empty }, { button("btnInvite", nil, { DataContext = empty, Command = inviteCommand }) }) }),
        button("MPApplyBtn", "Apply"), button("MPResetBtn", "Reset"), button("MPCancelBtn", "Cancel") })
    canvas.children = { hotbar, assignPage }
    s = assert(Host.snapshot())
    check(entry(s, "char/1/1").label == "Tav" and entry(s, "char/1/2").label == "Gale", "each player's characters are listed under them: " .. labels(s))
    check(entry(s, "slot/1").label == "Player 1: Fabian, host, you" and entry(s, "slot/2").label == "Player 2: Alex"
        and entry(s, "slot/3").label == "Player 3: open, Invite",
        "your column says you by the slot's IsCurrentPlayer, an empty one by HasPlayer: " .. labels(s))
    check(entry(s, "char/1/1/right") and not entry(s, "char/1/1/left"), "only the arrows the game allows are offered")
    check(entry(s, "char/1/1/right").label == "Give Tav to the player after", "an arrow says where the character goes")
    check(entry(s, "slot/2/kick") and entry(s, "slot/3").activate and entry(s, "slot/3").label:find("Invite", 1, true)
        and not entry(s, "slot/1/kick"), "kick a guest; an empty column is its invite")
    check(Host.perform(s.context, "char/1/1/right", "activate") and clicks[#clicks] == "BtnMoveRight", "the arrow is the game's own button")
    do
        local invite = assignPage.children[1].children[3].children[1]
        invite.props.IsEnabled = false
        s = assert(Host.snapshot())
        check(entry(s, "slot/3").enabled == false and not Host.perform(s.context, "slot/3", "activate"),
            "a guest's invite on the character assignment is unavailable, as the game greys it out")
        invite.props.IsEnabled = nil
        s = assert(Host.snapshot())
    end
    check(s.back == "button/MPCancelBtn" and entry(s, "button/MPApplyBtn"), "Apply is an action, Escape is Cancel")

    -- The server list: a ListView of games and the direct-connection box.
    local game = node("ListViewItem", { DataContext = node("VMLobbyEntry") }, { textBlock("Alex's game"), textBlock("2/4") })
    -- The box's template holds its Paste button (LobbyBrowser.xaml CopyPasteId, an icon alone).
    loca.h1d83b83bgc793g4f82gbb5ege61c6fb28475 = "Paste Code"
    local paste = button("CopyPasteId", nil, { Command = node("Cmd") })
    local field = node("ls.LSTextBox", { Name = "DirectConnectId", Text = "" },
        { node("Grid", {}, { node("ScrollViewer", { Name = "PART_ContentHost" }), paste }) })
    local refresh = button("RefreshButton", nil, { ToolTip = node("ls.LSTooltip", { Content = "Refresh list" }) })
    local browser = node("ls.UIWidget", { Name = "LobbyBrowser", ContextName = "LobbyBrowser" }, {
        node("ListView", { Name = "MainList" }, { game }), field, refresh, button("ConnectBtn", "Connect"), button("CloseButton", "Close") })
    canvas.children = { hotbar, browser }
    s = assert(Host.snapshot())
    local row
    for _, e in ipairs(s.entries) do if e.label == "Alex's game, 2/4" then row = e end end
    check(row and row.activate, "a game in the server list is a row, chosen as a click chooses it: " .. labels(s))
    local edit = entry(s, "field/DirectConnectId")
    check(edit and edit.role == "Edit" and edit.nativeEdit and edit.label == "Direct connection address or code",
        "the direct-connection box is a text field typed into")
    do
        local at
        for i, e in ipairs(s.entries) do if e.key == "field/DirectConnectId" then at = i end end
        local after = at and s.entries[at + 1]
        check(after and after.key == "button/CopyPasteId" and after.label == "Paste Code" and after.activate
            and after.stop ~= edit.stop, "the box's Paste follows the field, in a stop of its own: " .. labels(s))
        check(Host.perform(s.context, "button/CopyPasteId", "activate") and clicks[#clicks] == "CopyPasteId",
            "Enter on Paste presses the game's button")
    end
    -- A letter typed is no new screen (review of the multiplayer branch, 2026-12-20): the context
    -- stays, and the field's value is read again where it stands.
    do
        local before = s.context
        field.props.Text = "ABC"
        s = assert(Host.snapshot())
        check(s.context == before and entry(s, "field/DirectConnectId").value == "ABC",
            "typing into a field keeps the screen and updates the field's value")
        field.props.Text = ""
        s = assert(Host.snapshot())
    end
    check(entry(s, "button/RefreshButton") and entry(s, "button/RefreshButton").label == "Refresh list",
        "an icon button is named by its tooltip")

    -- The Larian account: only the step shown is read; a password is never said.
    loca.h433ee9f9g56fcg4107g8612gf3711bcad6cb = "I accept the terms of service"
    local chooseStep = node("Grid", { Name = "ScreenContainer", Visibility = "Collapsed" }, {
        button("CreateAccountBtn", "Create an account", { IsChecked = true }, "ls.LSRadioButton") })
    local password = node("ls.LSPasswordBox", { Name = "ConfirmPasswordEdit", Text = "hunter2" })
    local createStep = node("Grid", { Name = "ScreenContainer" }, {
        textBlock("Account name"), node("ls.LSTextBox", { Name = "UsernameEdit", Text = "Fabian" }),
        textBlock("Confirm password"), password,
        node("ls.LSCheckBox", { Name = "TermsCheck", IsChecked = false }),
        button("BackBtn", "Back"), button("CreateAccountBtn", "Create account") })
    local signUp = node("ls.UIWidget", { Name = "SignUp", ContextName = "SignUp" }, { chooseStep, createStep })
    canvas.children = { hotbar, signUp }
    s = assert(Host.snapshot())
    check(not labels(s):find("Create an account", 1, true), "a hidden step of the sign-up is not read: " .. labels(s))
    local name = entry(s, "field/UsernameEdit")
    check(name and name.label == "Account name" and name.value == "Fabian", "a text field is named by the line before it")
    check(name.stop ~= entry(s, "field/ConfirmPasswordEdit").stop,
        "each field is a group of its own, so Tab reaches every one (a field keeps every other key)")
    local heading = 0
    for _, e in ipairs(s.entries) do if e.role == "Text" and e.label == "Account name" then heading = heading + 1 end end
    check(heading == 0, "the line that names a field is not read again before it")
    local secret = entry(s, "field/ConfirmPasswordEdit")
    check(secret and secret.role == "Edit" and secret.value == nil and not labels(s):find("hunter2", 1, true),
        "a password field is a field, and what is in it is never said")
    -- Space on it (review of the multiplayer branch, 2026-12-20): the card titled the password, and
    -- every spoken line is logged. Now the box's Text is never asked for, nothing inside the box is
    -- walked, and nothing the layer prints, traces, writes or journals carries the password.
    do
        local out = {}
        local function keep(...) for i = 1, select("#", ...) do out[#out + 1] = tostring((select(i, ...))) end end
        local saved = { Host.log, Host.trace, Host.speak, Host.blackbox, Host.recordGap, Host.playtest, print, _P, Ext.Utils, Ext.IO }
        Host.log, Host.trace, Host.speak, Host.playtest = keep, keep, keep, keep
        Host.blackbox = function(kind, detail)
            keep(kind); for k, v in pairs(type(detail) == "table" and detail or {}) do keep(k, v) end
        end
        Host.recordGap = keep
        print, _P = keep, keep
        Ext.Utils = setmetatable({ Print = keep, PrintError = keep, PrintWarning = keep },
            { __index = function(_, k) return saved[9] and saved[9][k] end })
        Ext.IO = { SaveFile = keep, LoadFile = function() return nil end }
        local asked, inside = 0, 0
        local readGraph = Ext.Graph.Read
        Ext.Graph.Read = function(o, name)
            if o == password and (name == "Text" or name == "Password") then asked = asked + 1 end
            return readGraph(o, name)
        end
        local readChildren = Ext.Graph.Children
        Ext.Graph.Children = function(o)
            if o == password then inside = inside + 1 end
            return readChildren(o)
        end
        password.children = { node("ScrollViewer", { Name = "PART_ContentHost" }, { textBlock("hunter2") }) }
        local hint = node("ls.LSTooltip", { Name = "PasswordEditToolTip", IsOpen = true, PlacementTarget = password },
            { textBlock("At least eight letters") })
        password.props.ToolTip = hint
        s = assert(Host.snapshot())
        local card = Host.tooltip(s.context, "field/ConfirmPasswordEdit")
        local said = { labels(s) }
        for _, e in ipairs(s.entries) do said[#said + 1] = tostring(e.value) end
        for k, v in pairs(s.stopTitles or {}) do said[#said + 1] = tostring(k) .. tostring(v) end
        said[#said + 1] = tostring(s.title) .. tostring(s.context)
        if card then
            said[#said + 1] = tostring(card.title)
            for _, line in ipairs(card.lines) do said[#said + 1] = line.text end
        end
        Host.log, Host.trace, Host.speak, Host.blackbox, Host.recordGap, Host.playtest, print, _P, Ext.Utils, Ext.IO =
            table.unpack(saved, 1, 10)
        Ext.Graph.Read, Ext.Graph.Children = readGraph, readChildren
        password.props.ToolTip, password.children = nil, {}
        check(card and card.title == "Confirm password" and card.lines[1] and card.lines[1].text == "At least eight letters",
            "Space on a password field reads its card under the field's name: " .. tostring(card and card.title))
        check(asked == 0 and inside == 0, "the password box's text is never asked for, nor what it draws inside")
        check(not table.concat(said, "|"):find("hunter2", 1, true), "no row, value, title or card carries the password")
        check(#out > 0 and not table.concat(out, "|"):find("hunter2", 1, true),
            "nothing printed, traced, journalled or written carries the password")
        -- The old layer's console probes (a11y-menu props, realType) print and write what they read.
        local savedP = _P
        _P = function() end
        local legacy = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
        _P = savedP
        local box = { ToString = function() return "ls.LSPasswordBox: hunter2" end,
            GetAllProperties = function() return { Name = "PasswordEdit", Text = "hunter2", Password = "hunter2" } end }
        local p = legacy.props(box)
        check(p.Name == "PasswordEdit" and p.Text == nil and p.Password == nil and legacy.realType(box) == "ls.LSPasswordBox",
            "the old probes never take a password box's letters: " .. legacy.realType(box))
    end
    -- What is typed into the account's fields is spoken, but the speech log writes it out
    -- (review of #11, 2026-12-21: the e-mail, the name and the mailed code reached the log).
    do
        local logged, spoken = {}, {}
        local savedA11y, savedUtils, savedSpeech, savedP = _G.A11y, Ext.Utils, Ext.Speech, _P
        _P = function() end
        Ext.Utils = setmetatable({ Print = function(line) logged[#logged + 1] = line end, PrintError = function() end },
            { __index = function(_, k) return savedUtils and savedUtils[k] end })
        Ext.Speech = { Speak = function(text) spoken[#spoken + 1] = text; return true end }
        _G.A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
        _P = savedP
        s = assert(Host.snapshot())
        _G.A11y.say("Account name, " .. entry(s, "field/UsernameEdit").value, true)
        _G.A11y, Ext.Utils, Ext.Speech = savedA11y, savedUtils, savedSpeech
        check(spoken[1] == "Account name, Fabian", "the account's name is spoken: " .. tostring(spoken[1]))
        check(logged[1] and logged[1]:find("Account name, [typed text]", 1, true) and not logged[1]:find("Fabian", 1, true),
            "and kept out of the speech log: " .. tostring(logged[1]))
    end
    local terms = entry(s, "button/TermsCheck")
    check(terms and terms.label == "I accept the terms of service" and terms.role == "TickBox" and terms.value == false,
        "the terms box is named by the game's caption beside it")
    check(s.back == "button/BackBtn", "Back is Escape")
    chooseStep.props.Visibility, createStep.props.Visibility = "Visible", "Collapsed"
    s = assert(Host.snapshot())
    local create = entry(s, "button/CreateAccountBtn")
    check(create and create.role == "TickBox" and create.value == true, "a radio button says it is the one chosen")

    -- Reporting a player: the reasons as radio buttons, the summary as a field.
    local reason = node("RadioButton", { Name = "ReasonEntry", IsChecked = false }, { textBlock("Cheating") })
    local report = node("ls.UIWidget", { Name = "Report", ContextName = "ReportContext" }, {
        textBlock("Report Alex"), node("ItemsControl", { Name = "ReasonsList" }, { reason }),
        node("ls.LSTextBox", { Name = "Summary", Text = "" }), button("SubmitButton", "Submit"), button("CloseButton", "Cancel") })
    canvas.children = { hotbar, report }
    s = assert(Host.snapshot())
    local cheat = entry(s, "button/ReasonEntry")
    check(cheat and cheat.label == "Cheating" and cheat.role == "TickBox", "a report's reason is a choice: " .. labels(s))
    check(entry(s, "field/Summary") and entry(s, "field/Summary").label == "What happened", "the summary box is named")
    check(s.back == "button/CloseButton" and entry(s, "button/SubmitButton"), "Submit is an action, Escape is Cancel")
    check(Host.perform(s.context, "button/ReasonEntry", "activate") and clicks[#clicks] == "ReasonEntry", "Enter chooses the reason")
    canvas.children = {}
end

-- @next-panel
print(string.format("%d panel graph checks passed", checks))
