-- Keyboard loot window: Container.xaml, x:Name ContainerWidget, ContextName ContainerInventory
-- (the host names widgets by ContextName first), data context gui::DCContainerInventory.
-- The slots are icons, so names come from the view models, not the visual tree:
--   DataContext.CurrentPlayer.ContainerInventoryList[]   the open containers (Name, EntityUUID)
--     .LootInventory.Slots[]                              ls.VMInventorySlot (Index, Object)
--       .Object                                           ls.VMItem (Name, Description, Count,
--                                                         Gold, IsStolen, EntityUUID, Stats)
--   DataContext.TakeItemCommand.ActionCommand(item VM)    what double-clicking a slot does
--   DataContext.TakeAllAndCloseCommand.ActionCommand()    the Take all button (UITakeAll)
-- Facts from ref/bg3 Game/Container.lua (verified there on 2026-09-24), checked against the
-- current Container.xaml and DataTemplates.xaml (slot MouseDoubleClick) on 2026-11-19. Escape is left to
-- the game (UICancel closes the window); Space stays the graph's description reader.
--
-- Controller twins, followed (the game drives them; the graph presses nothing and takes no key):
--   Container_c.xaml   x:Name Container_c, the same ContextName and DCContainerInventory. One
--                      container at a time: containerName shows UIData.CurrentContainer, the
--                      others are a strip of icons nobody can focus (ContainerHeaderList).
--                      ContainerListBox holds its slots, a 7 x 5 LSGrid of ListBoxItems whose
--                      DataContext is the slot (VMInventorySlot) and whose CellRoot carries the
--                      item (DataContext Object), which is what the widget's FocusedElement points
--                      at. PlayerInvToggle (UITabNext) shows the selected character's own bag
--                      beside it, CharacterListBox, the same way. The prompts are LSButtons with a
--                      BoundEvent and a translated Tag; CancelMultiSelectButton shows only while
--                      several items are being picked (ls:MultiSelect.IsEnabled on a list).
--   Pickpocket_c.xaml  x:Name Pickpocket_c, ContextName Pickpocket, DCPickpocket: a near copy,
--                      with the victim's Container in place of the container list.
local M = {}
-- Pickpocket.xaml, the keyboard page (x:Name Pickpocket, ContextName Pickpocket), is read here too,
-- as Pickpocket_c is: the same DCPickpocket. The victim's Container.Inventory.Slots in
-- inventoryListBox. SelectionChanged runs SelectItemCommand. StealBtn runs TakeItemCommand
-- with the selected slot. Use that path to keep the roll and selection in sync.
M.WIDGETS = { ContainerInventory = true, ContainerWidget = true, Pickpocket = true }
M.CONTROLLER = { Container_c = true, Pickpocket_c = true }
local TAKE_ALL = "h1cc89290gfa2eg406cg9e5bg75a612b65633"

function M.new(ui)
    local read = ui.read
    local L = {}
    local pickSelection
    local function token(value)
        value = tostring(value or "")
        return #value .. ":" .. value
    end
    local function list(object, name)
        local collection = object and read(object, name)
        local out = {}
        if not collection then return out end
        local ok, count = pcall(function() return #collection end)
        if not ok or type(count) ~= "number" then return out end
        if count > 2048 then error("Loot slot limit exceeded") end
        for i = 1, count do
            local value = collection[i]
            if value ~= nil then out[#out + 1] = value end
        end
        return out
    end
    local function number(value)
        value = tonumber(value)
        if not value then return nil end
        if value == math.floor(value) then return string.format("%d", value) end
        return string.format("%.1f", value)
    end

    -- Command objects are the stock SE Noesis bindings; Ext.Graph has no
    -- parameterised command call. A missing or refusing command is not dispatched.
    function L.execute(owner, name, parameter)
        local holder = owner and read(owner, name)
        local command = holder and read(holder, "ActionCommand")
        if not command then return false end
        local ok, can = pcall(function() return command:CanExecute(parameter) end)
        if ok and can == false then return false end
        return (pcall(function() command:Execute(parameter) end))
    end

    local function itemLabel(item, picking)
        local itemName = ui.text(read(item, "Name")) or ui.translate("Item", "item")
        local count = tonumber(read(item, "Count")) or 1
        local label = count > 1 and ui.format("LootItemCount", "%s, quantity %s", itemName, count) or itemName
        if read(item, "IsStolen") == true then label = label .. ", " .. ui.translate("Stolen", "stolen") end
        -- Taking it would be stealing, by the game's own check (a11y-world-host, h.stealing), in
        -- the game's own word.
        -- The view model's EntityUUID is no Lua string; the scanner keys things by the text.
        local world, id = _G.WorldUI and _G.WorldUI.host, read(item, "EntityUUID")
        if not picking and world and world.stealing and id ~= nil and world.stealing(tostring(id)) then
            label = label .. ", " .. ui.translate("h884b6c13g5338g497dga91bg582640938cf9", "steal")
        end
        return label, count, itemName
    end
    local function itemDetails(item)
        local details = {}
        local description = ui.text(read(item, "Description"))
        if description and not description:find("%[%d+%]") then details[#details + 1] = description end
        local gold = number(read(item, "Gold"))
        if gold then details[#details + 1] = ui.format("LootValue", "Value in gold: %s", gold) end
        details[#details + 1] = ui.weightLine(item)
        return #details > 0 and table.concat(details, ". ") or nil
    end
    local function id(object) return tostring(object) end
    -- The element inside a cell that carries the item's card (DataTemplates.xaml, CellRoot).
    local function cardIn(cell)
        local found
        pcall(ui.walk, cell, function(object)
            if not found and read(object, "ToolTip") ~= nil then found = object end
            return found ~= nil
        end, 600, 32)
        return found
    end
    -- The keyboard windows list their slots from the model; the cell drawn for a slot is looked
    -- for only when Space asks for its card, once for the whole window.
    local function cardFinder(root)
        local cells
        return function(slot)
            return function()
                if not cells then
                    cells = {}
                    pcall(ui.walk, root, function(object)
                        if not ui.class(object):find("ListBoxItem", 1, true) then return end
                        local held = read(object, "DataContext")
                        if held == nil or not ui.class(held):find("InventorySlot", 1, true) then return end
                        cells[id(held)] = object
                        return true
                    end, 12000, 96)
                end
                local cell = cells[id(slot)]
                return cell and cardIn(cell)
            end
        end
    end

    -- The controller twin: the game's cursor walks the cells, the graph says where it is. Cells
    -- come from the realized lists, empty ones included, so the d-pad is heard on every step.
    local function follow(widget, model)
        local root = widget.object
        local player = read(model, "CurrentPlayer")
        local lists, prompts, texts, multi = {}, {}, {}, false
        ui.walk(root, function(object, _, parent)
            local name, kind = read(object, "Name"), ui.class(object)
            local side = parent and lists[id(parent)]
            if name == "ContainerListBox" or name == "CharacterListBox" then
                local list = { side = name == "ContainerListBox" and "container" or "character", cells = {} }
                lists[#lists + 1], lists[id(object)] = list, list
                return
            end
            if side then
                lists[id(object)] = side
                if kind:find("ListBoxItem", 1, true) then
                    side.cells[#side.cells + 1] = object
                    return true
                end
                return
            end
            if name == "containerName" then texts.container = ui.text(read(object, "Text")); return true end
            if name == "CancelMultiSelectButton" then multi = true end
            local event = read(object, "BoundEvent")
            if event and kind:find("Button", 1, true) then
                -- PlayerInvToggle keeps its caption on the hint inside it.
                local caption = ui.text(read(object, "Tag"))
                if not caption then
                    pcall(ui.walk, object, function(child)
                        caption = caption or ui.text(read(child, "Tag"))
                        return caption ~= nil
                    end, 64, 8)
                end
                if caption then
                    prompts[#prompts + 1] = { object = object, label = caption, event = event, name = name,
                        checked = kind:find("Toggle", 1, true) and read(object, "IsChecked") or nil }
                end
                return true
            end
        end, 12000, 96)
        local current = player and read(player, "UIData")
        current = current and read(current, "CurrentContainer")
        local containers = list(player, "ContainerInventoryList")
        local place
        for c, container in ipairs(containers) do
            if current and id(container) == id(current) then place = c end
        end
        local name = texts.container or (current and ui.text(read(current, "Name")))
        local victim = read(model, "Container")
        name = name or (victim and ui.text(read(victim, "Name"))) or ui.translate("Loot", "Loot")
        local character = player and read(player, "SelectedCharacter")
        -- The title is the container's name: opening on the player's bag or a prompt names that side.
        local snapshot = { key = "Loot", entries = {}, titleStop = "container", stopTitles = {
            container = name,
            character = character and ui.text(read(character, "Name")) or ui.translate("h283ce3cbg6733g4d4fgb15ag88eaac9d99fa", "Inventory"),
            actions = ui.translate("LootActions", "Actions") },
            title = #containers > 1 and place and ui.format("LootContainerOf", "%s, %s", name,
                ui.format("PositionOf", "%s of %s", place, #containers)) or name,
            -- Moving and taking change cells, not the screen; another container or bag is a new one.
            context = table.concat({ widget.name, id(root), id(model), id(current or victim), id(character) }, ":") }
        local bindings = {}
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = false
            if row.enabled == nil then row.enabled = true end
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
        end
        for _, side in ipairs(lists) do
            for i, cell in ipairs(side.cells) do
                local slot = read(cell, "DataContext")
                local item = slot and read(slot, "Object")
                local selected = multi and read(cell, "IsSelected") == true or nil
                if item then
                    local key = "item/" .. side.side .. "/" .. tostring(read(item, "EntityUUID") or i)
                    if bindings[key] then key = key .. "/" .. i end
                    add({ key = key, label = (itemLabel(item)), stop = side.side, selected = selected,
                        reason = _G.InventoryGraph.marks(ui, item), marks = true },
                        { passive = true, container = cell, model = item, description = itemDetails(item),
                          findTooltip = function() return cardIn(cell) end })
                else
                    add({ key = "empty/" .. side.side .. "/" .. i, label = ui.translate("LootEmpty", "Empty"),
                        stop = side.side, role = "Text", selected = selected }, { passive = true, container = cell })
                end
            end
        end
        for i, prompt in ipairs(prompts) do
            local key = "button/" .. tostring(prompt.name or i)
            if not bindings[key] then
                -- A prompt is pressed on the pad, never by the graph: name the button.
                add({ key = key, label = prompt.label, stop = "actions", selected = prompt.checked == true or nil,
                    value = ui.buttonName(prompt.event) }, { passive = true, control = prompt.object })
            end
        end
        if #snapshot.entries == 0 then return nil, "loot window opening" end
        -- Nothing left on the container's side, by the slots its list is bound to: they are right
        -- from the window's first frame, while the cells and the game's cursor come later (probe,
        -- 2026-12-03). Said while the cursor is on nothing (a11y-graph-nav.lua).
        local holds = false
        for _, slot in ipairs(list(current and read(current, "LootInventory"), "Slots")) do
            if read(slot, "Object") ~= nil then holds = true; break end
        end
        if current and not holds then snapshot.emptyText = ui.translate("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty") end
        return snapshot, bindings
    end

    local sentences = ui.sentences
    local function rendered(object) return object and ui.renderedText(object) or nil end
    -- A screen's prompts: each button the game binds, its caption and the pad button it raises.
    local function prompt(add, bindings, object, name, held)
        local caption = ui.label(object)
        if not caption then return end
        local key = "button/" .. tostring(name or read(object, "BoundEvent") or caption)
        if bindings[key] then return end
        add({ key = key, label = caption, stop = "actions", value = ui.promptValue(object, held),
            enabled = read(object, "IsEnabled") ~= false }, { passive = true, control = object })
    end
    local function screen(key, title, context)
        local snapshot = { key = key, title = title, entries = {}, context = context,
            stopTitles = { actions = ui.translate("LootActions", "Actions") } }
        local bindings = {}
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = false
            if row.enabled == nil then row.enabled = true end
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
        end
        return snapshot, bindings, add
    end

    local function pickpocket(widget, model)
        local root = widget.object
        local victim = read(model, "Container")
        local name = victim and ui.text(read(victim, "Name"))
        local snapshot = { key = "Pickpocket", title = name or ui.translate("Pickpocket", "Pickpocket"), entries = {},
            stopTitles = { items = name or ui.translate("Pickpocket", "Pickpocket"),
                actions = ui.translate("LootActions", "Actions") }, repeatNavigation = true, openFresh = true }
        local bindings, signature = {}, { token(widget.name), token(root), token(model), token(victim) }
        snapshot.titleScope = table.concat(signature)
        snapshot.rebuildScope, snapshot.passiveScope = snapshot.titleScope, snapshot.titleScope
        snapshot.quietRebuild, snapshot.quietUpdates = true, true
        local controls = ui.named(root, { inventoryListBox = true, StealBtn = true, CloseBtn = true }, 12000, 96)
        local inventory, steal = controls.inventoryListBox, controls.StealBtn
        local function itemAction(slot, key, label, action)
            if not inventory then return false end
            local api = ui.api()
            if action == "focus" then
                api.ScrollItemIntoView(inventory, slot)
                return true
            end
            if action ~= "activate" then return false end
            -- Select the exact object represented by the row.
            if id(read(inventory, "SelectedItem")) ~= id(slot)
                and not api.SetControlValue(inventory, "SelectedItem", slot) then return false end
            if id(read(inventory, "SelectedItem")) ~= id(slot) then return false end
            pickSelection = { scope = snapshot.titleScope, key = key, label = label }
            ui.speak(ui.format("PickpocketSelected", "Selected item: %s", label))
            return true
        end
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = false
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            binding.enabled = row.enabled ~= false
            signature[#signature + 1] = token(row.key) .. token(row.label)
        end
        local items, selectedKey, selectedLabel, selectedName, selectedCount = 0, nil, nil, nil, nil
        local card = cardFinder(root)
        local selected = read(inventory, "SelectedItem")
        for s, slot in ipairs(list(read(victim, "Inventory"), "Slots")) do
            local item = read(slot, "Object")
            if item then
                items = items + 1
                local label, count, itemName = itemLabel(item, true)
                local key = "item/" .. tostring(read(item, "EntityUUID") or item)
                if bindings[key] then key = key .. "/" .. s end
                add({ key = key, label = label, stop = "items", activate = true,
                    reason = _G.InventoryGraph.marks(ui, item), marks = true },
                    { layer = function(action) return itemAction(slot, key, label, action) end, description = itemDetails(item),
                      findTooltip = card(slot) })
                signature[#signature + 1] = token(item) .. token(count)
                snapshot.initialKey = snapshot.initialKey or key
                if id(slot) == id(selected) then
                    selectedKey, selectedLabel, selectedName, selectedCount = key, label, itemName, count
                end
            end
        end
        local function wasPicked()
            return selectedKey ~= nil and pickSelection ~= nil and pickSelection.scope == snapshot.titleScope
                and pickSelection.key == selectedKey and pickSelection.label == selectedLabel
        end
        local difficulty
        if items == 0 then
            add({ key = "empty", label = ui.translate("LootEmpty", "Empty"), stop = "items", role = "Text" },
                { passive = true, control = root })
        elseif items == 1 and selectedKey then
            -- The game shows no chance at -1. On a list with several items a valid chance
            -- can still describe the previous selection, so leave that preview unsaid.
            local roll = read(model, "Roll")
            local chance = tonumber(read(roll, "Chance"))
            if chance and chance >= 0 and read(roll, "Finished") ~= true then
                difficulty = number(read(roll, "DifficultyCheck"))
                if difficulty and wasPicked() then
                    local line = ui.format("PickpocketDifficulty", "Difficulty: %s", difficulty)
                    snapshot.passiveSpeech = { key = token(selectedKey) .. token(selectedLabel) .. token(difficulty), text = line }
                end
            end
        end
        if steal then
            local label = ui.label(steal) or ui.translate("h921e0841g7727g48b4g980eg3d45267ee8e0", "Steal")
            local function canSteal()
                -- A refresh can select a different item in the game. Require the player's choice.
                return wasPicked()
                    and id(read(inventory, "SelectedItem")) == id(selected)
                    and id(read(steal, "CommandParameter")) == id(selected) and read(steal, "IsEnabled") == true
            end
            local enabled = canSteal()
            if selectedName then
                local target = selectedCount > 1
                    and ui.format("PickpocketStack", "%s %s", selectedCount, selectedName) or selectedName
                if enabled and difficulty then
                    label = ui.format("PickpocketStealDifficulty", "%s %s. Difficulty %s.", label, target, difficulty)
                else
                    label = ui.format("PickpocketStealSelected", "%s %s", label, target)
                end
            end
            signature[#signature + 1] = token(selectedKey)
            add({ key = "button/StealBtn", label = label, stop = "actions", activate = true, enabled = enabled },
                { control = steal, layer = function(action)
                    if action == "activate" then return canSteal() and ui.api().Activate(steal) end
                end })
        end
        -- Close: Escape presses it, so it is no entry (docs/graph-kernel.md, a button that only closes).
        if controls.CloseBtn then
            snapshot.back = "button/CloseBtn"
            bindings[snapshot.back] = { control = controls.CloseBtn, layer = function(action)
                if action == "activate" then
                    local closed = ui.api().Activate(controls.CloseBtn)
                    if closed then pickSelection = nil end
                    return closed
                end
            end }
        end
        snapshot.initialKey = selectedKey or snapshot.initialKey or "empty"
        snapshot.context = table.concat(signature)
        return snapshot, bindings
    end

    function L.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        if not model then return nil, "loot model unavailable" end
        local rootName = tostring(read(root, "Name") or "")
        if M.CONTROLLER[rootName] then return follow(widget, model) end
        if rootName == "Pickpocket" then return pickpocket(widget, model) end
        local containers = list(read(model, "CurrentPlayer"), "ContainerInventoryList")
        if #containers == 0 then return nil, "loot window opening" end
        local snapshot = { key = "Loot", entries = {}, stopTitles = {}, repeatNavigation = true }
        local bindings, signature = {}, { token(widget.name), token(root), token(model) }
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = false
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            binding.enabled = row.enabled ~= false
            signature[#signature + 1] = token(row.key) .. token(row.label) .. token(row.enabled)
        end
        local names, card = {}, cardFinder(root)
        for c, container in ipairs(containers) do
            local name = ui.text(read(container, "Name")) or ui.translate("Loot", "Loot")
            names[#names + 1] = name
            local stop = "container/" .. c
            snapshot.stopTitles[stop] = name
            local items = 0
            for s, slot in ipairs(list(read(container, "LootInventory"), "Slots")) do
                local item = read(slot, "Object")
                if item then
                    items = items + 1
                    local label, count = itemLabel(item)
                    local description = itemDetails(item)
                    local id = read(item, "EntityUUID")
                    local key = "item/" .. c .. "/" .. tostring(id or read(slot, "Index") or s)
                    if bindings[key] then key = key .. "/" .. s end
                    add({ key = key, label = label, stop = stop, activate = true,
                        reason = _G.InventoryGraph.marks(ui, item), marks = true },
                        { command = "TakeItemCommand", owner = model, parameter = item, description = description,
                          findTooltip = card(slot) })
                    signature[#signature + 1] = token(item) .. token(count)
                    if not snapshot.initialKey then snapshot.initialKey = key end
                end
            end
            if items == 0 then
                add({ key = "empty/" .. c, label = ui.translate("LootEmpty", "Empty"), stop = stop,
                    role = "Text" }, { passive = true, control = root })
            end
        end
        snapshot.title = #names == 1 and names[1] or ui.translate("Loot", "Loot")
        add({ key = "takeAll", label = ui.translate(TAKE_ALL, "Take all"), stop = "actions",
            activate = true }, { command = "TakeAllAndCloseCommand", owner = model })
        snapshot.stopTitles.actions = ui.translate("LootActions", "Actions")
        -- With nothing inside, on "Empty": opened on "Take all", nobody was told that there is nothing.
        snapshot.initialKey = snapshot.initialKey or snapshot.entries[1].key
        snapshot.context = table.concat(signature)
        -- The window and whose things it holds: it begins at the first of them, or at "Empty", each
        -- time it opens, and an item taken leaves the cursor among the rest (a11y-graph-nav.lua).
        snapshot.scope, snapshot.anew = token(root) .. token(table.concat(names, "|")), true
        -- The mark for the host's refresh rule: which item lies in each slot. An item taken, by a
        -- key or by the game, changes it and the window is read again at once; a name or a
        -- count changing in place is heard at the host's one-second reread. The model is read from
        -- the live widget the host hands in: the one read here is dead at the next tick.
        snapshot.mark = function(live)
            local held = {}
            for _, container in ipairs(list(read(read(live.object, "DataContext"), "CurrentPlayer"), "ContainerInventoryList")) do
                held[#held + 1] = tostring(container)
                for _, slot in ipairs(list(read(container, "LootInventory"), "Slots")) do held[#held + 1] = tostring(read(slot, "Object")) end
            end
            return table.concat(held, ",")
        end
        return snapshot, bindings
    end
    return L
end
return M
