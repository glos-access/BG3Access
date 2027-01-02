-- Targeted Noesis reads for tooltip documents. All UI objects are local to a
-- call; references contain checked paths and identities, never userdata.
local M = {}

-- TextBlockFormatter uses a sentinel Text value while its formatted/localized
-- sentence lives in Inlines. Keep that sentence intact, including run spacing.
function M.renderedText(ui, root)
    local seen, count = {}, 0
    local function collect(object, depth)
        if not object or seen[tostring(object)] then return nil end
        if depth > 32 or count >= 2048 then error("Formatted text limit exceeded") end
        seen[tostring(object)], count = true, count + 1
        if ui.visible and not ui.visible(object) then return nil end
        if tostring(object.Type or ""):match("LineBreak$") then return "\n" end
        local raw = ui.text(ui.read(object, "Text"))
        if raw and not raw:match("^%s*%[ForceUpdate%]%s*$") then return raw end
        local inlines = ui.read(object, "Inlines")
        if not inlines then return nil end
        if #inlines > 2048 then error("Formatted inline limit exceeded") end
        local parts = {}
        for i = 1, #inlines do
            local part = collect(inlines[i], depth + 1)
            if part then parts[#parts + 1] = part end
        end
        return #parts > 0 and table.concat(parts) or nil
    end
    return collect(root, 0)
end

-- Values a card draws beside an icon, or in pieces: the panel that holds one, by its x:Name, is
-- one line. The names are the game's own for the same value: the heading of the tooltip the
-- panel carries (weight, price), the title of the health card (IDString "Health"), a property's
-- key by its TypeId (PropertyKeyStyle), all in Tooltips.xaml. A panel with no name here is only
-- put on one line: "14 Armour Class", "1d8+1 Piercing".
local WEIGHT, PRICE = "hd4969285gc8d8g41afg8e2cg12d5444acbe2", "hf9b209b9g3745g41a1g85dfg129065b9b215"
local HIT_POINTS = "hc410bc67g130dg4ccdgbb36g42bb0a72c08e"
local ARMOUR_CLASS = "h6d1b6256g3ea8g4e82gaa0agc7fbeb252fdf"
local PROPERTY_NAMES = { Range = "hb984e30dgab6ag4f54g883fg2f499f03b5f5", ZoneRadius = "h1151f17bgf35fg4312g9f25g7052866afc5d" }
local VALUE_ROWS = {
    WeightContainer = { name = WEIGHT }, GoldContainer = { name = PRICE },
    HealthTextStack = { name = HIT_POINTS, glue = "" }, -- TargetHealthBarTemplate: "26" "/26"
    HealthText = { name = HIT_POINTS }, -- a portrait's (CharacterPortraitTemplate)
    AC = { name = ARMOUR_CLASS }, -- the armour class card's own number (VMStatTooltip)
    armorDisplay = {}, DamageListEntry = {}, PropertyContainer = { names = PROPERTY_NAMES },
    -- "Proficiency with this weapon type unlocks:", then the actions, drawn as icons only.
    ActionsPanel = { icons = true },
}
-- What such an icon stands for: the name its own card is titled with (SpellsTooltip), from the
-- model it is bound to.
local unnamed = {}
local function iconName(ui, object)
    if ui.read(object, "Name") ~= "Icon" or not tostring(object.Type or ""):match("Rectangle$") then return nil end
    local model = ui.read(object, "DataContext")
    if model == nil or type(model) == "string" then return nil end
    local name = ui.text(ui.read(model, "Name"))
    if not name then
        local inner = ui.read(model, "Spell") or ui.read(model, "DataContext")
        name = inner ~= nil and type(inner) ~= "string" and ui.text(ui.read(inner, "Name")) or nil
    end
    if not name and ui.recordGap and not unnamed[tostring(model.Type)] then
        unnamed[tostring(model.Type)] = true -- once a session: Examine is read on every scan
        ui.recordGap("card icon without a name", tostring(model.Type))
    end
    return name
end
-- The entry of a panel that is one value, or nil. A TextBlock is a piece of one, never the panel.
function M.valueRow(ui, object)
    local name = ui.read(object, "Name")
    local row = type(name) == "string" and VALUE_ROWS[name]
    if row and not tostring(object.Type or ""):match("TextBlock$") then return row end
end
-- One part of how a stat adds up (StatParamsTemplate): a panel without a name of its own, its
-- number and what that number is from.
local SUM_ROW = {}
local function sumRow(ui, object)
    if not tostring(object.Type or ""):match("StackPanel$") then return nil end
    local parts = ui.children(object)
    if #parts == 2 and ui.read(parts[1], "Name") == "Value" and ui.read(parts[2], "Name") == "Description" then return SUM_ROW end
end
-- The title of a stat's card, where the game writes one of its own (VMStatTooltip): the card of
-- an item's armour class hangs on its number and explains the character's.
local function statTitle(ui, model)
    if ui.read(model, "IDString") == "ArmorClass" then return ui.text(ARMOUR_CLASS) end
end
-- That panel's pieces of text as its one line, after the value's name.
local function valueLine(ui, object, row, parts)
    if row.icons then
        return #parts > 1 and parts[1] .. " " .. table.concat(parts, ", ", 2) or parts[1]
    end
    local line = table.concat(parts, row.glue or " ")
    local handle = row.name
    if row.names then
        local data = ui.read(object, "DataContext")
        local kind = data ~= nil and ui.read(data, "TypeId")
        handle = kind and row.names[tostring(kind):match("([%w_]+)$")]
        -- A melee weapon's range is drawn as a word that names itself.
        if not line:find("%d") then handle = nil end
    end
    local name = handle and ui.text(handle)
    if not name then return line end
    return ui.format and ui.format("InventoryGold", "%s: %s", name, line) or name .. ": " .. line
end

-- What the last read of a card still filling said: a source is made anew for every request.
local lastCompared, lastLent
function M.new(ui, pages)
    local read, text, visible = ui.read, ui.text, ui.visible
    local S = {}
    local function authored(value)
        local raw = text(value)
        return raw and not raw:find("%[%d+%]") and raw or nil
    end
    local function descendants(object)
        local out, seen = {}, {}
        for _, child in ipairs(ui.children(object)) do
            seen[tostring(child)] = true
            out[#out + 1] = { object = child, field = "children", index = #out + 1 }
        end
        local inlines = read(object, "Inlines")
        if inlines then
            if #inlines > 2048 then error("Tooltip inline limit exceeded") end
            for i = 1, #inlines do
                local child = inlines[i]
                if not seen[tostring(child)] then
                    seen[tostring(child)] = true
                    out[#out + 1] = { object = child, field = "Inlines", index = i }
                end
            end
        end
        return out
    end
    local function extend(path, edge)
        local out = {}
        for i, part in ipairs(path) do out[i] = part end
        out[#out + 1] = { field = edge.field, index = edge.index, id = tostring(edge.object) }
        return out
    end
    local function anchor(object, seen, depth)
        if depth > 12 or seen[tostring(object)] then return nil end
        seen.count = (seen.count or 0) + 1
        if seen.count > 200 then return nil end
        seen[tostring(object)] = true
        local direct = M.renderedText(ui, object) or text(read(object, "Content"))
        if direct then return pages.clean(direct) end
        local named = depth == 0 and iconName(ui, object) or ui.label and ui.label(object)
        if named then return pages.clean(named) end
        local parts = {}
        for _, edge in ipairs(descendants(object)) do
            local word = anchor(edge.object, seen, depth + 1)
            if word then parts[#parts + 1] = word end
        end
        if #parts > 0 then return table.concat(parts, " ") end
        return nil
    end
    local function associatedTip(object)
        local tip = read(object, "ToolTip")
        if not tip or type(tip) == "string" then return tip end
        local owner = read(tip, "Inline") or read(tip, "PlacementTarget")
        if owner and tostring(owner) ~= tostring(object) then
            -- The pad builds a spell button's card itself when its cursor lands, placed on something
            -- else but bound to the button's data (2026-12-03, tooltip-watch-1..3). That card is this
            -- row's, open and whole; taken over, it closed and lost its data. Not so when it hangs
            -- on another row carrying the same shared card.
            local data = read(tip, "DataContext")
            local boundHere = data ~= nil and tostring(data) == tostring(read(object, "DataContext"))
            local otherRow = tostring(read(owner, "ToolTip")) == tostring(tip)
            if not (boundHere and not otherRow and read(tip, "IsOpen") == true) then return nil end
        end
        -- ManagedTooltip resources are shared. Only their current owner may
        -- read a generated card. An authored string needs no owner context.
        if not authored(read(tip, "Content")) and (not owner or read(tip, "IsOpen") ~= true) then return nil end
        return tip
    end
    function S.capture(root, title, prefix, keepTitle)
        local blocks, seen, count = {}, {}, 0
        local function refsUnder(object, path, refs, scanned, depth)
            if depth > 32 or scanned[tostring(object)] then return end
            scanned[tostring(object)] = true
            count = count + 1
            if count > 3000 then error("Tooltip scan limit exceeded") end
            if not visible(object) then return end
            local tag, tagType = read(object, "TagTooltip"), read(object, "TagType")
            tagType = tagType ~= nil and tostring(tagType):match("([%w_]+)$") or nil
            local tip = read(object, "ToolTip")
            if type(tag) == "string" and tag ~= "" and ui.glossary and ui.glossary(tag, tagType) then
                -- A rule term reads from the game's own handles; no popup to wait for.
                local label = anchor(object, {}, 0)
                if label then
                    refs[#refs + 1] = { id = "tag:" .. (tagType or "") .. ":" .. tag, label = label,
                        target = { glossary = true, tag = tag, tagType = tagType, label = label } }
                end
            elseif tip ~= nil then
                local label = anchor(object, {}, 0)
                if label then
                    refs[#refs + 1] = { id = tostring(object), label = label,
                        target = { path = path, id = tostring(object), label = label,
                            tag = read(object, "TagTooltip"), tagType = read(object, "TagType") } }
                end
            end
            for _, edge in ipairs(descendants(object)) do
                refsUnder(edge.object, extend(path, edge), refs, scanned, depth + 1)
            end
        end
        local function collect(object, path, depth)
            if depth > 40 or seen[tostring(object)] then return end
            seen[tostring(object)] = true
            count = count + 1
            if count > 3000 then error("Tooltip scan limit exceeded") end
            if not visible(object) then return end
            -- The pad template's picture of the pin button ("Untersuchen") above a pinnable card
            -- (DefaultTheme_c, 2026-12-03): a prompt, not part of what the card says.
            if read(object, "Name") == "uiHintContainer" then return end
            local row = M.valueRow(ui, object) or sumRow(ui, object)
            if row then
                local parts, refs, whole = {}, {}, {}
                local function pieces(part, steps, level)
                    if level > 12 or not visible(part) then return end
                    local words = M.renderedText(ui, part) or row.icons and iconName(ui, part)
                    if words then
                        if pages.clean(words) then
                            parts[#parts + 1] = words
                            refsUnder(part, steps, refs, {}, 0)
                        end
                        return
                    end
                    -- A tooltip on what surrounds a piece (armour class, around its number) is the line's.
                    local label = level > 0 and read(part, "ToolTip") ~= nil and anchor(part, {}, 0)
                    if label then
                        whole[#whole + 1] = { id = tostring(part), target = { path = steps, id = tostring(part), label = label,
                            tag = read(part, "TagTooltip"), tagType = read(part, "TagType") } }
                    end
                    for _, edge in ipairs(descendants(part)) do pieces(edge.object, extend(steps, edge), level + 1) end
                end
                pieces(object, path, 0)
                if #parts > 0 then
                    local line = valueLine(ui, object, row, parts)
                    for _, ref in ipairs(whole) do ref.label = pages.clean(line); refs[#refs + 1] = ref end
                    blocks[#blocks + 1] = { text = line, refs = refs }
                end
                return
            end
            local raw = M.renderedText(ui, object)
            if raw and raw:match("^[%s%p]+$") then return end -- visual list separators
            if raw and pages.clean(raw) then
                local refs = {}
                refsUnder(object, path, refs, {}, 0)
                blocks[#blocks + 1] = { text = raw, refs = refs }
                return -- TextBlock and its Runs describe the same sentence.
            end
            for _, edge in ipairs(descendants(object)) do collect(edge.object, extend(path, edge), depth + 1) end
        end
        collect(root, prefix or {}, 0)
        -- The row says it already, alone or with more behind it ("Healing Potion, quantity 2").
        local first, named = blocks[1] and pages.clean(blocks[1].text), pages.clean(title)
        if not keepTitle and #blocks > 1 and first and named and #blocks[1].refs == 0
            and (first == named or named:sub(1, #first + 1) == first .. ",") then
            table.remove(blocks, 1)
        end
        return pages.page(title, blocks)
    end
    local function resolve(root, target)
        local object = root
        if not visible(object) then return nil end
        for _, part in ipairs(target.path or {}) do
            if part.field == "ToolTip" then object = associatedTip(object)
            else
                local list = part.field == "children" and ui.children(object) or read(object, part.field)
                object = list and list[part.index]
            end
            if not object or type(object) == "string" or tostring(object) ~= part.id or not visible(object) then return nil end
        end
        if tostring(object) ~= target.id or read(object, "TagTooltip") ~= target.tag
            or read(object, "TagType") ~= target.tagType or anchor(object, {}, 0) ~= target.label then return nil end
        return object
    end
    -- The two cards of an equipment tooltip (CompareTooltipTemplate, Tooltips.xaml): the item the
    -- tooltip is of, and beside it, when something is worn in its place, the worn one.
    local function comparison(root, path)
        local seen, count, found = {}, 0, {}
        local function find(object, steps, depth)
            local id = tostring(object)
            if seen[id] or depth > 8 or count >= 128 then return end
            seen[id], count = true, count + 1
            local name = read(object, "Name")
            if name == "HoveredItemPanel" then found.hovered, found.hoveredPath = object, steps; return end
            if name == "EnclosingPanel" then found.compares = true end
            if not visible(object) then return end
            if name == "EquippedItemPanelBorder" then found.worn, found.wornPath = object, steps; return end
            for _, edge in ipairs(descendants(object)) do find(edge.object, extend(steps, edge), depth + 1) end
        end
        find(root, path, 0)
        return found
    end
    -- What a card's body is bound to (ItemsTooltip): the ls.VMTooltipItem on the panel that holds
    -- DamagesSection. The card's title is bound to the item itself.
    local function cardData(card)
        local data, count = nil, 0
        local function find(object, depth)
            for _, child in ipairs(ui.children(object)) do
                count = count + 1
                if data or count > 600 or depth > 32 then return end
                if read(child, "Name") == "DamagesSection" then data = read(object, "DataContext"); return end
                find(child, depth + 1)
            end
        end
        find(card, 0)
        return data ~= nil and tostring(data.Type or ""):find("VMTooltipItem", 1, true) and tostring(data) or nil
    end
    -- Whether each list a card draws has its rows: a list knows its items (HasItems) before the
    -- layout has made a row for them (a ContentPresenter each), and until then draws nothing.
    local function listsDrawn(card)
        local count, drawn = 0, true
        local function hasRow(object, depth)
            for _, child in ipairs(ui.children(object)) do
                count = count + 1
                if count > 3000 or depth > 8 then return true end -- past the limit nothing is claimed missing
                if tostring(child.Type or ""):find("ContentPresenter", 1, true) or hasRow(child, depth + 1) then return true end
            end
            return false
        end
        local function find(object, depth)
            if not drawn or count > 3000 or depth > 40 or not visible(object) then return end
            count = count + 1
            if read(object, "HasItems") == true and not hasRow(object, 0) then drawn = false; return end
            for _, child in ipairs(ui.children(object)) do find(child, depth + 1) end
        end
        find(card, 0)
        return drawn
    end
    -- Both cards as one page: the item asked about first, then the worn one under the game's word
    -- "Equipped". The template inherits the first item's data into the worn card until the game
    -- has made the worn one's, so a card read at once had the worn item's name over the other's
    -- damage and description (2026-12-24: "Dolch" with a longsword's 1d8). Until then it is
    -- pending; if that never comes, the page handed along holds the first item alone. The worn
    -- card's lists fill later still (2026-12-26: a worn longbow without its 1d8, enchantment, range
    -- and "Two-Handed"), so the page is whole once they have their rows and it reads the same twice.
    local EQUIPPED = "ha1ff7c28g1ddcg41d2g92e4g3b15371c596d"
    local function pageText(page)
        local out = {}
        for _, line in ipairs(page.lines) do out[#out + 1] = line.text end
        return table.concat(out, "\n")
    end
    local function comparedPage(title, cards)
        local page = S.capture(cards.hovered, title, cards.hoveredPath)
        if not page then return nil, "pending" end
        local own, other = cardData(cards.worn), cardData(cards.hovered)
        local worn = own and other and own ~= other and S.capture(cards.worn, "", cards.wornPath, true)
        if not worn or #worn.lines == 0 then return page, "pending" end
        local heading = text(EQUIPPED) or "Equipped"
        -- The pad's template draws that word above the card.
        if #worn.lines > 1 and worn.lines[1].text == heading then table.remove(worn.lines, 1) end
        worn.lines[1].text = heading .. ": " .. worn.lines[1].text
        for _, line in ipairs(worn.lines) do page.lines[#page.lines + 1] = line end
        for _, ref in ipairs(worn.refs) do page.refs[#page.refs + 1] = ref end
        local said = own .. "\n" .. pageText(page)
        local settled = said == lastCompared and listsDrawn(cards.worn) and listsDrawn(cards.hovered)
        lastCompared = said
        if not settled then return page, "pending" end
        return page
    end
    local function insideCard(target)
        for _, part in ipairs(target.path or {}) do if part.field == "ToolTip" then return true end end
        return false
    end
    -- The card of an action, or of armour class, drawn inside another card. The game never lays out a card opened there:
    -- it reads as open, holds its action and stays empty, whatever it is placed on, and
    -- ShowTooltipOnUIElementCommand does not open it either (2026-12-26). A row's own card builds
    -- the same page from the same action, so one is borrowed (ui.lend) and given back once read.
    -- Whole when it is titled with what was asked for, not the last one shown, and reads the same twice.
    local function lentPage(target, model)
        if model == nil or type(model) == "string" then return nil, "the card holds nothing" end
        local stat = statTitle(ui, model)
        local title = pages.clean(stat or target.label)
        local card = ui.lend(model)
        if not card then return nil, "no card to borrow" end
        local page = S.capture(card, title, {}, true)
        local first = page and #page.lines > 1 and page.lines[1].text
        -- A stat's title goes on with its short form: "Armour Class (AC)".
        if not first or first ~= title and not (stat and first:sub(1, #title) == title) then return nil, "pending" end
        local said = pageText(page)
        if said ~= lastLent then lastLent = said; return nil, "pending" end
        lastLent = nil
        ui.giveBack()
        if #page.lines[1].refs == 0 then table.remove(page.lines, 1) end
        return page
    end
    function S.follow(root, target)
        local object = resolve(root, target)
        if not object then return nil end
        -- What the row is called names its page. Its first text is often a count drawn over the picture:
        -- "2. Healing Potion, 1 of 9", "0. Alchemy Pouch" (2026-12-29).
        local title = target.title or target.label
        local tip = associatedTip(object)
        if type(tip) == "string" then return pages.page(title, { { text = authored(tip) } }) end
        if not tip then
            local candidate = read(object, "ToolTip")
            if ui.lend and candidate and insideCard(target) then
                local model = read(candidate, "Content")
                if iconName(ui, object) or model ~= nil and type(model) ~= "string" and statTitle(ui, model) then
                    return lentPage(target, model)
                end
            end
            if candidate and ui.openTooltip and ui.openTooltip(object, candidate) then
                if ui.opened then ui.opened(target, tostring(candidate)) end
                return nil, "pending" -- let Noesis bind and lay out the requested card
            end
            return nil
        end
        local path = extend(target.path or {}, { object = tip, field = "ToolTip" })
        local card = tip
        if target.itemCard then
            -- CompareTooltipTemplate can put the equipped item before the hovered item.
            -- Keep the path from the real tooltip so links in the item card still resolve.
            local cards = comparison(tip, path)
            if cards.hovered then card, path = cards.hovered, cards.hoveredPath
            elseif cards.compares then return nil, "pending" end
        else
            local cards = comparison(tip, path)
            if cards.worn and cards.hovered then return comparedPage(title, cards) end
        end
        -- Prefer the rendered card, preserving its inline references. Static
        -- string content remains readable before a popup is materialized.
        local page = S.capture(card, title, path)
        if page then return page end
        if card ~= tip then return nil, "pending" end
        page = pages.page(title, { { text = authored(read(tip, "Content")) } })
        if page then return page end
        -- The game hides an open card it has nothing for, by its own binding: the level-up's
        -- empty spell slot (CCSpellRefTooltip, collapsed while Spell is null, 2026-12-03). Bound
        -- to this row's data already and empty, it will not fill by waiting; bound to another, it
        -- may. Hidden alone is not empty: the game holds a hotbar card collapsed while it builds
        -- it, with the action as its Content (2026-12-03, keyboard: Jump said "No tooltip").
        local visibility = read(tip, "Visibility")
        local data = read(tip, "DataContext")
        if (visibility == "Collapsed" or visibility == "Hidden") and data ~= nil and read(tip, "Content") == nil
            and tostring(data) == tostring(read(object, "DataContext")) then
            return nil, "hidden by the game"
        end
        if ui.openTooltip then return nil, "pending" end
    end
    function S.control(root, title, itemCard)
        return S.follow(root, { id = tostring(root), path = {}, label = anchor(root, {}, 0), title = title,
            tag = read(root, "TagTooltip"), tagType = read(root, "TagType"), itemCard = itemCard })
    end
    function S.close(root, target, tipId)
        local object = resolve(root, target)
        if not object then return end
        local tip = read(object, "ToolTip")
        if tip and type(tip) ~= "string" and tostring(tip) == tipId then
            local owner = read(tip, "Inline") or read(tip, "PlacementTarget")
            if tostring(owner) == tostring(object) and ui.closeTooltip then ui.closeTooltip(tip) end
        end
    end
    return S
end

return M
