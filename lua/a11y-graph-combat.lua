-- The combat HUD on Tab (docs/combat.md): a graph screen over the always-present HotBar widget
-- (gui::DCHotBar), opened by the world's Tab and closed by Escape or by readying an action.
-- Stops follow the bar left to right: Character, Weapons, Actions (a zone per bar section,
-- Ctrl+Up/Down), Resources (with the reactions), Sections (tabs), Turn and rest, Turn order.
-- Controls, commands and labels: HotBar.xaml and docs/combat.md "The game's action bar".
--
-- Facts (live 2026-11-20, docs/combat.md "Data and commands"):
--   CurrentPlayer.SelectedCharacter.PlayerCharacterProperties.KeyboardHotBars[]: HotBarType,
--   SlotList[] of ls.VMHotBarSlot (CanUse, HotKey, SlotType, Content). Content is
--   ls.VMCharacterAction (Name, MainCost, CostSummary[], TargetingType, PrototypeID,
--   SpellSlotLevel, SpellUpcast[], IsConcentrationSpell, Description) or, for SlotType Item,
--   ls.VMItem (Name, Count, Description).
--   DataContext.UseSlotCommand(slot) readies the slot as a click does; with an ls.VMUpcast from
--   SpellUpcast[] it readies that slot level (ref/bg3 Game/Hotbar.lua, 2026-09-24).
local M = {}
M.WIDGETS = { HotBar = true }
-- The pad's action radial (ActionRadials.xaml, x:Name ActionRadials, ContextName HotBar): the
-- game drives it with the stick and the bumpers; the graph follows the slot under the stick.
-- The pad's two other wheels are followed the same way:
--   ShortcutsMenu_c.xaml   x:Name shortcutsMenu, ContextName GameMenu: the quick menu on the
--                          view button. ls:Radial MenuRadial holds one LSRadialListItem per
--                          panel, named only by its Tag (CharacterSheet, SpellBook, ...); its
--                          SelectedItem is the one under the stick, null at rest. The game writes
--                          that item's caption and description into ActionTitle and Description
--                          (ExtraInfo under a long rest: the supplies it needs and has), and its
--                          prompts sit in ButtonHintContainer.
--   SelectionFlyOut_c.xaml ContextName SelectionFlyOut: the variants of a spell or item the
--                          radial opens (Chromatic Orb's elements). DataContext
--                          ObjectCollectionList, groups with a Title and ObjectCollection of
--                          ls:VMHotBarSlot; OptionsContainer.LocalFocus is the variant the
--                          game is on, A uses it, B closes. It opens over the radial (rank 5).
M.CONTROLLER = { ActionRadials = true, shortcutsMenu = true, SelectionFlyOut_c = 5 }
-- The quick menu's items by Tag, with the caption the game shows for each (ShortcutsMenu_c.xaml
-- triggers on MenuRadial.SelectedItem.Tag), for the items the stick is not on.
local QUICK_MENU = { CharacterSheet = "hf76cbcb4g83ddg49d3gb01cgd00359f84713", SpellBook = "h15329947gc691g4323gac0fge3fbcecb92d9",
    TadPoles = "h7a19c42bg552dg402bgb667g74e9631417d1", Journal = "hb4bac393g5295g4e80g8dacge61e914d2313",
    CombatLog = "hf8bb283fg341bg41d6g8b83gd5e3f7a0a2a1", LongRest = "h54a9edbag9cf2g4f2egb188g1431d56c3159",
    Camp = "hc7281314gd545g490fgbfc8g1be95db0df3b", ShortRest = "h1b6123cege971g4469gbb07g7b5fbf925563",
    FTB = "h4be39006g604dg47cbg98c4g6cb5238b645d", Map = "h7c93a57bga2c1g42f2gaf44g494414ff2f56",
    Waypoints = "h4dd789bfg24f5g40f6gadccg5a6e39287311", Alchemy = "h61f2ae78g6fdag424dg8317g529da326f53c" }
-- Its prompts; QuickLoad is held, its event on the glyph only.
local QUICK_PROMPTS = { MenuButton = true, QuickSave = true, QuickLoad = "UIMessageBoxX", PingButton = true, CancelButton = true }
M.open = false
M.expanded = {}
-- The variants deck (HotBar.xaml IsShowingAContainerWithVariants): a click on a spell with
-- variants (Knowledge of the Ages, Chromatic Orb) readies nothing; the game shows its variants
-- in the SingleHotBar where the actions were. The bar stays open and the cursor lands on the
-- first variant (landing); the deck's close button, on Escape, brings the cursor back to the
-- spell it came from (returning). Each holds the slot's key until the cursor has landed.
M.landing, M.returning = nil, nil
-- The server's index of each keyboard bar (eoc::hotbar::Bar.Index, read 2026-12-18): the bar an
-- action is taken from, and the Custom bar (5) whose slots the game's number keys fire
-- (UISelectSlot1..12; which slot each key fires is the server's slotOfKey, a11y-world-server).
-- The filtered and variants views (SingleHotBar) have no index here, so Backslash is not
-- offered there.
M.BAR_INDEX = { CommonHotBar = 0, ClassHotBar = 1, ItemHotBar = 2, PassivesHotBar = 3, FixedSideBar = 4, CustomHotBar = 5 }

-- Game strings (HotBar.xaml): section tabs and the tooltips of icon-only buttons.
local TAB = { CommonHotBar = "haf48b625gb2f0g449egb3aegfddfa1be81c2", ItemHotBar = "h9dc5cd87g62b9g452ag8b97gdb226aa037d8",
    PassivesHotBar = "hccb74959ga789g46f6g8cc2g73edf1536b6a", CustomHotBar = "he8bcb230g4306g4c9cg9e7eg60623c783f61" }
-- The class icon's own tooltip is the ToggleInventory input event (caption and key); the
-- portrait beside it carries h6f500b99 ("Double-click to centre the camera"), which the icon
-- once said by mistake (heard 2026-12-13). The level-up button's text is its own TextBlock.
local TIP = { HotBarLevelUpButton = "he3ccedd0gceaeg4b1fg8e74g9dfc6da58cd2", LightSourceToggle = "h2e31637bgc0b9g498cg86fbg63290f36759d",
    ShortRestItem = "h199b711fg12f1g49c1ga68dg576a864a1fc2", LongRestItem = "h54a9edbag9cf2g4f2egb188g1431d56c3159",
    GoToCampItem = "hc7281314gd545g490fgbfc8g1be95db0df3b",
    Cantrips = "h7d02199dg44ecg4a1egbcacg9cc1cec197b3",
    -- The turn buttons' own words: End Turn and Cancel End Turn (their templates' titles), Flee
    -- Combat (its tooltip's title); Enter and Leave Turn-Based Mode are the captions the game
    -- gives those input events, kept for when an event comes without one.
    EndTurnButton = "h917f2b48g8735g4f9fgb529ga520b53eb2ed", CancelEndTurnButton = "h22faeb36g83adg4a12g97d5g2dfe7deb4b35",
    FleeButton = "h4f3e940eg341bg4f48gb10eg417fcfff1064", EnterFTBButton = "h937a48cegae79g4fcegb575g6c9e75a4542f",
    ExitFTBButton = "hbacc1daegde24g4cf7g83a4g0b65c2c4bd6c" }
-- Named controls whose visibility and IsEnabled the screen follows (the game hides what does
-- not apply, e.g. End turn out of combat).
local NAMED = { ClassIcon = true, HotBarLevelUpButton = true, MeleeWeapon = true, RangedWeapon = true, MeleeToggle = true, RangedToggle = true,
    DualWieldToggle = true, LightSourceToggle = true, CantripResourceButton = true,
    EndTurnButton = true, CancelEndTurnButton = true, FleeButton = true, EnterFTBButton = true, ExitFTBButton = true,
    ShortRestItem = true, LongRestItem = true, GoToCampItem = true,
    HotbarDeckButton_Common = true, HotbarDeckButton_Class = true, HotbarDeckButton_Items = true,
    HotbarDeckButton_Passives = true, HotbarDeckButton_Custom = true, ReactionsLineBtn = true, ActionResourcesList = true,
    CloseFilterBtn = true }

function M.keyboard(widget) return M.open == true and M.WIDGETS[widget.name] == true end

function M.new(ui)
    local read = ui.read
    local G = {}
    local function T(key, fallback) return ui.translate(key, fallback) end
    local function F(key, fallback, ...) return ui.format(key, fallback, ...) end
    local function list(object, name)
        local collection = object and read(object, name)
        local out = {}
        if not collection then return out end
        local ok, count = pcall(function() return #collection end)
        if not ok or type(count) ~= "number" then return out end
        if count > 1024 then error("Combat HUD list limit exceeded") end
        for i = 1, count do
            local value = collection[i]
            if value ~= nil then out[#out + 1] = value end
        end
        return out
    end
    local function enum(value) return value ~= nil and tostring(value):match("([%w_]+)$") or nil end
    local function plain(value)
        local t = ui.text(value)
        if t and not t:find("%[%d+%]") then return t end
    end

    -- A bar's name as the game's bar tabs give it (HotBar.xaml): the class's name for the class
    -- bar, the tab's for the others. Shared by the keyboard bar's zones and the pad's radial
    -- pages (ControllerHotBars, the same HotBarType).
    local function barName(kind, character)
        if kind == "ClassHotBar" then
            local classes = list(read(character, "Stats"), "ClassList")
            return classes[1] and plain(read(classes[1], "ClassDisplayName")) or nil
        end
        if kind == "FixedSideBar" then kind = "CommonHotBar" end
        return TAB[kind] and plain(TAB[kind]) or nil
    end

    local function costText(content)
        local cost = enum(read(content, "MainCost"))
        if cost == "Action" or cost == "ActionPoint" then return T("CombatCostAction", "action") end
        if cost == "BonusAction" or cost == "BonusActionPoint" then return T("CombatCostBonus", "bonus action") end
        if cost == "Reaction" or cost == "ReactionActionPoint" then return T("CombatCostReaction", "reaction") end
        return nil
    end
    -- What the slot lacks, from its own cost list: Value is what is left, MaxValue the cost.
    -- A spell slot's entry has no name there and was said by its kind, "needs WarlockSpellSlot"
    -- (15 times in the fight of 2026-12-26): the game's own word for one slot of the kind.
    local SLOT_NAMES = { SpellSlot = { "h4e0bbc17g498dg4eebgbd9fg439e25625039", "Spell Slot" },
        WarlockSpellSlot = { "h89f33eeeg9befg4fa7g96f6g715568bf3e9b", "Warlock Spell Slot" } }
    local function shortfall(content)
        local missing = {}
        for _, cost in ipairs(list(content, "CostSummary")) do
            local have, need = tonumber(read(cost, "Value")), tonumber(read(cost, "MaxValue"))
            if have and need and have < need then
                local kind = enum(read(cost, "TypeId"))
                local slotName = SLOT_NAMES[kind]
                missing[#missing + 1] = plain(read(cost, "Name")) or slotName and T(slotName[1], slotName[2]) or kind or "?"
            end
        end
        if #missing > 0 then return F("CombatNeeds", "needs %s", table.concat(missing, ", ")) end
        -- The list is wrong about movement (9 of 3 with 2.4 m left): the shared answer (a11y-reasons).
        local id = read(content, "PrototypeID")
        return _G.Reasons and id and _G.Reasons.needs(_G.Nav.me(), tostring(id), F) or nil
    end

    -- One slot phrase for the bar, the radial and the fly-out. The radial once said a shorter
    -- one, for a stick that passes many slots in a second; but each slot's speech cuts off the
    -- one before, so the wheel says what the keyboard says.
    -- A key as the game writes it on a slot ("1", "-", "CTRL + Z"), said as the player's keyboard
    -- prints it (a11y-lang); a number key as the world host names it in its answer, so the slot
    -- and "Jump on key ß" agree. Nil for no key or the game's unresolved placeholder.
    local NUMBER_TEXT = { ["1"] = 1, ["2"] = 2, ["3"] = 3, ["4"] = 4, ["5"] = 5, ["6"] = 6, ["7"] = 7, ["8"] = 8,
        ["9"] = 9, ["0"] = 10, ["-"] = 11, ["="] = 12 }
    local function keyName(raw)
        local text = raw ~= nil and tostring(raw) or ""
        if text == "" or text == "nil" or text:find("^ResStr_") then return nil end
        local host = _G.WorldUI and _G.WorldUI.host
        if NUMBER_TEXT[text] and host and host.numberKeyName then return host.numberKeyName(NUMBER_TEXT[text]) end
        if _G.Lang and _G.Lang.keyLabel then text = _G.Lang.keyLabel(text) end
        return text
    end
    -- What the server finds an action by on its bar, the string its hotbar element holds: a
    -- spell's PrototypeID (SpellId.Prototype), a passive's PassiveName (Passive; a passive has no
    -- PrototypeID, experiment-results 06.08), an item's uuid (Item). Nil for none of them, which
    -- the server refuses rather than take whatever sits in the slot (review of #5, 2026-12-19).
    local function actionId(content)
        local id = read(content, "PrototypeID") or read(content, "PassiveName") or read(content, "EntityUUID")
        return id ~= nil and tostring(id) ~= "" and tostring(id) or nil
    end
    -- DataTemplates.xaml draws ActiveSlotIndicatorPassive from the slot, not the
    -- passive's content. A missing property gives no verdict, including on the pad.
    local function passiveValue(slot)
        if enum(read(slot, "SlotType")) == "Passive" then
            local active = read(slot, "IsActive")
            if type(active) == "boolean" then return active end
        end
        return nil
    end
    -- reason: why the game will not use it, in its own words (gameReason), where they were read.
    local function slotLabel(slot, content, item, reason)
        local parts = {}
        local usable = read(slot, "CanUse") == true
        if not usable then parts[#parts + 1] = T("CombatUnavailable", "unavailable") end
        parts[#parts + 1] = plain(read(content, "Name")) or T("CombatAction", "action")
        if not usable then parts[#parts + 1] = reason or not item and shortfall(content) or nil end
        if item then
            local count = tonumber(read(content, "Count"))
            if count and count > 1 then parts[#parts + 1] = F("CombatQuantity", "%s left", count) end
        else
            parts[#parts + 1] = costText(content)
            local level = tonumber(read(content, "SpellSlotLevel"))
            if level and level > 0 then parts[#parts + 1] = F("CombatSpellLevel", "level %s spell", level) end
            if read(content, "IsConcentrationSpell") == true then parts[#parts + 1] = T("CombatConcentration", "concentration") end
            if #list(content, "SpellUpcast") > 1 then parts[#parts + 1] = T("CombatHasLevels", "has higher levels") end
        end
        local keyText = keyName(read(slot, "HotKey"))
        if keyText then parts[#parts + 1] = F("CombatKey", "key %s", keyText) end
        local out = {}
        for _, p in ipairs(parts) do if p and p ~= "" then out[#out + 1] = p end end
        return table.concat(out, ", "), usable
    end

    -- The resource bar as rows, as the game's bar draws it (HotBar.xaml ActionResourcesList over
    -- CurrentPlayer.UIData.ActionResourcesCostPreview): one row per named counter, its preview
    -- kept for the filter, and one row per kind of spell slot.
    -- The bar's own counter binds MaxValue on the ActionResource: the entry itself has none, and
    -- the row said "Channel Divinity, 1.0" (2026-12-09). The game keeps the counts as floats;
    -- whole ones are said without ".0". Said in words, not "1/1": a German voice read that as a
    -- date and the full count went unheard, where "0/1" was said as numbers (2026-12-09).
    -- Spell slots: the bar draws a box per spell level, marked only by its Roman numeral
    -- (ActionResource.TypeId SpellSlot or WarlockSpellSlot, Level). None was ever heard in the
    -- Resources part (logs to 2026-12-21), as a box was listed by its name. One row holds every
    -- level, as the player asked (2026-12-21); the game pools a multiclass character's slots in
    -- one set, and only a warlock's pact slots are their own, so those get a row of their own.
    -- Named as the game names them (the pad's resource bar, ActionResourceTemplates_c.xaml).
    local SLOT_KINDS = { SpellSlot = { "hbdeb8e2fg50e9g424fgbe6dg248268275452", "Spell Slots" },
        WarlockSpellSlot = { "hae8be2f3ge703g4de9gb6a5gec812104e828", "Warlock Spell Slots" } }
    local function count(v) v = tonumber(v); return v and (v == math.floor(v) and string.format("%d", v) or tostring(v)) end
    local function resourceLines(previews)
        local lines, slotLine = {}, {}
        for i, r in ipairs(previews) do
            -- A cost preview (the action bar's) holds its resource; a character's own list
            -- (Stats.ActionResources) is the resources themselves.
            local res = read(r, "ActionResource") or r
            local kind = enum(read(res, "TypeId"))
            local have = count(read(r, "Value") or read(res, "Value"))
            local max = count(read(r, "MaxValue") or read(res, "MaxValue"))
            local level = tonumber((read(res, "Level")))
            if SLOT_KINDS[kind] and level then
                -- The kind's row stands where its first box stands; each level adds to it. A level
                -- the character has no slot of is left out: the game lists every level up to the
                -- highest with a maximum of 0 (heard 2026-12-21: "level 8, 0 of 0" with only levels
                -- 1 and 2).
                if have and max and tonumber(max) > 0 then
                    local line = slotLine[kind]
                    if not line then
                        line = { key = "resources/slots/" .. kind, levels = {} }
                        slotLine[kind] = line
                        lines[#lines + 1] = line
                    end
                    line.levels[#line.levels + 1] = { level = level,
                        text = F("CombatSlotLevel", "level %s, %s of %s left", level, have, max) }
                end
            else
                local name = plain(read(res, "Name")) or plain(read(r, "Name"))
                if name then
                    local label = name
                    if have and max then label = label .. ", " .. F("CombatResourceLeft", "%s of %s left", have, max)
                    elseif have then label = label .. ", " .. F("CombatQuantity", "%s left", have) end
                    lines[#lines + 1] = { key = "resources/" .. i .. "/" .. name, label = label, name = name, preview = r }
                end
            end
        end
        for kind, line in pairs(slotLine) do
            table.sort(line.levels, function(a, b) return a.level < b.level end)
            local parts = { T(SLOT_KINDS[kind][1], SLOT_KINDS[kind][2]) }
            for _, one in ipairs(line.levels) do parts[#parts + 1] = one.text end
            line.label, line.levels = table.concat(parts, ", "), nil
        end
        return lines
    end

    local function description(content)
        return plain(read(content, "Description")) or plain(read(content, "ShortDescription"))
    end

    -- The radial page in play: HotBarList.Tag is the page the stick last moved on, and its
    -- ItemsSource the twelve slots its wheel draws (PreloadedActionRadials_c.xaml, HotBarRadial).
    -- ActionRadials.Tag is the slot under the stick (LocalFocus.DataContext), nil at rest.
    -- ActionButton is the panel beside the wheel that describes what the stick points at (name,
    -- description, why it cannot be used): the radial's tooltip, which the reader opens.
    -- SingleBar is the wheel the game draws in the pages' place while SingleHotBar.SlotList holds
    -- anything (singleBarHolder): a spell's variants, the spell slot levels to cast it at, the
    -- items to throw. RadialTypeText above it names which ("Select Variant", "Select Spell Slot
    -- Level", "Select Item"); the walk sees only what is visible, so a name found is the one shown.
    local RADIAL_STOP = { HotBarRadial = true, SingleBar = true }
    local function radialParts(root)
        local found, panel, single, typeText
        if ui.walk then
            pcall(ui.walk, root, function(object)
                -- Done once the panel and the wheel shown are known: the pages, or the single
                -- wheel with its name (the pages are collapsed under it, never found then).
                if panel and (found or (single and typeText)) then return true end
                local name = read(object, "Name")
                if name == "HotBarList" then found = found or object; return true end
                if name == "ActionButton" then panel = panel or object; return true end
                if name == "SingleBar" then single = single or object end
                if name == "RadialTypeText" then typeText = typeText or plain(read(object, "Text")) end
                if RADIAL_STOP[name] then return true end
            end, 3000, 24)
        end
        return found, panel, single, typeText
    end
    -- The wheel's own LSRadialListItems in its order, each one's DataContext the slot.
    local function wheelSlots(wheel)
        local out, seenItem = {}, {}
        pcall(ui.walk, wheel, function(object)
            if object ~= wheel and tostring(object.Type or ""):find("RadialListItem", 1, true) then
                if not seenItem[tostring(object)] then
                    seenItem[tostring(object)] = true
                    out[#out + 1] = read(object, "DataContext") or false
                end
                return true
            end
        end, 2000, 12)
        return out
    end
    -- The stick passes between slots through a moment with nothing under it (Tag nil); the radial
    -- is still open, so the last slot stands until the next one, rather than the screen closing
    -- and opening again ("Radial menu" before every slot, heard 2026-12-03). What stands is the
    -- reading already made: the game frees the slot the stick left, and reading it again failed
    -- ("BaseComponent whose lifetime has expired", every slot of the fight on 2026-12-03), which
    -- detached the screen just the same. Only for a moment, so a radial opened again later does
    -- not start on the slot it was closed on.
    local HOLD_LAST = 1500
    local lastReading = {}
    local function clock() return ui.time and tonumber(ui.time()) or 0 end
    -- Why the game will not use a slot, in its own words: the warning lines of the slot's tooltip
    -- (UnavailableReasons, Tooltips.xaml; a scroll's stand on the spell in it). The slot itself does
    -- not hold them. The pad's wheel has the game make that tooltip for the slot under the stick
    -- (CreateFocusedTooltipDataCommand, FocusedSlotTooltipData, PreloadedActionRadials_c.xaml) and
    -- draws the lines; the keyboard's bar is the same class and draws nothing from it, so there it
    -- is made here, read and taken back. The game has it ready in the next update, not in the one that
    -- asks (read live 2026-12-28; until then every reason was missed, 14 of 14).
    -- Nil when the game gives no line, which is so when only an action or a slot is lacking: what the
    -- slot lacks is said as before.
    local reasonTrace
    local function makeTooltip(model, slot)
        local command = read(model, "CreateFocusedTooltipDataCommand")
        return command ~= nil and pcall(function() command:Execute(slot) end)
    end
    local function gameReason(model, content)
        local data, lines = read(model, "FocusedSlotTooltipData"), {}
        for _, owner in ipairs({ data, data and read(data, "Spell") }) do
            for _, entry in ipairs(#lines == 0 and list(owner, "UnavailableReasons") or {}) do
                lines[#lines + 1] = plain(read(entry, "Line"))
            end
        end
        local found = tostring(plain(read(content, "Name"))) .. ": " .. (data and "lines=" .. #lines or "no tooltip")
        if ui.trace and found ~= reasonTrace then
            reasonTrace = found
            ui.trace("unavailable " .. found)
        end
        return #lines > 0 and table.concat(lines, ", ") or nil, data ~= nil
    end
    -- Only the slot the cursor is on is asked, as it lands (G.perform, focus): a tooltip costs, and a
    -- bar holds dozens. What was read stands while the slot stays unavailable for the same want in the
    -- same moment (whose bar, whose turn), until the next press. sent: asked for, not read yet; the
    -- line, and every scan, waits for it, READS reads at most.
    local READS = 5
    local asked = {}
    local function focusedReason(key, model, slot, content, usable, moment)
        if asked.key ~= key then return nil end
        if usable then asked = { key = key }; return nil end
        local when = moment .. "/" .. tostring(shortfall(content))
        if asked.when == when then return asked.text end
        if not asked.sent then
            -- Another character's or turn's reason is not said while this one's is awaited.
            if asked.moment ~= moment then asked.text = nil end
            if makeTooltip(model, slot) then asked.sent = 0 else asked = { key = key, when = when } end
            return asked.text, asked.sent ~= nil
        end
        local text, there = gameReason(model, content)
        asked.sent = asked.sent + 1
        if not there and asked.sent < READS then return asked.text, true end
        makeTooltip(model, nil)
        asked = { key = key, when = when, text = text, moment = moment }
        return text
    end
    local radialTrace
    local function inspectRadial(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local pointed = read(root, "Tag")
        -- Not across a change of wheel: A on a spell with variants or levels swaps the page for
        -- the single wheel, and the stick lets go of a slot as it does; the old page's slots
        -- held then would take the d-pad and A for that moment.
        local singleCount = #list(read(model, "SingleHotBar"), "SlotList")
        -- Which single wheel, by the model's own state (HotBar.xaml): the variants wheel gives
        -- way to the levels wheel in the same SingleHotBar, maybe with as many slots, and its
        -- title line may be drawn a frame later than the slots.
        local singleKind = (read(model, "IsShowingAContainerWithVariants") == true and "variants" or "")
            .. (read(model, "IsSelectingUpcastedSpell") == true and "levels" or "")
        if not pointed and lastReading.root == tostring(root) and lastReading.single == singleCount
            and lastReading.kind == singleKind and clock() - lastReading.at <= HOLD_LAST then
            return lastReading.snapshot, lastReading.bindings
        end
        local hotBarList, panel, singleBar, typeText = radialParts(root)
        -- The variants, levels or items wheel, when the game shows it (heard 2026-12-21: A on
        -- Command opened its five commands, and the reader found one unnamed slot, so the d-pad
        -- did nothing there). Its slots are the game's SingleHotBar, as the keyboard bar reads them.
        local single = read(model, "SingleHotBar")
        local singleSlots = singleBar and single and list(single, "SlotList") or {}
        if #singleSlots > 0 then hotBarList = nil end
        local page = hotBarList and read(hotBarList, "Tag")
        local slots = #singleSlots > 0 and singleSlots or page and list(page, "ItemsSource") or {}
        -- The page's own wheel (HotBarRadial in the ls.PageView), its twelve LSRadialListItems in
        -- the wheel's order, each one's DataContext the slot. Live 2026-12-12 the page's
        -- ItemsSource read as no list, and only the slot under the stick was known; the wheel's
        -- items are what it draws, so they stand in, and they are what the d-pad points at.
        local wheel, wheelItems = nil, {}
        if page and ui.walk then
            pcall(ui.walk, page, function(object)
                if wheel then return true end
                if read(object, "Name") == "HotBarRadial" then wheel = object; return true end
            end, 600, 30)
        end
        if wheel then wheelItems = wheelSlots(wheel) end
        local fromWheel = #slots <= 1 and #wheelItems > 1
        if fromWheel then slots = wheelItems end
        -- The single wheel's slots come from its model; its own items stand in only if that list
        -- did not read, and empty slots are left out either way.
        if singleBar and #singleSlots == 0 then
            local items = wheelSlots(singleBar)
            if #items > 0 then singleSlots, slots = items, items end
        end
        if #singleSlots > 0 then wheel, fromWheel = singleBar, true end
        -- Else the page the list has selected, as the keyboard bar reads a bar (SlotList).
        local selected = #slots == 0 and hotBarList and read(hotBarList, "SelectedItem") or nil
        if selected then slots = list(selected, "SlotList") end
        if #slots == 0 and pointed then slots = { pointed } end
        -- The stick's slot is a radial item; the model behind it is its DataContext.
        local pointedModel = pointed and read(pointed, "DataContext")
        local function isPointed(slot)
            return pointed ~= nil and (tostring(slot) == tostring(pointed)
                or pointedModel ~= nil and tostring(slot) == tostring(pointedModel))
        end
        -- Which of these the live radial has: the page is not found yet (one slot, no "of 12").
        local seen = tostring(hotBarList ~= nil) .. "/" .. tostring(page ~= nil) .. "/" .. #slots .. "/" .. tostring(panel ~= nil)
            .. "/" .. #singleSlots
        if seen ~= radialTrace and ui.trace then
            radialTrace = seen
            ui.trace("radial single=" .. #singleSlots .. " type=" .. tostring(typeText)
                .. " list=" .. tostring(hotBarList ~= nil) .. " page=" .. tostring(page ~= nil)
                .. " selectedItem=" .. tostring(hotBarList and read(hotBarList, "SelectedItem") ~= nil)
                .. " slots=" .. #slots .. " panel=" .. tostring(panel ~= nil)
                .. " selected=" .. tostring(hotBarList and read(hotBarList, "SelectedIndex")))
        end
        -- Titled by its page, the bar the shoulder buttons turn to ("Common", the class's name,
        -- "Items"), with its place among that bar's pages. Not "Radial menu": the game plays its
        -- own sound on opening, and the words came before every slot of a fight (115 times,
        -- 2026-12-05). The page's DataContext is its bar (the page's assign command hands it on as
        -- the bar, PreloadedActionRadials_c.xaml); the bar list's SelectedIndex, read before, was
        -- never set, so every wheel fell back to the graph's "Main menu" (heard 2026-12-21). Each
        -- page holds twelve slots from its StartIndex (the PagedList's GroupAmount).
        local parts = {}
        if #singleSlots > 0 then
            parts[1] = typeText
        else
            local bar = page and read(page, "DataContext")
            local character = read(read(model, "CurrentPlayer"), "SelectedCharacter")
            parts[1] = bar and barName(enum(read(bar, "HotBarType")), character) or nil
            local pages, start = tonumber((bar and read(bar, "NumberOfBars"))), tonumber((page and read(page, "StartIndex")))
            if parts[1] and pages and pages > 1 and start and start >= 0 and start < pages * 12 then
                parts[2] = F("CombatRadialPage", "page %s of %s", math.floor(start / 12) + 1, pages)
            end
        end
        -- No title read: none is said, rather than the graph's own fallback for a menu.
        local snapshot = { key = "CombatRadial", title = #parts > 0 and table.concat(parts, ", ") or false, entries = {},
            back = "close", context = "CombatRadial:" .. tostring(root) .. ":" .. tostring(page or single)
                -- The variants wheel and the levels wheel after it are two screens: the new one
                -- is said and its cursor starts afresh.
                .. ":" .. (singleBar and singleKind or ""), noGameFocus = true }
        local bindings = {}
        -- The d-pad walks the page's slots with the graph's own cursor (the wheel lets go of a
        -- slot set while the stick is centred: SelectedIndex set by the reader was back at -1
        -- within ten frames, live 2026-12-12), and A on a slot reached so points the wheel at it
        -- and hands the press to the game, whose own A uses what the wheel points at.
        if wheel then snapshot.padBrowse, snapshot.padUse = "slots", true end
        for i, slot in ipairs(slots) do
            local content = slot and read(slot, "Content")
            local row = { key = "radial/" .. i, role = "Button", enabled = true, stop = wheel and "slots" or nil }
            local binding = { slot = slot, model = slot, combat = true, passive = true }
            if wheel and slot then
                -- The game's A on the wheel is the hidden LSButton UseSlotBinding: the widget's
                -- UseSlotCommand with ActionRadials.Tag, the slot under the stick, which is nil
                -- with the stick centred (PreloadedActionRadials_c.xaml). Tapping A after setting
                -- SelectedIndex did nothing live (2026-12-12): the same command is run with the
                -- slot the d-pad reached, as the keyboard bar runs it with its slot.
                binding.use = function()
                    local command = read(model, "UseSlotCommand")
                    if not command then return false end
                    -- The game opens its levels wheel only with more than one level castable;
                    -- with one it aims at once at that level (logged 2026-12-21: Arms of Hadar,
                    -- levels=1 castable=1, aimed as Shout_ArmsOfHadar_2; Guiding Bolt with two
                    -- opened "Select Spell Slot Level"). A passes through either way.
                    local content = read(slot, "Content")
                    local levels, castable = list(content, "SpellUpcast"), 0
                    for _, upcast in ipairs(levels) do
                        if read(upcast, "CanUse") == true then castable = castable + 1 end
                    end
                    if ui.trace then
                        ui.trace("radial use " .. tostring(plain(read(content, "Name"))) .. " levels=" .. #levels
                            .. " castable=" .. castable .. " single=" .. tostring(#singleSlots > 0))
                    end
                    local ok = pcall(function() command:Execute(slot) end)
                    if not ok and ui.trace then ui.trace("radial use failed: " .. tostring(slot)) end
                    return ok
                end
            end
            -- The wheel's empty slots are left out: the game marks one under the stick by its
            -- sound, and the d-pad has none to step over.
            if fromWheel and not content then row = nil
            elseif content then
                local item = enum(read(slot, "SlotType")) == "Item"
                local reason = isPointed(slot) and read(slot, "CanUse") ~= true and gameReason(model, content) or nil
                local label, usable = slotLabel(slot, content, item, reason)
                row.label, row.value = label, passiveValue(slot)
                binding.usable = usable
                if panel and isPointed(slot) then
                    binding.document, binding.documentControl = true, panel
                    -- Back pins it, as R3 does (the radial's PinTooltipBinding, UIShowInfo):
                    -- the pinned tooltip stays when the stick is let go and reads line by line.
                    snapshot.padPin = "RIGHTSTICK"
                else binding.description = description(content) end
            else
                -- An empty slot says nothing: the game's own sound marks it (2026-12-06, the user).
                row.label = ""
            end
            -- A goes to the game here; the host learns what it readies (CombatHost.armed).
            local function pointedAt()
                local host = content and _G.WorldUI and _G.WorldUI.combatHost
                if host then host.radialPointed(tostring(read(content, "PrototypeID") or ""), plain(read(content, "Name"))) end
            end
            if row then
                snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
                if isPointed(slot) then
                    snapshot.focusKey = row.key
                    pointedAt()
                end
                if binding.use then
                    local run = binding.use
                    binding.use = function()
                        pointedAt()
                        return run()
                    end
                end
            end
        end
        if #snapshot.entries == 0 then return nil, "radial empty" end
        snapshot.focusSource = "ActionRadials.Tag"
        if pointed then
            lastReading = { root = tostring(root), at = clock(), snapshot = snapshot, bindings = bindings, single = singleCount,
                kind = singleKind }
        end
        return snapshot, bindings
    end

    -- A named control near the root, and what its TextBlock or its TextBlocks say.
    local function named(root, wanted, cap)
        local found = {}
        if ui.named then pcall(ui.named, root, wanted, cap or 4000, 32, found) end
        return found
    end
    local function said(object)
        if not object then return nil end
        local t = plain(read(object, "Text"))
        if t then return t end
        local out = {}
        if ui.walk then
            pcall(ui.walk, object, function(child)
                local s = plain(read(child, "Text"))
                if s then out[#out + 1] = s; return true end
            end, 200, 12)
        end
        return #out > 0 and table.concat(out, " ") or nil
    end
    -- The quick menu: the item under the stick, captioned as the game captions it, and the
    -- others by their Tag. Like the radial, the last item stands for a moment while the stick
    -- is at rest.
    local lastQuick = {}
    local function inspectQuickMenu(widget)
        local root = widget.object
        local parts = named(root, { MenuRadial = true, ActionTitle = true, Description = true, ExtraInfo = true,
            SaveLoadErrors = true, ButtonHintContainer = true })
        local radial = parts.MenuRadial
        if not radial then return nil, "quick menu opening" end
        local items = {}
        pcall(ui.walk, radial, function(object)
            if object ~= radial and tostring(object.Type or ""):find("RadialListItem", 1, true) then
                items[#items + 1] = object; return true
            end
        end, 2000, 16)
        if #items == 0 then return nil, "quick menu empty" end
        local pointed = read(radial, "SelectedItem")
        if pointed then lastQuick = { root = tostring(root), item = tostring(pointed), at = clock() }
        elseif lastQuick.root == tostring(root) and clock() - lastQuick.at <= HOLD_LAST then pointed = lastQuick.item end
        local snapshot = { key = "QuickMenu", title = T("QuickMenu", "Quick menu"), entries = {}, back = "close",
            context = "QuickMenu:" .. tostring(root), noGameFocus = true, focusSource = "MenuRadial.SelectedItem",
            stopTitles = { actions = T("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") } }
        local bindings = {}
        -- The d-pad steps the wheel (the player's wish 2026-12-12: holding the stick on an item
        -- until A is pressed is hard by ear). The wheel's SelectedIndex is what the stick sets;
        -- set here, the game keeps it (measured: two seconds unchanged with the stick centred),
        -- and its own A opens the item as after the stick. Items are in index order.
        snapshot.padStep = "quick/step"
        bindings["quick/step"] = { combat = true, passive = true, step = function(direction)
            local index = read(radial, "SelectedIndex")
            if type(index) ~= "number" or index < 0 then
                index = nil
                for i, item in ipairs(items) do
                    if pointed ~= nil and tostring(item) == tostring(pointed) then index = i - 1 end
                end
            end
            if index == nil then index = direction > 0 and 0 or #items - 1
            else index = (index + direction) % #items end
            return ui.select ~= nil and ui.select(radial, index) == true
        end }
        for i, item in ipairs(items) do
            local tag = tostring(read(item, "Tag") or i)
            local here = pointed ~= nil and tostring(item) == tostring(pointed)
            -- The Tag is the game's internal name ("FTB"): never spoken, so an item with no
            -- caption and no known Tag is left out.
            local label = here and said(parts.ActionTitle) or (QUICK_MENU[tag] and plain(QUICK_MENU[tag])) or nil
            if label then
                local row = { key = "quick/" .. tag, label = label, role = "Button", stop = "menu",
                    enabled = read(item, "IsEnabled") ~= false }
                local binding = { control = item, passive = true }
                if here then
                    local about = {}
                    for _, part in ipairs({ parts.Description, parts.ExtraInfo, parts.SaveLoadErrors }) do
                        about[#about + 1] = said(part)
                    end
                    binding.description = #about > 0 and table.concat(about, ". ") or nil
                    snapshot.focusKey = row.key
                end
                snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            end
        end
        if parts.ButtonHintContainer then
            pcall(ui.walk, parts.ButtonHintContainer, function(object)
                local id = read(object, "Name")
                local held = QUICK_PROMPTS[id]
                if not held or not tostring(object.Type or ""):find("Button", 1, true) then return end
                local label = plain(read(object, "Tag"))
                if label then
                    local pad = ui.promptValue(object, type(held) == "string" and held or nil)
                    local row = { key = "button/" .. id, label = label, value = pad, stop = "actions",
                        enabled = read(object, "IsEnabled") ~= false }
                    snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, { control = object, passive = true }
                end
                return true
            end, 400, 12)
        end
        return snapshot, bindings
    end
    -- The variants fly-out: each group's slots as the bar says a slot, on the variant the game is on.
    local function inspectFlyOut(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local groups = model and list(model, "ObjectCollectionList") or {}
        local parent = model and read(model, "ParentControl")
        local parentSlot = parent and read(parent, "DataContext")
        local parentContent = parentSlot and read(parentSlot, "Content")
        local options = named(root, { OptionsContainer = true }, 2000).OptionsContainer
        local focus = options and read(options, "LocalFocus")
        local focusModel = focus and read(focus, "DataContext")
        local snapshot = { key = "CombatFlyOut", entries = {}, back = "close", stopTitles = {},
            title = plain(parentContent and read(parentContent, "Name")) or T("CombatVariants", "Variants"),
            context = "CombatFlyOut:" .. tostring(root) .. ":" .. tostring(model) }
        local bindings = {}
        for g, group in ipairs(groups) do
            local stop = "group/" .. g
            snapshot.stopTitles[stop] = plain(read(group, "Title"))
            for i, slot in ipairs(list(group, "ObjectCollection")) do
                local content = read(slot, "Content")
                local row = { key = "variant/" .. g .. "/" .. i, role = "Button", stop = stop, enabled = true }
                if content then
                    local label, usable = slotLabel(slot, content, enum(read(slot, "SlotType")) == "Item")
                    row.label, row.value = label, passiveValue(slot)
                    bindings[row.key] = { model = slot, passive = true, usable = usable, description = description(content) }
                else
                    row.label = T("CombatEmptySlot", "empty")
                    bindings[row.key] = { model = slot, passive = true }
                end
                snapshot.entries[#snapshot.entries + 1] = row
                if focusModel and tostring(focusModel) == tostring(slot) then
                    snapshot.focusKey, snapshot.focusSource = row.key, "OptionsContainer.LocalFocus"
                end
            end
        end
        if #snapshot.entries == 0 then return nil, "fly-out opening" end
        return snapshot, bindings
    end

    -- The bar's mark for the host's refresh rule (a11y-graph-host H.snapshot): what changes on the
    -- bar without a key, read from the view model and the combat layer, never from the tree. The
    -- model is read from the live widget the host hands in, never kept from the read that made the
    -- mark: the extender ends every game object's lifetime when the tick that fetched it returns,
    -- and touching a kept one fails ("FrameworkElement whose lifetime has expired", 2026-12-09:
    -- the bar kept its named controls between ticks and every read of it failed). Its
    -- character, deck and switches; resources and movement left, from the bar's preview and the
    -- character's own (so an action spent is heard at the next scan); the fight, the turn, who
    -- acts, and the turn order's length, health and who acts now (so a turn passing is heard at
    -- once). Left to the one-second reread: a slot's own state alone (a cooldown, a count), the
    -- reactions' switches and a caption. nil while a resource filter is on: the filtered bar
    -- (SingleHotBar) is paced by its cost, and what it reads is unchanged while a crash there is looked into.
    local function barMark(model, combat)
        if (plain(read(model, "CurrentSingleHotbarFilter")) or "") ~= "" then return nil end
        local player = read(model, "CurrentPlayer")
        local character = player and read(player, "SelectedCharacter")
        local pcp = character and read(character, "PlayerCharacterProperties")
        local uiData = player and read(player, "UIData")
        local parts = { tostring(read(character, "EntityUUID")), tostring(enum(read(read(model, "CurrentShownDeck"), "HotBarType"))),
            tostring(read(model, "IsShowingPassivesDeck")), tostring(read(model, "IsShowingCustomDeck")),
            tostring(read(pcp, "HasRangedSetActive")), tostring(read(pcp, "IsDualWieldingToggledOn")) }
        local move = read(uiData, "MovementResourceCostPreview")
        parts[#parts + 1] = tostring(read(move, "Value") or read(read(move, "ActionResource"), "Value"))
        for _, r in ipairs(list(uiData, "ActionResourcesCostPreview")) do
            parts[#parts + 1] = tostring(read(r, "Value") or read(read(r, "ActionResource"), "Value")) .. "/" .. tostring(read(r, "MaxValue"))
        end
        local state = combat and combat.state and combat.state()
        if state then
            local actor, res = state.actor or {}, state.resources or {}
            parts[#parts + 1] = table.concat({ tostring(state.inCombat), tostring(state.myTurn), tostring(state.endTurnRequested),
                tostring(actor.health and actor.health.hp), table.concat(state.acting or {}, ","),
                tostring(res.action), tostring(res.bonus), tostring(res.reaction), tostring(res.movement) }, ";")
            if state.inCombat and combat.order then
                local order = combat.order()
                parts[#parts + 1] = tostring(#order)
                for _, who in ipairs(order) do
                    parts[#parts + 1] = tostring(who.name) .. ":" .. tostring(who.health and who.health.hp) .. ":" .. tostring(who.current)
                        .. ":" .. tostring(who.ended) .. ":" .. tostring(who.undo)
                end
            end
        end
        return table.concat(parts, "|")
    end

    function G.inspect(widget)
        local root = widget.object
        local rootName = read(root, "Name")
        if rootName == "ActionRadials" then return inspectRadial(widget) end
        if rootName == "shortcutsMenu" then return inspectQuickMenu(widget) end
        if rootName == "SelectionFlyOut_c" then return inspectFlyOut(widget) end
        local model = read(root, "DataContext")
        local player = model and read(model, "CurrentPlayer")
        local character = player and read(player, "SelectedCharacter")
        local pcp = character and read(character, "PlayerCharacterProperties")
        if not pcp then return nil, "action bar unavailable" end
        local uiData = read(player, "UIData")
        local combat = _G.WorldUI and _G.WorldUI.combatHost
        local snapshot = { key = "CombatHud", title = T("CombatHudTitle", "Action bar"), entries = {}, back = "close",
            stopTitles = { character = T("CombatHudCharacter", "Character"), weapons = T("CombatHudWeapons", "Weapons"),
                actions = T("CombatHudActions", "Actions"), resources = T("CombatHudResources", "Resources"),
                sections = T("CombatHudSections", "Sections"),
                turn = T("CombatHudTurn", "Turn and rest"),
                order = T("CombatHudOrder", "Turn order") },
            regionTitles = {},
            context = "CombatHud:" .. tostring(root) .. ":" .. tostring(read(character, "EntityUUID")),
            initialKey = nil }
        local bindings, used = {}, {}
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = row.role == "TickBox"
            if row.enabled == nil then row.enabled = true end
            -- Enter presses a row only when it says so (a11y-graph-nav): every row with a
            -- command does. Without this the sections, resources, reactions and turn buttons
            -- ran on a direct call (the tests) but Enter did nothing (heard 2026-11-30).
            if row.activate == nil and not binding.passive then row.activate = true end
            if used[row.key] then local n = 2; while used[row.key .. "/" .. n] do n = n + 1 end; row.key = row.key .. "/" .. n end
            used[row.key] = true
            binding.combat = true
            binding.model = binding.model or model
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            return row.key
        end
        local function command(name, arg) return { command = name, arg = arg } end

        -- The visible named controls, found by a walk on every whole read: a control is a game
        -- object, dead at the next tick, so none is kept (barMark). The host's refresh rule makes
        -- whole reads rare instead. A filtered bar has no mark and is paced by its cost.
        local state = combat and combat.state and combat.state()
        local moment = snapshot.context .. "/" .. tostring(state and state.myTurn) .. "/" .. table.concat(state and state.acting or {}, ",")
        local filterName = plain(read(model, "CurrentSingleHotbarFilter")) or ""
        local filtering = filterName ~= ""
        local named = {}
        if ui.named then pcall(ui.named, root, NAMED, 6000, 80, named) end
        if not filtering then
            snapshot.mark = function(live) return barMark(read(live.object, "DataContext"), combat) end
        end
        local function enabled(name) return named[name] ~= nil and read(named[name], "IsEnabled") ~= false end
        -- Enter clicks the game's own button (HotBar.xaml): its Click triggers pick the command
        -- and turn the authored text into the parameter the command wants. Running a command
        -- from Lua with a string was refused or ignored (deck tabs said "unavailable", the class
        -- icon and the reactions line opened nothing, 2026-11-30).
        local function buttonIn(control)
            if not control then return nil end
            if tostring(control.Type or ""):find("Button", 1, true) then return control end
            local found
            if ui.walk then
                pcall(ui.walk, control, function(o)
                    if found then return true end
                    if o ~= control and tostring(o.Type or ""):find("Button", 1, true) then found = o; return true end
                end, 200, 12)
            end
            return found
        end
        local function clickBinding(control, fallback)
            local button = buttonIn(control)
            if button then return { click = button, tooltipControl = button } end
            -- The command fallback still shows the control's tooltip on Space.
            if fallback and control then fallback.tooltipControl = control end
            return fallback
        end
        -- Space: the tooltip the game hangs on this control (or on an element inside it,
        -- which H.tooltip searches for).
        local function withTip(binding, control)
            if control then binding.tooltipControl = control end
            return binding
        end
        -- An action's own card is the LSTooltip on its slot's contentContainer border
        -- (HotBar.xaml HotBarTemplate), bound to that slot. Found on Space only: the bar
        -- holds dozens of slots and the scan is not worth doing on every tick.
        local function slotTooltip(slot)
            return function()
                local found, want = nil, tostring(slot)
                if not ui.walk then return nil end
                pcall(ui.walk, root, function(o)
                    if found then return true end
                    if read(o, "Name") == "contentContainer" and tostring(read(o, "DataContext")) == want then
                        found = o; return true
                    end
                end, 8000, 96)
                return found
            end
        end
        -- A button's caption and shortcut from the game's input events (FindInputEventConverter).
        local events = {}
        for _, e in ipairs(list(uiData, "InputEvents")) do
            local id = read(e, "EventName") or read(e, "EventId") or read(e, "Id") or read(e, "Name")
            if id then events[enum(id) or tostring(id)] = e end
        end
        local function caption(id)
            local e = events[id]
            if not e then return nil end
            local c, key = plain(read(e, "Caption")), plain(read(e, "Shortcut"))
            if key and _G.Lang and _G.Lang.keyLabel then key = _G.Lang.keyLabel(key) end
            if c and key then return c .. ", " .. key end
            return c
        end

        -- Character: portrait name and health, the class icon (character sheet), the level-up
        -- button while the game shows it (a level to take, out of combat), movement left.
        local actor = state and state.actor
        if actor then
            local line = actor.name
            if actor.health and actor.health.hp then line = line .. ", " .. actor.health.hp .. "/" .. tostring(actor.health.max) end
            add({ key = "character/portrait", label = line, stop = "character", role = "Text" }, { passive = true })
        end
        local sheetLabel = caption("ToggleInventory") or plain(QUICK_MENU.CharacterSheet)
        if named.ClassIcon and sheetLabel then
            add({ key = "character/sheet", label = sheetLabel, stop = "character" }, clickBinding(named.ClassIcon, command("CustomEvent", "ToggleCharacterPanel")))
        end
        local levelUpLabel = plain(TIP.HotBarLevelUpButton)
        if named.HotBarLevelUpButton and levelUpLabel then
            add({ key = "character/levelup", label = levelUpLabel, stop = "character", enabled = enabled("HotBarLevelUpButton") },
                clickBinding(named.HotBarLevelUpButton, command("StartLevelUp", character)))
        end
        local move = read(uiData, "MovementResourceCostPreview")
        local moveValue = tonumber(read(move, "Value") or read(read(move, "ActionResource"), "Value"))
        if moveValue then
            add({ key = "character/movement", label = F("CombatMovementLeft", "%s movement", F("CombatMetres", "%s m", string.format("%.1f", moveValue))),
                stop = "character", role = "Text" }, { passive = true })
        end

        -- Weapons: the equipped weapons (a click attacks with them) and the switches.
        local equipment = read(character, "Equipment")
        for _, w in ipairs({ { "MeleeWeapon", "MeleeMainHand", "UseMeleeWeaponCommand" }, { "RangedWeapon", "RangedMainHand", "UseRangedWeaponCommand" } }) do
            local vm = read(equipment, w[2])
            local item = vm and (read(vm, "Item") or vm)
            local name = item and plain(read(item, "Name"))
            if named[w[1]] and name then
                add({ key = "weapons/" .. w[1], label = name, stop = "weapons", enabled = enabled(w[1]) },
                    withTip(command(w[3]), named[w[1]]))
            end
        end
        local setLabel = caption("ToggleWeaponSet")
        if named.MeleeToggle and setLabel then
            add({ key = "weapons/set", label = setLabel, stop = "weapons", role = "TickBox", value = read(pcp, "HasRangedSetActive") == true,
                enabled = enabled("RangedToggle") or enabled("MeleeToggle") }, withTip(command("SwitchWeaponSetCommand"), named.MeleeToggle))
        end
        local dualLabel = caption("ToggleDualWielding")
        if named.DualWieldToggle and dualLabel and read(pcp, "IsDualWieldingAllowed") == true then
            add({ key = "weapons/dual", label = dualLabel, stop = "weapons", role = "TickBox",
                value = read(pcp, "IsDualWieldingToggledOn") == true, enabled = enabled("DualWieldToggle") },
                withTip(command("ToggleDualWieldingCommand"), named.DualWieldToggle))
        end
        if named.LightSourceToggle and plain(TIP.LightSourceToggle) then
            add({ key = "weapons/light", label = plain(TIP.LightSourceToggle), stop = "weapons",
                enabled = enabled("LightSourceToggle") }, withTip(command("SwapLightSourceCommand"), named.LightSourceToggle))
        end

        -- Actions: one zone per bar, in the order the bar draws them; Ctrl+Up/Down jumps.
        local function barTitle(kind) return barName(kind, character) end
        -- Only what the bar shows now (HotBar.xaml, heard 2026-11-30: a filter picked and every
        -- action still listed). The Passives and Custom decks and the resource filter's
        -- SingleHotBar are drawn over the bars; otherwise the Concertina gives the whole width
        -- to CurrentShownDeck (HYPOTHESIS: the side bar goes with Common), or shows all.
        local deckShown = enum(read(read(model, "CurrentShownDeck"), "HotBarType"))
        local filterText = plain(read(model, "CurrentSingleHotbarFilter"))
        local variants = read(model, "IsShowingAContainerWithVariants") == true and read(model, "SingleHotBar") ~= nil
        local bars, forced = list(pcp, "KeyboardHotBars"), nil
        -- The number key each action already sits on: the Custom bar's slots carry the key the
        -- game shows (HotKey "1"), and the same action elsewhere on the bar says it too.
        local numberKeys = {}
        do
            local custom
            for _, bar in ipairs(bars) do
                if enum(read(bar, "HotBarType")) == "CustomHotBar" then custom = bar end
            end
            custom = custom or read(pcp, "CustomHotBar")
            for _, slot in ipairs(custom and list(custom, "SlotList") or {}) do
                local content, hotKey = read(slot, "Content"), keyName(plain(read(slot, "HotKey")))
                local id = content and actionId(content)
                if id and id ~= "" and hotKey and not numberKeys[id] then numberKeys[id] = hotKey end
            end
        end
        if variants then
            -- The variants, untitled: the spell's name is in each of them.
            bars, forced = { read(model, "SingleHotBar") }, "SingleHotBar"
        elseif read(model, "IsShowingPassivesDeck") == true and read(pcp, "PassivesHotBar") then
            bars, forced = { read(pcp, "PassivesHotBar") }, "PassivesHotBar"
        elseif read(model, "IsShowingCustomDeck") == true and read(pcp, "CustomHotBar") then
            bars, forced = { read(pcp, "CustomHotBar") }, "CustomHotBar"
        elseif filterText and filterText ~= "" and read(model, "SingleHotBar") then
            bars, forced = { read(model, "SingleHotBar") }, "SingleHotBar"
            snapshot.regionTitles["zone/SingleHotBar"] = filterText
        elseif deckShown and deckShown ~= "InvalidHotBar" then
            local only = {}
            for _, bar in ipairs(bars) do
                local kind = enum(read(bar, "HotBarType"))
                if kind == deckShown or (deckShown == "CommonHotBar" and kind == "FixedSideBar") then only[#only + 1] = bar end
            end
            if #only > 0 then bars = only end
        end
        for b, bar in ipairs(bars) do
            local kind = forced or enum(read(bar, "HotBarType")) or tostring(b)
            local region = "zone/" .. (kind == "FixedSideBar" and "CommonHotBar" or kind)
            snapshot.regionTitles[region] = snapshot.regionTitles[region] or barTitle(kind)
            local any = false
            for s, slot in ipairs(list(bar, "SlotList")) do
                local content = read(slot, "Content")
                if content then
                    any = true
                    local item = enum(read(slot, "SlotType")) == "Item"
                    local id = actionId(content) or (b .. "/" .. s)
                    local slotKey = "slot/" .. kind .. "/" .. id
                    -- The second place of an action on a bar is a row of its own (add), with its own reason.
                    if used[slotKey] then local n = 2; while used[slotKey .. "/" .. n] do n = n + 1 end; slotKey = slotKey .. "/" .. n end
                    local reason, waiting = focusedReason(slotKey, model, slot, content, read(slot, "CanUse") == true, moment)
                    if waiting then snapshot.mark = nil end
                    local label, usable = slotLabel(slot, content, item, reason)
                    if kind ~= "CustomHotBar" and numberKeys[id] then
                        label = label .. ", " .. F("CombatKey", "key %s", numberKeys[id])
                    end
                    local upcasts = (not item) and list(content, "SpellUpcast") or {}
                    -- An action on a bar the server knows can be put on a number key (Backslash),
                    -- on the bar of the character it is shown for: the world host's own character
                    -- is not read again while the bar is open, and after F2 the request went to
                    -- the one selected before (blindadventurer, review of #5, 2026-12-19).
                    local barIndex = M.BAR_INDEX[kind]
                    local key = add({ key = slotKey, label = label, value = passiveValue(slot),
                        stop = "actions", region = region,
                        activate = true, secondary = #upcasts > 1 or nil, assignKey = barIndex ~= nil or nil },
                        { slot = slot, usable = usable, findTooltip = slotTooltip(slot), description = description(content),
                          hotbar = barIndex and { bar = barIndex, slot = tonumber(read(slot, "SlotIndex")),
                              character = read(character, "EntityUUID") and tostring(read(character, "EntityUUID")) or nil,
                              action = actionId(content),
                              name = plain(read(content, "Name")) or label:match("^[^,]+") } })
                    snapshot.initialKey = snapshot.initialKey or key
                    if #upcasts > 1 and M.expanded[key] then
                        for _, upcast in ipairs(upcasts) do
                            local level = tonumber(read(upcast, "SlotLevel")) or 0
                            local can = read(upcast, "CanUse") == true
                            local text = F("CombatAtLevel", "at level %s", level)
                            if not can then text = T("CombatUnavailable", "unavailable") .. ", " .. text end
                            add({ key = key .. "/level/" .. level, label = text, stop = "actions", region = region, activate = true },
                                { slot = upcast, usable = can })
                        end
                    end
                end
            end
            if not any and kind == "CustomHotBar" and barTitle(kind) then
                -- The empty Custom bar is still on screen, to drop actions on.
                add({ key = "slot/CustomHotBar/empty", label = barTitle(kind), stop = "actions", region = region, role = "Text" },
                    { passive = true, bar = bar })
            end
        end
        -- The variants deck: the cursor lands on the first variant once the game shows them, and
        -- Escape is the deck's own close button (its click cancels and clears the deck), not the
        -- bar's close; back on the bar, the cursor lands on the spell again.
        if variants then
            local first
            for _, entry in ipairs(snapshot.entries) do
                if entry.stop == "actions" then first = entry.key break end
            end
            if M.landing and first then snapshot.landKey, M.landing = first, nil end
            if named.CloseFilterBtn then
                local close = clickBinding(named.CloseFilterBtn, command("ClearSingleHotbarCommand"))
                if close then
                    close.closesVariants, close.combat, close.model = true, true, model
                    bindings.closeVariants, snapshot.back = close, "closeVariants"
                end
            end
        elseif M.returning then
            for _, entry in ipairs(snapshot.entries) do
                if entry.key == M.returning then snapshot.landKey, M.returning = entry.key, nil break end
            end
        end

        -- Resources: what the turn has left; a click filters the bar to actions that use it, and
        -- a click on the filtering one shows every action again (the button's Click triggers).
        local resourceButtons = {}
        if named.ActionResourcesList and ui.walk then
            pcall(ui.walk, named.ActionResourcesList, function(o)
                if tostring(o.Type or ""):find("Button", 1, true) then
                    local dc = read(o, "DataContext")
                    if dc ~= nil then resourceButtons[tostring(dc)] = o end
                    return true
                end
            end, 600, 24)
        end
        for _, line in ipairs(resourceLines(list(uiData, "ActionResourcesCostPreview"))) do
            if line.preview then
                local label = line.label
                if filterName == line.name then label = label .. ", " .. T("CombatFilterOn", "filter on") end
                add({ key = line.key, label = label, stop = "resources" },
                    clickBinding(resourceButtons[tostring(line.preview)], command("FilterActionResourceCommand", line.preview)))
            else
                add({ key = line.key, label = line.label, stop = "resources", role = "Text" }, { passive = true })
            end
        end
        -- The filtering row says so, as the game marks its button (HotBar.xaml: the bar's
        -- CurrentSingleHotbarFilter equals the resource's Name). The row under the cursor is said
        -- again when its words change, so Enter is heard as "filter on", and its absence when the
        -- filter is lifted; a bar opened with a filter still on says it on that row.
        local cantrips = plain(TIP.Cantrips)
        if named.CantripResourceButton and cantrips then
            local label = filterName == cantrips and (cantrips .. ", " .. T("CombatFilterOn", "filter on")) or cantrips
            add({ key = "resources/cantrips", label = label, stop = "resources" }, clickBinding(named.CantripResourceButton, command("FilterCantripsCommand", TIP.Cantrips)))
        end

        -- Reactions: each with its on/off state, in the Resources part after the counters. A
        -- reaction is spent like one (Opportunity Attack takes the turn's reaction), and the
        -- list is short; a part of its own was one more Tab for two or three rows (the player's
        -- wish, 2026-12-18). They are switched on the character panel's reactions page
        -- (CharacterSheetTemplates_k InterruptPanelTemplate), which a click on the bar's
        -- reactions line opens; the row is that button, not a switch of its own.
        for i, interrupt in ipairs(list(pcp, "Interrupts")) do
            local name = plain(read(interrupt, "Name")) or plain(read(read(interrupt, "Interrupt"), "Name"))
            if name then
                add({ key = "reactions/" .. i .. "/" .. name, label = name, stop = "resources",
                    value = read(interrupt, "Enabled") == true },
                    clickBinding(named.ReactionsLineBtn, command("CustomEvent", "ToggleInterrupts")))
            end
        end

        -- Sections: the tabs under the bar; a second click on the shown tab shows all again.
        -- Enter clicks the tab's own button (HotBar.xaml BottomLinks): its Click triggers pick
        -- the command and turn the authored text into the deck enum, and Passives runs
        -- SetIsShowingPassivesDeckCommand after its storyboard. Calling
        -- SetCurrentShownDeckCommand with a Lua string was refused: "unavailable" (2026-11-30).
        -- The stop is listed only while a section is picked, to show all again. With all
        -- shown, the list of actions already holds every bar as a zone and Ctrl+Up/Down jumps
        -- from one to the next: a stop that only narrows the list was a second way to the same
        -- place, and confusing to meet between the actions and the turn (heard 2026-12-18).
        local shown = enum(read(read(model, "CurrentShownDeck"), "HotBarType"))
        local passives = read(model, "IsShowingPassivesDeck") == true
        local sections, picked = {}, false
        local tabs = { { "HotbarDeckButton_Common", "CommonHotBar" }, { "HotbarDeckButton_Class", "ClassHotBar" },
            { "HotbarDeckButton_Items", "ItemHotBar" }, { "HotbarDeckButton_Passives", "PassivesHotBar" } }
        for _, tab in ipairs(tabs) do
            local title = barTitle(tab[2])
            if named[tab[1]] and title then
                local on = tab[2] == "PassivesHotBar" and passives or shown == tab[2]
                picked = picked or on
                sections[#sections + 1] = { { key = "sections/" .. tab[2], label = title, stop = "sections", selected = on or nil },
                    clickBinding(named[tab[1]], command("SetCurrentShownDeckCommand", on and "InvalidHotBar" or tab[2])) }
            end
        end
        if named.HotbarDeckButton_Custom and barTitle("CustomHotBar") then
            local custom = read(model, "IsShowingCustomDeck") == true
            picked = picked or custom
            sections[#sections + 1] = { { key = "sections/CustomHotBar", label = barTitle("CustomHotBar"), stop = "sections", selected = custom or nil },
                clickBinding(named.HotbarDeckButton_Custom, command("SetIsShowingCustomDeckCommand", not custom)) }
        end
        if picked then for _, section in ipairs(sections) do add(section[1], section[2]) end end

        -- Turn and rest.
        -- The input event's caption when the game has it, else the button's own game text: in
        -- turn-based mode out of a fight neither End turn nor Leave turn-based mode was listed
        -- (live 2026-12-17), so a keyboard player could not get out of it.
        local turn = {
            { "EndTurnButton", caption("UIEndTurn") or plain(TIP.EndTurnButton), "EndTurn" },
            { "CancelEndTurnButton", caption("UICancelEndTurn") or plain(TIP.CancelEndTurnButton), "CancelEndTurn" },
            { "FleeButton", caption("UIFleeFromCombat") or plain(TIP.FleeButton), "Flee" },
            { "EnterFTBButton", caption("UIEnterTurnBased") or plain(TIP.EnterFTBButton), "ToggleTurnBasedMode" },
            { "ExitFTBButton", caption("UILeaveTurnBased") or plain(TIP.ExitFTBButton), "ToggleTurnBasedMode" },
            { "ShortRestItem", plain(TIP.ShortRestItem), "ShortRest" },
            { "LongRestItem", plain(TIP.LongRestItem), "CampTravel" },
            { "GoToCampItem", plain(TIP.GoToCampItem), "GoToCamp" } }
        for _, t in ipairs(turn) do
            if named[t[1]] and t[2] then
                local row = { key = "turn/" .. t[1], label = t[2], stop = "turn", enabled = enabled(t[1]) }
                if t[1] == "FleeButton" and not row.enabled then
                    local cause = plain(read(pcp, "FleeBlockCause"))
                    if cause then row.label = row.label .. ", " .. cause end
                end
                add(row, withTip(command(t[3]), named[t[1]]))
            end
        end

        -- The bar's own options (hotbarOptions: the lock, more and fewer rows) are not listed. The
        -- rows only change how many icons are drawn, and this screen reads every slot from the
        -- model whatever is drawn; the lock only stops a mouse from dragging slots, and the
        -- graph drags none. A stop no keyboard player needs is a stop in the way (2026-12-13).

        -- Turn order.
        if state and state.inCombat and combat.order then
            for i, who in ipairs(combat.order()) do
                local bits = { who.name }
                if who.enemy then bits[#bits + 1] = T("CombatEnemy", "enemy") end
                if who.current then bits[#bits + 1] = T("CombatActingNow", "acting now") end
                -- The hourglass on one of ours in a shared turn, in a11y-combat's words (endedText;
                -- this file repeats "acting now" and the health the same way). The row is the
                -- portrait's state, so a turn ended under the cursor reads the row again. Which
                -- one is selected is left to Shift+R and the bar's Character part: as the row's
                -- `selected`, F1 to F4 said "not selected" on the row the cursor stood on.
                if who.ended then
                    bits[#bits + 1] = who.undo and T("CombatTurnEndedUndo", "turn ended, can be taken back") or T("CombatTurnEnded", "turn ended")
                end
                if who.health and who.health.hp then
                    bits[#bits + 1] = who.health.hp <= 0 and T("CombatDown", "down")
                        or F("CombatHealth", "%s of %s health", who.health.hp, who.health.max)
                end
                add({ key = "order/" .. i .. "/" .. who.name, label = table.concat(bits, ", "), stop = "order", role = "Text" },
                    { passive = true })
            end
        end

        if #snapshot.entries == 0 then return nil, "action bar empty" end
        snapshot.initialKey = snapshot.initialKey or snapshot.entries[1].key
        bindings.close = { combat = true, close = true }
        return snapshot, bindings
    end

    function G.perform(binding, action, key, direction)
        if action == "focus" then
            -- An unavailable action is said with the game's reason, which the next read asks for
            -- (focusedReason): the line waits for that read, as for a row not drawn yet.
            local fresh = key ~= asked.key
            if fresh then asked = { key = key } end
            if fresh and binding.slot and not binding.usable and read(binding.slot, "Content")
                and makeTooltip(binding.model, binding.slot) then
                asked.sent = 0
                return true, "pending"
            end
            return true
        end
        local reason = asked.key == key and asked.text or nil
        asked = { key = asked.key, text = asked.text, moment = asked.moment }
        if binding.close then
            if action ~= "activate" then return false end
            M.open = false
            ui.speak(T("CombatHudClosed", "Action bar closed"))
            return true
        end
        if binding.passive then return false end
        -- Escape on the variants deck: back on the bar, the cursor returns to the spell.
        if binding.closesVariants and action == "activate" then M.returning = M.variantsFrom end
        if action == "secondary" and key and binding.slot then
            M.expanded[key] = not M.expanded[key] or nil
            return true
        end
        -- Put the action on a number key (1 to 12, the game's UISelectSlot), or take it off
        -- every number key (0): asked of the server's hotbar system as a mouse drop is
        -- (a11y-world-server, M.hotkey), which answers when the game has done it. The number
        -- comes as the press's direction; key is the entry's own key.
        if action == "assign" then
            local hotbar, host = binding.hotbar, _G.WorldUI and _G.WorldUI.host
            if not (hotbar and hotbar.slot and hotbar.character and host and host.hotkey) then return false end
            return host.hotkey(hotbar.bar, hotbar.slot, direction, hotbar.name, hotbar.action, hotbar.character)
        end
        if action ~= "activate" then return false end
        -- A section tab: the game's own button is clicked.
        if binding.click then
            if not ui.press then return false end
            local ok, done = pcall(ui.press, binding.click)
            return ok and done == true
        end
        -- A button runs the command its click runs (HotBar.xaml).
        if binding.command then
            local command = read(binding.model, binding.command)
            if not command then return false end
            return pcall(function() command:Execute(binding.arg) end)
        end
        if not binding.slot then return false end
        if not binding.usable then
            -- Enter on an unavailable action says why instead (its label already does).
            ui.speak(T("CombatUnavailable", "unavailable") .. (reason and ", " .. reason or ""))
            return true
        end
        local command = read(binding.model, "UseSlotCommand")
        if not command then return false end
        local toggle = enum(read(binding.slot, "SlotType")) == "Passive"
        local ok = pcall(function() command:Execute(binding.slot) end)
        -- Stay on a passive. The graph reads the game's answer on refresh and
        -- speaks the change once, even when it arrives after the command returns.
        if toggle then return ok end
        -- A spell with variants readies nothing: the game shows its variants on the bar, and the
        -- bar stays open on them (M.landing). Known by its own variants list alone (2026-12-09:
        -- Knowledge of the Ages lists 5, each variant none). The open deck is no sign: it is
        -- still open when a variant is pressed, and taking it for one kept the bar open on every
        -- variant and put the cursor back on the first instead of aiming.
        local content = ok and read(binding.slot, "Content")
        local variantCount = content and #list(content, "SpellVariants") or 0
        if ok and variantCount > 0 then
            if ui.trace then
                ui.trace(string.format("variants %s: %d listed", tostring(plain(read(content, "Name"))), variantCount))
            end
            M.landing, M.variantsFrom = key or true, key
            return true
        end
        -- Back to the world: aiming happens there (period, comma, I, Enter, Backspace).
        if ok then
            M.open = false
            -- The combat layer keeps what was chosen: out of a fight the main-hand attack was
            -- chosen and the game showed nothing readied (live 2026-11-30).
            local content = read(binding.slot, "Content")
            local combat = _G.WorldUI and _G.WorldUI.combat
            if content and combat and combat.chose then
                combat.chose(tostring(read(content, "PrototypeID") or ""), plain(read(content, "Name")), read(content, "SpellSlotLevel"),
                    #list(content, "SpellUpcast") > 1 or (tonumber(read(content, "MaxTargets")) or 1) > 1)
            end
        end
        return ok
    end
    G.resourceLines = resourceLines
    return G
end

return M
