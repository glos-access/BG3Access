-- Keyboard panels read from their view models (Game.pak XAML extracted 2026-11-28).
-- Each panel is a small adapter: WIDGETS (ContextName or x:Name), present(widget) when the
-- widget can sit in the tree hidden, and inspect(widget) -> snapshot, bindings. Enter runs the
-- command the panel's own mouse gesture runs, with the same parameter; nothing is decided
-- for the player. None of this has been driven in the game yet.
--
-- On the pad the same readers follow the controller twins (a11y-graph-host.lua followedBy): the
-- game drives the page, its focus picks the row, and the graph presses nothing. A twin's
-- prompts (LSButtons with a BoundEvent and a translated Tag) are listed with the pad button
-- they raise. A string names an element only the controller layout has, where both layouts
-- keep one x:Name (ModBrowserSplashScreen, ModioSignIn). The trade, camp, reward, pickpocket,
-- split and examine twins belong to the loot and inventory adapters, which read them as grids.
local M = {}
M.CONTROLLER = { Trade_c = true, Donate_c = true, MakeCamp = "MakeCampHolder", RewardPanel_c = true, SplitItem_c = 9, Examine_c = 5, JournalMap_c = true, Combine_c = true, LearnSpells_c = true, TadpolePowersTree_c = true,
    Insert_c = true, Sort_c = true, ExamineSurfaces_c = true, PinnedTooltips_c = true, PartyLineActive_c = true,
    ModBrowserHome_c = true, ModBrowserInstalled_c = true, ModBrowser_c = true, AccountManagement_c = true,
    ModBrowserSplashScreen = "ModioPrivacyBtn", ModioSignIn = "rootPanel",
    -- The first start: Eula_c keeps the keyboard page's x:Name, and only it names CurrentUser
    -- (the keyboard Eula names a Title too, seen live 2026-12-12).
    Eula = "CurrentUser", GammaCalibration_c = true, HDRCalibration_c = true,
    -- The multiplayer pages (2026-12-19): the lobby and the character assignment read from
    -- their models, the server list, the connection settings and the crossplay friends generic.
    Lobby_c = true, CharacterAssign_c = true, LobbyBrowser_c = true, ConnectivityMenu_c = true,
    FriendsList_c = true, CrossplayProfile_c = true }
-- The followed screens that change only when the player acts (a11y-graph-host settledScreen).
M.SETTLED = { Trade_c = true, Donate_c = true, Combine_c = true }

function M.new(ui)
    local read, walk, class, text = ui.read, ui.walk, ui.class, ui.text
    local P = {}
    local function token(value)
        value = tostring(value or "")
        return #value .. ":" .. value
    end
    local function list(object, name)
        local collection = object and (name and read(object, name) or object)
        local out = {}
        if not collection or type(collection) == "string" then return out end
        local ok, count = pcall(function() return #collection end)
        if not ok or type(count) ~= "number" then return out end
        if count > 2048 then error("Panel collection limit exceeded") end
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
    -- A slider's value to as many decimals as its own step, so every press is heard: the
    -- gamma slider moves by 0.01, and one decimal said "1.0" for five presses in a row.
    local function sliderNumber(value, step)
        value, step = tonumber(value), tonumber(step)
        if not value then return nil end
        local places = 1
        if step and step > 0 and step < 1 then places = math.min(3, math.ceil(-math.log(step, 10) - 1e-9)) end
        if step and step >= 1 then places = 0 end
        local s = string.format("%." .. places .. "f", value)
        if places > 0 then s = s:gsub("0+$", ""):gsub("%.$", "") end
        if s == "-0" then s = "0" end
        return s
    end
    local function words(root, skipButtons, cap, depth)
        local out = {}
        if not root then return out end
        walk(root, function(o)
            if o ~= root and skipButtons and class(o):find("Button", 1, true) then return true end
            if class(o) == "TextBlock" then
                local s = ui.renderedText(o)
                if s and s ~= "" and s ~= "[ForceUpdate]" and not s:match("^[%s%p]+$") then out[#out + 1] = s end
                return true
            end
        end, cap or 2048, depth or 40)
        return out
    end
    local function named(root, wanted) return ui.named(root, wanted, 12000, 64) end
    -- Stock SE Noesis command holders (ActionCommand), as the loot window uses them.
    function P.execute(owner, name, parameter)
        local holder = owner and read(owner, name)
        local command = holder and (read(holder, "ActionCommand") or holder)
        if not command or type(command) ~= "userdata" and type(command) ~= "table" then return false end
        local ok, can = pcall(function() return command:CanExecute(parameter) end)
        if ok and can == false then return false end
        return (pcall(function() command:Execute(parameter) end))
    end
    local function run(owner, name, parameter)
        return function() return P.execute(owner, name, parameter) end
    end
    -- Space: the game's own card (an item's LSTooltip) instead of the bare description. The
    -- element with the ToolTip is searched only when Space is pressed (H.tooltip runs
    -- findTooltip), inside a known control, or inside the first element bound to a model.
    local function tipInside(owner)
        local found
        if owner then
            -- The host's walk raises past its cap; a tooltip search must not.
            pcall(walk, owner, function(o)
                if found then return true end
                if read(o, "ToolTip") ~= nil then found = o; return true end
            end, 600, 32)
        end
        return found
    end
    local function tipFinder(owner) return function() return tipInside(owner) end end
    local function modelTipFinder(root, model)
        return function()
            local holder, want = nil, tostring(model)
            pcall(walk, root, function(o)
                if holder then return true end
                if tostring(read(o, "DataContext")) == want then holder = o; return true end
            end, 12000, 96)
            return tipInside(holder)
        end
    end
    local function itemRow(item)
        local name = text(read(item, "Name")) or ui.translate("Item", "item")
        local count = tonumber(read(item, "Count")) or 1
        local label = count > 1 and ui.format("LootItemCount", "%s, quantity %s", name, count) or name
        if read(item, "IsStolen") == true then label = label .. ", " .. ui.translate("Stolen", "stolen") end
        local value = number(read(item, "Gold")) or number(read(item, "Value"))
        local details = {}
        local description = text(read(item, "Description"))
        if description and not description:find("%[%d+%]") then details[#details + 1] = description end
        details[#details + 1] = ui.weightLine(item)
        return label, value, #details > 0 and table.concat(details, ". ") or nil
    end
    local function builder(key, title)
        local snapshot = { key = key, title = title, entries = {}, stopTitles = {}, repeatNavigation = true }
        local bindings, signature = {}, { token(key) }
        local function add(row, binding)
            if bindings[row.key] then row.key = row.key .. "/" .. (#snapshot.entries + 1) end
            row.role = row.role or "Button"
            row.speechRole = false
            binding.enabled = row.enabled ~= false
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            -- A field's text is no part of the screen's identity: each typed letter changed it, and
            -- the whole page was said again from its title (review of the multiplayer branch,
            -- 2026-12-20). The save name keeps its value out of the context the same way.
            signature[#signature + 1] = token(row.key) .. token(row.label) .. token(row.role ~= "Edit" and row.value or nil)
                .. token(row.enabled)
            return row
        end
        local function finish(extra)
            -- The graph takes each Tab stop as one run: a stop met again after another one is
            -- a duplicate, and the whole page then fails to build ("empty graph", the mod
            -- manager on 2026-11-29). Entries keep their order inside a stop; stops keep the
            -- order in which they first appear.
            local order, byStop = {}, {}
            for _, row in ipairs(snapshot.entries) do
                local s = row.stop or false
                if not byStop[s] then byStop[s] = {}; order[#order + 1] = s end
                byStop[s][#byStop[s] + 1] = row
            end
            if #order > 1 then
                local out = {}
                for _, s in ipairs(order) do
                    for _, row in ipairs(byStop[s]) do out[#out + 1] = row end
                end
                snapshot.entries = out
            end
            signature[#signature + 1] = token(extra)
            snapshot.context = table.concat(signature)
            if not snapshot.initialKey and snapshot.entries[1] then snapshot.initialKey = snapshot.entries[1].key end
            return snapshot, bindings
        end
        return snapshot, add, finish
    end
    -- A button the panel authored: its rendered caption, else a game handle.
    local function control(add, object, key, stop, fallback, extra)
        if not object or read(object, "IsVisible") == false then return end
        local label = words(object)[1] or (fallback and text(fallback))
        if not label then return end
        local row = { key = key, label = label, stop = stop, activate = true, enabled = read(object, "IsEnabled") ~= false }
        for k, v in pairs(extra or {}) do row[k] = v end
        return add(row, { control = object, tooltipControl = object })
    end
    -- A page's Close on the keyboard is Escape and no entry: a Close to walk past is a second way
    -- to one press. Its binding stays, for Escape to press. A page holding nothing else keeps it.
    local function unlist(snapshot, key)
        if #snapshot.entries < 2 then return end
        for i, row in ipairs(snapshot.entries) do
            if row.key == key then table.remove(snapshot.entries, i) return end
        end
    end
    -- The controller twin of a page (M.CONTROLLER): the game drives it and the graph follows.
    local function twin(root) return ui.twinClaim(M.CONTROLLER, root) ~= nil end
    -- A twin's prompt is pressed on the pad, never by the graph: its caption and the button.
    local function prompt(add, object, key, stop, held)
        local label = (ui.label and ui.label(object)) or words(object)[1]
        if not label then return end
        local row = { key = key, label = label, stop = stop or "actions", enabled = read(object, "IsEnabled") ~= false,
            value = ui.promptValue(object, held) }
        if class(object):find("Toggle", 1, true) then row.selected = read(object, "IsChecked") == true or nil end
        return add(row, { passive = true, control = object })
    end
    -- A cell drawn as an icon is named by its view-model: an inventory slot's item, an item
    -- itself, or a tadpole power (ls:VMTadpolePower, State Hidden, Disabled, Enabled, Active).
    local POWER_STATE = { Hidden = { "TadpolePowerHidden", "locked" }, Disabled = { "TadpolePowerUnreachable", "not reachable yet" },
        Enabled = { "TadpolePowerAvailable", "can be unlocked" }, Active = { "TadpolePowerActive", "unlocked" } }
    local function modelLabel(dc)
        if dc == nil or type(dc) == "string" then return nil end
        local item = read(dc, "Object")
        if item then return (itemRow(item)) end
        local power = read(dc, "Power")
        if power then
            local name = text(read(power, "DisplayName")) or text(read(power, "Name"))
            local state = POWER_STATE[tostring(read(dc, "State"))]
            return name and state and ui.format("PanelRowState", "%s, %s", name, ui.translate(state[1], state[2])) or name
        end
        if read(dc, "EntityUUID") ~= nil or read(dc, "EntityHandle") ~= nil then return (itemRow(dc)) end
    end

    -- Trade.xaml (x:Name Trade, ContextName Trade), data context ls DCTrade:
    --   Mode "Trade" | "Barter"; TradePartyGold, TraderInventoryGold, PriceModifierPercentage,
    --   CharacterOfferGold, TraderOfferGold; TraderInventory.Slots, PartyCharacterInventories[]
    --   (Name, Inventory.Gold, Inventory.Slots), CharacterOffer.Slots, TraderOffer.Slots.
    --   A slot's double click: TradeItemCommand(Object) in Trade mode, MoveTradeItem(Object)
    --   in Barter mode, UseGameObject(Object) for a bag (Object.Inventories not empty).
    --   Buttons: TradeBarterToggleBtn (SetTradeMode), BalanceBtn (BalanceTrade), BarterBtn
    --   (FinishBarter), TradeButton (FinishTrade), WaresButton (SellWares), TradeCloseBtn.
    local TRADE_BUTTONS = { TradeBarterToggleBtn = true, BalanceBtn = true, BarterBtn = true,
        TradeButton = true, WaresButton = true, TradeCloseBtn = true }
    local TRADE_LABELS = { BalanceBtn = "hb0e3f01fg505eg43ffg87e0g088ea4853d46",
        TradeButton = "h4d74c17cg64c1g4bbdgb6dag29a88b29bed2", BarterBtn = "hdfe9a22fg1d5ag4132g9d91g716029f5d66f",
        WaresButton = "h592bb99bg5f52g4042ga35eg5382daa71bdb", TradeCloseBtn = "h6fefa28bg2149g4cacga071gd95b236b2d0b" }
    -- The controller pages (Trade_c, MakeCamp_c, ...) share the ContextName; only the
    -- keyboard page, told by its x:Name, is read here.
    local function keyboardPage(name)
        return function(widget) return read(widget.object, "Name") == name end
    end
    -- Trade_c, the pad's twin, is read here too, from the page itself rather than the model: its
    -- grids show the model's slots filtered by the tab and sorted, and the party's come from each
    -- member's TradeInventories (merged), not Inventory.Slots, so model rows listed the party as
    -- empty and never met the cursor (heard 2026-12-07: the d-pad in the party's bag repeated the
    -- bag's header). Each SlotRoot cell the page shows is a row, its DataContext the item or
    -- nothing (an empty cell), under the list it sits in: TraderInventoryContainer, PlayerOffer,
    -- TraderOffer, or a member's Expander SingleInventoryRoot, whose ExpanderButton header (name
    -- in CharacterName, weight in WeightDisplayControl) opens and closes the bag. The gold the
    -- keyboard lists as rows, a cursor the game drives never reaches, so there it heads the
    -- screen and the trader's goods, and the party's is said on each bag's header.
    -- Prompts: the buttons with a BoundEvent, and BalanceOfferHolder, held X (ContextMenu).
    local TRADE_LISTS = { TraderInventoryContainer = "trader", PlayerOffer = "offer", TraderOffer = "traderOffer" }
    local TRADE_HELD = { BalanceOfferHolder = "ContextMenu" }
    -- How long a keyboard trade page waits for its model to be filled before it is read as it
    -- stands (ms), and the page being waited for: one at a time. A wait not looked at for
    -- TRADE_WAIT_GAP ms belongs to a window that closed: an open page is read at least once a
    -- second (a11y-graph-host, REREAD_MS).
    local TRADE_FILL_LIMIT, TRADE_WAIT_GAP, tradeWait = 1000, 1400, nil
    local trade = { WIDGETS = { Trade = true },
        present = function(widget) return read(widget.object, "Name") == "Trade" or twin(widget.object) end }
    function trade.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        if not model then return nil, "trade model unavailable" end
        local follow = twin(root)
        local barter = tostring(read(model, "Mode")) == "Barter"
        local snapshot, add, finish = builder("Trade", ui.translate("Trade", "Trade"))
        local trader = read(model, "Trader")
        snapshot.stopTitles = { trader = text(trader and read(trader, "Name")) or ui.translate("TradeTrader", "Trader's goods"),
            offer = ui.translate("TradeYourOffer", "Your offer"), traderOffer = ui.translate("TradeTheirOffer", "Trader's offer"),
            actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") }
        -- No stop holds text alone (2026-12-18). The mode, the gold and the prices are said as the
        -- window opens, and each sum of gold sits in the heading of the goods it belongs to, said
        -- when Tab lands there, so it can be looked up again after a trade. The keyboard had a
        -- stop of these lines to Tab through; the pad page was built this way from the start.
        local function money(fmtKey, fallback, value)
            value = number(value)
            return value and ui.format(fmtKey, fallback, value) or nil
        end
        local modeLabel = barter and ui.translate("TradeModeBarter", "Barter mode") or ui.translate("TradeModeTrade", "Trade mode")
        local modifier = number(read(model, "PriceModifierPercentage"))
        local prices = modifier and ui.format("TradePriceModifier", "Prices: %s%%", modifier) or nil
        local partyGold = money("TradePartyGold", "Party gold: %s", read(model, "TradePartyGold"))
        local traderGold = money("TradeTraderGold", "Trader's gold: %s", read(model, "TraderInventoryGold"))
        local function heading(stop, line)
            if line then snapshot.stopTitles[stop] = snapshot.stopTitles[stop] .. ", " .. line end
        end
        -- The opening leaves out a sum of 0: the two sums are filled one after the other, and "Party
        -- gold: 0" was said with 449 and with 110 there (2026-12-24, 2026-12-27). The headings read
        -- them again whenever Tab lands there, so a real 0 is heard there.
        local function opening(line, field) return tonumber(read(model, field)) ~= 0 and line or nil end
        local openingParty, openingTrader = opening(partyGold, "TradePartyGold"), opening(traderGold, "TraderInventoryGold")
        local traderTitle = snapshot.stopTitles.trader .. (openingTrader and ", " .. openingTrader or "")
        heading("trader", traderGold)
        -- The trader's name and gold open the window with the mode, so the goods the cursor
        -- opens on are known to be the trader's (heard 2026-12-18: what was the player's and
        -- what the trader's was not clear).
        -- The pad's page keeps its opening: its cursor opens on the game's own place.
        snapshot.title = follow and ui.sentences({ modeLabel, openingParty, openingTrader, prices })
            or ui.sentences({ modeLabel, traderTitle, openingParty, prices })
        -- After a buy or a sale only the mode is said again; the new sums are in the headings.
        if not follow then snapshot.shortTitle, snapshot.saidOncePerPress = modeLabel, true end
        -- The price the trade asks (TradePrice, with the trader's modifier) where the game gives it.
        -- A pile of gold is said by its amount alone: its count is its worth, and "Gold, quantity
        -- 720, 720 gold" said it twice (heard 2026-12-18). The pile is the game's OBJ_GoldPile
        -- (LOOT_Gold_A and its kin).
        local function priced(item)
            if ui.statsId and ui.statsId(item) == "OBJ_GoldPile" then
                local name = text(read(item, "Name")) or ui.translate("Item", "item")
                local amount = tonumber(read(item, "Count"))
                return amount and ui.format("PanelRowState", "%s, %s", name, amount) or name, nil
            end
            local label, value, description = itemRow(item)
            value = number(read(item, "TradePrice")) or value
            if value then label = ui.format("TradeItemPrice", "%s, %s gold", label, value) end
            return label, description
        end
        if barter then
            heading("offer", money("TradeOfferGold", "Your gold offered: %s", read(model, "CharacterOfferGold")))
            heading("traderOffer", money("TradeTraderOfferGold", "Trader's gold offered: %s", read(model, "TraderOfferGold")))
        end
        if follow then
            local empty = ui.translate("LootEmpty", "Empty")
            -- A member's bag header: the name and the weight the header shows, open or closed.
            local function header(area, button)
                local owner = area.character and read(area.character, "OwnerObject")
                local name, weight
                pcall(walk, button, function(o)
                    local id = read(o, "Name")
                    if id == "CharacterName" then name = ui.renderedText(o); return true end
                    if id == "WeightDisplayControl" then weight = words(o, false, 60, 16); return true end
                end, 400, 32)
                name = (owner and ui.characterName(owner)) or (name ~= "" and name) or ui.translate("Party", "Party")
                snapshot.stopTitles[area.stop] = name
                local label = name
                -- WeightDisplayTemplate: current weight, "/", maximum; words() drops the slash.
                if weight and #weight == 2 then
                    label = ui.format("PanelRowState", "%s, %s", name, ui.format("InventoryWeight", "Weight: %s of %s", weight[1], weight[2]))
                end
                -- The party's gold sits on the header, where it can be looked up again (asked
                -- 2026-12-07), and not in the bag's heading, which would say it twice there.
                if partyGold then label = ui.format("PanelRowState", "%s, %s", label, partyGold) end
                area.header = area.stop .. "/header"
                add({ key = area.header, label = label, stop = area.stop, expandable = true,
                    expanded = read(area.expander, "IsExpanded") ~= false }, { passive = true, control = button })
            end
            local areas, members, shown = {}, 0, 0
            walk(root, function(o, _, parent)
                local area = parent and areas[tostring(parent)]
                local id = read(o, "Name")
                if id == "SingleInventoryRoot" then
                    members = members + 1
                    area = { stop = "party/" .. members, expander = o, character = read(o, "DataContext"), cells = 0 }
                    snapshot.stopTitles[area.stop] = ui.translate("Party", "Party")
                elseif TRADE_LISTS[id] then
                    area = { stop = TRADE_LISTS[id], cells = 0 }
                end
                if area then areas[tostring(o)] = area end
                if area and area.expander and id == "ExpanderButton" then
                    shown = shown + 1
                    header(area, o)
                    return true
                end
                if id == "SlotRoot" then
                    if not area then return true end
                    shown, area.cells = shown + 1, area.cells + 1
                    local item = read(o, "DataContext")
                    if item ~= nil and type(item) ~= "string" then
                        local label, description = priced(item)
                        add({ key = area.stop .. "/" .. tostring(read(item, "EntityUUID") or area.cells), label = label,
                            stop = area.stop, parent = area.header, marks = true,
                            reason = _G.InventoryGraph.marks(ui, item, _G.InventoryGraph.worn(ui, item)) },
                            { passive = true, control = o, model = item, description = description })
                    else
                        -- Keyed by the cell itself: the grid lists its focused cell last, so a count
                        -- would give an empty cell another key with every move.
                        add({ key = area.stop .. "/empty/" .. tostring(o), label = empty, stop = area.stop, role = "Text",
                            parent = area.header }, { passive = true, control = o })
                    end
                    return true
                end
                if not class(o):find("Button", 1, true) then return end
                if read(o, "BoundEvent") ~= nil or TRADE_HELD[id] then
                    prompt(add, o, "button/" .. tostring(id or read(o, "BoundEvent")), "actions", TRADE_HELD[id])
                end
                return true
            end, 20000, 128)
            -- The page opens a moment before its grids and gold are filled (2026-12-07: "Party
            -- gold: 0", then 383 a tenth of a second later); it is read once they are there.
            if shown == 0 then return nil, "trade page not built yet" end
            snapshot.initialKey = nil
            for _, row in ipairs(snapshot.entries) do
                if row.stop == "trader" then snapshot.initialKey = row.key break end
            end
            -- One screen per trade and mode, as the pad's inventory is: the rows' signature
            -- changes with every move (the A prompt says buy, sell or use for the cell under the
            -- cursor), and a changed screen is said again with its title, so the gold was repeated
            -- on every cell (heard 2026-12-07). Changed rows are still read where the cursor is.
            local found, bindings = finish()
            found.context = table.concat({ "Trade_c", tostring(root), tostring(model), tostring(barter) }, ":")
            return found, bindings
        end
        -- One inventory, or with several = true a member's several (TradeInventories) as one list.
        local function slots(collections, stop, prefix, several)
            local n, s = 0, 0
            if not several then collections = { collections } end
            for _, collection in ipairs(collections) do for _, slot in ipairs(list(collection, "Slots")) do
                s = s + 1
                local item = read(slot, "Object")
                if item then
                    n = n + 1
                    local label, description = priced(item)
                    local bag = #list(item, "Inventories") > 0
                    local command = bag and "UseGameObject" or (barter and "MoveTradeItem" or "TradeItemCommand")
                    local key = prefix .. "/" .. tostring(read(item, "EntityUUID") or read(slot, "Index") or s)
                    add({ key = key, label = label, stop = stop, activate = true,
                        reason = _G.InventoryGraph.marks(ui, item), marks = true },
                        { run = run(model, command, item), description = description, findTooltip = modelTipFinder(root, slot) })
                end
            end end
            if n == 0 then
                add({ key = prefix .. "/empty", label = ui.translate("LootEmpty", "Empty"), stop = stop, role = "Text" },
                    { passive = true, control = root })
            end
            return n
        end
        if barter then
            slots(read(model, "CharacterOffer"), "offer", "offer")
            slots(read(model, "TraderOffer"), "traderOffer", "traderOffer")
        end
        -- The page opens a moment before its model is filled: the price modifier still 0 and the
        -- trader's goods empty, and the opening said "Party gold: 0. Trader's gold: 0. Prices:
        -- 0%. Empty" (heard 2026-12-18). It is read once the model is filled, as the pad's is.
        -- The sign of a filled model is the party's goods list (PartyCharacterInventories): the
        -- party always has a member, so the list is never empty once the model is there. The
        -- first sign taken, a modifier other than 0 or some goods of the trader's, never came
        -- for a trader with nothing to sell at 0%, and the window stayed silent for good
        -- (blindadventurer, review of #3, 2026-12-19). Should the list still be empty after a
        -- second, the page is read as it stands.
        -- The gold comes after the list: "Trader's gold: 0. Party gold: 0. Prices: 9%" with the
        -- list there and 553 gold in the trader's goods (heard 2026-12-20). So both sums at 0 are
        -- waited out too, within the same second: one of them is 0 for real only rarely.
        local gold = (number(read(model, "TradePartyGold")) or 0) + (number(read(model, "TraderInventoryGold")) or 0)
        -- The window's opening is kept while it is read every frame; one not read for a moment was
        -- closed, and opened again (the same model) it waits afresh, not read at once with zeros.
        -- Once open longer than the second, it is read as it stands, sums of 0 and all.
        local now = ui.time and tonumber(ui.time()) or nil
        if not tradeWait or tradeWait.model ~= tostring(model)
            or (now and tradeWait.seen and now - tradeWait.seen > TRADE_WAIT_GAP) then
            tradeWait = { model = tostring(model), since = now }
        end
        tradeWait.seen = now
        if (#list(model, "PartyCharacterInventories") == 0 or gold == 0)
            and now and tradeWait.since and now - tradeWait.since < TRADE_FILL_LIMIT then
            return nil, "trade page not built yet"
        end
        slots(read(model, "TraderInventory"), "trader", "trader")
        -- Each member's goods: the page binds the member's OwnerObject for the name and merges
        -- its TradeInventories for the goods (CharacterSheetTemplates_k, the party list), as the
        -- pad's page does (Trade_c above). Name and Inventory, read here before, are not on this
        -- model: every member was "Party", "Empty" (heard 2026-12-18). Kept as a fallback.
        for c, character in ipairs(list(model, "PartyCharacterInventories")) do
            local owner = read(character, "OwnerObject")
            local name = (owner and ui.characterName(owner)) or text(read(character, "Name")) or ui.translate("Party", "Party")
            local stop = "party/" .. c
            snapshot.stopTitles[stop] = name
            heading(stop, partyGold)
            local inventories = list(character, "TradeInventories")
            if #inventories > 0 then slots(inventories, stop, "party/" .. c, true)
            else slots(read(character, "Inventory") or character, stop, "party/" .. c) end
        end
        local found = named(root, TRADE_BUTTONS)
        for _, id in ipairs({ "TradeBarterToggleBtn", "BalanceBtn", "BarterBtn", "TradeButton", "WaresButton", "TradeCloseBtn" }) do
            local fallback = TRADE_LABELS[id]
            if id == "TradeBarterToggleBtn" then
                -- The toggle's caption is both modes' words; say what pressing it does.
                local o = found[id]
                if o and read(o, "IsVisible") ~= false then
                    add({ key = "button/" .. id, stop = "actions", activate = true, enabled = read(o, "IsEnabled") ~= false,
                        label = barter and ui.translate("TradeSwitchToTrade", "Switch to trade") or ui.translate("TradeSwitchToBarter", "Switch to barter") },
                        { control = o })
                end
            else
                control(add, found[id], "button/" .. id, "actions", fallback)
            end
        end
        snapshot.back = found.TradeCloseBtn and "button/TradeCloseBtn" or nil
        if snapshot.back and not follow then unlist(snapshot, snapshot.back) end
        snapshot.initialKey = "trader/" .. "empty"
        for _, row in ipairs(snapshot.entries) do
            if row.stop == "trader" then snapshot.initialKey = row.key break end
        end
        return finish(tostring(model) .. tostring(barter))
    end
    P.trade = trade

    -- Donate.xaml (x:Name Donate, ContextName Donate), data context ls DCDonate: the magic items a
    -- companion can be fed (Gale's hunger), titled "Consumable Items", with a Donate button.
    --   DonateSourceInventories[]   one per party member: OwnerObject, and TradeInventories merged,
    --                               filtered by the tab and NonDonatedItemsPredicate and sorted
    --                               by the page itself. The filter is a predicate the layer cannot
    --                               run, so the cells the page shows are the rows, as on Trade_c.
    --   rootElement                 a member's StackPanel (DataContext that member); its ListBox
    --                               Inventory holds ListBoxItems whose DataContext is the slot.
    --   DonateBtn                   DonateItemsCommand with Inventory's SelectedItems.
    --   CloseBtn                    CustomEvent CloseWidget.
    -- Enter feeds an item as the pad's A does: DonateItemsCommand with the item, which is what
    -- Donate_c hands it (its focused cell's DataContext). The keyboard page's own way, a selection
    -- and then Donate, is not taken: the page clears every list the mouse is not over as soon as a
    -- selection changes, so a selection made by the layer would be undone at once; DonateBtn,
    -- off without one, is left out. Escape presses Close: the game's keyboard state for this page
    -- (Keyboard.xaml, state Donate) takes no Escape, as Trade's does, so the page could be left
    -- only with the mouse (heard 2026-12-20: no way back to the game).
    -- Donate_c.xaml, the pad's twin, is followed: as on Trade_c, each member is an Expander
    -- SingleInventoryRoot with an ExpanderButton header (CharacterName), each SlotRoot cell the
    -- page shows is a row, its DataContext the item or nothing, and DonateButton (UIAccept) and
    -- CloseButton (UICancel) are prompts.
    local DONATE_TITLE = "h5a5655c8geaa1g4455g8534g7a7ac2f7815d"
    -- What Enter gave is said once the game has taken it: the item leaves the page (the page hides
    -- what was donated). Heard 2026-12-20: after Enter only the title came again, with no word that
    -- Gale had eaten anything. An item still there after DONATE_LIMIT ms was refused, and that is
    -- said instead. donating: row key -> { label, since }; notice: the sentence said with the title,
    -- kept while the page's rows stay as they were when it was said.
    local DONATE_LIMIT, donating, notice, notices = 1000, {}, nil, 0
    local donate = { WIDGETS = { Donate = true },
        present = function(widget) return read(widget.object, "Name") == "Donate" or twin(widget.object) end }
    function donate.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        if not model then return nil, "donate model unavailable" end
        local follow = twin(root)
        -- Another opening of the page starts with nothing waiting and nothing to say.
        if donating.model ~= tostring(model) then donating, notice = { model = tostring(model) }, nil end
        local snapshot, add, finish = builder("Donate", ui.translate(DONATE_TITLE, "Consumable Items"))
        snapshot.stopTitles.actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions")
        local empty = ui.translate("LootEmpty", "Empty")
        local areas, order, close, present = {}, {}, nil, {}
        local function cellRow(area, object, item)
            area.cells = area.cells + 1
            if item ~= nil and type(item) ~= "string" then
                area.items = area.items + 1
                local label, _, description = itemRow(item)
                local key = area.stop .. "/" .. tostring(read(item, "EntityUUID") or area.cells)
                local worn = _G.InventoryGraph.worn(ui, item)
                if follow then
                    add({ key = key, label = label, stop = area.stop, parent = area.header, reason = worn },
                        { passive = true, control = object, model = item, description = description })
                else
                    present[key] = true
                    local donated = run(model, "DonateItemsCommand", item)
                    add({ key = key, label = label, stop = area.stop, activate = true, reason = worn }, { run = function()
                        if not donated() then return false end
                        donating[key] = { label = label, since = ui.time and tonumber(ui.time()) or nil }
                        return true
                    end, description = description, findTooltip = tipFinder(object) })
                end
            elseif follow then
                -- Keyed by the cell itself, as on Trade_c: the grid lists its focused cell last.
                add({ key = area.stop .. "/empty/" .. tostring(object), label = empty, stop = area.stop, role = "Text",
                    parent = area.header }, { passive = true, control = object })
            end
        end
        walk(root, function(o, _, parent)
            local area = parent and areas[tostring(parent)]
            local id = read(o, "Name")
            if id == "rootElement" or id == "SingleInventoryRoot" then
                local member = read(o, "DataContext")
                local owner = member and read(member, "OwnerObject")
                area = { stop = "party/" .. (#order + 1), cells = 0, items = 0 }
                order[#order + 1] = area
                snapshot.stopTitles[area.stop] = (owner and ui.characterName(owner)) or ui.translate("Party", "Party")
                if id == "SingleInventoryRoot" then area.expander = o end
            end
            if area then areas[tostring(o)] = area end
            if follow and area and area.expander and id == "ExpanderButton" then
                area.header = area.stop .. "/header"
                add({ key = area.header, label = snapshot.stopTitles[area.stop], stop = area.stop, expandable = true,
                    expanded = read(area.expander, "IsExpanded") ~= false }, { passive = true, control = o })
                return true
            end
            if follow and id == "SlotRoot" then
                if area then cellRow(area, o, read(o, "DataContext")) end
                return true
            end
            if not follow and area and class(o):find("ListBoxItem", 1, true) then
                local slot = read(o, "DataContext")
                cellRow(area, o, slot and read(slot, "Object"))
                return true
            end
            if not class(o):find("Button", 1, true) then return end
            if follow and read(o, "BoundEvent") ~= nil then
                prompt(add, o, "button/" .. tostring(id or read(o, "BoundEvent")), "actions")
            elseif id == "CloseBtn" then
                close = o
            end
            return true
        end, 20000, 128)
        -- The page opens a moment before its lists are built, as the trade page does.
        if #order == 0 then return nil, "donate page not built yet" end
        if not follow then
            for _, area in ipairs(order) do
                if area.items == 0 then
                    add({ key = area.stop .. "/empty", label = empty, stop = area.stop, role = "Text" },
                        { passive = true, control = root })
                end
            end
        end
        if not follow then
            -- Every item that left, or stayed past the limit, since the last read is said, given
            -- first, each kind in the labels' order: two given before one read were said as one,
            -- which one by chance (review of #12, 2026-12-21).
            local now, given, refused = ui.time and tonumber(ui.time()) or nil, {}, {}
            for key, wait in pairs(donating) do
                if key == "model" then
                elseif not present[key] then
                    given[#given + 1], donating[key] = wait.label, nil
                elseif now and wait.since and now - wait.since >= DONATE_LIMIT then
                    refused[#refused + 1], donating[key] = wait.label, nil
                end
            end
            table.sort(given); table.sort(refused)
            local lines = {}
            for _, label in ipairs(given) do lines[#lines + 1] = ui.format("DonateGiven", "Given: %s", label) end
            for _, label in ipairs(refused) do lines[#lines + 1] = ui.format("DonateRefused", "Not given: %s", label) end
            if #lines > 0 then notices = notices + 1; notice = { text = ui.sentences(lines), id = notices } end
        end
        -- The last notice's number stays in the context until the next one: taken out once the
        -- notice was over, the unchanged page read as a new screen and its title was said again
        -- (review of #12, 2026-12-21).
        local found, bindings = finish(tostring(model) .. ":" .. notices)
        if notice and not follow then
            -- Said with the title as the changed page is read; a later read of the same rows keeps it.
            if notice.context == nil then notice.context = found.context end
            if notice.context == found.context then found.title = ui.sentences({ notice.text, found.title })
            else notice = nil end
        end
        if follow then
            -- One screen while it is up: a move or an item eaten changes rows, not the screen.
            found.context = table.concat({ "Donate_c", tostring(root), tostring(model) }, ":")
        elseif close then
            found.back, bindings["button/CloseBtn"] = "button/CloseBtn", { control = close }
        end
        return found, bindings
    end
    P.donate = donate

    -- MakeCamp.xaml (ContextName MakeCamp): the supplies a long rest uses.
    --   SuppliesView        LSListBox, SelectionMode Multiple, ItemsSource
    --                       PartyCampSupplies.Slots (ls:VMCampInventorySlot: Object, SelectedAmount);
    --                       SelectionChanged -> OnItemSelectedCommand(SelectedItems)
    --   SelectedSuppliesAmount / CurrentPlayer.RequiredPartySupplies   "12/40"
    --   AutoSelectBtn       AutoSelectCommand ("Auto-select")
    --   StartRestBtn        ProcessRestCommand ("Long rest" / "Partial rest")
    --   PanelHolder         CancelCampCommand on ToggleInGameMenu (Escape)
    -- Choosing a supply is the list's own selection, toggled on the realized item.
    local LONG_REST, AUTO_SELECT = "h54a9edbag9cf2g4f2egb188g1431d56c3159", "h520e6ffag14aag4d3aga15dg1ed8d9a0b852"
    -- MakeCamp_c, the pad's twin, keeps the x:Name MakeCamp and is told apart by MakeCampHolder
    -- (M.CONTROLLER). The same reader follows it: the game's cursor walks the SuppliesView items
    -- and A toggles one; the total heads the screen and the supplies, and the buttons are prompts.
    local camp = { WIDGETS = { MakeCamp = true }, present = keyboardPage("MakeCamp") }
    function camp.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        if not model then return nil, "camp model unavailable" end
        local follow = twin(root)
        local snapshot, add, finish = builder("MakeCamp", text(LONG_REST) or ui.translate("LongRest", "Long rest"))
        snapshot.stopTitles = { supplies = ui.translate("CampSupplyItems", "Supplies to use"),
            actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") }
        local chosen = number(read(model, "SelectedSuppliesAmount")) or "0"
        local player = read(model, "CurrentPlayer")
        local needed = number(player and read(player, "RequiredPartySupplies"))
        local total = needed and ui.format("CampSuppliesChosen", "Supplies chosen: %s of %s", chosen, needed)
            or ui.format("CampSuppliesChosenOnly", "Supplies chosen: %s", chosen)
        if needed then
            total = total .. ", " .. (tonumber(chosen) >= tonumber(needed)
                and ui.translate("EnoughForALongRest", "enough for a long rest")
                or ui.translate("NotEnoughForALongRest", "not enough for a long rest"))
        end
        -- How much is chosen is said as the page opens and heads the supplies, on the keyboard as
        -- on the pad; the keyboard had it as a stop of one line (2026-12-18). There it is also on
        -- the button that starts the rest, which is where it decides anything.
        -- A supply chosen or let go says the rest's name again, not the count: that is on the
        -- supply's own row and on the button.
        if not follow then snapshot.shortTitle = snapshot.title end
        snapshot.title = snapshot.title .. ". " .. total
        snapshot.stopTitles.supplies = snapshot.stopTitles.supplies .. ", " .. total
        local found = named(root, { SuppliesView = true, AutoSelectBtn = true, StartRestBtn = true })
        local realized, cells = {}, {}
        if found.SuppliesView then
            walk(found.SuppliesView, function(o)
                if class(o):find("ListBoxItem", 1, true) then
                    realized[tostring(read(o, "DataContext"))] = o
                    cells[#cells + 1] = o
                    return true
                end
            end, 4000, 40)
        end
        local n = 0
        for s, slot in ipairs(list(read(model, "PartyCampSupplies"), "Slots")) do
            local item = read(slot, "Object")
            if item then
                n = n + 1
                local label = itemRow(item)
                local container = realized[tostring(slot)]
                local selected = container and read(container, "IsSelected") == true
                local amount = number(read(slot, "SelectedAmount"))
                if selected and amount and amount ~= "0" then
                    label = ui.format("CampSupplyUsing", "%s, using %s", label, amount)
                end
                local key = "supply/" .. tostring(read(item, "EntityUUID") or s)
                if follow then
                    add({ key = key, label = label, stop = "supplies", selected = selected or nil, role = "TickBox" },
                        { passive = true, container = container, model = item })
                else
                add({ key = key, label = label, stop = "supplies", activate = true, selected = selected or nil,
                    role = "TickBox", enabled = container ~= nil },
                    { run = function()
                        if not container or not ui.api then return false end
                        return ui.api().SetControlValue(container, "IsSelected", not (read(container, "IsSelected") == true))
                    end, control = container, findTooltip = container and tipFinder(container) or nil })
                end
            end
        end
        if follow then
            -- An empty cell is a place the game's cursor can stand on.
            for i, cell in ipairs(cells) do
                if not read(read(cell, "DataContext"), "Object") then
                    n = n + 1
                    add({ key = "supply/empty/" .. i, label = ui.translate("LootEmpty", "Empty"), stop = "supplies", role = "Text" },
                        { passive = true, container = cell })
                end
            end
            if n == 0 then return nil, "camp opening" end
            walk(root, function(o)
                if not class(o):find("Button", 1, true) then return end
                local id = read(o, "Name")
                prompt(add, o, "button/" .. tostring(id or read(o, "BoundEvent")), "actions")
                return true
            end, 12000, 96)
            return finish(tostring(model) .. total)
        end
        if n == 0 then
            add({ key = "supplies/empty", label = ui.translate("LootEmpty", "Empty"), stop = "supplies", role = "Text" },
                { passive = true, control = root })
        end
        control(add, found.AutoSelectBtn, "button/AutoSelectBtn", "actions", AUTO_SELECT)
        control(add, found.StartRestBtn, "button/StartRestBtn", "actions", LONG_REST, { value = total })
        add({ key = "cancel", label = ui.translate("CampCancel", "Cancel"), stop = "actions", activate = true },
            { run = run(model, "CancelCampCommand") })
        snapshot.back = "cancel"
        unlist(snapshot, snapshot.back)
        snapshot.initialKey = found.AutoSelectBtn and "button/AutoSelectBtn" or nil
        return finish(tostring(model))
    end
    P.camp = camp

    -- JournalMap.xaml (x:Name JournalMap, ContextName JournalMap): the map page of the journal.
    --   JournalHeader       MapButton, QuestsButton, InspirationButton, DialoguesButton,
    --                       TutorialsButton (JournalTemplates.xaml), as on the quest page
    --   ZoneName            the region shown
    --   Waypoints           ItemsControl over CurrentPlayer.Waypoints: RegionName, then
    --                       RegionWaypoints over WaypointList (ls:VMWaypoint), each an LSButton
    --                       WaypointEntryButton whose Command is GotoWaypoint(waypoint):
    --                       fast travel, as clicking the waypoint in the sidebar does
    --   TravelError         why travel is refused now (WaypointErrorMessage)
    --   CloseButton         CustomEvent CloseAll
    -- The map picture itself (LSWorldMap) is the Map stop: one entry that hands every key but
    -- Tab and Escape to the world layer, which moves a map cursor over what the map draws
    -- (a11y-world map mode, h.mapScan; docs/world-navigation.md, 2026-12-20). The waypoints
    -- are one stop, their regions zones inside it (Ctrl+Up/Down): each region was a stop of its
    -- own, the camp's among them, a Tab each to pass (the player, 2026-12-20).
    -- JournalMap_c.xaml (x:Name JournalMap_c, the same ContextName) on the pad: no tabs, the
    --   region in SubRegionName, and the waypoints under WaypointContainer only while Y
    --   (WaypointBtn) shows them: each a focusable ContentControl Container holding its name
    --   (txt); A travels there (WaypointListTravelBinding). The prompts sit in the bottom strip.
    local JOURNAL_TABS = {
        { "MapButton", "h7b064d66g5d48g4f9dg93c7g020e32c40def" }, { "QuestsButton", "h70f42b48g6d94g4fadga21egd28627f404d6" },
        { "InspirationButton", "hccf10b5eg7400g48beg8523gb20b5431dd4d" }, { "DialoguesButton", "hc610c4aeg0285g4e2agbc31g4bb458c1c7b3" },
        { "TutorialsButton", "h20907681g950fg42f3g844fg251c11592d4d" } }
    local map = { WIDGETS = { JournalMap = true }, present = function(widget)
        local name = read(widget.object, "Name")
        return name == "JournalMap" or name == "JournalMap_c"
    end }
    function map.inspect(widget)
        local root = widget.object
        local follow = twin(root)
        local snapshot, add, finish = builder("JournalMap", text("h7b064d66g5d48g4f9dg93c7g020e32c40def") or ui.translate("Map", "Map"))
        snapshot.stopTitles = { tabs = ui.translate("Sections", "Sections"), zone = ui.translate("MapZone", "Region"),
            actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions"),
            waypoints = text("h4dd789bfg24f5g40f6gadccg5a6e39287311") or ui.translate("Waypoints", "Waypoints") }
        snapshot.regionTitles = {}
        snapshot.zoneOnEntry = true
        local wanted = { ZoneName = true, SubRegionName = true, Waypoints = true, CloseButton = true }
        for _, tab in ipairs(JOURNAL_TABS) do wanted[tab[1]] = true end
        local found = named(root, wanted)
        for _, tab in ipairs(JOURNAL_TABS) do
            local o = found[tab[1]]
            if o then
                local current = tab[1] == "MapButton"
                add({ key = "tab/" .. tab[1], label = text(tab[2]) or words(o)[1] or tab[1], stop = "tabs",
                    selected = current or nil, activate = not current, enabled = read(o, "IsEnabled") ~= false },
                    { control = o })
            end
        end
        local zoneName = found.ZoneName or found.SubRegionName
        local zone = zoneName and words(zoneName)[1]
        -- On the keyboard the region is said with the map's name as it opens, and so is why the
        -- party cannot travel; they were a stop of text to Tab through (2026-12-18).
        local opening = { snapshot.title }
        if zone and follow then add({ key = "zone", label = zone, stop = "zone", role = "Text" }, { passive = true, control = zoneName })
        elseif zone then opening[#opening + 1] = zone end
        -- The map itself, on the keyboard only: the pad's map is the game's own cursor.
        if not follow then
            add({ key = "map", label = ui.translate("MapCursorStop", "Map cursor"), stop = "map", role = "Text", worldKeys = true },
                { passive = true, control = root })
            snapshot.stopTitles.map = text("h7b064d66g5d48g4f9dg93c7g020e32c40def") or ui.translate("Map", "Map")
            snapshot.initialKey = "map"
        end
        local count, region, regions = 0, nil, 0
        if found.Waypoints then
            walk(found.Waypoints, function(o)
                local id, kind = read(o, "Name"), class(o)
                if (id == "WaypointEntryButton" and kind:find("Button", 1, true)) or (follow and id == "Container") then
                    local dc = read(o, "DataContext")
                    local label = words(o)[1] or (dc and text(read(dc, "Name")))
                    if label then
                        count = count + 1
                        local enabled = read(o, "IsEnabled") ~= false
                        add({ key = "waypoint/" .. tostring(dc and (read(dc, "Id") or read(dc, "WaypointID")) or label), label = label,
                            stop = follow and (region or "waypoints") or "waypoints", region = not follow and region or nil,
                            activate = not follow, enabled = enabled }, { control = o, passive = follow or nil })
                        if not snapshot.initialKey and enabled and follow then snapshot.initialKey = snapshot.entries[#snapshot.entries].key end
                    end
                    return true
                end
                if kind == "TextBlock" then
                    local heading = ui.renderedText(o)
                    if heading and heading ~= "" then
                        regions = regions + 1
                        region = "region/" .. regions
                        if follow then snapshot.stopTitles[region] = heading else snapshot.regionTitles[region] = heading end
                    end
                    return true
                end
            end, 12000, 64)
        end
        -- On the pad the list is shut until Y opens it: no list is not no waypoints.
        if count == 0 and (found.Waypoints or not follow) then
            add({ key = "waypoints/none", label = ui.translate("MapNoWaypoints", "No waypoints discovered"),
                stop = follow and "zone" or "waypoints", role = "Text" }, { passive = true, control = root })
        end
        -- Why the party cannot travel now (in combat, someone too far away, ...).
        local model = read(root, "DataContext")
        local player = model and read(model, "CurrentPlayer")
        local travelError = player and read(player, "TravelError")
        local refused = travelError ~= nil and tostring(travelError) ~= "None" and tostring(travelError) or nil
        if refused then
            local line = _G.Reasons and _G.Reasons.travel(refused) or ui.translate("MapTravelBlocked", "Fast travel is not possible now")
            if follow then
                add({ key = "travelError", label = line, stop = "zone", role = "Text" }, { passive = true, control = root })
            else
                -- Said as the map opens, and heading the waypoints, where it can be heard again;
                -- a new reason (the fight over, someone left behind) is said whole (titleScope).
                opening[#opening + 1] = line
                for _, row in ipairs(snapshot.entries) do
                    if row.stop == "waypoints" then
                        local heading = snapshot.stopTitles[row.stop]
                        if not (heading and heading:find(line, 1, true)) then
                            snapshot.stopTitles[row.stop] = heading and (heading .. ", " .. line) or line
                        end
                    end
                end
            end
        end
        if not follow then
            snapshot.shortTitle, snapshot.titleScope = snapshot.title, refused
            snapshot.title = ui.sentences(opening)
        end
        if follow then
            walk(root, function(o)
                if class(o):find("Button", 1, true) and read(o, "BoundEvent") ~= nil then
                    prompt(add, o, "button/" .. tostring(read(o, "Name") or read(o, "BoundEvent")))
                    return true
                end
            end, 12000, 64)
        elseif control(add, found.CloseButton, "button/CloseButton", "actions", "h6fefa28bg2149g4cacga071gd95b236b2d0b") then
            snapshot.back = "button/CloseButton"
            unlist(snapshot, snapshot.back)
        end
        if not follow then return finish(tostring(model) .. tostring(refused)) end
        if #snapshot.entries == 0 then return nil, "map opening" end
        local _, bindings = finish(tostring(model))
        -- Opening the waypoints with Y changes rows, not the screen.
        snapshot.context = token("JournalMap") .. token(root) .. token("follow")
        return snapshot, bindings
    end
    P.map = map

    -- RewardPanel.xaml (x:Name RewardPanel): a quest's reward.
    --   QuestName, QuestDescription; MandatoryItems.Slots (what is given anyway);
    --   OptionalItems (choose one: a Border per item whose click runs
    --   ToggleOptionalItemCommand(Object)); ReceiverCharacter.Name;
    --   CloseButton runs GetRewardsAndClose.ActionCommand (take and close).
    -- RewardPanel_c, the pad's twin (the same model), is followed by this reader too: the game's
    -- cursor walks the cells of MandatoryTreasure and OptionalTreasure (a cell's DataContext is
    -- the slot, VMInventorySlot), A chooses (SelectItemButton) and Y accepts
    -- (AcceptSelectionButton, UIEndTurn). The quest heads the screen, the receiver the items given,
    -- and the game's own captions (YouReceive, Choose "0 of 1") head their groups.
    local reward = { WIDGETS = { RewardPanel = true },
        present = function(widget) return read(widget.object, "Name") == "RewardPanel" or twin(widget.object) end, rank = 6 }
    function reward.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        if not model then return nil, "reward model unavailable" end
        local follow = twin(root)
        local snapshot, add, finish = builder("RewardPanel", text(read(model, "QuestName")) or ui.translate("Reward", "Reward"))
        snapshot.stopTitles = { given = ui.translate("RewardGiven", "You receive"),
            choose = ui.translate("RewardChoose", "Choose one"), actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") }
        local description = text(read(model, "QuestDescription"))
        local receiver = read(model, "ReceiverCharacter")
        receiver = receiver and text(read(receiver, "Name"))
        local cells, captions = {}, {}
        if follow then
            walk(root, function(o)
                local name = read(o, "Name")
                if name == "YouReceive" or name == "Choose" or name == "CharacterName" then
                    captions[name] = ui.renderedText and ui.renderedText(o) or text(read(o, "Text"))
                    return true
                end
                local item = read(read(o, "DataContext"), "Object")
                if item and not cells[tostring(item)] then cells[tostring(item)] = o; return true end
            end, 12000, 96)
            receiver = receiver or captions.CharacterName
            if description then snapshot.title = snapshot.title .. ". " .. description end
            snapshot.stopTitles.given = captions.YouReceive or snapshot.stopTitles.given
            snapshot.stopTitles.choose = captions.Choose or snapshot.stopTitles.choose
            if receiver then
                snapshot.stopTitles.given = snapshot.stopTitles.given .. ", " .. ui.format("RewardReceiver", "For %s", receiver)
            end
        elseif receiver then
            -- The quest's sentence and the receiver are said as the reward opens (below), and the
            -- receiver heads what is given, as on the pad; they were a stop of text (2026-12-18).
            snapshot.stopTitles.given = snapshot.stopTitles.given .. ", " .. ui.format("RewardReceiver", "For %s", receiver)
        end
        for s, slot in ipairs(list(read(model, "MandatoryItems"), "Slots")) do
            local item = read(slot, "Object")
            if item then
                local label, _, details = itemRow(item)
                add({ key = "given/" .. tostring(read(item, "EntityUUID") or s), label = label, stop = "given", role = "Text" },
                    follow and { passive = true, container = cells[tostring(item)], model = item, description = details }
                    or { passive = true, control = root, description = details })
            end
        end
        -- The chosen ones are the model's SelectedItems (CollectionContainsItemBehavior over
        -- SelectedItems, RewardPanel.xaml); each option is an LSButton whose click runs
        -- ToggleOptionalItemCommand(Object), so Enter clicks that button when it is realized.
        local picked = {}
        for _, it in ipairs(list(model, "SelectedItems")) do picked[tostring(it)] = true end
        local optionButtons = {}
        walk(root, function(o)
            if class(o):find("Button", 1, true) then
                local dc = read(o, "DataContext")
                if dc ~= nil then optionButtons[tostring(dc)] = o end
            end
        end, 4000, 48)
        local chosen
        local options = list(model, "OptionalItems")
        for s, option in ipairs(options) do
            local item = read(option, "Object") or option
            local label, _, details = itemRow(item)
            local selected = picked[tostring(item)] == true
            local key = "choose/" .. tostring(read(item, "EntityUUID") or s)
            local button = optionButtons[tostring(option)]
            if follow then
                add({ key = key, label = label, stop = "choose", selected = selected or nil, role = "TickBox" },
                    { passive = true, container = cells[tostring(item)], model = item, description = details })
            else
            -- Its place is among the choices; the button that takes the reward shares their stop.
            add({ key = key, label = label, stop = "choose", activate = true, selected = selected or nil, role = "TickBox",
                position = { index = s, count = #options } },
                button and { control = button, description = details, findTooltip = tipFinder(button) }
                or { run = run(model, "ToggleOptionalItemCommand", item), description = details })
            end
            if selected then chosen = key end
            snapshot.initialKey = snapshot.initialKey or key
        end
        if follow then
            if #snapshot.entries == 0 then return nil, "rewards opening" end
            walk(root, function(o)
                if not class(o):find("Button", 1, true) then return end
                if read(o, "BoundEvent") ~= nil then
                    prompt(add, o, "button/" .. tostring(read(o, "Name") or read(o, "BoundEvent")), "actions")
                end
                return true
            end, 12000, 96)
            return finish(tostring(model) .. tostring(snapshot.title))
        end
        local found = named(root, { CloseButton = true })
        local accept = found.CloseButton and words(found.CloseButton)[1] or ui.translate("RewardAccept", "Take the reward")
        -- The reward is heard whole as it opens and taken without a Tab (2026-12-18): the quest,
        -- who receives, what is given; the cursor opens on the first choice, and the button that
        -- takes the reward is the last row under the choices. With nothing to choose the cursor
        -- opens on that button. The given items were a stop nothing said on opening; it stays,
        -- for Space on an item.
        -- A choice taken or let go says the quest's name again, not the whole reward; each reward
        -- opens on its first choice, not where the last one was left (openFresh).
        local given = {}
        for _, row in ipairs(snapshot.entries) do if row.stop == "given" then given[#given + 1] = row.label end end
        snapshot.shortTitle, snapshot.openFresh = snapshot.title, true
        snapshot.title = ui.sentences({ snapshot.title, description,
            receiver and ui.format("RewardReceiver", "For %s", receiver) or nil,
            #given > 0 and (ui.translate("RewardGiven", "You receive") .. ": " .. table.concat(given, ", ")) or nil })
        add({ key = "accept", label = accept, stop = #options > 0 and "choose" or "actions", activate = true,
            speechPosition = false },
            found.CloseButton and { control = found.CloseButton } or { run = run(model, "GetRewardsAndClose") })
        snapshot.initialKey = chosen or snapshot.initialKey or "accept"
        return finish(tostring(model))
    end
    P.reward = reward

    -- The pad's party line (PlayerPortraitsActive_c.xaml, x:Name PartyLineActive_c, ContextName
    -- PartyLine; template PreloadedPlayerPortraitsActive_c): LT (PartyManagement) opens it, the
    -- d-pad walks the portraits, A takes the one it is on, B closes. Only a pad page: the
    -- keyboard's portraits are clicked on the HUD. Its resting twin, PartyLine_c, is the HUD and
    -- never claimed. A portrait is an LSEntityObject CharacterCore whose DataContext is the
    -- character (ls:Character): Name, Stats.Health.Value and Max, Stats.IsAlive, DownedInfo.Active,
    -- IsCurrentTurn, ConcentrationSpell, Stats.Level.LevelUpAvailable, CharacterType (Summon,
    -- Follower), PlayerCharacterProperties.IsSelectedForGrouping. The game's focus is that
    -- CharacterCore (probe, 2026-12-03). The model (DCPartyLine) holds the linked groups in
    -- Data.Players[].PartyGroups[].Characters[]; CurrentPlayer.SelectedCharacter is the one in
    -- control. The prompts sit in ButtonHintsLeft, and the game shows which apply where (a
    -- follower links instead of grouping, a camp member is shown instead of taken). The page is
    -- claimed only while a portrait holds the focus: the line closes by leaving the tree, and a
    -- page with no portrait under the cursor is nothing to read.
    local PARTY_HELD = { GroupingPartyButton = true, GroupingAllSplitButton = true }
    local party = { WIDGETS = { PartyLine = true }, rank = 5, present = function(widget)
        if read(widget.object, "Name") ~= "PartyLineActive_c" then return false end
        local focus = read(widget.object, "FocusedElement")
        return focus ~= nil and read(focus, "Name") == "CharacterCore"
    end }
    local function memberLabel(who)
        local parts = { ui.characterName(who) }
        if not parts[1] then return nil end
        local stats = read(who, "Stats")
        local health = stats and read(stats, "Health")
        local hp, max = tonumber(health and read(health, "Value")), tonumber(health and read(health, "Max"))
        local downed = read(who, "DownedInfo")
        if stats and read(stats, "IsAlive") == false then parts[#parts + 1] = ui.translate("PartyDead", "dead")
        elseif downed and read(downed, "Active") == true then
            -- The game's word for it, no 0: up and down pass the effects by, and a companion who
            -- is down was only a name there (review of #15, 2026-12-22).
            parts[#parts + 1] = ui.translate("h371b7c23g65beg45f4g8680gbcd03907e57f", "Downed")
            -- The tally marks beside the portrait, none before the first death saving throw.
            local won, lost = tonumber(read(downed, "RollSuccesses")) or 0, tonumber(read(downed, "RollFailures")) or 0
            if won + lost > 0 then parts[#parts + 1] = ui.format("PartyDeathSaves", "death saving throws: succeeded %s, failed %s", number(won), number(lost)) end
        elseif hp == 0 then
            for _, status in ipairs(list(who, "StatusEffects")) do parts[#parts + 1] = text(read(status, "Name")) end
        elseif hp and max then
            local line, extra = ui.format("CombatHealth", "%s of %s health", number(hp), number(max)), read(stats, "TemporaryHealth")
            local temporary = tonumber(extra and read(extra, "Value")) or 0
            parts[#parts + 1] = temporary > 0 and ui.format("HealthWithTemporary", "%s, plus %s temporary", line, number(temporary)) or line
        end
        -- Its effects follow as rows of their own below it (statusRows).
        local kind = tostring(read(who, "CharacterType") or "")
        if kind:find("Summon", 1, true) then parts[#parts + 1] = ui.translate("PartySummon", "summon")
        elseif kind:find("Follower", 1, true) then parts[#parts + 1] = ui.translate("PartyFollower", "follower") end
        if read(who, "IsCurrentTurn") == true then parts[#parts + 1] = ui.translate("CombatActingNow", "acting now") end
        local spell = read(who, "ConcentrationSpell")
        if spell then
            local name = text(read(spell, "Name"))
            parts[#parts + 1] = ui.translate("CombatConcentration", "concentration") .. (name and ", " .. name or "")
        end
        local level = stats and read(stats, "Level")
        if level and read(level, "LevelUpAvailable") == true then parts[#parts + 1] = ui.translate("LevelUp", "Level up") end
        local properties = read(who, "PlayerCharacterProperties")
        if properties and read(properties, "IsSelectedForGrouping") == true then
            parts[#parts + 1] = ui.translate("PartyChosenForGrouping", "chosen for grouping")
        end
        return table.concat(parts, ", ")
    end
    -- Each character is a row of its own (the player's wish, 2026-12-21): up and down walk the
    -- characters, summons and followers among them, and left and right that character's
    -- resources, then its effects. The resources are the keyboard action bar's for the one in
    -- control (CurrentPlayer.UIData.ActionResourcesCostPreview, that character's only) and its
    -- own Stats.ActionResources for every other (VMActionResource, as ActionResources_c.xaml
    -- binds them). An effect is as the portrait shows its icon (StatusEffects, each an
    -- ls:VMStatus: Name, Description, Duration in turns, shown when above 0, Examine_c.xaml),
    -- its description on Back.
    local function statusRows(add, who, memberKey)
        for _, status in ipairs(list(who, "StatusEffects")) do
            local name = text(read(status, "Name"))
            if name then
                local turns = tonumber((read(status, "Duration")))
                local label = name
                if turns and turns > 0 then label = label .. ", " .. ui.format("PartyStatusTurns", "turns: %s", number(turns)) end
                -- Its text has gaps the game fills as it draws it ("[1]", the context string's Params,
                -- an empty one from the status's stats entry).
                -- Keyed by its name, not its place: an effect that ends moves the others up.
                add({ key = "status/" .. memberKey .. "/" .. name, label = label, stop = "party", role = "Text",
                        pointKey = memberKey, row = memberKey },
                    { passive = true, description = function() return ui.contextText(read(status, "Description"), read(status, "StatusId")) end })
            end
        end
    end
    local function resourceRows(add, resources, memberKey)
        for _, line in ipairs(ui.resourceLines(resources)) do
            add({ key = "resource/" .. memberKey .. "/" .. line.key, label = line.label, stop = "party", role = "Text",
                pointKey = memberKey, row = memberKey }, { passive = true })
        end
    end
    -- The page's buttons on a character the game's cursor is not on (a11y-graph-nav padUseKey):
    -- what the game's own prompt runs for that button with the portrait under its cursor
    -- (PreloadedPlayerPortraits_c.xaml, ButtonHintsLeft and the bindings beside it), run with
    -- the character reached, and refused where the game's triggers would hide or switch off that
    -- prompt for this character. The game shows or hides the prompts by the portrait its own
    -- cursor is on, so they are not asked; their rules are read for the one reached.
    -- A, ButtonSelect: HideCharacterSelectCommand. Off for all with PlayerPortraitsRoot's Tag
    --   False; a camp member outside the party (CampNonPartyMember: no party group, no owner) is
    --   shown instead, one handed a reward checks it: those are refused.
    -- X, GroupingButton (GroupingSelect): CharacterToGroupSelectionCommand, LinkFollowerCommand on
    -- a summon. Y, GroupingSplitButton (GroupingSplit): SeparateCharacterCommand,
    --   UnlinkFollowerCommand on a summon; while characters are chosen, ConfirmGroupingButton
    --   (GroupingConfirm, Y) instead: GroupCharactersCommand. Hidden with the Tag False, with one
    --   character assigned, in turn-based mode or a fight, on a follower, and for a camp member
    --   outside the party.
    -- Right bumper, LevelUpBinding (UITabNext): StartLevelUp, then the line closes and selects the
    --   character, as its triggers do. Off in a dialogue or while a reward is handed out, for a
    --   character with no level to take (Stats.Level.LevelUpAvailable), in a fight, downed or
    --   dead, and while the interface takes no interaction (UIData.AllowInteraction).
    -- Left stick press, InterruptsBinding (UISort): ShowInterrupts, then the line closes and
    --   selects the character, as its triggers do. Only for an avatar or a companion with
    --   reactions; off in a dialogue or while a reward is handed out.
    -- The right stick's card belongs to the game's own portrait: refused (Back reads a row's).
    -- A held X or Y (the whole party, all summons) is the game's: the capture sees only presses.
    local PARTY_BUTTONS = { "A", "X", "Y", "RIGHTSHOULDER", "LEFTSTICK", "RIGHTSTICK" }
    local function partyActions(model, who, found, member)
        local player = model and read(model, "CurrentPlayer")
        local function run(name, argument, noArgument)
            local command = model and read(model, name)
            if not command then return false end
            return (pcall(function()
                if noArgument then command:Execute() else command:Execute(argument) end
            end))
        end
        -- A named event of the page's (CustomEvent): the command takes the name boxed, which Execute
        -- from Lua cannot give it ("expected a light C++ object, got string": the reactions of
        -- anyone but the game's own portrait were "unavailable", 2026-12-23).
        local function event(name)
            local graph = ui.api and ui.api()
            return model ~= nil and graph ~= nil and graph.RunCustomEvent ~= nil and graph.RunCustomEvent(model, name) == true
        end
        local function on(object, name, value) return object ~= nil and read(object, name) == value end
        -- An enum as the game gives it, compared by its name, never by == with a string.
        local function mode(object, wanted)
            return object ~= nil and tostring(read(object, "CharacterMode") or ""):find(wanted, 1, true) ~= nil
        end
        return function(button)
            local tag = found.root and read(found.root, "Tag")
            local off = tag == false or tostring(tag) == "False"
            local properties = read(who, "PlayerCharacterProperties")
            local kind = tostring(read(who, "CharacterType") or "")
            local summon = kind:find("Summon", 1, true) ~= nil
            if button == "A" then
                if off or not member or on(properties, "IsReceivingReward", true) then return false end
                return run("HideCharacterSelectCommand", who)
            end
            if button == "X" or button == "Y" then
                -- Collections are counted by the file's list helper: read raises on one.
                if button == "Y" and #list(model, "GroupingSelection") > 0 then
                    return run("GroupCharactersCommand", nil, true)
                end
                local assigned = #list(player, "AssignedCharacters")
                if off or not member or assigned <= 1 or mode(who, "InFTB") or mode(who, "InCombat")
                    or kind:find("Follower", 1, true) then return false end
                if button == "X" then return run(summon and "LinkFollowerCommand" or "CharacterToGroupSelectionCommand", who) end
                return run(summon and "UnlinkFollowerCommand" or "SeparateCharacterCommand", who)
            end
            if button == "RIGHTSHOULDER" then
                local current = player and read(player, "SelectedCharacter")
                local stats = read(who, "Stats")
                if off or mode(current, "InDialogue")
                    or on(current and read(current, "PlayerCharacterProperties"), "IsReceivingReward", true)
                    or read(read(stats, "Level"), "LevelUpAvailable") ~= true or mode(who, "InCombat")
                    or on(read(who, "DownedInfo"), "Active", true) or on(stats, "IsAlive", false)
                    or on(read(player, "UIData"), "AllowInteraction", false) then return false end
                if not run("StartLevelUp", who) then return false end
                event("ClosePlayerPortraits")
                run("HideCharacterSelectCommand", who)
                return true
            end
            if button == "LEFTSTICK" then
                local current = player and read(player, "SelectedCharacter")
                if not (kind:find("Avatar", 1, true) or kind:find("Companion", 1, true))
                    or #list(properties, "Interrupts") == 0 or mode(current, "InDialogue")
                    or on(current and read(current, "PlayerCharacterProperties"), "IsReceivingReward", true) then return false end
                if not event("ShowInterrupts") then return false end
                event("ClosePlayerPortraits")
                run("HideCharacterSelectCommand", who)
                return true
            end
            return false
        end
    end
    function party.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local player = model and read(model, "CurrentPlayer")
        local current = player and read(player, "SelectedCharacter")
        local snapshot, add, finish = builder("PartyLine", ui.translate("Party", "Party"))
        snapshot.stopTitles.actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions")
        -- Which linked group each character is in; a follower or summon is not listed there and
        -- goes with the portrait read before it.
        local groupOf, groups = {}, 0
        for _, owner in ipairs(list(model and read(model, "Data"), "Players")) do
            for _, group in ipairs(list(owner, "PartyGroups")) do
                groups = groups + 1
                for _, who in ipairs(list(group, "Characters")) do groupOf[tostring(who)] = groups end
            end
        end
        local lastGroup, seen, found, members = 1, {}, {}, {}
        local ok, failure = pcall(walk, root, function(o)
            local id = read(o, "Name")
            if id == "CharacterCore" then
                local who = read(o, "DataContext")
                local label = who and not seen[tostring(who)] and memberLabel(who)
                if label then
                    seen[tostring(who)] = true
                    -- One list for the d-pad: a linked group is named on its first character.
                    local group = groupOf[tostring(who)] or lastGroup
                    if groups > 1 and (group ~= lastGroup or not seen.any) then
                        label = ui.format("PartyGroup", "linked group %s", group) .. ", " .. label
                    end
                    lastGroup, seen.any = group, true
                    local key = "member/" .. tostring(who)
                    local isCurrent = current ~= nil and tostring(who) == tostring(current)
                    -- A summon or follower sits beside the portrait before it (Followers,
                    -- PreloadedPlayerPortraits_c.xaml): the game's cursor goes there sideways.
                    local kind = tostring(read(who, "CharacterType") or "")
                    local beside = (kind:find("Summon", 1, true) or kind:find("Follower", 1, true)) and seen.owner or nil
                    if not beside then seen.owner = key end
                    -- Its row is one character's: the page's buttons anywhere on it act on this one.
                    local row = { key = key, label = label, stop = "party", selected = isCurrent or nil, pointKey = key, row = key }
                    members[#members + 1] = row
                    add(row, { passive = true, control = o, model = who, tooltipControl = o,
                        use = partyActions(model, who, found, groups == 0 or groupOf[tostring(who)] ~= nil or beside ~= nil) })
                    resourceRows(add, isCurrent and list(read(player, "UIData"), "ActionResourcesCostPreview")
                        or list(read(who, "Stats"), "ActionResources"), key)
                    statusRows(add, who, key)
                end
                return true
            end
            if id == "PlayerPortraitsRoot" then found.root = o end
            if id == "ButtonHintsLeft" then
                pcall(walk, o, function(b)
                    local name = read(b, "Name")
                    if b ~= o and class(b):find("Button", 1, true) then
                        prompt(add, b, "button/" .. tostring(name), "actions", PARTY_HELD[name])
                        return true
                    end
                end, 400, 16)
                return true
            end
        end, 20000, 128)
        -- Past the walk's limit the portraits may be cut short: no screen rather than a part of one.
        if not ok then return nil, "party line not readable: " .. tostring(failure) end
        if #snapshot.entries == 0 then return nil, "party line opening" end
        -- A character says its place among the characters; the kernel would number it in its own
        -- row ("1 of 7"), and a character with nothing beside it among the bare ones.
        if #members > 1 then
            for i, row in ipairs(members) do row.position = { index = i, count = #members } end
        end
        local _, bindings = finish(tostring(root))
        -- One screen while it is up: a portrait that changes (health, grouping) is said as a row.
        snapshot.context = token("PartyLine") .. token(root) .. token("follow")
        snapshot.padBrowse, snapshot.padPoint, snapshot.padRows = "party", true, true
        snapshot.padUseButtons = PARTY_BUTTONS
        -- Read whole on a press, a move of the game's cursor and once a second (the host's refresh
        -- rule), not ten times a second: a read of four characters with their resources and
        -- effects took 25 ms, up to 217 (logs of 2026-12-21).
        snapshot.settled = true
        return snapshot, bindings
    end
    P.party = party

    -- Combine.xaml draws the base and up to four ingredients as icons. The keyboard
    -- model also has the controller's ToggleItemCommand. It takes the inventory item
    -- itself and fills the first free ingredient slot. Only CombineButton starts crafting.
    local combine = {}
    local function combineInventory(model)
        local player = read(model, "CurrentPlayer")
        local character = read(player, "SelectedCharacter")
        return list(read(character, "Inventory"), "Slots")
    end
    local function combineTooltip(slot)
        return function()
            for _, widget in ipairs(ui.widgets()) do
                if read(widget.object, "Name") == "CharacterPanel" then
                    return modelTipFinder(widget.object, slot)()
                end
            end
        end
    end
    local function keyboardCombine(root)
        local model = read(root, "DataContext")
        local ingredients = read(model, "Ingredients")
        local base = read(model, "BaseItem")
        local controls = named(root, { CombineButton = true, CloseButton = true })
        local button = controls.CombineButton
        if not base or not ingredients or not button or not controls.CloseButton then return nil, "combine opening" end
        local scope = token(root) .. token(model) .. token(base)
        if combine.scope ~= scope then combine = { scope = scope } end
        local count = #ingredients
        local names, used, firstFree = { (itemRow(base)) }, { [tostring(base)] = true }
        local signature = scope
        for i = 1, count do
            local item = ingredients[i]
            signature = signature .. token(item)
            if item then
                used[tostring(item)] = true
                names[i + 1] = itemRow(item)
            else
                firstFree = firstFree or i
                names[i + 1] = ui.translate("LootEmpty", "Empty")
            end
        end
        local ready = read(button, "IsEnabled") == true
        local caption = text(read(button, "Content")) or words(button)[1]
            or ui.translate("h040b1f64g325eg4b46gb957gc2347cf3fb0d", "Combine")
        local state = tostring(read(model, "CurrentState"))
        local failure = tostring(read(model, "FailReason"))
        local message
        if state == "Success" then
            message = text(read(read(model, "ResultItem"), "Name"))
        elseif state == "Fail" or failure ~= "nil" and failure ~= "None" then
            message = words(root)[1]
        end
        local pending = combine.pending
        if pending then
            local actual = ingredients[pending.index]
            if tostring(actual) == pending.expected and (not actual or ready or firstFree or message
                or ui.time() >= pending.deadline) then
                combine.pending, combine.picker = nil, nil
                combine.focus = "slot/" .. (pending.index + 1)
            elseif message or ui.time() >= pending.deadline then
                combine.pending = nil
                message = message or ui.translate("Unavailableba691ba0", "unavailable")
            end
        end
        if combine.picker and combine.picker ~= signature and not combine.pending then combine.picker = nil end
        local function toggle(item, index, removing)
            if combine.pending or not P.execute(model, "ToggleItemCommand", item) then return false end
            combine.pending = { index = index, expected = removing and "nil" or tostring(item),
                deadline = ui.time() + 1000 }
            return true
        end
        local function slotLabel(i)
            return ui.format("CombineSlot", "Slot %s of %s, %s", i, count + 1, names[i])
        end
        local snapshot, add, finish = builder("Combine", ui.translate("Combine", "Combine items"))
        snapshot.openFresh, snapshot.resetFocus = true, true
        snapshot.titleScope = scope
        if message then
            snapshot.passiveScope = scope
            snapshot.passiveSpeech = { key = message, text = message }
        end
        if combine.picker then
            snapshot.title = ui.translate("h283ce3cbg6733g4d4fgb15ag88eaac9d99fa", "Inventory")
            snapshot.titleScope = scope .. "/picker"
            for _, slot in ipairs(combineInventory(model)) do
                local item = read(slot, "Object")
                if item and not used[tostring(item)] then
                    local label, _, description = itemRow(item)
                    local key = "item/" .. tostring(read(item, "EntityUUID") or item)
                    add({ key = key, label = label, stop = "items", activate = true }, {
                        description = description, findTooltip = combineTooltip(slot),
                        run = function() return toggle(item, firstFree, false) end })
                end
            end
            if #snapshot.entries == 0 then
                add({ key = "empty", stop = "items", label = ui.translate("LootEmpty", "Empty") }, { passive = true })
            end
            snapshot.back = "picker/back"
            local page, bindings = finish(combine.picker .. "/picker")
            bindings[page.back] = { run = function()
                combine.picker, combine.pending = nil, nil
                return true
            end }
            return page, bindings
        end
        -- The button changes state while crafting. Keep focus and let the game's
        -- result or error speak alone when the ingredients are still the same.
        snapshot.rebuildScope = signature
        snapshot.quietRebuild = true
        local focus = firstFree and firstFree + 1 or 1
        snapshot.initialKey = combine.focus or "slot/" .. focus
        local summary = {}
        for i = 1, count + 1 do
            local item = i == 1 and base or ingredients[i - 1]
            local empty = not item
            local row = { key = "slot/" .. i, stop = "slots", label = slotLabel(i), speechPosition = false,
                activate = empty and firstFree == i - 1, secondary = i > 1 and not empty }
            if ready and row.key == snapshot.initialKey then
                row.reason = ui.format("CombineReady", "%s available", caption)
            end
            local binding = {}
            if item then
                local _, _, description = itemRow(item)
                binding.description, binding.findTooltip = description, modelTipFinder(root, item)
            end
            binding.layer = function(action)
                if action == "focus" then return true end
                if action == "secondary" and row.secondary then return toggle(item, i - 1, true) end
                if action == "activate" and row.activate and not combine.pending then
                    combine.picker, combine.focus = signature, row.key
                    return true
                end
                return false
            end
            add(row, binding)
            summary[#summary + 1] = names[i]
            if row.key ~= snapshot.initialKey then snapshot.title = snapshot.title .. ". " .. row.label end
        end
        local action = ui.format("PanelRowState", "%s, %s", caption, table.concat(summary, ", "))
        add({ key = "button/CombineButton", stop = "actions", label = action, activate = true, enabled = ready },
            { control = button })
        snapshot.back = "button/CloseButton"
        local page, bindings = finish(signature)
        bindings[page.back] = { control = controls.CloseButton, layer = function(action)
            if action == "activate" then combine = {} end
        end }
        return page, bindings
    end

    -- The multiplayer pages (Mods/MainUI/GUI/Pages, Patch 8 hotfix 10, read 2026-12-19; not walked
    -- in the game yet). Both are read from their models, so one reader serves the keyboard page
    -- and its pad twin: on the pad the game's focus sits on an element whose model is a slot, an
    -- option or a character (FocusedElement.DataContext), and the host matches it by that model.
    --   Lobby.xaml, Lobby_c.xaml (ContextName Lobby): PlayerSlots, each with SlotIndex, State (Open,
    --     Taken, Closed), IsHost, IsReady, Player (Name, IsLocalPLayer); on the keyboard page each slot
    --     has the invite icon emptyIcon (InvitePlayer), a ready button (ReadyPressed, SlotIndex) and
    --     btnKick (KickPlayer, SlotIndex; enabled for the host). Options, the session's settings
    --     (LobbyTemplates: Text, with a combo box over ComboItems or a toggle on Value, or a
    --     VMListButton); LobbyTitle; DirectConnectionID with CopyBtn; BackBtn (ReturnToMainMenu),
    --     LaunchBtn (LaunchGame), OptionsBtn. The pad page's prompts act on the focused slot.
    --   CharacterAssign.xaml, _c (ContextName CharacterAssign; the Escape menu's connectivity
    --     button): PlayerSlots (VMCharacterAssignPlayerSlot: SlotIndex, Player, IsHost,
    --     IsCurrentPlayer, AssignedCharacters, each with its Character), BtnMoveLeft and BtnMoveRight
    --     on each character (MoveCharacterLeft/RightCommand), btnInvite on an empty column, btnKick,
    --     MPApplyBtn (ConfirmChangesCommand), MPResetBtn (ResetPendingCommand), MPCancelBtn,
    --     SessionSettingBtn (ConnectivityMenuOpen). The pad moves a character with left and right.
    local function same(a, b) return a ~= nil and b ~= nil and tostring(a) == tostring(b) end
    local function isLocal(player)
        return player ~= nil and (read(player, "IsLocalPLayer") == true or read(player, "IsLocalPlayer") == true)
    end
    -- The player in a slot. The character assignment's slot says whether anyone sits there
    -- (HasPlayer, CharacterAssign.xaml's triggers) and whether it is this computer's player
    -- (IsCurrentPlayer); the lobby's slot has neither and its player says IsLocalPlayer (review
    -- of the multiplayer branch, 2026-12-20: "you" was looked for on the assignment's player).
    local function seated(slot)
        if read(slot, "HasPlayer") == false then return nil end
        return read(slot, "Player")
    end
    local function mySlot(slot) return read(slot, "IsCurrentPlayer") == true or isLocal(seated(slot)) end
    -- A player's slot, in the order the page shows them: "Player 2: Name, host, you, ready".
    local function slotLabel(slot, place, withReady)
        local state, player = tostring(read(slot, "State") or ""), seated(slot)
        local name = player and text(read(player, "Name"))
        local parts = {}
        if state:find("Closed", 1, true) then parts[1] = ui.translate("SlotClosed", "closed")
        elseif not name or state:find("Open", 1, true) then parts[1] = ui.translate("SlotOpen", "open")
        else
            parts[1] = name
            if read(slot, "IsHost") == true then parts[#parts + 1] = text("h336a8d4cga78dg439dg91d8g19932bdac7cb") or ui.translate("Host", "host") end
            if mySlot(slot) then parts[#parts + 1] = text("h0818d69bgad1eg4355ga953gfaa88b9e8cdd") or ui.translate("You", "you") end
            if withReady then
                parts[#parts + 1] = read(slot, "IsReady") == true and ui.translate("LobbyReady", "ready")
                    or ui.translate("LobbyNotReady", "not ready")
            end
        end
        return ui.format("PlayerSlot", "Player %s: %s", place, table.concat(parts, ", "))
    end
    -- The controls a slot's template holds on the keyboard page, by the slot's model.
    local function slotControls(root, model, commands)
        local by = {}
        pcall(walk, root, function(o)
            local dc = read(o, "DataContext")
            local key = dc ~= nil and dc ~= model and tostring(dc)
            if key and class(o):find("Button", 1, true) then
                local id, command = read(o, "Name"), read(o, "Command")
                local own = by[key] or {}
                by[key] = own
                for name, property in pairs(commands) do
                    if id == name or (property and same(command, read(model, property))) then own[name] = own[name] or o end
                end
                -- The lobby's ready button has no x:Name: the slot's unnamed button that is
                -- given the slot (ReadyPressed, CommandParameter SlotIndex).
                if commands.ready and not id and read(o, "CommandParameter") ~= nil then own.ready = own.ready or o end
                return true
            end
        end, 20000, 128)
        return by
    end
    -- The page's own buttons outside the slots and options, as the generic panels list them.
    local function pageButtons(root, add, follow, skip, held)
        pcall(walk, root, function(o)
            local id, kind = read(o, "Name"), class(o)
            if id and skip[id] then return true end
            if kind:find("Button", 1, true) then
                if follow then
                    if read(o, "BoundEvent") ~= nil then prompt(add, o, "button/" .. tostring(id or tostring(o)), "actions", held and held[id]) end
                else
                    local label = words(o)[1]
                    local tip = read(o, "ToolTip")
                    if not label and tip ~= nil then label = type(tip) == "string" and text(tip) or text(read(tip, "Content")) end
                    if label and read(o, "Visibility") ~= "Collapsed" then
                        add({ key = "button/" .. tostring(id or tostring(o)), label = label, stop = "actions", activate = true,
                            enabled = read(o, "IsEnabled") ~= false }, { control = o, tooltipControl = o })
                    end
                end
                return true
            end
        end, 20000, 128)
    end
    -- A session setting (LobbyTemplates): a list stepped with left and right, a switch, or a button.
    local function optionRows(root, add, follow, listName)
        local box
        pcall(walk, root, function(o)
            if read(o, "Name") == listName then box = o; return true end
        end, 20000, 128)
        if not box then return end
        local seen = {}
        pcall(walk, box, function(o)
            local dc = read(o, "DataContext")
            if o == box or dc == nil or seen[tostring(dc)] or same(dc, read(box, "DataContext")) then return end
            local label = text(read(dc, "Text"))
            if not label then return end
            seen[tostring(dc)] = true
            local combo, toggle, button
            walk(o, function(c)
                local k = class(c)
                if k:find("ComboBox", 1, true) then combo = combo or c; return true end
                if k:find("ToggleButton", 1, true) then toggle = toggle or c; return true end
                if k:find("Button", 1, true) then button = button or c; return true end
            end, 400, 24)
            local key = "option/" .. tostring(dc)
            if combo or read(dc, "ComboItems") ~= nil then
                local selected = read(dc, "SelectedItem")
                add({ key = key, label = label, value = (combo and text(read(combo, "Text"))) or (selected and text(read(selected, "Name"))),
                    role = "ComboBox", adjust = not follow, stop = "options", enabled = read(dc, "Enabled") ~= false },
                    -- Stepped through the box's own selection, with the list's size said here: the
                    -- host's options reader needs no ListItemType on the model then.
                    { model = dc, container = o, control = combo, choiceList = combo, choiceCount = #list(dc, "ComboItems"),
                        passive = follow or nil })
            elseif toggle or type(read(dc, "Value")) == "boolean" then
                add({ key = key, label = label, value = read(dc, "Value") == true, role = "TickBox", activate = not follow,
                    stop = "options", enabled = read(dc, "Enabled") ~= false }, { model = dc, container = o, control = toggle or o, passive = follow or nil })
            else
                add({ key = key, label = label, stop = "options", activate = not follow and button ~= nil },
                    { model = dc, container = o, control = button or o, passive = follow or not button or nil })
            end
            return true
        end, 8000, 64)
    end

    local lobby = { WIDGETS = { Lobby = true }, rank = 6, present = function(widget)
        local name = read(widget.object, "Name")
        return name == "Lobby" or name == "Lobby_c"
    end }
    function lobby.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local follow = twin(root)
        local title = model and text(read(model, "LobbyTitle")) or ui.translate("Lobby", "Lobby")
        local snapshot, add, finish = builder("Lobby", title)
        snapshot.stopTitles = { players = ui.translate("LobbyPlayers", "Players"),
            options = text("ha1114645g6104g4cafga220g9e7ed65b7e79") or ui.translate("LobbySettings", "Session settings"),
            actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") }
        local controls = not follow and slotControls(root, model,
            { emptyIcon = "InvitePlayer", ready = "ReadyPressed", btnKick = "KickPlayer" }) or {}
        local hostHere = model and read(model, "IsHost") == true
        for place, slot in ipairs(list(model, "PlayerSlots")) do
            local key = "slot/" .. place
            local own = controls[tostring(slot)] or {}
            local state = tostring(read(slot, "State") or "")
            -- An open slot is its invite, one stop: "Player 3: open, Invite friend", Enter on it
            -- as a click on the slot's icon (heard 2026-12-19: three open slots, each a slot and
            -- an Invite after it, read as the same pair three times over).
            if own.emptyIcon and state:find("Open", 1, true) then
                local invite = text("h5bacb1e0geecag4473g9aa1g3f3ed207377e") or ui.translate("Invite", "Invite")
                -- The game greys the icon out for a guest and offline (Lobby.xaml's style sets
                -- IsEnabled False), so the slot says unavailable there (review of the multiplayer
                -- branch, 2026-12-20: it was offered to guests as pressable).
                add({ key = key, label = slotLabel(slot, place, true) .. ", " .. invite, stop = "players", activate = true,
                    enabled = read(own.emptyIcon, "IsEnabled") ~= false },
                    { model = slot, container = own.emptyIcon, control = own.emptyIcon })
            else
                add({ key = key, label = slotLabel(slot, place, true), stop = "players" },
                    { passive = true, model = slot, control = own.ready })
            end
            if own.ready and isLocal(read(slot, "Player")) then
                add({ key = key .. "/ready", label = words(own.ready)[1] or ui.translate("LobbyReady", "ready"), stop = "players",
                    activate = true, enabled = read(own.ready, "IsEnabled") ~= false }, { control = own.ready })
            end
            local player = read(slot, "Player")
            if own.btnKick and hostHere and player and state:find("Taken", 1, true) and read(slot, "IsHost") ~= true then
                add({ key = key .. "/kick", label = ui.format("LobbyKick", "Kick %s", text(read(player, "Name")) or place),
                    stop = "players", activate = true }, { control = own.btnKick })
            end
        end
        optionRows(root, add, follow, follow and "Settings" or "LobbyOptions")
        -- The direct-connection code, with Copy after it, when the host has direct connections on.
        local code = model and text(read(model, "DirectConnectionID"))
        if code and code ~= "" then
            add({ key = "code", label = text("haf666ef6gd33fg456cg830bg4158a2107a5e") or ui.translate("DirectCode", "Direct connection code"),
                value = code, role = "Text", stop = "actions" }, { passive = true })
        end
        pageButtons(root, add, follow, { Slots = true, Settings = true, Options = true, LobbyOptions = true,
            PlayerSlotsSection = true, PlayerSlots = true })
        if #snapshot.entries == 0 then return nil, "lobby opening" end
        local _, bindings = finish(tostring(root))
        snapshot.initialKey = "slot/1"
        for _, row in ipairs(snapshot.entries) do
            if row.key == "button/BackBtn" or row.key == "button/BackCancelBtn" then snapshot.back = row.key end
        end
        if follow then snapshot.context = token("Lobby") .. token(root) .. token("follow") end
        return snapshot, bindings
    end
    P.lobby = lobby

    local assign = { WIDGETS = { CharacterAssign = true }, rank = 6, present = function(widget)
        local name = read(widget.object, "Name")
        return name == "CharacterAssign" or name == "CharacterAssign_c"
    end }
    function assign.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local follow = twin(root)
        local snapshot, add, finish = builder("CharacterAssign", ui.translate("CharacterAssign", "Assign characters"))
        snapshot.stopTitles = { actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") }
        local controls = not follow and slotControls(root, model, { btnInvite = "InvitePlayer", btnKick = "KickPlayer",
            BtnMoveLeft = false, BtnMoveRight = false }) or {}
        local hostHere = model and read(model, "IsHost") == true
        for place, slot in ipairs(list(model, "PlayerSlots")) do
            local stop = "player/" .. place
            local player = seated(slot)
            snapshot.stopTitles[stop] = slotLabel(slot, place, false)
            local own = controls[tostring(slot)] or {}
            -- An empty column is its invite, one stop, as an open lobby slot is.
            if own.btnInvite and not player then
                local invite = text("h5bacb1e0geecag4473g9aa1g3f3ed207377e") or ui.translate("Invite", "Invite")
                -- Greyed out for a guest (CharacterAssign.xaml: IsEnabled False unless IsHost).
                add({ key = "slot/" .. place, label = slotLabel(slot, place, false) .. ", " .. invite, stop = stop, activate = true,
                    enabled = read(own.btnInvite, "IsEnabled") ~= false },
                    { model = slot, container = own.btnInvite, control = own.btnInvite })
            else
                add({ key = "slot/" .. place, label = slotLabel(slot, place, false), stop = stop },
                    { passive = true, model = slot })
            end
            if own.btnKick and hostHere and player and not mySlot(slot) then
                add({ key = "slot/" .. place .. "/kick", label = ui.format("LobbyKick", "Kick %s", text(read(player, "Name")) or place),
                    stop = stop, activate = true }, { control = own.btnKick })
            end
            for i, assigned in ipairs(list(slot, "AssignedCharacters")) do
                local who = read(assigned, "Character") or assigned
                local name = ui.characterName(who) or modelLabel(who) or ui.format("CharacterNumber", "Character %s", i)
                local key = "char/" .. place .. "/" .. i
                local mine = controls[tostring(assigned)] or {}
                add({ key = key, label = name, stop = stop }, { passive = true, model = assigned })
                -- The keyboard page's arrows on the portrait: to the player before or after.
                if not follow then
                    if mine.BtnMoveLeft and read(mine.BtnMoveLeft, "IsEnabled") ~= false then
                        add({ key = key .. "/left", label = ui.format("AssignMoveLeft", "Give %s to the player before", name),
                            stop = stop, activate = true }, { control = mine.BtnMoveLeft })
                    end
                    if mine.BtnMoveRight and read(mine.BtnMoveRight, "IsEnabled") ~= false then
                        add({ key = key .. "/right", label = ui.format("AssignMoveRight", "Give %s to the player after", name),
                            stop = stop, activate = true }, { control = mine.BtnMoveRight })
                    end
                end
            end
        end
        pageButtons(root, add, follow, { Slots = true, PlayerSlots = true, AssignedCharacters = true })
        if #snapshot.entries == 0 then return nil, "character assignment opening" end
        local _, bindings = finish(tostring(root))
        snapshot.initialKey = "slot/1"
        for _, row in ipairs(snapshot.entries) do
            if row.key == "button/MPCancelBtn" or row.key == "button/MPCloseBtn" or row.key == "button/BackCancelBtn" then snapshot.back = row.key end
        end
        if follow then snapshot.context = token("CharacterAssign") .. token(root) .. token("follow") end
        return snapshot, bindings
    end
    P.assign = assign

    -- Smaller panels read generically, in the order the tree lays them out: their text, their
    -- buttons (the button's own Command), list rows (selected the way a click selects them)
    -- and sliders (moved by their own step). Authored names from each page (Game.pak 2026-11-28):
    --   SplitItem.xaml        Slider TargetCount of ItemCount, ConfirmSplitButton (ApplySplit)
    --   LearnSpells.xaml      ScrollList (multi-select LearnableScrolls: Name, SpellLevel,
    --                         LearnCost), TranscribeButton (TranscribeScrollsCommand), CloseButton
    --   (Pickpocket.xaml is the loot adapter's, with its pad twin: the same item model.)
    --   Examine.xaml          the examined character or item's sheet, CloseExamine
    --   TadpolePowersTree.xaml  the illithid powers and their buttons
    --   CharacterFullRespec.xaml  gameplayTabs and finishFullRespec (FinishRespec)
    --   Insert.xaml           the slots an item is put into (SlotsList) beside the bag (Inventory)
    -- Their controller twins (pad) are followed with the same reading: prompts are listed with
    -- their button, a cell drawn as an icon is named by its model, and rows that are not list
    -- items are named in rows (x:Name and the class it must have):
    --   LearnSpells_c.xaml    an ItemsControl ScrollList of LSNineSliceImage Container rows
    --   TadpolePowersTree_c.xaml  Powers, a Grid Container per ls:VMTadpolePower
    --   Combine_c.xaml, Insert_c.xaml  the ingredients or slots and the bag (Inventory), ListBoxes
    --   SortInventory_c.xaml  (Sort_c) the sort orders, an LSListBox whose selection the d-pad moves
    --   ExamineSurfaces_c.xaml  the cloud and surface under the cursor, and Close; no keyboard page
    --   PinnedTooltips_c.xaml  a tooltip the player pinned: R3 on the action radial (UIShowInfo, the
    --                         radial's PinTooltipBinding; Back there too, see the combat adapter),
    --                         Back on other pages (UIPinTooltip). A modal state of its own over
    --                         the page it was pinned on, so it stays when the radial's stick is
    --                         let go. ListBox PinnedTooltips, the selected (last) item the pinned
    --                         tooltip; ChildTooltips, a Grid Container per term it explains, where
    --                         the game's d-pad goes. The tooltip is read in the reader's own lines
    --                         and the d-pad walks them, as a book's paragraphs; the terms are the
    --                         reader's links, so their explanations are not rows of their own.
    --   ModBrowserHome_c, ModBrowserInstalled_c, ModBrowser_c, AccountManagement_c, and the
    --                         splash and mod.io pages, which keep the keyboard's x:Name
    local GENERIC = {
        { name = "SplitItem", title = { "SplitStack", "Split stack" }, rank = 7, pad = "SplitItem_c" },
        { name = "LearnSpells", context = "LearnSpellsContext", title = { "LearnSpells", "Learn spells from scrolls" }, rank = 5,
            pad = "LearnSpells_c", rows = { Container = "NineSlice" } },
        -- Examine_c: the creature's stat rows (named, and the items of four lists, as the game's
        -- focus lands on them, heard live 2026-12-02), or the item card read whole.
        { name = "Examine", title = { "Examine", "Examine" }, rank = 5, pad = "Examine_c",
            subject = { "CurrentPlayer", "UIData", "ExamineTarget", "Name" }, start = "content",
            -- The keyboard's page: a creature's stats column and an item's resistances are the
            -- character sheet's templates; an item's card has its values named (TooltipSource).
            sheet = { CharacterInfoPanel = true, ResistanceContainer = true }, values = { PortraitHP = true },
            rows = { PortraitHP = true, ACInfo = true, RaceTypeInfo = true, NPCRaceInfo = true, PlayerRaceInfo = true,
                InitiativeStat = true, MovementStat = true, DarkVisionStat = true, SizeStat = true, weightStat = true,
                ResistanceRow = true, ConditionsListTemplate = true, ItemHealth = true },
            lists = { AbilitiesRow = true, StatusHolder = true, FeaturesHolder = true, SavingThrowRow = true },
            card = "ItemTooltip" },
        { name = "Combine", title = { "Combine", "Combine items" }, rank = 5, pad = "Combine_c" },
        { name = "TadpolePowersTree", title = { "TadpolePowers", "Illithid powers" }, rank = 5,
            pad = "TadpolePowersTree_c", rows = { Container = "Grid" } },
        { name = "Insert", title = { "InsertItem", "Insert an item" }, rank = 5, pad = "Insert_c" },
        { name = "SortInventory", context = "SortInventoryContext", title = { "h6074b15bg8b28g4581gbc17g6f6576c30397", "Sort" },
            rank = 7, pad = "Sort_c" },
        { name = "ExamineSurfaces", context = "ExamineSurfaces_c", title = { "ExamineSurfaces", "Surfaces" }, rank = 5,
            pad = "ExamineSurfaces_c" },
        -- Above every page a tooltip can be pinned on (the radial, examine, the bag).
        { name = "PinnedTooltips_c", title = { "PinnedTooltip", "Pinned tooltip" }, rank = 8,
            pad = "PinnedTooltips_c", skip = { ChildTooltips = true }, documents = true },
        { name = "CharacterFullRespec", title = { "FullRespec", "Full respec" }, rank = 5 },
        -- The in-game mod manager (Mods/ModBrowser/GUI/Pages). Home holds the page tabs; the
        -- page shown beside it lends them, so both are reachable from either page.
        { name = "ModBrowserInstalled", title = { "ModsInstalled", "Installed mods" }, rank = 6, extra = { "ModBrowserHome" },
            pad = "ModBrowserInstalled_c" },
        { name = "ModBrowser", context = "ModBrowserDownload", title = { "ModsBrowse", "Browse mods" }, rank = 6, extra = { "ModBrowserHome" },
            pad = "ModBrowser_c" },
        { name = "ModBrowserHome", title = { "ModManager", "Mod manager" }, rank = 5, pad = "ModBrowserHome_c" },
        { name = "ModBrowserSplashScreen", context = "ModBrowserHome", title = { "ModManager", "Mod manager" }, rank = 7 },
        -- Before a save loads, over the load list (rank 8): a confirmation, Escape is Cancel.
        { name = "ModVerification", title = { "ModVerification", "Mods needed by this save" }, rank = 10,
            modal = true, back = "CancelButton" },
        { name = "ModioSignIn", title = { "ModioSignIn", "Sign in to mod.io" }, rank = 7 },
        { name = "AccountManagement", title = { "AccountManagement", "Accounts" }, rank = 7, pad = "AccountManagement_c" },
        -- The first start (Mods/MainUI/GUI/Pages, Game.pak 2026-12-04): Eula (title, "By
        -- accepting, you agree...", ToSButton and PrivacyButton open the browser, AcceptBtn
        -- goes on to SensitiveSettings, read as an options page), then GammaCalibration (one
        -- Slider bound to Gamma 0.5-1.5, AcceptButton; ResetButtonFirstTimeSetup) or, with an
        -- HDR display, HDRCalibration (two phases of sliders, AcceptButton each). The title
        -- is the page header's own handle; the page starts on the button that goes on.
        { name = "Eula", title = { "hf21c0f1egd4a5g440fgb099gb721c5997f5a", "EULA" }, rank = 7, initial = "button/AcceptBtn" },
        { name = "GammaCalibration", title = { "h9cf496a5gae80g41f4g9e8ag47703135a6a0", "Gamma correction" }, rank = 7,
            slider = "h9cf496a5gae80g41f4g9e8ag47703135a6a0", initial = "button/AcceptButton", pad = "GammaCalibration_c" },
        { name = "HDRCalibration", title = { "h9cf496a5gae80g41f4g9e8ag47703135a6a0", "Gamma correction" }, rank = 7,
            sliderFromText = true, initial = "button/AcceptButton", pad = "HDRCalibration_c" },
        -- Multiplayer (2026-12-19, not walked in the game yet). LobbyBrowser.xaml: the community
        -- buttons OnlineButton and LANButton (OnSetCommunity), the server list MainList (a ListView
        -- of Lobbies, SelectedLobby), the filters (Options), the direct-connection box DirectConnectId
        -- with CopyPasteId (OnPasteCode), CrossplayButton, RefreshButton, ConnectBtn
        -- (OnConnectLobby), CreateBtn (OnCreateLobby), CloseButton. Its pad twin LobbyBrowser_c.
        { name = "LobbyBrowser", title = { "MultiplayerGames", "Multiplayer games" }, rank = 6, pad = "LobbyBrowser_c",
            fields = { DirectConnectId = { "DirectConnectAddress", "Direct connection address or code" } },
            -- The box's Paste is an icon with no caption or tooltip: named by the game's "Paste
            -- Code", the caption of the pad page's EnterInviteCodeBtn (LobbyBrowser_c.xaml).
            labels = { RefreshButton = { "Refresh", "Refresh" },
                CopyPasteId = { "h1d83b83bgc793g4f82gbb5ege61c6fb28475", "Paste code" } } },
        -- ConnectivityMenu.xaml (the character assignment's session settings): who may join
        -- (SetLobbyVisibility: Public, Friends, Private, Offline), LAN and direct connections, the
        -- direct-connection code with Copy, ConfirmSettings and CloseConnectivityMenu.
        { name = "ConnectivityMenu", title = { "SessionSettings", "Session settings" }, rank = 7, pad = "ConnectivityMenu_c" },
        -- The crossplay friends (CrossplayUI, ContextName Crossplay): friends, invites, friend
        -- requests, blocked players, each row with its own accept, decline, invite or join buttons.
        { name = "Friendslist", context = "Crossplay", title = { "CrossplayFriends", "Crossplay friends" }, rank = 7,
            pad = "FriendsList_c" },
        -- A friend's profile card, pad only (CrossplayProfile_c): invite, join, mute, report.
        { name = "CrossplayProfile_c", context = "Crossplay", title = { "CrossplayProfile", "Player profile" }, rank = 8,
            pad = "CrossplayProfile_c" },
        -- SignUp.xaml (the Larian account for crossplay): one widget, one step visible at a time
        -- (ScreenContainer): create an account or log in (CreateAccountBtn, LoginBtn, radio
        -- buttons), then e-mail and password (EmailEdit, PasswordEdit), the account's name and the
        -- password again (UsernameEdit, ConfirmPasswordEdit), the terms and the newsletter
        -- (TermsCheck, SubscribeCheck, their captions beside them), the code sent by mail
        -- (CodeEdit), BackBtn (CancelBack) and the step's own button (NextBtn, CreateAccountBtn,
        -- LoginBtn). Its pad twin SignUp_c (Clairmont override).
        { name = "SignUp", title = { "LarianAccount", "Larian account" }, rank = 8, pad = "SignUp_c", back = "BackBtn",
            -- Its boxes are fields, each named by the line before it. What is typed into them (the
            -- e-mail, the account's name, the code) is spoken but kept out of the speech log.
            fields = {}, unlogged = true,
            labels = { TermsCheck = { "h433ee9f9g56fcg4107g8612gf3711bcad6cb", "Terms of service" },
                SubscribeCheck = { "hcb35a7e4g4ebbg4245gb800g8cddab337d22", "Newsletter" } } },
        -- Report.xaml (ContextName ReportContext): the reported player (Report.Data), the reasons
        -- (ReasonsList, a RadioButton per Report.Reasons with its ReasonText), the summary box
        -- (Summary), BlockUser, SubmitButton (SendReportCommand) and CloseButton; afterwards the
        -- result. Its pad twin Report_c.
        { name = "Report", context = "ReportContext", title = { "ReportPlayer", "Report a player" }, rank = 8, pad = "Report_c",
            fields = { Summary = { "ReportSummary", "What happened" } } },
    }
    local function genericPanel(spec)
        local panel = { WIDGETS = { [spec.context or spec.name] = true }, rank = spec.rank, present = function(widget)
            local name = read(widget.object, "Name")
            -- A page with no x:Name of its own (HDRCalibration.xaml) is known by its ContextName.
            if name == nil then return widget.name == (spec.context or spec.name) end
            return name == spec.name or (spec.pad ~= nil and name == spec.pad)
        end }
        -- A pad page with no ContextName (SplitItem_c) is named by its x:Name.
        if spec.pad then panel.WIDGETS[spec.pad] = true end
        -- Sibling widgets whose controls this page lends (by x:Name, or its pad twin's), read
        -- before the page.
        local function siblings()
            local out = {}
            if not spec.extra or not ui.api then return out end
            local want = {}
            for _, name in ipairs(spec.extra) do want[name], want[name .. "_c"] = true, true end
            local top = ui.api().GetRoot()
            if top then
                walk(top, function(o)
                    if class(o):match("UIWidget$") then
                        if want[read(o, "Name")] then out[#out + 1] = o end
                        return true
                    end
                end, 512, 16)
            end
            return out
        end
        function panel.inspect(widget)
            local root = widget.object
            if spec.name == "Combine" and read(root, "Name") == "Combine" then return keyboardCombine(root) end
            -- A page about one thing (Examine: the creature or item) is titled by it, on both devices.
            local subject = read(root, "DataContext")
            -- Its last field is the name: a companion's is a reference only the entity names
            -- (2026-12-04: Gale's Examine said "Examine"), so ui.characterName reads it.
            local fields = spec.subject or {}
            for i = 1, #fields - 1 do subject = subject and read(subject, fields[i]) end
            if #fields > 0 then
                local last = fields[#fields]
                subject = subject and ((last == "Name" and ui.characterName and ui.characterName(subject)) or text(read(subject, last)))
            else subject = nil end
            local snapshot, add, finish = builder(spec.name, subject or ui.translate(spec.title[1], spec.title[2]))
            snapshot.stopTitles = { content = ui.translate("Description", "Description"),
                rows = ui.translate("Choices", "Choices"), actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") }
            local follow = twin(root)
            local lastText, closeKey, n, chosenKey, sliderKey = nil, nil, 0, nil, nil
            -- A button that only closes the page, where spec.back names an answer (Cancel).
            local closeOnly = false
            -- A row that is a tooltip (spec.documents) is a deep card. Its text is under the
            -- card's tooltipContent presenter (DefaultTheme_c.Styles.xaml), deeper than the
            -- reader looks from the row, so the card is read from there, line by line as the
            -- reader opens it (ui.documentLines), and the reader opens it whole with its links,
            -- as the examine card is opened.
            local cards = {}
            local function card(o)
                local key = tostring(o)
                if cards[key] == nil then
                    local found
                    pcall(walk, o, function(c)
                        if found then return true end
                        if read(c, "Name") == "tooltipContent" then found = c; return true end
                    end, 6000, 96)
                    cards[key] = found or o
                end
                return cards[key]
            end
            local firstLine
            local function rowBinding(o)
                if spec.documents then return { passive = true, control = o, documentControl = card(o), document = true } end
                -- The tooltip may hang below the row: Examine_c's feature items are a
                -- ContentPresenter whose ContentControl carries the ManagedTooltip (2026-12-04,
                -- Darkvision on the pad said "No tooltip").
                return { passive = true, control = o, findTooltip = tipFinder(o) }
            end
            local function visit(o)
                if n >= 400 then return true end
                local id, kind = read(o, "Name"), class(o)
                if spec.skip and id and spec.skip[id] then return true end
                if spec.sheet and not follow then
                    local lines
                    if id and spec.sheet[id] then lines = _G.InventoryGraph.sheetLines(ui, o)
                    elseif _G.TooltipSource.valueRow(ui, o) then
                        lines = {}
                        -- The tooltip may hang on a piece of the line: armour class, on its number.
                        for _, line in ipairs(ui.documentLines(o)) do
                            lines[#lines + 1] = { object = o, label = line, findTooltip = tipFinder(o) }
                        end
                        -- Each action a weapon unlocks has a card: Space opens the line with its links.
                        if id == "ActionsPanel" and lines[1] then lines[1].findTooltip, lines[1].document = nil, true end
                    end
                    for _, line in ipairs(lines or {}) do
                        if not line.tab then
                            n = n + 1
                            lastText = line.label
                            add({ key = "text/" .. n, label = line.label, stop = "content", role = "Text" },
                                { passive = true, control = line.object, findTooltip = line.findTooltip,
                                  document = line.document })
                        end
                    end
                    if lines then return true end
                end
                -- A twin's card the focus stays on (Examine_c's ItemTooltip): read whole, one row.
                if follow and spec.card and id == spec.card then
                    local parts = ui.documentLines(o)
                    if #parts > 0 then
                        n = n + 1
                        add({ key = "card", label = table.concat(parts, ". "), stop = "rows", speechPosition = false },
                            { passive = true, control = o, documentControl = o, document = true })
                    end
                    return true
                end
                -- A twin's named list whose items are focusable rows (Examine_c's AbilitiesRow): each
                -- item, the first element below the list with a model of its own, is one row.
                if follow and spec.lists and id and spec.lists[id] then
                    local own = tostring(read(o, "DataContext"))
                    pcall(walk, o, function(c)
                        local dc = c ~= o and class(c) == "ContentPresenter" and read(c, "DataContext")
                        if dc ~= nil and dc ~= false and tostring(dc) ~= own then
                            local parts = words(c, true)
                            if #parts > 0 then
                                n = n + 1
                                add({ key = "row/" .. n, label = table.concat(parts, ", "), stop = "rows" }, rowBinding(c))
                            end
                            return true
                        end
                    end, 4000, 32)
                    return true
                end
                -- A twin's focusable row that is no list item: one row, where the game's focus lands.
                -- true takes the named element whatever its class.
                local rowClass = follow and spec.rows and id and spec.rows[id]
                if rowClass and (rowClass == true or kind:find(rowClass, 1, true)) then
                    local parts = spec.values and spec.values[id] and ui.documentLines(o) or words(o, true)
                    local label = #parts > 0 and table.concat(parts, ", ") or modelLabel(read(o, "DataContext"))
                    if label then
                        n = n + 1
                        add({ key = "row/" .. n, label = label, stop = "rows", enabled = read(o, "IsEnabled") ~= false },
                            rowBinding(o))
                    end
                    return true
                end
                -- A pinned card: one row per line, under its own cursor (a pinned card not
                -- chosen is the one before it, dimmed by the game).
                if follow and spec.documents and kind:find("ListBoxItem", 1, true) then
                    if read(o, "IsSelected") == false then return true end
                    for _, line in ipairs(ui.documentLines(card(o))) do
                        n = n + 1
                        local row = add({ key = "line/" .. n, label = line, stop = "card" }, rowBinding(o))
                        firstLine = firstLine or row.key
                    end
                    return true
                end
                -- A ListView's rows (the server list) are ListViewItems, ListBoxItems by another name.
                if kind:find("ListBoxItem", 1, true) or kind:find("ListViewItem", 1, true) then
                    local parts = words(o, true)
                    -- A row that carries its own button (the installed mods' enable switch) is
                    -- that button, named by the row; otherwise the row is selected as a click
                    -- selects it.
                    -- Only the keyboard page uses it: on a twin it raised at its depth inside a
                    -- deep row (a pinned tooltip's card) and took the whole screen with it.
                    local inner = {}
                    if not follow then
                        walk(o, function(c)
                            if c ~= o and class(c):find("Button", 1, true) then inner[#inner + 1] = c; return true end
                        end, 800, 32)
                    end
                    -- The installed mods' switch is a plain LSButton (modEnableCheckBox) drawing
                    -- an icon from the row's model, so its state is the model's EnabledCurrent
                    -- (ModEnableButtonTemplate, Lib_Keyboard.xaml; read live 2026-11-29).
                    local model = read(o, "DataContext")
                    local enabled = nil
                    if model ~= nil then
                        enabled = read(model, "EnabledCurrent")
                        if enabled == nil then
                            local ok, v = pcall(function() return model.EnabledCurrent end)
                            if ok then enabled = v end
                        end
                    end
                    if follow then
                        -- The game's focus says where the cursor is; a cell drawn as an icon is
                        -- named by its model, and an empty slot is said as empty.
                        local label = #parts > 0 and table.concat(parts, ", ") or modelLabel(model)
                            or (model ~= nil and class(model):find("Slot", 1, true) and ui.translate("LootEmpty", "Empty")) or nil
                        if label then
                            n = n + 1
                            local row = { key = "row/" .. n, label = label, stop = "rows", enabled = read(o, "IsEnabled") ~= false }
                            if type(enabled) == "boolean" then row.value = enabled; row.role = "TickBox" end
                            if read(o, "IsSelected") == true then chosenKey = chosenKey or row.key end
                            add(row, rowBinding(o))
                        end
                    elseif #parts > 0 and #inner > 0 then
                        for i, b in ipairs(inner) do
                            n = n + 1
                            local own = words(b)[1]
                            local row = { key = "row/" .. n, label = i == 1 and table.concat(parts, ", ") or (own or tostring(i)),
                                stop = "rows", activate = true, enabled = read(b, "IsEnabled") ~= false }
                            if i == 1 and own then row.label = row.label .. ", " .. own end
                            if class(b):find("Toggle", 1, true) then row.value = read(b, "IsChecked") == true; row.role = "TickBox" end
                            if i == 1 and type(enabled) == "boolean" then row.value = enabled; row.role = "TickBox" end
                            add(row, { control = b, tooltipControl = o })
                        end
                    elseif #parts > 0 then
                        n = n + 1
                        local selected = read(o, "IsSelected") == true
                        add({ key = "row/" .. n, label = table.concat(parts, ", "), stop = "rows", activate = true,
                            selected = selected or nil, role = "TickBox", enabled = read(o, "IsEnabled") ~= false },
                            { control = o, tooltipControl = o, run = function()
                                if not ui.api then return false end
                                return ui.api().SetControlValue(o, "IsSelected", not (read(o, "IsSelected") == true))
                            end })
                    end
                    return true
                end
                if follow and kind:find("Button", 1, true) and read(o, "BoundEvent") ~= nil then
                    n = n + 1
                    prompt(add, o, "button/" .. (id ~= "" and id or n))
                    return true
                end
                -- A text box (the direct-connection address): typed into on the keyboard, as the
                -- save name is (nativeEdit); followed on the pad, where the game opens its own.
                -- A password box is the same field, and what is in it is never said.
                local secret = kind:find("PasswordBox", 1, true) ~= nil
                -- Each field is a stop of its own: a field keeps every key but Tab, so in one stop with
                -- others the fields after the first could not be reached (heard 2026-12-19: the
                -- account's e-mail and passwords after its name). A field named by the line before it
                -- takes that line's place.
                -- Only on a page whose spec lists its fields (review of the multiplayer branch,
                -- 2026-12-20): the mod browser's search box (ModBrowser.xaml SearchText) and any
                -- other generic page stay as they were read before, never walked with a field.
                if spec.fields and (kind:find("TextBox", 1, true) or secret) then
                    local field = spec.fields and id and spec.fields[id]
                    local label = (field and ui.translate(field[1], field[2])) or lastText or ui.translate("TextField", "Text field")
                    local value = not secret and read(o, "Text") or nil
                    if spec.unlogged and ui.keepOutOfLog then ui.keepOutOfLog(value) end
                    if not field and lastText and label == lastText then
                        local last = snapshot.entries[#snapshot.entries]
                        if last and last.role == "Text" and last.label == lastText then
                            table.remove(snapshot.entries)
                        end
                    end
                    n = n + 1
                    local stop = "field/" .. (id ~= "" and id or n)
                    snapshot.stopTitles[stop] = label
                    add({ key = stop, label = label, value = type(value) == "string" and value or nil,
                        role = "Edit", nativeEdit = not follow, stop = stop, speechPosition = false,
                        enabled = read(o, "IsEnabled") ~= false }, { control = o, passive = follow or nil,
                            -- Space on a password field: its card (the rules a password must keep) is
                            -- titled by the field's name, never by what the box holds, which the host
                            -- does not read (review of the multiplayer branch, 2026-12-20).
                            tooltipLabel = secret and function(object) if tostring(object) == tostring(o) then return label end end or nil })
                    lastText = nil
                    -- A button inside the box's own template (the direct-connection box's Paste,
                    -- CopyPasteId, OnPasteCode) follows the field as an entry of its own, in a stop
                    -- of its own: the field keeps every key but Tab. Review of the multiplayer branch,
                    -- 2026-12-20: the field returned here unwalked and Paste could not be reached.
                    if not follow and not secret then
                        local inner = {}
                        pcall(walk, o, function(c)
                            -- A long box's scroll bar (the report's summary) is no button of the field's.
                            if class(c):find("ScrollBar", 1, true) then return true end
                            if c ~= o and class(c):find("Button", 1, true) then inner[#inner + 1] = c; return true end
                        end, 400, 24)
                        for _, b in ipairs(inner) do
                            local from = #snapshot.entries
                            visit(b)
                            for i = from + 1, #snapshot.entries do snapshot.entries[i].stop = stop .. "/buttons" end
                        end
                    end
                    return true
                end
                if kind:find("Button", 1, true) or kind:find("CheckBox", 1, true) then
                    local label = words(o)[1]
                    local tip = read(o, "ToolTip")
                    if not label and type(tip) == "string" then label = text(tip) end
                    -- An icon button's LSTooltip holds its caption (the invite slots, Refresh).
                    if not label and tip ~= nil and type(tip) ~= "string" then label = text(read(tip, "Content")) end
                    local own = spec.labels and id and spec.labels[id]
                    -- A game handle (the terms caption) is read as the game's text, a layer key translated.
                    if not label and own then
                        label = (own[1]:match("^h%x+g") and text(own[1])) or ui.translate(own[1], own[2])
                    end
                    if not label and (id == "CloseButton" or id == "CloseBtn" or id == "CloseTextBtn" or id == "CloseExamine") then
                        label = text("h6fefa28bg2149g4cacga071gd95b236b2d0b")
                    end
                    if label then
                        n = n + 1
                        local key = "button/" .. (id ~= "" and id or n)
                        local row = { key = key, label = label, stop = "actions", activate = true,
                            enabled = read(o, "IsEnabled") ~= false }
                        -- A radio button (create an account or log in, a report's reason) says
                        -- whether it is the one chosen, as a switch does.
                        if kind:find("Toggle", 1, true) or kind:find("CheckBox", 1, true) or kind:find("RadioButton", 1, true) then
                            row.value = read(o, "IsChecked") == true; row.role = "TickBox"
                        end
                        row = add(row, { control = o, tooltipControl = o, passive = follow or nil })
                        if id and (id:find("Close", 1, true) or id == spec.back) then
                            closeKey, closeOnly = row.key, id ~= spec.back
                        end
                    end
                    return true
                end
                if kind:match("Slider$") then
                    n = n + 1
                    -- A calibration slider is named by its page (gamma) or by the line above it.
                    local sliderLabel = spec.slider and ui.translate(spec.slider, spec.title[2])
                        or (spec.sliderFromText and lastText) or ui.translate("Amount", "Amount")
                    -- On the pad "5 of 20", where the slider counts whole steps up to a maximum
                    -- (SplitItem_c's TargetCount of ItemCount); the keyboard page shows its own "/20"
                    -- beside the slider. Gamma's 0.5 to 1.5 is no count: its value alone.
                    local step = tonumber(read(o, "SmallChange"))
                    local value, maximum = sliderNumber(read(o, "Value"), step), number(read(o, "Maximum"))
                    if follow and value and maximum and (not step or step >= 1) then value = ui.format("PositionOf", "%s of %s", value, maximum) end
                    local row = add({ key = "slider/" .. (id ~= "" and id or n), label = sliderLabel,
                        value = value, stop = "rows", adjust = not follow, role = "Slider" },
                        follow and { passive = true, control = o } or { control = o, slider = true })
                    sliderKey = sliderKey or row.key
                    return true
                end
                if kind == "TextBlock" then
                    local line = ui.renderedText(o)
                    if line and line ~= "" and line ~= lastText and not line:match("^[%s%p]+$") and line ~= "[ForceUpdate]" then
                        n = n + 1
                        lastText = line
                        add({ key = "text/" .. n, label = line, stop = "content", role = "Text" }, { passive = true, control = o })
                    end
                    return true
                end
            end
            for _, other in ipairs(siblings()) do walk(other, visit, 4000, 64) end
            walk(root, visit, 20000, 96)
            if #snapshot.entries == 0 then return nil, spec.name .. " opening" end
            -- A line of text heads the controls after it ("Search filters", then the filter
            -- switches): it joins their stop, and each heading starts a region there, so
            -- Ctrl+Up/Down jumps from one group to the next. Lines after the last control
            -- stay in the description.
            -- The screen's Close is no group of controls: the lines before it stay content
            -- (2026-12-04: the keyboard's Examine, its whole sheet ahead of Close, became Close's
            -- headings and the cursor could stand on Close alone).
            local entries, nextStop = snapshot.entries, nil
            for i = #entries, 1, -1 do
                local row = entries[i]
                if row.stop == "content" then
                    if nextStop then row.stop = nextStop end
                elseif row.key == closeKey then nextStop = nil
                else nextStop = row.stop end
            end
            -- Unlisted only now: the lines before it are kept in the description by the row.
            if closeOnly and not follow then unlist(snapshot, closeKey); entries = snapshot.entries end
            local region = {}
            for _, row in ipairs(entries) do
                if row.role == "Text" and row.stop ~= "content" then region[row.stop] = row.key end
                row.region = region[row.stop]
            end
            if follow then
                -- The game's cursor never lands on a line of text. A line heading controls is said
                -- as the cursor moves into them, and the lines before the first control join the
                -- screen's title (SplitItem_c: the item over its slider).
                snapshot.regionTitles = snapshot.regionTitles or {}
                local kept, lead, control = {}, {}, false
                for _, row in ipairs(entries) do
                    if row.role == "Text" and row.stop ~= "content" then
                        snapshot.regionTitles[row.key] = row.label
                        -- A caption repeating the title (Combine_c's "Combine") is not said twice.
                        local said = snapshot.title:lower():find(row.label:lower(), 1, true)
                        if not control and not said then lead[#lead + 1] = row.label end
                    else
                        if row.role ~= "Text" then control = true end
                        kept[#kept + 1] = row
                    end
                end
                if #kept > 0 then
                    snapshot.entries, entries = kept, kept
                    if #lead > 0 then snapshot.title = snapshot.title .. ". " .. table.concat(lead, ". ") end
                end
            end
            snapshot.back = closeKey
            snapshot.modal = spec.modal
            for _, row in ipairs(snapshot.entries) do
                if row.stop == "rows" and row.role ~= "Text" then snapshot.initialKey = row.key break end
            end
            for _, row in ipairs(snapshot.entries) do
                if spec.initial and row.key == spec.initial then snapshot.initialKey = row.key break end
            end
            -- A page never opens on its Close when it holds anything else (2026-12-04: the
            -- keyboard's Examine opened on Close, its sheet in another stop).
            -- A page about one thing opens on what it says (spec.start: Examine's sheet, not the
            -- paperdoll's rotate buttons ahead of it).
            if not snapshot.initialKey and spec.start then
                for _, row in ipairs(snapshot.entries) do
                    if row.stop == spec.start then snapshot.initialKey = row.key break end
                end
            end
            if not snapshot.initialKey then
                for _, row in ipairs(snapshot.entries) do
                    if row.key ~= closeKey then snapshot.initialKey = row.key break end
                end
            end
            if not follow then return finish(tostring(root)) end
            -- The sort list moves its selection, not the focus: with no focus, the selection.
            if chosenKey and read(root, "FocusedElement") == nil then snapshot.focusKey = chosenKey end
            -- A page whose one control is a slider the stick moves (SplitItem_c) holds no focus: the slider.
            if not snapshot.focusKey and sliderKey and read(root, "FocusedElement") == nil then
                snapshot.focusKey, snapshot.focusSource = sliderKey, "Slider"
            end
            -- A pinned card has no cursor in it: the d-pad walks the graph's, from its first line.
            if firstLine then snapshot.focusKey, snapshot.padBrowse = firstLine, "card" end
            local _, bindings = finish(tostring(root))
            -- One screen while it is up: rows that change are said as rows, not as a new screen.
            snapshot.context = token(spec.name) .. token(root) .. token("follow")
            return snapshot, bindings
        end
        return panel
    end
    for _, spec in ipairs(GENERIC) do P[spec.name] = genericPanel(spec) end

    P.ALL = { trade, donate, camp, map, reward, party, lobby, assign }
    for _, spec in ipairs(GENERIC) do P.ALL[#P.ALL + 1] = P[spec.name] end
    -- Several pages can share a ContextName (ModBrowserHome); with the widget at hand the one
    -- whose page it is wins.
    function P.find(name, widget)
        local first
        for _, panel in ipairs(P.ALL) do
            if panel.WIDGETS[name] then
                if not widget or not panel.present or panel.present(widget) then return panel end
                first = first or panel
            end
        end
        return first
    end
    return P
end
return M
