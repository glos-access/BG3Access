-- The action bar screen (lua/a11y-graph-combat.lua) over a fake HotBar view model shaped like
-- HotBar.xaml and the live dump in docs/combat.md "The game's action bar".
local root = assert(arg[1])
local CombatGraph = assert(loadfile(root .. "/lua/a11y-graph-combat.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

local ran = {}
local function cmd(name) return { Execute = function(_, arg) ran[#ran + 1] = { name, arg } end } end
local function slot(name, props)
    props = props or {}
    return { CanUse = props.canUse ~= false, HotKey = props.key, SlotType = props.type or "Spell", SlotIndex = props.index,
        Content = { Name = name, PrototypeID = props.id or name, MainCost = props.cost, TargetingType = props.target,
            CostSummary = {}, SpellUpcast = {} } }
end
local events = {
    { EventName = "UIEndTurn", Caption = "End turn", Shortcut = "Space" },
    { EventName = "ToggleWeaponSet", Caption = "Switch weapon set", Shortcut = "F" },
    { EventName = "ToggleInventory", Caption = "Character Sheet", Shortcut = "I" },
}
local pcp = {
    KeyboardHotBars = {
        { HotBarType = "CommonHotBar", SlotList = { slot("Jump", { key = "CTRL + Z", cost = "BonusAction", index = 0 }) } },
        { HotBarType = "ClassHotBar", SlotList = { slot("Sacred Flame", { cost = "Action", target = "Target" }) } },
        { HotBarType = "ItemHotBar", SlotList = { slot("Potion", { type = "Item" }) } },
        { HotBarType = "FixedSideBar", SlotList = {} },
        { HotBarType = "CustomHotBar", SlotList = {} },
    },
    Interrupts = { { Name = "Opportunity Attack", Enabled = true } },
    HasRangedSetActive = false, HotBarUnlocked = false, CanEndTurn = true,
}
local model = {
    CurrentPlayer = {
        SelectedCharacter = { EntityUUID = "tav", PlayerCharacterProperties = pcp,
            Stats = { ClassList = { { ClassDisplayName = "Cleric" } } },
            Equipment = { MeleeMainHand = { Item = { Name = "Mace" } } } },
        UIData = { InputEvents = events, MovementResourceCostPreview = { Value = 9 },
            ActionResourcesCostPreview = { { ActionResource = { Name = "Action point" }, Value = 1, MaxValue = 1 },
                { ActionResource = { Name = "Channel Divinity", Value = 1.0, MaxValue = 2.0 }, Value = 1.0 },
                -- Spell slot boxes carry no name, only their level (HotBar.xaml's Roman numeral).
                { ActionResource = { TypeId = "SpellSlot", Level = 2, Value = 1.0, MaxValue = 2.0 } },
                { ActionResource = { TypeId = "SpellSlot", Level = 1, Value = 0.0, MaxValue = 4.0 } },
                { ActionResource = { TypeId = "WarlockSpellSlot", Level = 1, Value = 1.0, MaxValue = 1.0 } },
                -- A level the character has none of: listed by the game with a maximum of 0.
                { ActionResource = { TypeId = "SpellSlot", Level = 8, Value = 0.0, MaxValue = 0.0 } } } },
    },
    CurrentShownDeck = { HotBarType = "InvalidHotBar" }, IsShowingCustomDeck = false,
    UseSlotCommand = cmd("UseSlotCommand"), EndTurn = cmd("EndTurn"), SetCurrentShownDeckCommand = cmd("SetCurrentShownDeckCommand"),
    SetIsShowingCustomDeckCommand = cmd("SetIsShowingCustomDeckCommand"), SwitchWeaponSetCommand = cmd("SwitchWeaponSetCommand"),
    LockHotBarCommand = cmd("LockHotBarCommand"), FilterActionResourceCommand = cmd("FilterActionResourceCommand"),
    CustomEvent = cmd("CustomEvent"), UseMeleeWeaponCommand = cmd("UseMeleeWeaponCommand"),
}
-- The visible named controls; FleeButton is absent (hidden), EndTurnButton is shown.
local controls = {}
for _, name in ipairs({ "ClassIcon", "HotBarLevelUpButton", "MeleeWeapon", "MeleeToggle", "RangedToggle", "EndTurnButton", "LockHotbarButton",
    "HotbarDeckButton_Common", "HotbarDeckButton_Class", "HotbarDeckButton_Custom", "HotbarDeckButton_Passives" }) do
    local control = { Name = name, IsEnabled = true }
    -- A section tab is a ListBoxItem holding the LSButton whose Click triggers run its command.
    if name:find("^HotbarDeckButton") then control.controls = { { Type = "ls.LSButton", Name = name .. "/button" } } end
    if name == "ClassIcon" or name == "HotBarLevelUpButton" then control.Type = "ls.LSButton" end
    controls[#controls + 1] = control
end
-- The reactions line and the resource buttons (an LSButton per ActionResourcesCostPreview entry).
controls[#controls + 1] = { Name = "ReactionsLineBtn", Type = "ls.LSButton", IsEnabled = true }
controls[#controls + 1] = { Name = "ActionResourcesList", IsEnabled = true, controls = {
    { Type = "ls.LSButton", Name = "resource/button", DataContext = model.CurrentPlayer.UIData.ActionResourcesCostPreview[1] } } }
local widget = { object = { DataContext = model, controls = controls }, name = "HotBar" }
local ui = {
    read = function(o, k) if type(o) == "table" then return o[k] end end,
    text = function(v)
        if type(v) ~= "string" then return nil end
        if v:find("^h%x+g") then return "tr:" .. v:sub(1, 9) end
        return v
    end,
    walk = function(r, visit) for _, c in ipairs(r.controls or {}) do visit(c) end end,
    named = function(r, wanted, _, _, found)
        for _, c in ipairs(r.controls or {}) do if wanted[c.Name] and not found[c.Name] then found[c.Name] = c end end
        return found
    end,
    press = function(control) ran[#ran + 1] = { "click", control.Name }; return true end,
    translate = function(_, fallback) return fallback end,
    format = function(_, fallback, ...) return string.format(fallback, ...) end,
    speak = function() end,
}
local G = CombatGraph.new(ui)
local snapshot, bindings = G.inspect(widget)
check(snapshot, "the screen builds")
local byKey, stops, order = {}, {}, {}
for _, e in ipairs(snapshot.entries) do
    byKey[e.key] = e
    if not stops[e.stop] then stops[e.stop] = true; order[#order + 1] = e.stop end
end
check(table.concat(order, ",") == "character,weapons,actions,resources,turn",
    "stops follow the bar left to right: " .. table.concat(order, ","))
-- The class icon says the game's own tooltip, the ToggleInventory caption and key, not the
-- portrait's "Double-click to centre the camera" (heard 2026-12-13).
check(byKey["character/sheet"].label == "Character Sheet, I", "the sheet button: " .. byKey["character/sheet"].label)
-- The level-up button is listed while the game shows it, after the sheet, with the game's text.
check(byKey["character/levelup"] and byKey["character/levelup"].label == "tr:he3ccedd0"
    and snapshot.entries[1].key == "character/sheet" and snapshot.entries[2].key == "character/levelup",
    "the level-up button follows the sheet")
check(byKey["character/movement"].label == "9.0 m movement", "movement left: " .. byKey["character/movement"].label)
check(byKey["weapons/MeleeWeapon"].label == "Mace" and byKey["weapons/RangedWeapon"] == nil, "only the shown weapon buttons")
check(byKey["weapons/set"].label == "Switch weapon set, F" and byKey["weapons/set"].value == false,
    "a switch takes the game's caption and shortcut")

-- Actions: a zone per bar with the game's titles; the side bar joins Common.
local jump, flame = byKey["slot/CommonHotBar/Jump"], byKey["slot/ClassHotBar/Sacred Flame"]
-- Space on an action opens the game's card: the LSTooltip on the slot's contentContainer,
-- found by the slot it is bound to (2026-11-30: Rage said "No tooltip" three times).
local jumpSlot = bindings[jump.key].slot
local card = { Name = "contentContainer", DataContext = jumpSlot, ToolTip = {} }
controls[#controls + 1] = card
check(bindings[jump.key].findTooltip and bindings[jump.key].findTooltip() == card, "an action's tooltip is its slot's own card")
table.remove(controls)
check(bindings["character/sheet"].tooltipControl and bindings["weapons/MeleeWeapon"].tooltipControl,
    "the bar's buttons carry the control the game hangs their tooltip on")
check(not byKey["sections/ClassHotBar"] and not byKey["sections/CustomHotBar"] and not stops.sections,
    "with every bar shown there is no Sections stop: the bars are zones of the actions")
check(jump.region == "zone/CommonHotBar" and flame.region == "zone/ClassHotBar", "slots carry their bar's zone")
check(snapshot.regionTitles["zone/CommonHotBar"] == "tr:haf48b625" and snapshot.regionTitles["zone/ClassHotBar"] == "Cleric",
    "zone titles are the game's tab names (class tab = class name)")
check(jump.label == "Jump, bonus action, key CTRL + Z", "slot label with the game's key: " .. jump.label)
-- What an action aims at is not said, whatever its kind: the game shows neither a word nor an icon
-- for it, and "targets a creature" was wrong for area spells (Grease, Faerie Fire). Its cost stays,
-- and the combat host's groundOnly, which aiming needs, is not asked for the row.
do
    local bar = pcp.KeyboardHotBars[1].SlotList
    local saved = bar[1]
    local kinds = { Jump = "Projectile", Grease = "Target", ["Burning Hands"] = "Zone", Shield = "Shout", ["Misty Step"] = "Teleportation" }
    local n = 0
    for name, kind in pairs(kinds) do n = n + 1; bar[n] = slot(name, { cost = "Action", target = kind }) end
    _G.WorldUI = { combatHost = { groundOnly = function() error("the row asks what the spell aims at") end } }
    local labels = {}
    for _, e in ipairs(G.inspect(widget).entries) do labels[e.key] = e.label end
    _G.WorldUI = nil
    for i = n, 1, -1 do bar[i] = nil end
    bar[1] = saved
    for name in pairs(kinds) do
        local label = labels["slot/CommonHotBar/" .. name]
        check(label == name .. ", action", "name and cost, no word for the target: " .. tostring(label))
    end
end
check(byKey["slot/CustomHotBar/empty"] and byKey["slot/CustomHotBar/empty"].region == "zone/CustomHotBar",
    "the empty Custom bar is still a zone")
check(snapshot.initialKey == "slot/CommonHotBar/Jump", "focus starts on the first action")

-- Buttons run the command their click runs, and Enter reaches them: the keyboard presses only a
-- row marked activate (a11y-graph-nav), which the sections missed (heard 2026-11-30).
local unpressable
for _, row in ipairs(snapshot.entries) do
    if not row.activate and row.role ~= "Text" then unpressable = row.key end
end
check(byKey["turn/EndTurnButton"].activate and not unpressable,
    "every row with a command answers Enter: " .. tostring(unpressable))
check(G.perform(bindings["turn/EndTurnButton"], "activate") and ran[#ran][1] == "EndTurn", "End turn runs EndTurn")
check(byKey["turn/EndTurnButton"].label == "End turn, Space", "End turn is the game's caption")
check(byKey["turn/FleeButton"] == nil, "a hidden button is not listed")
-- Enter on a section clicks the tab's own button: the game's Click triggers choose the command
-- and its enum parameter (a Lua string to SetCurrentShownDeckCommand was refused, 2026-11-30).
check(not byKey["options/lock"] and not stops.options, "the bar's lock and rows are not listed: they only serve the mouse and the eye")
check(byKey["reactions/1/Opportunity Attack"].value == true, "reactions with their state")
check(byKey["reactions/1/Opportunity Attack"].stop == "resources" and not stops.reactions,
    "the reactions are rows of the Resources part, not a part of their own")
G.perform(bindings["resources/1/Action point"], "activate")
check(ran[#ran][1] == "click" and ran[#ran][2] == "resource/button",
    "a resource clicks its own button: the game's triggers filter or show all again")
-- The class icon and the reactions line are the game's buttons too (CustomEvent with a Lua
-- string opened nothing, 2026-11-30).
check(G.perform(bindings["character/sheet"], "activate") and ran[#ran][2] == "ClassIcon", "the class icon opens the sheet by its click")
check(G.perform(bindings["character/levelup"], "activate") and ran[#ran][2] == "HotBarLevelUpButton",
    "the level-up button starts the level-up by its click")
check(G.perform(bindings["reactions/1/Opportunity Attack"], "activate") and ran[#ran][2] == "ReactionsLineBtn"
    and byKey["reactions/1/Opportunity Attack"].role == "Button",
    "a reaction row opens the reactions page through the bar's reactions line")
check(byKey["resources/1/Action point"].label == "Action point, 1 of 1 left", "resource left of max, in words")
check(byKey["resources/slots/SpellSlot"] and byKey["resources/slots/SpellSlot"].label
        == "Spell Slots, level 1, 0 of 4 left, level 2, 1 of 2 left",
    "every spell slot level in one row, lowest first: " .. tostring(byKey["resources/slots/SpellSlot"] and byKey["resources/slots/SpellSlot"].label))
check(byKey["resources/slots/WarlockSpellSlot"] and byKey["resources/slots/WarlockSpellSlot"].label == "Warlock Spell Slots, level 1, 1 of 1 left",
    "a warlock's pact slots in a row of their own")
do
    local counters = 0
    for key in pairs(byKey) do if key:find("^resources/") then counters = counters + 1 end end
    check(counters == 4, "two counters and two slot rows, no row per level box: " .. counters)
end
check(byKey["resources/2/Channel Divinity"].label == "Channel Divinity, 1 of 2 left",
    "the maximum from the resource itself, whole counts without a decimal: " .. byKey["resources/2/Channel Divinity"].label)
-- The filtering resource says so, as the game marks its button: the bar's filter is its Name.
model.CurrentSingleHotbarFilter = "Channel Divinity"
model.SingleHotBar = { HotBarType = "CommonHotBar", SlotList = {} }
do
    local filtered = {}
    for _, e in ipairs(G.inspect(widget).entries) do filtered[e.key] = e end
    check(filtered["resources/2/Channel Divinity"].label == "Channel Divinity, 1 of 2 left, filter on"
        and filtered["resources/1/Action point"].label == "Action point, 1 of 1 left",
        "the filtering resource row says filter on, the others do not")
end
model.CurrentSingleHotbarFilter = nil; model.SingleHotBar = nil

-- The actions list follows the bar's filter (heard 2026-11-30: Class picked, all still listed).
local function slotsOf(s)
    local out = {}
    for _, e in ipairs(s.entries) do if e.stop == "actions" and e.role ~= "Text" then out[#out + 1] = e.key end end
    return table.concat(out, ",")
end
model.CurrentShownDeck = { HotBarType = "ClassHotBar" }
local filtered = assert(G.inspect(widget))
local filteredKeys = {}
for _, e in ipairs(filtered.entries) do filteredKeys[e.key] = e end
check(slotsOf(filtered) == "slot/ClassHotBar/Sacred Flame" and filteredKeys["sections/ClassHotBar"].selected,
    "a section picked lists only its actions: " .. slotsOf(filtered))
-- While a section is picked the stop is there, to show all again. Enter on a section clicks the
-- tab's own button: the game's Click triggers choose the command and its enum parameter (a Lua
-- string to SetCurrentShownDeckCommand was refused, 2026-11-30).
do
    local _, picked = G.inspect(widget)
    check(filteredKeys["sections/ClassHotBar"].activate and G.perform(picked["sections/ClassHotBar"], "activate")
        and ran[#ran][1] == "click" and ran[#ran][2] == "HotbarDeckButton_Class/button",
        "Enter on the picked section clicks the tab's button, which shows all again")
    G.perform(picked["sections/CommonHotBar"], "activate")
    check(ran[#ran][2] == "HotbarDeckButton_Common/button", "another tab clicks its own button")
    G.perform(picked["sections/CustomHotBar"], "activate")
    check(ran[#ran][2] == "HotbarDeckButton_Custom/button", "the Custom tab clicks its button")
    check(filteredKeys["sections/PassivesHotBar"] and not filteredKeys["sections/PassivesHotBar"].selected,
        "Passives is selected by IsShowingPassivesDeck, not by the shown deck")
end
pcp.PassivesHotBar = { HotBarType = "PassivesHotBar", SlotList = { slot("Rage Passive", { type = "Passive" }) } }
model.IsShowingPassivesDeck = true
check(slotsOf(assert(G.inspect(widget))) == "slot/PassivesHotBar/Rage Passive", "Passives lists the passives deck only")
do
    local passive = pcp.PassivesHotBar.SlotList[1]
    passive.Content = { Name = "Non-Lethal Attacks", PassiveName = "NonLethal" }
    local key = "slot/PassivesHotBar/NonLethal"
    local function state()
        local hud, actions = G.inspect(widget)
        for _, row in ipairs(hud.entries) do
            if row.key == key then return row.value, actions[key] end
        end
        error("passive lost its key")
    end
    check(state() == nil, "an unreadable passive state is not announced as off")
    CombatGraph.open = true
    local aimed = false
    _G.WorldUI = { combat = { chose = function() aimed = true end } }
    for _, active in ipairs({ false, true }) do
        passive.IsActive = active
        local value, action = state()
        local count = #ran
        check(value == active and G.perform(action, "activate", key), "Enter operates the passive")
        check(#ran == count + 1 and ran[#ran][2] == passive and CombatGraph.open and not aimed,
            "toggle once and stay in the bar without aiming")
        check(state() == active, "command dispatch alone does not change the reported state")
        passive.IsActive = not active
        check(state() == not active, "read the game's delayed answer on the same row")
    end
    _G.WorldUI = nil
end
model.IsShowingPassivesDeck = false; model.CurrentShownDeck = { HotBarType = "InvalidHotBar" }
model.CurrentSingleHotbarFilter = "Action point"
model.SingleHotBar = { HotBarType = "CommonHotBar", SlotList = { slot("Sacred Flame", { cost = "Action" }) } }
local single = assert(G.inspect(widget))
check(slotsOf(single) == "slot/SingleHotBar/Sacred Flame" and single.regionTitles["zone/SingleHotBar"] == "Action point",
    "a resource filter lists the game's filtered bar under the resource's name: " .. slotsOf(single))
model.CurrentSingleHotbarFilter = nil; model.SingleHotBar = nil
check(slotsOf(assert(G.inspect(widget))):find("slot/CommonHotBar/Jump", 1, true), "no filter: every bar again")

-- A slot readies its action and closes the screen.
CombatGraph.open = true
local chosen
_G.WorldUI = { combat = { chose = function(spell, name) chosen = { spell = spell, name = name } end } }
check(G.perform(bindings[jump.key], "activate") and ran[#ran][1] == "UseSlotCommand" and CombatGraph.open == false,
    "Enter on a slot readies it")
check(chosen and chosen.spell ~= "" and chosen.name, "and the combat layer remembers the choice")
_G.WorldUI = nil
-- An action goes on a number key through the world host's request, with its bar and slot as the
-- server knows them (Common = 0); the bar's own slots, not the variants deck, offer it.
do
    local asked
    _G.WorldUI = { host = { hotkey = function(bar, slotIndex, number, name, action, character)
        asked = { bar = bar, slot = slotIndex, number = number, name = name, action = action, character = character }; return true end } }
    check(jump.assignKey and G.perform(bindings[jump.key], "assign", jump.key, 3) and asked and asked.bar == 0 and asked.slot == 0
        and asked.number == 3 and asked.name == "Jump", "an action is asked onto number key 3 with its bar and slot")
    check(asked.action and asked.action ~= "", "and with its own id, for the server to find it again: " .. tostring(asked.action))
    check(asked.character == "tav", "and for the character whose bar it is: " .. tostring(asked.character))
    -- A change of character with the bar open (F2): the bar read again is the new character's,
    -- and its actions go on the new character's keys, not the one selected before (review of #5).
    local selected = model.CurrentPlayer.SelectedCharacter
    model.CurrentPlayer.SelectedCharacter = setmetatable({ EntityUUID = "gale" }, { __index = selected })
    local galeSnapshot, galeBindings = assert(G.inspect(widget))
    local galeJump
    for _, e in ipairs(galeSnapshot.entries) do if e.key == "slot/CommonHotBar/Jump" then galeJump = e end end
    check(galeJump and G.perform(galeBindings[galeJump.key], "assign", galeJump.key, 2) and asked.character == "gale",
        "after a change of character the action goes on the new character's bar: " .. tostring(asked.character))
    model.CurrentPlayer.SelectedCharacter = selected
    -- A passive has no PrototypeID: it is named to the server by its PassiveName, the string
    -- the server's element holds (review of #5: it went unnamed and the slot was taken as asked).
    local commonList = pcp.KeyboardHotBars[1].SlotList
    local passive = slot("Non-Lethal Attacks", { type = "Passive", index = 1 })
    passive.Content.PrototypeID, passive.Content.PassiveName = nil, "NonLethal"
    commonList[#commonList + 1] = passive
    local withPassive, passiveBindings = assert(G.inspect(widget))
    local passiveEntry
    for _, e in ipairs(withPassive.entries) do
        if passiveBindings[e.key] and passiveBindings[e.key].slot == passive then passiveEntry = e end
    end
    check(passiveEntry and G.perform(passiveBindings[passiveEntry.key], "assign", passiveEntry.key, 4) and asked.action == "NonLethal",
        "a passive is named by its PassiveName: " .. tostring(asked and asked.action))
    -- Its switch is said, on or off as the game marks the slot, and pressing it keeps the bar
    -- open, where the new state is heard; an action's own mark (readied) is no switch.
    check(passiveEntry.value == nil, "a switch the game gives no state for says none")
    passive.IsActive, commonList[1].IsActive = true, true
    local function barRow(wanted)
        local shown, itsBindings = assert(G.inspect(widget))
        for _, e in ipairs(shown.entries) do if itsBindings[e.key] and itsBindings[e.key].slot == wanted then return e, itsBindings[e.key] end end
    end
    local switch, switchBinding = barRow(passive)
    check(switch.value == true and barRow(commonList[1]).value == nil, "a passive switched on says so, a readied action does not")
    CombatGraph.open = true
    check(G.perform(switchBinding, "activate", switch.key) and ran[#ran][1] == "UseSlotCommand" and CombatGraph.open == true,
        "pressing the switch leaves the bar open")
    passive.IsActive = false
    check(barRow(passive).value == false and barRow(passive).key == switch.key, "switched off, the same row says off")
    commonList[1].IsActive = nil
    commonList[#commonList] = nil
    -- A bar that does not say whose it is asks nothing.
    local unnamed = bindings[jump.key].hotbar.character
    bindings[jump.key].hotbar.character = nil; asked = nil
    check(not G.perform(bindings[jump.key], "assign", jump.key, 3) and not asked, "a bar of no known character asks nothing")
    bindings[jump.key].hotbar.character = unnamed
    _G.WorldUI = nil
    check(not G.perform(bindings[jump.key], "assign", jump.key, 3), "with no world host nothing is asked and the key says so")
    -- The same action sitting on a number key says that key on its own bar too.
    local customBar = pcp.KeyboardHotBars[5]
    customBar.SlotList = { slot("Jump", { key = "1", index = 0 }) }
    local withKey = assert(G.inspect(widget))
    local found
    for _, e in ipairs(withKey.entries) do if e.key == "slot/CommonHotBar/Jump" then found = e end end
    check(found and found.label:find("key 1", 1, true), "an action on a number key names it: " .. tostring(found and found.label))
    -- The key after 0 is named as the world host names it in its answer, on both bars.
    _G.WorldUI = { host = { numberKeyName = function(number) return number == 11 and "ß" or tostring(number) end } }
    customBar.SlotList = { slot("Jump", { key = "-", index = 0 }) }
    withKey = assert(G.inspect(widget))
    local onCustom
    for _, e in ipairs(withKey.entries) do
        if e.key == "slot/CommonHotBar/Jump" then found = e elseif e.key == "slot/CustomHotBar/Jump" then onCustom = e end
    end
    check(found and found.label:find("key ß", 1, true) and onCustom and onCustom.label:find("key ß", 1, true),
        "the bar and the answer name the key the same way: " .. tostring(found and found.label))
    _G.WorldUI = nil
    customBar.SlotList = {}
end
-- The pad's action radial: the graph follows the slot under the stick (ActionRadials.Tag), on
-- the page the stick last moved on (HotBarList.Tag), each slot said as the bar says it.
do
    local rage = slot("Rage", { cost = "BonusAction", target = "Shout" })
    rage.Content.Description = "Enter a rage."
    local bolt = slot("Fire Bolt", { cost = "Action", target = "Target", canUse = false })
    bolt.Content.CostSummary = { { Name = "Action point", Value = 0, MaxValue = 1 } }
    local potion = slot("Potion", { type = "Item" }); potion.Content.Count = 3
    local empty = { CanUse = false, SlotType = "None" }
    -- The page (an ls.PageView) has its bar as DataContext and starts at its StartIndex; the bar
    -- list's SelectedIndex is never set in the game (live 2026-12-21), so it is left out here.
    local page = { ItemsSource = { rage, bolt, potion, empty }, StartIndex = 12,
        DataContext = { HotBarType = "ClassHotBar", NumberOfBars = 2 } }
    local hotBarList = { Name = "HotBarList", Tag = page,
        ItemsSource = { { HotBarType = "ClassHotBar" }, { HotBarType = "CommonHotBar" }, { HotBarType = "ItemHotBar" } } }
    local radialRoot = { Name = "ActionRadials", DataContext = model, Tag = bolt, controls = { hotBarList } }
    check(CombatGraph.CONTROLLER.ActionRadials == true, "the radial is a followed controller screen")
    local radial, radialBindings = G.inspect({ object = radialRoot, name = "HotBar" })
    check(radial and radial.key == "CombatRadial" and #radial.entries == 4, "the radial lists the page's slots")
    check(radial.title == "Cleric, page 2 of 2",
        "the title names the page the shoulder buttons turn to, not the wheel: " .. tostring(radial and radial.title))
    check(radial.entries[1].label == "Rage, bonus action", "a slot is said as on the bar: " .. radial.entries[1].label)
    check(radial.entries[2].label:find("^unavailable, Fire Bolt, needs Action point, action"), "an unavailable slot says why: " .. radial.entries[2].label)
    -- A spell slot's cost has no name of its own: the game's word for it, not its kind.
    bolt.Content.CostSummary = { { TypeId = "WarlockSpellSlot", Value = 0, MaxValue = 1 } }
    check(assert(G.inspect({ object = radialRoot, name = "HotBar" })).entries[2].label:find("needs Warlock Spell Slot", 1, true), "a missing pact slot by the game's name")
    bolt.Content.CostSummary = { { Name = "Action point", Value = 0, MaxValue = 1 } }
    -- A passive's switch is said on the wheel as on the bar.
    rage.SlotType, rage.IsActive = "Passive", false
    check(assert(G.inspect({ object = radialRoot, name = "HotBar" })).entries[1].value == false, "a passive on the wheel says it is off")
    rage.SlotType, rage.IsActive = "Spell", nil
    radial, radialBindings = G.inspect({ object = radialRoot, name = "HotBar" })
    check(radial.entries[3].label == "Potion, 3 left" and radial.entries[4].label == "", "items say how many; empty slots stay in place, silent")
    check(radial.focusKey == "radial/2" and radial.noGameFocus, "the focus is the slot under the stick")
    check(radialBindings["radial/1"].description == "Enter a rage.", "the description waits for the tooltip reader")
    check(not G.perform(radialBindings["radial/1"], "activate"), "the game uses the slot, not the graph")
    radialRoot.Tag = nil
    -- The game frees the slot the stick left: reading it again is an error (live 2026-12-03).
    setmetatable(bolt, { __index = function() error("BaseComponent whose lifetime has expired") end })
    for key in pairs(bolt) do bolt[key] = nil end
    radial = G.inspect({ object = radialRoot, name = "HotBar" })
    check(radial.focusKey == "radial/2" and radial.entries[2].label:find("^unavailable, Fire Bolt, needs Action point"),
        "between two slots the last reading stands, without touching the slot the game freed")
    hotBarList.Tag = nil; radialRoot.Tag = rage
    radial = G.inspect({ object = radialRoot, name = "HotBar" })
    check(#radial.entries == 1 and radial.focusKey == "radial/1", "without the page, the slot under the stick alone")
    check(radial.title == false, "and no page to name: no title, never the graph's \"Main menu\"")
end
-- A on a spell with variants (Befehlen) or levels: the game draws SingleBar in the pages' place,
-- its slots the model's SingleHotBar, titled by RadialTypeText (2026-12-21: read as one unnamed
-- slot, the d-pad dead). The d-pad walks it and A uses the variant reached.
do
    local halt = slot("Command: Halt", { cost = "Action", target = "Target" })
    local flee = slot("Command: Flee", { cost = "Action", target = "Target" })
    local blank = { CanUse = false, SlotType = "None" }
    local hidden = { Name = "HotBarList", Tag = { ItemsSource = { slot("Rage") } } }
    local wheelModel = setmetatable({ SingleHotBar = { SlotList = { halt, flee, blank } }, IsShowingAContainerWithVariants = true },
        { __index = model })
    local items = {}
    for _, s in ipairs({ halt, flee, blank }) do items[#items + 1] = { Type = "ls.LSRadialListItem", DataContext = s } end
    local root = { Name = "ActionRadials", DataContext = wheelModel, Tag = halt, controls = {
        { Name = "SingleBar", controls = items }, { Name = "RadialTypeText", Text = "Select Variant" }, hidden } }
    local K = CombatGraph.new(ui)
    local wheel, wheelBindings = K.inspect({ object = root, name = "HotBar" })
    check(wheel and wheel.title == "Select Variant", "the variants wheel says the game's own title: " .. tostring(wheel and wheel.title))
    check(#wheel.entries == 2 and wheel.entries[1].label:find("^Command: Halt") and wheel.entries[2].label:find("^Command: Flee"),
        "its variants are listed, the empty slot left out, not the page behind it")
    check(wheel.padBrowse == "slots" and wheel.padUse, "the d-pad walks the variants")
    ran = {}
    check(wheelBindings["radial/2"].use() == true and ran[1] and ran[1][1] == "UseSlotCommand" and ran[1][2] == flee,
        "A uses the variant the d-pad reached, through the game's own UseSlotCommand")
    -- The variant taken, the game shows its levels in the same SingleHotBar, as many slots, the
    -- stick let go: another screen, never the variants held over, even before its title is drawn.
    root.Tag = nil
    wheelModel.IsShowingAContainerWithVariants, wheelModel.IsSelectingUpcastedSpell = false, true
    root.controls[2].Text = nil
    local levels = K.inspect({ object = root, name = "HotBar" })
    check(levels.context ~= wheel.context, "the levels wheel after the variants is a screen of its own")
    root.controls[2].Text = "Select Spell Slot Level"
    local titled = K.inspect({ object = root, name = "HotBar" })
    check(titled.title == "Select Spell Slot Level" and titled.context == levels.context,
        "its title drawn a frame later keeps it the same screen")
    root.Tag = halt
    wheelModel.IsShowingAContainerWithVariants, wheelModel.IsSelectingUpcastedSpell = true, nil
    -- Back on the pages (the wheel closed): the variants' reading is not held for the pages.
    root.Tag = nil
    wheelModel.SingleHotBar = { SlotList = {} }
    root.controls = { hidden }
    local pages = K.inspect({ object = root, name = "HotBar" })
    check(pages and pages.entries[1].label:find("^Rage"), "the pages come back at once, not the variants held over")
end
-- No game object is kept between reads: the extender ends its lifetime with the tick that
-- fetched it (2026-12-09, every read of the bar failed on a kept control). Every whole read
-- walks for the named controls; the host's refresh rule reads the bar's mark between whole
-- reads, from the live widget it hands in: what the turn spends changes it, a filter has none.
do
    local walks = 0
    local counting = setmetatable({ named = function(r, ...)
            if r == widget.object then walks = walks + 1 end
            return ui.named(r, ...)
        end }, { __index = ui })
    local K = CombatGraph.new(counting)
    local first = K.inspect(widget)
    local second = K.inspect(widget)
    check(walks == 2 and #second.entries == #first.entries, "every read walks for the named controls: " .. walks .. " walks")
    local marked = K.inspect(widget)
    local before = marked.mark(widget)
    check(type(before) == "string" and marked.mark(widget) == before, "the bar has a mark, the same while nothing changes")
    local preview = model.CurrentPlayer.UIData.ActionResourcesCostPreview[1]
    preview.Value = 0
    check(marked.mark(widget) ~= before, "an action point spent changes the mark")
    preview.Value = 1
    -- The mark reads the model of the widget it is handed, not the one it was made from.
    local kept = widget.object.DataContext
    widget.object.DataContext = setmetatable({ CurrentSingleHotbarFilter = "Action point" }, { __index = kept })
    check(marked.mark(widget) == nil, "the mark reads the live widget's model")
    widget.object.DataContext = kept
    model.CurrentSingleHotbarFilter = "Action point"
    model.SingleHotBar = { HotBarType = "CommonHotBar", SlotList = { slot("Sacred Flame", { cost = "Action" }) } }
    walks = 0
    local filtered = K.inspect(widget)
    K.inspect(widget)
    check(filtered.mark == nil and marked.mark(widget) == nil and walks == 2,
        "a filtered bar has no mark and walks on every read, as before")
    model.CurrentSingleHotbarFilter = nil; model.SingleHotBar = nil
end
-- A spell with variants (Knowledge of the Ages): Enter clicks the slot as for any action, but
-- the bar stays open; once the game shows the variants deck the cursor lands on the first
-- variant, Escape is the deck's own close button, and back on the bar the cursor lands on the
-- spell again. Nothing is said of its own: the cursor's move is said as any move is.
do
    local knowledge = slot("Knowledge of the Ages", { id = "Shout_KnowledgeOfTheAges", cost = "Action" })
    knowledge.Content.SpellVariants = { {}, {} }
    local classBar = pcp.KeyboardHotBars[2]
    classBar.SlotList[#classBar.SlotList + 1] = knowledge
    local K = CombatGraph.new(ui)
    CombatGraph.open = true
    local bar, keys = K.inspect(widget)
    local spellKey = "slot/ClassHotBar/Shout_KnowledgeOfTheAges"
    check(bar.landKey == nil and keys[spellKey], "the spell is an action like any")
    check(K.perform(keys[spellKey], "activate", spellKey) and CombatGraph.open == true,
        "Enter on a spell with variants keeps the bar open")
    local deck = K.inspect(widget)
    check(deck.landKey == nil, "nothing to land on before the game shows the variants")
    model.IsShowingAContainerWithVariants = true
    model.SingleHotBar = { HotBarType = "InvalidHotBar", SlotList = {
        slot("Knowledge of the Ages: Charisma", { id = "Shout_KnowledgeOfTheAges_Charisma" }),
        slot("Knowledge of the Ages: Wisdom", { id = "Shout_KnowledgeOfTheAges_Wisdom" }) } }
    local close = { Name = "CloseFilterBtn", Type = "ls.LSButton", IsEnabled = true }
    controls[#controls + 1] = close
    local shown, shownKeys = K.inspect(widget)
    local listed = {}
    for _, e in ipairs(shown.entries) do if e.stop == "actions" then listed[#listed + 1] = e.key end end
    check(#listed == 2 and shown.landKey == "slot/SingleHotBar/Shout_KnowledgeOfTheAges_Charisma",
        "the variants are the actions, and the cursor lands on the first: " .. tostring(shown.landKey))
    check(shown.regionTitles["zone/SingleHotBar"] == nil, "the variants carry no title of their own")
    check(K.inspect(widget).landKey == nil, "it lands once; the player walks on from there")
    -- A variant is an action: Enter readies it and the bar closes for aiming, though the deck is
    -- still open (2026-12-09: the open deck was taken for a spell with variants, and every
    -- variant put the cursor back on the first).
    local variantKey = "slot/SingleHotBar/Shout_KnowledgeOfTheAges_Wisdom"
    check(K.perform(shownKeys[variantKey], "activate", variantKey) and CombatGraph.open == false
        and K.inspect(widget).landKey == nil, "Enter on a variant readies it and closes the bar")
    CombatGraph.open = true
    check(shown.back == "closeVariants" and K.perform(shownKeys.closeVariants, "activate") and ran[#ran][2] == "CloseFilterBtn",
        "Escape presses the deck's own close button")
    table.remove(controls)
    model.IsShowingAContainerWithVariants = nil; model.SingleHotBar = nil
    local back = K.inspect(widget)
    check(back.landKey == spellKey and back.back == "close", "back on the bar, the cursor lands on the spell again")
    table.remove(classBar.SlotList)
end
-- The turn order in a fight: the hourglass on one of ours in a shared turn is in its row, and
-- its ending changes the bar's mark; which one is selected is not (F1 to F4 said "not
-- selected" on the row the cursor stood on).
do
    local fight = { inCombat = true, actor = { id = "tav", name = "Tav" }, resources = {}, acting = { "Tav" } }
    local order = { { name = "Tav", selected = true, current = true, health = { hp = 20, max = 30 } },
        { name = "Gale", ended = true, undo = true, health = { hp = 8, max = 8 } } }
    _G.WorldUI = { combatHost = { state = function() return fight end, order = function() return order end } }
    local inFight = assert(G.inspect(widget))
    local rows = {}
    for _, e in ipairs(inFight.entries) do if e.stop == "order" then rows[#rows + 1] = e end end
    check(#rows == 2 and rows[1].label == "Tav, acting now, 20 of 30 health" and rows[1].selected == nil
        and rows[2].label == "Gale, turn ended, can be taken back, 8 of 8 health",
        "the turn order rows: " .. tostring(rows[1] and rows[1].label) .. " | " .. tostring(rows[2] and rows[2].label))
    local before = inFight.mark(widget)
    order[2].undo = false
    check(inFight.mark(widget) ~= before, "an ending that can no longer be taken back changes the mark")
    _G.WorldUI = nil
end
-- Why an action is unavailable, in the game's words: the lines of the slot's tooltip, which the game
-- makes on CreateFocusedTooltipDataCommand (HotBar's own view model; the pad's wheel runs it and draws
-- FocusedSlotTooltipData.UnavailableReasons, each entry's Line: PreloadedActionRadials_c.xaml, Tooltips.xaml
-- 7860; a scroll's stand on its Spell, 7104). Through the real graph, over objects that behave as the
-- game's. The data is there in the update after the command (read in the running game, 2026-12-28).
do
    local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
    local function module(name) return assert(loadfile(root .. "/lua/" .. name .. ".lua"))() end
    local view, collection = game.view, function(items) return game.list("Noesis::BaseCollection", items or {}) end
    local function reasons(...)
        local lines = {}
        for _, line in ipairs({ ... }) do lines[#lines + 1] = view("a warning line", { Line = line }) end
        return collection(lines)
    end
    local function barSlot(id, name, canUse, kind)
        return view("ls.VMHotBarSlot", { CanUse = canUse, SlotType = kind or "Spell", HotKey = game.none, SlotIndex = 0,
            Content = view(kind == "Item" and "ls.VMItem" or "ls.VMCharacterAction", { Name = name, PrototypeID = id, MainCost = "BonusAction",
                CostSummary = collection(), SpellUpcast = collection() }) })
    end
    local dash = barSlot("Shout_Dash", "Dash", true)
    local hide, jump = barSlot("Shout_Hide", "Hide", false), barSlot("Projectile_Jump", "Jump", false)
    local scroll = barSlot("Scroll", "Scroll of Fly", false, "Item")
    local tooltips = {
        [hide] = view("ls.VMTooltipSpell", { UnavailableReasons = reasons("Can't hide while an enemy sees you.", "") }),
        [jump] = view("ls.VMTooltipSpell", { UnavailableReasons = reasons() }),
        [scroll] = view("ls.VMTooltipItem", { UnavailableReasons = reasons(),
            Spell = view("ls.VMTooltipSpell", { UnavailableReasons = reasons("Cannot be used in combat.") }) }) }
    local made, used, coming = {}, {}, nil
    local model = view("gui::DCHotBar", { FocusedSlotTooltipData = game.none })
    local make = view("ls.DelegateCommand")
    function make:Execute(slot)
        local definition = slot ~= nil and game.behind(slot) or nil
        made[#made + 1] = definition or "clear"
        model.props.FocusedSlotTooltipData, coming = game.none, definition and tooltips[definition] or nil
    end
    local use = view("ls.DelegateCommand")
    function use:Execute(slot) used[#used + 1] = game.behind(slot) end
    model.props.CreateFocusedTooltipDataCommand, model.props.UseSlotCommand = make, use
    local slots = view("ls.VMHotBar", { HotBarType = "CommonHotBar", SlotList = collection({ dash, hide, jump, scroll }) })
    model.props.CurrentPlayer = view("ls.VMPlayer", { SelectedCharacter = view("ls.VMCharacter", { EntityUUID = "tav",
        PlayerCharacterProperties = view("ls.VMPlayerCharacterProperties", { KeyboardHotBars = collection({ slots }) }) }) })
    local bar = view("ls.UIWidget", { Name = "HotBar", ContextName = "HotBar", DataContext = model })
    local canvas = view("Canvas", {}, { bar })
    local keyboard, queue, published, said, traces, now = true, {}, nil, {}, {}, 0
    Ext = { Graph = game.graph(function() return canvas end), Loca = { GetTranslatedString = function(handle) return "" end } }
    Ext.Graph.IsKeyboardMode = function() return keyboard end
    Ext.Graph.CanOwnInput = Ext.Graph.IsKeyboardMode
    Tooltips, TooltipSource, _G.CombatGraph = module("a11y-tooltips"), module("a11y-tooltip-source"), CombatGraph
    local Host, K = module("a11y-graph-host"), module("a11y-graph")
    GraphHost, GraphCore = Host, K
    function Host.time() return now end
    function Host.speak(line) said[#said + 1] = line end
    function Host.log(line) error(line) end
    function Host.trace(line) if line:find("^unavailable ") then traces[#traces + 1] = line end end
    function Host.publish(context) published = context; return true end
    function Host.poll() local e = table.remove(queue, 1); if e then return e[1], e[2] end end
    function Host.release() published, queue = nil, {} end
    local nav = module("a11y-graph-nav").new(Host, K)
    local function tick(n)
        for _ = 1, n or 1 do
            now = now + 100
            if coming then model.props.FocusedSlotTooltipData, coming = coming, nil end
            game.update(nav.tick)
        end
    end
    local function press(name) said, made = {}, {}; queue[#queue + 1] = { published, name }; tick(4) end
    CombatGraph.open = true
    tick(3)
    check(said[#said]:find("Dash, bonus action", 1, true) and #made == 0, "a usable action asks nothing: " .. tostring(said[#said]))
    press("DOWN")
    check(#said == 1 and said[1]:find("^unavailable, Hide, Can't hide while an enemy sees you., bonus action"),
        "the game's reason is in the one line said: " .. table.concat(said, " / "))
    check(#made == 2 and made[1] == hide and made[2] == "clear", "one tooltip, of this slot alone, and taken back: " .. #made)
    check(traces[1] == "unavailable Hide: lines=1", "what came is traced: " .. tostring(traces[1]))
    tick(30)
    check(#said == 1 and #made == 2, "resting there says and asks nothing more: " .. #said .. " " .. #made)
    press("RETURN")
    check(#used == 0 and #said == 1 and said[1] == "unavailable, Can't hide while an enemy sees you.", "Enter says why: " .. table.concat(said, " / "))
    press("DOWN")
    check(#said == 1 and said[1]:find("^unavailable, Jump, bonus action"), "no line from the game: as before: " .. table.concat(said, " / "))
    check(traces[#traces] == "unavailable Jump: lines=0", "and the trace says so: " .. tostring(traces[#traces]))
    press("RETURN"); check(said[1] == "unavailable", "Enter as before too: " .. tostring(said[1]))
    press("DOWN")
    check(#said == 1 and said[1]:find("^unavailable, Scroll of Fly, Cannot be used in combat."), "a scroll's reason is its spell's: " .. table.concat(said, " / "))
    press("UP"); press("UP")
    check(said[1]:find("^unavailable, Hide, Can't hide", 1), "back on it, it is asked again: " .. tostring(said[1]))
    said, made = {}, {}
    hide.props.CanUse = true; tick(15)
    check(#said == 1 and said[1]:find("^Hide, bonus action") and #made == 0, "usable again, the reason goes: " .. table.concat(said, " / "))
    -- Another character's bar, and another turn, with the cursor on the same action: asked afresh.
    hide.props.CanUse = false; tick(15)
    local character = model.props.CurrentPlayer.props.SelectedCharacter
    tooltips[hide].props.UnavailableReasons = reasons("Gale is busy.")
    character.props.EntityUUID = "gale"; tick(15)
    check(said[#said]:find("unavailable, Hide, Gale is busy.", 1, true), "the last character's reason is not kept: " .. said[#said])
    tooltips[hide].props.UnavailableReasons = reasons("Not your turn.")
    _G.WorldUI = { combatHost = { state = function() return { inCombat = false, myTurn = false, acting = { "Imp" } } end } }; tick(15)
    _G.WorldUI = nil
    check(said[#said]:find("unavailable, Hide, Not your turn.", 1, true), "nor the last turn's: " .. said[#said])
    -- The bar shut and opened again by another character, on the same action (review, 2026-12-28).
    press("ESCAPE"); tooltips[hide].props.UnavailableReasons = reasons("Wyll has no use for it.")
    character.props.EntityUUID = "wyll"; tick(5); said = {}; CombatGraph.open = true; tick(8)
    for _, line in ipairs(said) do check(not line:find("Not your turn.", 1, true), "never the last one's reason: " .. line) end
    check(said[#said]:find("Wyll has no use for it.", 1, true), "but its own: " .. table.concat(said, " / "))
    tooltips[hide].props.UnavailableReasons = reasons("Can't hide while an enemy sees you.")
    -- The same action a second time on the bar is a row of its own, with its reason (review, 2026-12-28).
    local twin = barSlot("Shout_Hide", "Hide", false)
    tooltips[twin] = view("ls.VMTooltipSpell", { UnavailableReasons = reasons("Twice here.") })
    slots.props.SlotList = collection({ dash, hide, jump, scroll, twin }); tick(5)
    local heard = {}
    for _ = 1, 6 do press("DOWN"); heard[#heard + 1] = table.concat(said, " / ") end
    check(table.concat(heard, " / "):find("unavailable, Hide, Twice here.", 1, true), "the second place says why: " .. table.concat(heard, " / "))
    slots.props.SlotList = collection({ dash, hide, jump, scroll }); tick(5); made = {}
    -- The pad's wheel: the game itself made the tooltip for the slot under the stick; it is read, and
    -- never made or taken back by us, which would empty the game's own panel.
    hide.props.CanUse = false
    local G = CombatGraph.new({ time = function() return now end, text = function(v) return type(v) == "string" and v ~= "" and v or nil end,
        read = function(o, name) local ok, value = Ext.Graph.Read(o, name); return ok and value or nil end,
        walk = function(o, visit) for _, child in ipairs(Ext.Graph.Children(o)) do visit(child) end end,
        translate = function(_, fallback) return fallback end, format = function(_, fallback, ...) return string.format(fallback, ...) end })
    local page = view("ls.PageView", { ItemsSource = collection({ dash, hide, jump }) })
    local radial = view("ls.UIWidget", { Name = "ActionRadials", ContextName = "HotBar", DataContext = model, Tag = hide },
        { view("ls.LSListBox", { Name = "HotBarList", Tag = page }) })
    model.props.FocusedSlotTooltipData, made = tooltips[hide], {}
    local wheel = game.update(function() return G.inspect({ object = game.hand(radial), name = "HotBar" }) end)
    check(wheel.entries[2].label:find("^unavailable, Hide, Can't hide while an enemy sees you.") and wheel.entries[3].label:find("^unavailable, Jump, bonus")
        and #made == 0, "on the pad's wheel the slot under the stick says it, the others as before: " .. wheel.entries[2].label)
end
print("Graph combat: " .. checks .. " action bar layout and command checks passed")
