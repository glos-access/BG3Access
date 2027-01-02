-- Following the game on the controller twins of the keyboard panels (a11y-graph-panels.lua):
-- the map (JournalMap_c), combining (Combine_c), learning from scrolls (LearnSpells_c), the
-- illithid powers (TadpolePowersTree_c), sorting the bag (Sort_c), the surfaces (ExamineSurfaces_c)
-- and the mod manager's pages. The trees use the names in the game's XAML. On a followed screen
-- the graph must never press, focus, scroll or take a key. Twins of panels another adapter
-- follows (Pickpocket_c) stay that adapter's.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
LootGraph = assert(loadfile(root .. "/lua/a11y-graph-loot.lua"))()
InventoryGraph = assert(loadfile(root .. "/lua/a11y-graph-inventory.lua"))()
PanelsGraph = assert(loadfile(root .. "/lua/a11y-graph-panels.lua"))()
CombatGraph = assert(loadfile(root .. "/lua/a11y-graph-combat.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Nav = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local checks, serial = 0, 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    serial = serial + 1
    local id = serial
    return setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
end
local function text(s, name) return node("TextBlock", { Text = s, Name = name }) end
local now, published, queue, spoken = 0, nil, {}, {}
local keyboardMode, driven = false, {}
local loca = {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return loca[handle] or handle end } }
Lang = { t = function(key, fallback) return fallback or key end,
    f = function(_, fallback, ...) return string.format(fallback, ...) end }
Pad = { HUD_WIDGETS = { HotBar = true } }
local canvas = node("Canvas")
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not (o.Type == "ls.LSButton" and o.props.BoundEvent and name == "Content"),
        "a prompt's input-event Content is never read")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return keyboardMode end
function Ext.Graph.CanOwnInput() return keyboardMode end
for _, name in ipairs({ "FocusControl", "Activate", "ScrollItemIntoView", "SetControlValue", "ClickControl",
    "SelectTab", "PressControl", "OpenContextMenu" }) do
    Ext.Graph[name] = function(o) driven[#driven + 1] = { name = name, object = o }; return true end
end
function Host.time() return now end
function Host.speak(line, interrupt) spoken[#spoken + 1] = { text = line, interrupt = interrupt } end
function Host.log() end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
function Host.release() published, queue = nil, {} end
local tickFn
function Host.subscribe(fn) tickFn = fn; return 1 end
function Host.unsubscribe() tickFn = nil end
GraphHost, GraphCore = Host, K
local function tick() now = now + 100; tickFn() end
local function last() return spoken[#spoken] and spoken[#spoken].text or "" end
local function has(s, word) return s ~= nil and s:find(word, 1, true) ~= nil end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function find(s, label) for _, row in ipairs(s.entries) do if row.label == label then return row end end end
local function quiet() return published == nil and #driven == 0 end
local function prompt(name, tag, event, kind, extra)
    local props = { Name = name, Tag = tag, BoundEvent = event }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node(kind or "ls.LSButton", props)
end
local function item(name, extra)
    local props = { Name = name, EntityUUID = name:lower() }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMItem", props)
end
-- The pad's own HUD (an x:Name ending in _c) stands for the controller interface being up.
local hotbar = node("ls.UIWidget", { Name = "HotBar_c", ContextName = "HotBar" }, { prompt("unrelated", "Attack") })
local function fresh() spoken, driven = {}, {} end

-- Combine_c: the ingredients and the bag are icons, named by their items; the prompts say
-- their pad buttons; the game's focus is the cursor.
local bottle, herb = item("Empty Bottle"), item("Herb", { Count = 2 })
local function cell(slot) return node("ListBoxItem", { DataContext = slot }, { node("Grid", { Name = "Container" }) }) end
local ingredient = cell(bottle)
local herbCell = cell(node("ls.VMInventorySlot", { Object = herb }))
local emptyCell = cell(node("ls.VMInventorySlot"))
local combine = node("ls.UIWidget", { Name = "Combine_c", ContextName = "Combine", DataContext = node("ls.DCCombine") }, {
    node("Grid", { Name = "bgFade" }, {
        text("Combine", "containerName"),
        node("ListBox", {}, { ingredient }),
        node("ListBox", { Name = "Inventory" }, { herbCell, emptyCell }),
        prompt("btnCombine", "Combine", "UITakeAll"),
        node("ls.AlignableWrapPanel", { Name = "ButtonHolder" }, {
            prompt("btnAddRemove", "Add", "UIAccept"), prompt("Cancel", "Back", "UICancel") }) }) })
combine.props.FocusedElement = herbCell
canvas.children = { hotbar, combine }
local snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Combine" and snapshot.title == "Combine items", "the controller combining is followed")
check(find(snapshot, "Empty Bottle") and find(snapshot, "Herb, quantity 2") and find(snapshot, "Empty"),
    "icon cells are named by their items, an empty slot as empty")
check(snapshot.focusKey == find(snapshot, "Herb, quantity 2").key, "the cursor is the game's focus")
check(find(snapshot, "Add").value == "A" and find(snapshot, "Back").value == "B" and entry(snapshot, "button/btnCombine").value == "Y",
    "the prompts are listed with their pad buttons")
check(not find(snapshot, "Add").activate and not find(snapshot, "Herb, quantity 2").activate, "nothing is pressed by the graph")
fresh(); Nav.start(); tick()
check(has(last(), "Combine items") and has(last(), "Herb, quantity 2"), "opening says the screen and the cell: " .. last())
combine.props.FocusedElement = emptyCell
tick()
check(has(last(), "Empty") and not has(last(), "Combine items"), "moving says the next cell only: " .. last())
combine.props.FocusedElement = herbCell
herb.props.Count = 1
tick()
check(has(last(), "Herb") and not has(last(), "Combine items"), "a changed cell is a row, not a new screen: " .. last())
check(quiet(), "combining takes no key and drives nothing")
Nav.stop()
-- The keyboard page stays the keyboard's; on the pad it is left alone.
local keyboardCombine = node("ls.UIWidget", { Name = "Combine", ContextName = "Combine" }, { node("ls.LSButton", { Name = "x" }, { text("Combine") }) })
canvas.children = { hotbar, keyboardCombine }
local none, reason = Host.snapshot()
check(none == nil and reason == "controller input", "the keyboard combining is not followed")

-- LearnSpells_c: rows are LSNineSliceImage Containers inside an outer Grid also named Container.
local fireball = node("ls.LSNineSliceImage", { Name = "Container", DataContext = node("VMScroll") }, {
    text("1", "Quantity"), text("III", "SpellLevel"), text("Fireball", "Name"), text("150", "Cost") })
local shield = node("ls.LSNineSliceImage", { Name = "Container", DataContext = node("VMScroll") }, {
    text("1", "Quantity"), text("I", "SpellLevel"), text("Shield", "Name"), text("50", "Cost") })
local learn = node("ls.UIWidget", { Name = "LearnSpells_c", ContextName = "LearnSpellsContext" }, {
    node("Grid", { Name = "Container" }, {
        text("Transcribe scrolls", "Title"),
        node("ItemsControl", { Name = "ScrollList" }, { fireball, shield }),
        prompt("CloseWidgetButton", "Close", "UICancel") }) })
learn.props.FocusedElement = shield
canvas.children = { hotbar, learn }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "LearnSpells", "the controller scrolls are followed")
check(find(snapshot, "1, III, Fireball, 150") and snapshot.focusKey == find(snapshot, "1, I, Shield, 50").key,
    "each scroll is one row, and the focus is on it")
check(find(snapshot, "Close").value == "B", "Close is the game's B")

-- TadpolePowersTree_c: the powers are icons, named by their power and its state.
local function power(name, state) return node("ls.VMTadpolePower", { Power = node("VMPower", { DisplayName = name }), State = state }) end
local illithidWisdom = node("Grid", { Name = "Container", DataContext = power("Illithid Wisdom", "Active") }, { node("Ellipse", { Name = "Icon" }) })
local favourable = node("Grid", { Name = "Container", DataContext = power("Favourable Beginnings", "Enabled") }, { node("Ellipse", { Name = "Icon" }) })
local tadpoles = node("ls.UIWidget", { Name = "TadpolePowersTree_c", ContextName = "TadpolePowersTree" }, {
    node("ItemsControl", { Name = "Powers" }, { illithidWisdom, favourable }),
    prompt("CloseButton", "Close", "UICancel") })
tadpoles.props.FocusedElement = favourable
canvas.children = { hotbar, tadpoles }
snapshot = assert(Host.snapshot())
check(snapshot.follow and find(snapshot, "Illithid Wisdom, unlocked")
    and snapshot.focusKey == find(snapshot, "Favourable Beginnings, can be unlocked").key, "a power says its name and state")

-- Sort_c: the d-pad moves the list's selection, not the focus.
local byValue = node("ls.LSListBoxItem", {}, { text("Value") })
local byWeight = node("ls.LSListBoxItem", { IsSelected = true }, { text("Weight") })
local sort = node("ls.UIWidget", { Name = "Sort_c", ContextName = "SortInventoryContext" }, {
    text("Sort by"), node("ls.LSListBox", { Name = "SortOptions" }, { byValue, byWeight }),
    prompt(nil, "Sort", "UIAccept"), prompt(nil, "Cancel", "UICancel") })
local panel = node("ls.UIWidget", { Name = "CharacterPanel_c", ContextName = "Alchemy" })
canvas.children = { hotbar, sort, panel }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "SortInventory" and snapshot.title == "Sort. Sort by",
    "sorting is followed over the bag it opened from")
check(snapshot.focusKey == find(snapshot, "Weight").key, "with no focus the selection is the cursor")
check(not find(snapshot, "Weight").selected, "the cursor is not also said as selected")

-- ExamineSurfaces_c: what lies under the cursor, and Close.
local surfaces = node("ls.UIWidget", { Name = "ExamineSurfaces_c" }, {
    node("Border", { Name = "bgFade" }, { text("Fire"), text("Burning: 1d4 fire damage per turn."),
        prompt(nil, "Close", "UICancel") }) })
canvas.children = { hotbar, surfaces }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.title == "Surfaces. Fire. Burning: 1d4 fire damage per turn."
    and find(snapshot, "Close").value == "B", "the surfaces are said with the screen, Close on B: " .. snapshot.title)
fresh(); Nav.start(); tick()
check(has(last(), "Surfaces. Fire. Burning"), "opening says the screen and what lies there: " .. last())
check(quiet(), "the surfaces take no key")
Nav.stop()

-- PinnedTooltips_c: R3 on the action radial pins the slot's tooltip (Back there too), a modal
-- of its own over the radial, so it stays when the stick is let go. The selected list item is
-- the tooltip; each term it explains is a Grid Container the game's d-pad focuses. Deep, as a
-- real card is, with its text under the card's tooltipContent presenter.
local function deep(levels, leaf)
    for _ = 1, levels do leaf = node("Border", {}, { leaf }) end
    return leaf
end
local spell = node("ListBoxItem", { IsSelected = true }, { deep(50, node("ContentPresenter", { Name = "tooltipContent" }, {
    node("StackPanel", {}, { text("Fire Bolt"), text("Hurl a mote of fire."), text("1d10 Fire") }) })) })
local older = node("ListBoxItem", { IsSelected = false }, { node("ContentPresenter", { Name = "tooltipContent" }, {
    text("Older pin") }) })
local term = node("ContentPresenter", { Focusable = true }, { text("Fire"), text("Burns things.") })
local radial = node("ls.UIWidget", { Name = "ActionRadials", ContextName = "HotBar" })
local pinned = node("ls.UIWidget", { Name = "PinnedTooltips_c" }, {
    node("ListBox", { Name = "PinnedTooltips" }, { older, spell }),
    node("DockPanel", { Name = "ChildTooltips" }, { node("Grid", { Name = "Container" }, { term }) }),
    prompt("PinBtn", "Pin", "UIAccept"), prompt("RemoveBtn", "Remove", "UICancel") })
canvas.children = { hotbar, radial, pinned }
snapshot = assert(Host.snapshot())
local first, second, third = find(snapshot, "Fire Bolt"), find(snapshot, "Hurl a mote of fire."), find(snapshot, "1d10 Fire")
check(snapshot.follow and snapshot.title == "Pinned tooltip" and first and second and third,
    "the pinned tooltip is followed in the reader's lines")
check(first.stop == "card" and second.stop == "card" and third.stop == "card", "the lines are one run")
check(not find(snapshot, "Older pin"), "a pinned card not chosen is not read")
check(not find(snapshot, "Fire, Burns things.") and not find(snapshot, "Burns things."),
    "the terms it explains are not rows")
check(snapshot.focusKey == first.key and snapshot.padBrowse == "card", "the d-pad walks the lines from the first")
check(find(snapshot, "Remove").value == "B", "its prompts say their buttons")
pinned.props.FocusedElement = term
snapshot = assert(Host.snapshot())
check(snapshot.focusKey == first.key, "the game's d-pad on a term does not move the cursor")
local tipPage = Host.tooltip(snapshot.context, second.key)
local tipText = {}
for _, line in ipairs(tipPage and tipPage.lines or {}) do tipText[#tipText + 1] = line.text end
check(table.concat(tipText, " ") == "Fire Bolt Hurl a mote of fire. 1d10 Fire", "the reader opens the tooltip whole")
fresh(); Nav.start(); tick()
check(has(last(), "Pinned tooltip") and has(last(), "Fire Bolt"), "pinning says the screen and the first line: " .. last())
check(quiet(), "the pinned tooltip takes no key")
Nav.stop()

-- JournalMap_c: the waypoints show only while Y holds them open.
loca.h7b064d66g5d48g4f9dg93c7g020e32c40def = "Map"
local grove = node("ContentControl", { Name = "Container", DataContext = node("ls.VMWaypoint", { Id = "grove", Name = "Emerald Grove" }) },
    { text("Emerald Grove", "txt") })
local ruins = node("ContentControl", { Name = "Container", DataContext = node("ls.VMWaypoint", { Id = "ruins", Name = "Overgrown Ruins" }) },
    { text("Overgrown Ruins", "txt") })
local waypointList = node("Grid", { Name = "WaypointContainer", Visibility = "Collapsed" }, {
    node("ItemsControl", { Name = "Waypoints" }, { node("StackPanel", {}, { text("Wilderness"),
        node("ItemsControl", { Name = "RegionWaypoints" }, { grove, ruins }) }) }) })
local waypointToggle = prompt("WaypointBtn", "Waypoints", "UIDelete", "ls.LSToggleButton", { IsChecked = false })
local mapModel = node("ls.JournalMap", { CurrentPlayer = node("ls.Player", { TravelError = "None" }) })
local map = node("ls.UIWidget", { Name = "JournalMap_c", ContextName = "JournalMap", DataContext = mapModel }, {
    node("Grid", { Name = "Content" }, {
        node("ls.LSWorldMap", { Name = "WorldMap" }),
        node("StackPanel", { Name = "LocationContainer" }, { text("Druid Grove", "SubRegionName") }),
        waypointList,
        node("ls.AlignableWrapPanel", {}, { waypointToggle, prompt("CloseBtn", "Close", "UICancel") }) }) })
canvas.children = { hotbar, map }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "JournalMap" and entry(snapshot, "zone").label == "Druid Grove",
    "the controller map is followed and names the region")
-- The game's sentence for a refusal (JournalTemplates.xaml, WaypointErrorMessage).
Reasons = assert(loadfile(root .. "/lua/a11y-reasons.lua"))()
local translated = Ext.Loca.GetTranslatedString
Ext.Loca.GetTranslatedString = function(handle)
    return handle == "ha227a142g2946g47f2g9b98g3903acaafcb2" and "You cannot fast travel in Turn-Based Mode." or translated(handle)
end
mapModel.props.CurrentPlayer.props.TravelError = "FTB"
check(entry(assert(Host.snapshot()), "travelError").label == "You cannot fast travel in Turn-Based Mode.", "a refused travel is a row in the game's words")
mapModel.props.CurrentPlayer.props.TravelError, Ext.Loca.GetTranslatedString = "None", translated
check(not entry(snapshot, "waypoints/none") and entry(snapshot, "button/WaypointBtn").value == "Y",
    "a shut list is not no waypoints, and Y opens it")
fresh(); Nav.start(); tick()
check(has(last(), "Map"), "opening says the map: " .. last())
waypointList.props.Visibility, waypointToggle.props.IsChecked = "Visible", true
map.props.FocusedElement = grove
tick()
check(has(last(), "Emerald Grove") and not has(last(), "Map."), "opening the list says the waypoint, not the map again: " .. last())
map.props.FocusedElement = ruins
tick()
check(has(last(), "Overgrown Ruins"), "moving says the next waypoint")
check(quiet(), "the map takes no key and drives nothing")
Nav.stop()
-- With the world's map cursor on the shut map, the page gives the pad to the cursor; its list,
-- open, is read again.
waypointList.props.Visibility, waypointToggle.props.IsChecked, map.props.FocusedElement = "Collapsed", false, nil
local inMap = true
WorldUI = { nav = { inMap = function() return inMap end } }
local none, why = Host.snapshot()
check(none == nil and why == "map cursor", "the map cursor holds the pad's map: " .. tostring(why))
inMap = false
check(Host.snapshot().key == "JournalMap", "without the cursor the map is followed again")
WorldUI = nil

-- The mod manager: the installed list with Home's controller page beside it. The focus sits on
-- the row's contentHolder, and the switch is a checkbox drawing an icon.
local function mod(name, on)
    local holder = node("ContentControl", { Name = "contentHolder" }, { text(name) })
    return node("ListBoxItem", { DataContext = node("ls.VMModPreview", { Name = name, EnabledCurrent = on }) }, {
        node("Grid", { Name = "modPreviewPanel" }, { holder,
            node("ls.LSCheckBox", { Name = "modEnableCheckBox", IsChecked = on }) }) }), holder
end
local access, accessHolder = mod("BG3Access", true)
local camera, cameraHolder = mod("Camera Unlock", false)
local home = node("ls.UIWidget", { Name = "ModBrowserHome_c", ContextName = "ModBrowserHome" }, {
    prompt("BrowseTab", "Browse", "UITabPrev"), prompt("InstalledTab", "Installed", "UITabNext") })
local installed = node("ls.UIWidget", { Name = "ModBrowserInstalled_c", ContextName = "ModBrowserInstalled" }, {
    node("ListBox", { Name = "ModList" }, { access, camera }), prompt("toggleButton", "Enable", "UIAccept") })
installed.props.FocusedElement = cameraHolder
canvas.children = { hotbar, home, installed }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "ModBrowserInstalled", "the controller installed list is followed")
local cameraRow = find(snapshot, "Camera Unlock")
check(cameraRow and cameraRow.value == false and find(snapshot, "BG3Access").value == true, "each mod says whether it is on")
check(snapshot.focusKey == cameraRow.key, "the focus inside a row finds the row")
check(find(snapshot, "Installed") and find(snapshot, "Enable").value == "A", "Home's tabs are lent, the prompts say their buttons")
installed.props.FocusedElement = accessHolder
snapshot = assert(Host.snapshot())
check(snapshot.focusKey == find(snapshot, "BG3Access").key, "moving the focus moves the row")

-- The policy page keeps the keyboard's x:Name; ModioPrivacyBtn tells the controller one.
local privacy = node("ls.LSCheckBox", { Name = "LarianModPrivacyCheckbox", IsChecked = false }, { text("I accept the privacy policy") })
local splash = node("ls.UIWidget", { Name = "ModBrowserSplashScreen", ContextName = "ModBrowserHome" }, {
    text("Mods", "Title"),
    node("DockPanel", { Name = "Body" }, { node("ls.LSButton", { Name = "ModioPrivacyBtn" }, { text("mod.io privacy policy") }), privacy }),
    prompt("ChangePrivacyCheckboxButton", "Change", "UIAccept"), prompt("CloseButton", "Close", "UICancel") })
splash.props.FocusedElement = privacy
canvas.children = { hotbar, splash }
snapshot = assert(Host.snapshot())
local privacyRow = find(snapshot, "I accept the privacy policy")
check(snapshot.follow and privacyRow and privacyRow.value == false and snapshot.focusKey == privacyRow.key,
    "the controller policy page is followed on its check box")
privacy.props.IsChecked = true
snapshot = assert(Host.snapshot())
check(find(snapshot, "I accept the privacy policy").value == true, "ticking it is heard as its state")
local keyboardSplash = node("ls.UIWidget", { Name = "ModBrowserSplashScreen", ContextName = "ModBrowserHome" }, {
    text("Mods", "Title"), node("ls.LSButton", { Name = "AcceptButton" }, { text("Accept") }) })
canvas.children = { hotbar, keyboardSplash }
none, reason = Host.snapshot()
check(none == nil and reason == "controller input", "the keyboard policy page is not followed")

-- A twin another adapter follows keeps its reader: Pickpocket_c is the loot adapter's grid,
-- not the keyboard panel's generic reading of the same ContextName.
local purse = item("Purse")
local purseCell = node("ListBoxItem", { DataContext = node("ls.VMInventorySlot", { Object = purse }) })
local pickpocket = node("ls.UIWidget", { Name = "Pickpocket_c", ContextName = "Pickpocket",
    DataContext = node("ls.DCPickpocket", { Container = node("ls.Character", { Name = "Mattis" }) }) }, {
    node("ListBox", { Name = "ContainerListBox" }, { purseCell }) })
pickpocket.props.FocusedElement = purseCell
canvas.children = { hotbar, pickpocket }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Loot" and snapshot.focusKey == "item/container/purse",
    "pickpocketing on the pad stays with the loot adapter")
-- The pad's party line (PlayerPortraitsActive_c.xaml): LT opens it, the d-pad walks the portraits
-- (CharacterCore, DataContext the character), A takes one. Its resting twin is the HUD.
Pad.HUD_WIDGETS.PartyLine_c = true
local function member(name, hp, max, extra)
    local props = { Name = name, Stats = node("ls.Stats", { IsAlive = true, Health = node("ls.Health", { Value = hp, Max = max }),
        Level = node("ls.Level", { LevelUpAvailable = false }) }), PlayerCharacterProperties = node("ls.PCP", {}) }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.Character", props)
end
-- The origin companions' Name is a ResStr_ reference (2026-12-04); the entity names them.
local gale = member("ResStr_2395164499", 14, 14, { EntityUUID = "gale-uuid" })
local savedNav = _G.Nav
_G.Nav = { nameOf = function(entity) return entity and entity.name end }
Ext.Entity = { Get = function(uuid) return uuid == "gale-uuid" and { name = "Gale" } or nil end }
-- Down, the game's own status names her state; no 0 and no word of ours beside it (2026-12-10).
local lae = member("Lae'zel", 0, 15, { DownedInfo = node("ls.Downed", { Active = true }),
    StatusEffects = { node("ls.VMStatus", { Name = "Downed" }) } })
local cat = member("Summoned Cat", 2, 2, { CharacterType = "Summon" })
-- Every other character's resources are its own (Stats.ActionResources, the resources themselves).
cat.props.Stats.props.ActionResources = { node("ls.VMActionResource", { Name = "Action", Value = 0, MaxValue = 1 }) }
-- Its effects come after its health, as the portrait shows their icons (StatusEffects).
local wyll = member("Wyll", 9, 12, { ConcentrationSpell = node("ls.Spell", { Name = "Hex" }),
    -- A status's text is a context string: words with gaps the game fills from its Params.
    StatusEffects = { node("ls.VMStatus", { Name = "Bless", Duration = 3, Description = node("ls.VMContextTransString",
            { Text = "Adds [1] to attack rolls.", Params = { node("ls.VMContextTransStringParam", { Text = "1d4" }) } }) }),
        -- Values the interface leaves empty (Armour of Agathys's damage, 2026-12-21): filled from
        -- the status's stats entry; one that cannot be worded is drawn as nothing.
        node("ls.VMStatus", { Name = "Poisoned", Duration = 0, StatusId = "TEST_AGATHYS", Description = node("ls.VMContextTransString",
            { Text = "The attacker takes [1], and this ends[2].", Params = {
                node("ls.VMContextTransStringParam", { Text = "", Type = "Damage" }),
                node("ls.VMContextTransStringParam", { Text = "" }) } }) }) } })
Ext.Stats = { Get = function(id) return id == "TEST_AGATHYS" and { DescriptionParams = "DealDamage(10,Cold);LevelMapValue(X)" } or nil end }
Pad.paramWord = function(p) return p == "DealDamage(10,Cold)" and "10 cold damage" or nil end
local function core(who) return node("ls.LSEntityObject", { Name = "CharacterCore", DataContext = who }) end
local galeCore, laeCore, catCore, wyllCore = core(gale), core(lae), core(cat), core(wyll)
-- The resource bar of the one in control, as the keyboard's action bar reads it.
local uiData = node("ls.UIData", { ActionResourcesCostPreview = {
    node("ls.VMActionResourceCostPreview", { ActionResource = node("ls.VMActionResource", { Name = "Action", Value = 1, MaxValue = 1 }) }),
    node("ls.VMActionResourceCostPreview", { ActionResource = node("ls.VMActionResource", { TypeId = "SpellSlot", Level = 1, Value = 2, MaxValue = 3 }) }) } })
-- A's command on the party line (ButtonSelect): the game takes the character it is given.
local selected = {}
local selectCommand = { Execute = function(_, who) selected[#selected + 1] = who end }
local partyRan = {}
-- A game collection: counted and indexed by number, and raises on a name, as the game's does
-- (2026-12-21: reading its Type took the line down).
local function collection(items)
    return setmetatable(items, { __index = function(_, k)
        if type(k) ~= "number" then error("bad argument #2 to '__index' (number expected, got string)") end
    end })
end
-- As the game's: an object or nothing, a string raises.
local function partyCommand(name) return { Execute = function(_, who)
    if type(who) == "string" then error("Param 2: expected a light C++ object, got string") end
    partyRan[#partyRan + 1] = { name, who }
end } end
function Ext.Graph.RunCustomEvent(owner, name)
    if not owner.props.CustomEvent then return false end
    partyRan[#partyRan + 1] = { "event", name }
    return true
end
local lineModel = node("ls.DCPartyLine", { HideCharacterSelectCommand = selectCommand,
    CharacterToGroupSelectionCommand = partyCommand("group"), LinkFollowerCommand = partyCommand("link"),
    SeparateCharacterCommand = partyCommand("split"), UnlinkFollowerCommand = partyCommand("unlink"),
    GroupCharactersCommand = partyCommand("confirm"), StartLevelUp = partyCommand("levelUp"),
    CustomEvent = partyCommand("event"), CurrentPlayer = node("ls.Player", { SelectedCharacter = gale, UIData = uiData }),
    Data = node("ls.Data", { Players = { node("ls.Owner", { PartyGroups = {
        node("ls.VMCharacterGroup", { Characters = { gale, lae } }), node("ls.VMCharacterGroup", { Characters = { wyll } }) } }) } }) })
local resting = node("ls.UIWidget", { Name = "PartyLine_c", ContextName = "PartyLine", DataContext = lineModel },
    { node("ls.LSEntityObject", { Name = "CharacterCore", DataContext = gale }) })
local activeLine = node("ls.UIWidget", { Name = "PartyLineActive_c", ContextName = "PartyLine", DataContext = lineModel }, {
    node("Grid", { Name = "PlayerPortraitsRoot", Tag = true }),
    node("ScrollViewer", { Name = "PartyLineHolder" }, { galeCore, laeCore, catCore, wyllCore }),
    node("ls.LSWrapPanel", { Name = "ButtonHintsLeft" }, { prompt("ButtonSelect", "Select", "UIAccept"),
        prompt("GroupingButton", "Group", "GroupingSelect"),
        prompt("ButtonListen", "Listen", "UIAccept", nil, { Visibility = "Collapsed" }),
        prompt("ButtonCancel", "Back", "UICancel") }) })
canvas.children = { hotbar, resting }
none, reason = Host.snapshot()
check(none == nil, "the resting party line on the HUD is never read: " .. tostring(reason))
canvas.children = { hotbar, resting, activeLine }
none, reason = Host.snapshot()
check(none == nil, "an open party line with no portrait under the cursor is not claimed: " .. tostring(reason))
activeLine.props.FocusedElement = galeCore
do local s, why = Host.snapshot(); snapshot = assert(s, tostring(why)) end
check(snapshot.follow and snapshot.key == "PartyLine" and snapshot.title == "Party", "the open party line is followed")
local galeRow = find(snapshot, "linked group 1, Gale, 14 of 14 health")
check(galeRow and snapshot.focusKey == galeRow.key and galeRow.selected,
    "the cursor is the portrait the game focuses, and the one in control is selected; a linked group is named on its first")
check(find(snapshot, "Lae'zel, Downed") and find(snapshot, "Summoned Cat, 2 of 2 health, summon")
    and find(snapshot, "linked group 2, Wyll, 9 of 12 health, concentration, Hex"), "each portrait says its state, its effects not in it")
-- Each character a row (2026-12-21): up and down walk the characters, the summon among them;
-- left and right its resources, then its effects. The one in control has the action bar's.
local order, rows = {}, {}
for _, e in ipairs(snapshot.entries) do
    if e.stop == "party" then
        if not rows[#rows] or rows[#rows].key ~= e.row then rows[#rows + 1] = { key = e.row, labels = {} } end
        rows[#rows].labels[#rows[#rows].labels + 1] = e.label
    end
end
for _, r in ipairs(rows) do order[#order + 1] = table.concat(r.labels, " > ") end
check(table.concat(order, " | ") == "linked group 1, Gale, 14 of 14 health > Action, 1 of 1 left > Spell Slots, level 1, 2 of 3 left"
    .. " | Lae'zel, Downed > Downed | Summoned Cat, 2 of 2 health, summon > Action, 0 of 1 left"
    .. " | linked group 2, Wyll, 9 of 12 health, concentration, Hex > Bless, turns: 3 > Poisoned",
    "one row per character, its resources and effects beside it: " .. table.concat(order, " | "))
check(snapshot.padBrowse == "party" and snapshot.padPoint and snapshot.padRows, "the d-pad walks it, rows on left and right")
do
    local cat, bless = find(snapshot, "Summoned Cat, 2 of 2 health, summon"), find(snapshot, "Bless, turns: 3")
    check(cat.position and cat.position.index == 3 and cat.position.count == 4 and not bless.position,
        "a character says its place among the characters, its row's items theirs in the row")
    check(bless.key:find("/Bless$"), "an effect is keyed by its name, not its place: " .. bless.key)
end
local bless = find(snapshot, "Bless, turns: 3")
check(bless.pointKey == find(snapshot, "linked group 2, Wyll, 9 of 12 health, concentration, Hex").key,
    "an effect's row carries its character's portrait")
-- A on another character than the game's (a11y-graph-nav padUseKey) runs the game's select
-- with it, where ButtonSelect would be the game's A.
do
    local catKey, laeKey = find(snapshot, "Summoned Cat, 2 of 2 health, summon").key, find(snapshot, "Lae'zel, Downed").key
    check(Host.perform(snapshot.context, catKey, "use", "A") and selected[#selected] == cat,
        "A on a summon selects it with the game's own command")
    check(Host.perform(snapshot.context, laeKey, "use", "A") and selected[#selected] == lae, "and a party member")
    local groups = lineModel.props.Data
    lineModel.props.Data = node("ls.Data", { Players = { node("ls.Owner", { PartyGroups = {
        node("ls.VMCharacterGroup", { Characters = { gale } }), node("ls.VMCharacterGroup", { Characters = { wyll } }) } }) } })
    local count = #selected
    check(not Host.perform(snapshot.context, laeKey, "use", "A") and #selected == count,
        "a camp member outside the party is shown by the game, not taken: refused")
    lineModel.props.Data = groups
    local portraits = activeLine.children[1]
    portraits.props.Tag = false
    check(not Host.perform(snapshot.context, laeKey, "use", "A") and #selected == count, "select switched off by the game: refused")
    portraits.props.Tag = true
    -- The game hides its Select prompt by the portrait its own cursor is on (a camp member
    -- outside the party shows instead): the one reached is still taken.
    local hints = activeLine.children[3]
    local select = table.remove(hints.children, 1)
    check(Host.perform(snapshot.context, catKey, "use", "A") and selected[#selected] == cat,
        "Select hidden for the game's own portrait: the character reached is still taken")
    table.insert(hints.children, 1, select)
    -- The page's other buttons, run with the character reached by the game's own rules for it.
    local player = lineModel.props.CurrentPlayer
    player.props.AssignedCharacters = collection({ gale, lae, wyll })
    local function ran() return partyRan[#partyRan] and partyRan[#partyRan][1] end
    check(Host.perform(snapshot.context, laeKey, "use", "X") and ran() == "group" and partyRan[#partyRan][2] == lae,
        "X chooses the character reached for grouping")
    check(Host.perform(snapshot.context, catKey, "use", "X") and ran() == "link", "X on a summon links it, as the game does")
    check(Host.perform(snapshot.context, catKey, "use", "Y") and ran() == "unlink", "Y on a summon unlinks it")
    check(Host.perform(snapshot.context, laeKey, "use", "Y") and ran() == "split", "Y splits a character off")
    lineModel.props.GroupingSelection = collection({ gale })
    check(Host.perform(snapshot.context, laeKey, "use", "Y") and ran() == "confirm", "with characters chosen, Y confirms the grouping")
    lineModel.props.GroupingSelection = nil
    lae.props.CharacterMode = "InCombat"
    local before = #partyRan
    check(not Host.perform(snapshot.context, laeKey, "use", "X") and #partyRan == before, "grouping in a fight: refused, as the game hides it")
    lae.props.CharacterMode = nil
    player.props.AssignedCharacters = collection({ gale })
    check(not Host.perform(snapshot.context, laeKey, "use", "X") and #partyRan == before, "one character assigned: no grouping")
    player.props.AssignedCharacters = nil
    check(not Host.perform(snapshot.context, laeKey, "use", "RIGHTSHOULDER") and #partyRan == before,
        "no level to take: the bumper refuses")
    lae.props.Stats.props.Level.props.LevelUpAvailable = true
    check(not Host.perform(snapshot.context, laeKey, "use", "RIGHTSHOULDER") and #partyRan == before,
        "level up for one downed: refused, as the game switches its binding off")
    lae.props.DownedInfo.props.Active = false
    check(Host.perform(snapshot.context, laeKey, "use", "RIGHTSHOULDER") and partyRan[before + 1][1] == "levelUp"
        and partyRan[before + 1][2] == lae and selected[#selected] == lae,
        "the bumper levels the character reached and selects it, as the game's binding does")
    lae.props.DownedInfo.props.Active = true
    before = #partyRan
    lae.props.DownedInfo.props.Active = false
    lae.props.Stats.props.Level.props.LevelUpAvailable = true
    lae.props.CharacterMode = "InCombat"
    check(not Host.perform(snapshot.context, laeKey, "use", "RIGHTSHOULDER") and #partyRan == before,
        "level up in a fight: refused, as the game switches its binding off")
    lae.props.CharacterMode = nil
    lae.props.Stats.props.IsAlive = false
    check(not Host.perform(snapshot.context, laeKey, "use", "RIGHTSHOULDER") and #partyRan == before, "and for the dead")
    lae.props.Stats.props.IsAlive = true
    lae.props.Stats.props.Level.props.LevelUpAvailable = false
    lae.props.DownedInfo.props.Active = true
    -- A camp member outside the party: the game hides grouping for it too.
    player.props.AssignedCharacters = collection({ gale, lae, wyll })
    local saved = lineModel.props.Data
    lineModel.props.Data = node("ls.Data", { Players = { node("ls.Owner", { PartyGroups = {
        node("ls.VMCharacterGroup", { Characters = { gale } }), node("ls.VMCharacterGroup", { Characters = { wyll } }) } }) } })
    check(not Host.perform(snapshot.context, laeKey, "use", "X") and #partyRan == before,
        "grouping a camp member outside the party: refused")
    lineModel.props.Data = saved
    player.props.AssignedCharacters = nil
    -- The reactions page (left stick) opens for the character reached and selects it; one without
    -- reactions, or a summon, has none to show.
    before = #partyRan
    check(not Host.perform(snapshot.context, laeKey, "use", "LEFTSTICK") and #partyRan == before, "no reactions: refused")
    lae.props.PlayerCharacterProperties = node("ls.Properties", { Interrupts = collection({ {} }) })
    lae.props.CharacterType = "Companion"
    check(Host.perform(snapshot.context, laeKey, "use", "LEFTSTICK") and partyRan[before + 1][1] == "event"
        and partyRan[before + 1][2] == "ShowInterrupts" and selected[#selected] == lae, "the left stick opens the reactions of the one reached")
    lae.props.PlayerCharacterProperties, lae.props.CharacterType = nil, nil
    check(not Host.perform(snapshot.context, laeKey, "use", "RIGHTSTICK"), "the stick presses stay the game's portrait's: refused")
    check(snapshot.padUseButtons and #snapshot.padUseButtons == 6, "the page names the buttons it takes")
end
do
    local page = Host.tooltip(snapshot.context, bless.key)
    local lines = {}
    for _, l in ipairs(page and page.lines or {}) do lines[#lines + 1] = l.text end
    check(table.concat(lines, " "):find("Adds 1d4 to attack rolls.", 1, true) and not table.concat(lines, " "):find("[1]", 1, true),
        "Back on an effect reads its text, the game's gaps filled: " .. table.concat(lines, " "))
    local poisoned = Host.tooltip(snapshot.context, find(snapshot, "Poisoned").key)
    local said = {}
    for _, l in ipairs(poisoned and poisoned.lines or {}) do said[#said + 1] = l.text end
    check(table.concat(said, " "):find("The attacker takes 10 cold damage, and this ends.", 1, true),
        "an empty value is filled from the status's stats entry, one it cannot word drawn as nothing: " .. table.concat(said, " "))
    -- The same with no values in the interface at all (heard as "[2]", 2026-12-23).
    local d = wyll.props.StatusEffects[2].props.Description.props
    local kept = d.Params
    d.Params = nil
    poisoned, said = Host.tooltip(snapshot.context, find(snapshot, "Poisoned").key), {}
    for _, l in ipairs(poisoned and poisoned.lines or {}) do said[#said + 1] = l.text end
    d.Params = kept
    check(table.concat(said, " "):find("The attacker takes 10 cold damage, and this ends.", 1, true),
        "without values the stats entry fills the gaps too: " .. table.concat(said, " "))
end
-- With no press and no move the line is read whole once a second, not on every scan.
do
    local clockWas, at = Host.time, 1000000
    function Host.time() return at end
    Host.snapshot(); at = at + 1500
    local whole = Host.snapshot()
    at = at + 500
    check(Host.snapshot() == whole, "unpressed, the line's last read stands")
    at = at + 600
    check(Host.snapshot() ~= whole, "and is read again after a second")
    Host.time = clockWas
end
check(find(snapshot, "Select").value == "A" and find(snapshot, "Back").value == "B" and find(snapshot, "Group")
    and not find(snapshot, "Listen"), "the prompts the game shows are listed with their buttons, hidden ones are not")
fresh(); Nav.start(); tick()
check(has(last(), "Party") and has(last(), "Gale, 14 of 14 health"), "opening says the line and the portrait: " .. last())
activeLine.props.FocusedElement = laeCore; tick()
check(has(last(), "Lae'zel") and not has(last(), "Party."), "moving says the next portrait only: " .. last())
-- A d-pad press the game answers without moving (the line's end; the game still clicks) says the
-- portrait again, on the frame after the press; one that moves is said once.
local padSerial = 0
function Host.padNavPress() return padSerial, "DPadLeft" end
tick()
local count = #spoken
padSerial = padSerial + 1; tick()
check(#spoken == count, "not on the press's own frame")
tick()
check(#spoken == count + 1 and has(last(), "Lae'zel"), "a press that leaves the focus says it again: " .. last())
padSerial = padSerial + 1; tick(); activeLine.props.FocusedElement = galeCore; tick(); tick()
check(#spoken == count + 2 and has(last(), "Gale"), "a press the game answers a frame late is said once: " .. last())
activeLine.props.FocusedElement = laeCore; tick()
Host.padNavPress = nil
activeLine.props.FocusedElement = wyllCore; tick()
check(has(last(), "linked group 2") and has(last(), "Wyll"), "entering another linked group names it: " .. last())
check(quiet(), "the party line takes no key and drives nothing")
Nav.stop()
canvas.children = { hotbar, resting }
none = Host.snapshot()
check(none == nil, "closed, the party line leaves nothing to read")
Pad.HUD_WIDGETS.PartyLine_c = nil
_G.Nav, Ext.Entity = savedNav, nil

-- The first start on the pad (Mods/MainUI/GUI/Pages, Game.pak): no HUD is up yet. Eula_c keeps
-- the keyboard page's x:Name and alone names CurrentUser; its buttons are prompts.
loca.hf21c0f1egd4a5g440fgb099gb721c5997f5a = "EULA"
loca.h9cf496a5gae80g41f4g9e8ag47703135a6a0 = "Gamma correction"
local eulaPad = node("ls.UIWidget", { Name = "Eula" }, {
    text("EULA", "Title"),
    node("Grid", {}, {
        node("ls.LSScrollViewer", { Name = "ContentScrollViewer" }, { text("End User License Agreement", "Message") }),
        text("By accepting, you agree to these terms and conditions."),
        node("TextBlock", { Name = "CurrentUser", Text = "Player", Visibility = "Collapsed" }) }),
    node("StackPanel", { Name = "AcceptPart" }, {
        prompt("AcceptBtn", "Accept", "UIAccept", nil, { CommandParameter = "OpenSensitiveSettings" }),
        prompt(nil, "Scroll", "UIScroll") }),
    node("StackPanel", {}, { prompt("ToSButton", "Terms of Service", "UIMessageBoxX"),
        prompt("PrivacyButton", "Privacy Policy", "UIMessageBoxY") }) })
canvas.children = { eulaPad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Eula" and has(snapshot.title, "EULA")
    and has(snapshot.title, "By accepting, you agree"), "the pad licence is followed, its lines in its title: " .. tostring(snapshot.title))
check(find(snapshot, "Accept") and find(snapshot, "Terms of Service") and find(snapshot, "Privacy Policy")
    and find(snapshot, "Scroll") and not find(snapshot, "Player"), "its four prompts are listed, the hidden profile name is not")
fresh(); Nav.start(); tick()
check(last() == "EULA. End User License Agreement. By accepting, you agree to these terms and conditions.",
    "opening says the title and the lines, once each: " .. last())
check(quiet(), "the pad licence takes no key and presses nothing")
Nav.stop()
-- The keyboard page names a Title too (seen live 2026-12-12) but no CurrentUser: it stays the keyboard's.
canvas.children = { node("ls.UIWidget", { Name = "Eula" }, { text("EULA", "Title"), node("ls.LSButton", { Name = "AcceptBtn" }, { text("Accept") }) }) }
snapshot = assert(Host.snapshot())
check(snapshot.key == "Eula" and not snapshot.follow, "the keyboard licence is not followed")

-- GammaCalibration_c: the game puts its focus on GammaSlider; the stick moves it by 0.01.
local gammaSlider = node("ls.LSSlider", { Name = "GammaSlider", Value = 1, Minimum = 0.5, Maximum = 1.5, SmallChange = 0.01 })
local gammaPad = node("ls.UIWidget", { Name = "GammaCalibration_c" }, { node("Grid", {}, {
    text("Gamma correction"),
    node("StackPanel", {}, { node("Grid", {}, { text("Barely visible"), text("Visible"), text("Clearly visible") }),
        text("Set the slider so that the symbols' visibility matches their description."), gammaSlider }),
    node("StackPanel", { Name = "PADPrompts" }, { prompt("AcceptButton", "Accept", "UIAccept"),
        prompt(nil, "Reset", "UICreate"), prompt("CancelButton", "Cancel", "UICancel", nil, { Visibility = "Collapsed" }) }) }) })
gammaPad.props.FocusedElement = gammaSlider
canvas.children = { gammaPad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "GammaCalibration" and snapshot.focusKey == "slider/GammaSlider",
    "the pad gamma page is followed, on its slider")
check(entry(snapshot, "slider/GammaSlider").label == "Gamma correction" and entry(snapshot, "slider/GammaSlider").value == "1",
    "the slider is named by the page and says its value alone, no count of 1.5")
fresh(); Nav.start(); tick()
check(has(last(), "Gamma correction, 1") and not has(last(), " of 1.5"), "opening says the slider: " .. last())
gammaSlider.props.Value = 1.01; tick()
check(last() == "1.01", "each step of the stick is heard: " .. last())
check(quiet(), "the pad gamma page takes no key and moves nothing")
Nav.stop()

-- HDRCalibration_c (with an HDR display): the focused slider, named by the line before it.
local brightness = node("ls.LSSlider", { Name = "BrightnessSlider", Value = 3, Minimum = 0, Maximum = 10, SmallChange = 0.1 })
local hdrPad = node("ls.UIWidget", { Name = "HDRCalibration_c", ContextName = "HDRCalibration" }, {
    node("Grid", { Name = "GridRoot" }, { text("Adjust until the logo is barely visible."), brightness }),
    node("StackPanel", { Name = "ControllerHints" }, { prompt("NextPhase", "Next", "UIAccept") }) })
hdrPad.props.FocusedElement = brightness
canvas.children = { hdrPad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "HDRCalibration" and snapshot.focusKey == "slider/BrightnessSlider"
    and entry(snapshot, "slider/BrightnessSlider").label == "Adjust until the logo is barely visible."
    and entry(snapshot, "slider/BrightnessSlider").value == "3", "the pad HDR page follows its focused slider")

-- Report_c (Report_c.xaml, ContextName ReportContext): the reasons are radio buttons, the summary a
-- text box, the prompts under them. It was read by nobody until it was listed in CONTROLLER.
local cheating = node("RadioButton", { Name = "ReasonEntry", IsChecked = false }, { text("Cheating") })
local summary = node("ls.LSTextBox", { Name = "Summary", Text = "" })
local reportPad = node("ls.UIWidget", { Name = "Report_c", ContextName = "ReportContext" }, { node("Grid", { Name = "ReportRoot" }, {
    text("Report Alex", "ReportTitle"),
    node("StackPanel", { Name = "ReportReasons" }, { node("ItemsControl", { Name = "ReasonsList" }, { cheating }) }), summary,
    node("StackPanel", { Name = "ButtonsHolder" }, { prompt("SelectReasonButton", "Select", "UIAccept"),
        prompt("SubmitButton", "Submit", "UIMessageBoxY"), prompt("CloseButton", "Close", "UICancel") }) }) })
reportPad.props.FocusedElement = cheating
canvas.children = { hotbar, reportPad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "Report" and snapshot.focusKey == "button/ReasonEntry",
    "the pad's report page is followed, on the reason in focus: " .. tostring(snapshot.focusKey))
check(entry(snapshot, "field/Summary").label == "What happened" and entry(snapshot, "button/SubmitButton").value == "Y",
    "its summary is named and its prompts say their buttons")
fresh(); Nav.start(); tick()
check(has(last(), "Report Alex") and has(last(), "Cheating"), "opening says the page and the reason: " .. last())
reportPad.props.FocusedElement = summary; tick()
check(has(last(), "What happened"), "moving to the summary says it: " .. last())
check(quiet(), "the pad's report page takes no key and presses nothing")
Nav.stop()

-- SignUp_c (Clairmont override SignUp_c.xaml, ContextName SignUp), its log-in step: each box is named
-- by the line before it, and what stands in a password box is never said.
local password = node("ls.LSPasswordBox", { Name = "PasswordEdit", Text = "hunter2" })
local signUpPad = node("ls.UIWidget", { Name = "SignUp_c", ContextName = "SignUp" }, { node("StackPanel", { Name = "ScreenContainer" }, {
    text("Log in", "Title"), text("Email", "Email"), node("ls.LSTextBox", { Name = "EmailEdit", Text = "" }),
    text("Password", "Password"), password, node("ls.LSButton", { Name = "LoginBtn" }, { text("Log in") }) }) })
signUpPad.props.FocusedElement = password
canvas.children = { hotbar, signUpPad }
snapshot = assert(Host.snapshot())
check(snapshot.follow and snapshot.key == "SignUp" and snapshot.focusKey == "field/PasswordEdit"
    and entry(snapshot, "field/PasswordEdit").label == "Password", "the pad's sign-up is followed, on the box in focus")
fresh(); Nav.start(); tick()
check(has(last(), "Password") and quiet(), "opening says the box and presses nothing: " .. last())
for _, said in ipairs(spoken) do check(not has(said.text, "hunter2"), "the password is never said: " .. said.text) end
Nav.stop()

-- A pad page a panel names is read only when CONTROLLER lists it too: Report_c and SignUp_c were
-- written and documented, and silent.
do
    local file = assert(io.open(root .. "/lua/a11y-graph-panels.lua", "rb"))
    local source, pages = file:read("a"), 0
    file:close()
    for name in source:gmatch('pad = "([%w_]+)"') do
        pages = pages + 1
        check(PanelsGraph.CONTROLLER[name], name .. " is a panel's pad page and not in CONTROLLER")
    end
    check(pages > 15, "the panels' pad pages are found in the source: " .. pages)
end
canvas.children = {}
print("graph-follow-panels: " .. checks .. " checks passed")
