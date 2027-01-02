-- Passive announcements, read from what the game shows on screen, so the game's own settings
-- decide (subtitles off means no subtitle is spoken, as none is seen):
--   Notifications (Notification.xaml, x:Name NotificationWidget; Notification_c.xaml on the pad)
--     Notifications   the banner (quest updates, items, experience, warnings); its DataContext
--                     is CurrentPlayer.UIData.Notification, and the view model keeps the last one
--                     after the banner is gone, so the visible rendered text is what is read.
--     SideTutorials   the hint cards beside the minimap (NotificationLib SideTutorialsStyle).
--   Overheads (OverheadInfo.xaml and OverheadInfo_c.xaml, ls:DCOverheads)
--     InnerDialogSubtitle   the ambient subtitle above the hotbar: "Speaker: " (CurrentSpeaker)
--                           and CurrentSubtitle, faded in and out by Opacity.
--     CurrentPlayer.Overheads   one ContentPresenter per character, collapsed while off screen:
--                           Dialogues (barks), Messages (status), Damages (TextBlock TextContent,
--                           ls:OverheadMessage Text, faded by TextOpacity), the targeting text
--                           (EntityOverheads.Target.Text) and PassiveRolls (OverheadPassives.xaml:
--                           ResultText and "(SourceName)", the outcome only as an icon). The
--                           death saving throw overhead is icons only.
-- One exception to reading what is seen: talk follows the game's Subtitles option
-- (CurrentPlayer.UIOptions.ShowSubtitles). The game applies that option to the dialogue window
-- alone (DialogueTemplates.xaml) and keeps drawing chatter overhead with it off. Talk is the
-- ambient subtitle and the overhead lines whose ls:OverheadMessage Type is Dialogue (the party)
-- or DialogueNPC (everyone else; the enum's other values are Status, Experience,
-- ExperienceOverflow and Default); status messages, damage, rolls and banners are read either
-- way. The game does not mark which lines are voiced; those left unsaid are logged with their type.
-- Nothing here takes input. A text is spoken when it appears and forgotten when it goes, so
-- the same text shown again later is spoken again. A line the dialogue window shows is left to
-- the dialogue reader. Widgets are found by ContextName, as the graph host finds them, so the
-- controller twins are read as well; their regions carry the same names.
--   PlayerPortraits (PlayerPortraits.xaml; CharacterPortrait in DataTemplates_k.xaml), in a
--     multiplayer game: the ear on another player's character while it talks to someone
--     (ListenInGrid, shown when its CharacterMode is InDialogue, its OwnerUserID is not
--     CurrentPlayer.UserId and the game has players on other computers), with ListenToDialog,
--     the command that listens in, given the character. Said once as it appears, with the key
--     that listens in (M.listenIn, the world's listenIn binding).
local M = {}
M.INTERVAL = 250
M.WIDGET = "Notifications"
M.REGIONS = { Notifications = true, SideTutorials = true }
M.OVERHEADS = "Overheads"
M.SUBTITLE = "InnerDialogSubtitle"
M.WATCHED = { Notifications = true, Overheads = true, Dialogue = true, PlayerPortraits = true }
M.LISTEN = "ListenToDialog"
-- Banners of what the combat module already says from the game's own turn state, with more in
-- it (a11y-combat: whose turn, actions and movement; the fight beginning). Read here as well,
-- each turn was heard twice, "Your turn. Lae'zel" beside "Your turn, Lae'zel, action..."
-- (2026-12-04). Known by the banner's type (NotificationLib.xaml, Notification.TemplateSwitcher),
-- the same in every language.
M.SAID_ELSEWHERE = { CombatTurn = true, CombatStarted = true }
M.TALK = { Dialogue = true, DialogueNPC = true }
-- Overhead lines said from the game's log instead (a11y-combat collapseXp): the experience number
-- is drawn over a character only while it is on screen, the log line always comes (2026-12-13).
M.OVERHEAD_ELSEWHERE = { Experience = true }
-- The words on whoever they are drawn over: effects coming and going, misses, critical hits. Said
-- with the name, since a sighted player sees over whom they stand.
M.OVERHEAD_NAMED = { Status = true, Default = true }

function M.new(host)
    local N = { shown = {}, lastScan = -math.huge, unsaid = {}, held = {} }
    local function clean(value)
        if not value then return nil end
        value = value:gsub("<[Bb][Rr]%s*/?>", ". "):gsub("<[^<>]->", "")
            :gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        return value ~= "" and not value:find("%[%d+%]") and value or nil
    end
    local function path(ui, object, dotted)
        for part in dotted:gmatch("[^.]+") do
            if not object then return nil end
            object = ui.read(object, part)
        end
        return object
    end
    -- The Type of the view model behind an object, without its enum prefix.
    local function typeOf(ui, object)
        local data = ui.read(object, "DataContext")
        local kind = data and ui.read(data, "Type")
        return kind ~= nil and (tostring(kind):match("([%w_]+)$") or "") or nil
    end
    -- An effect that ends is drawn as its name with a line through it (OverheadPassives.xaml,
    -- TextTemplate: TextAnimation StrikeThrough). The value itself reads "Strikethrough" (live
    -- 2026-12-28); the XAML does not mind the case.
    local function crossedOut(ui, object)
        local data = ui.read(object, "DataContext")
        return data ~= nil and (tostring(ui.read(data, "TextAnimation")):match("([%w_]+)$") or ""):lower() == "strikethrough"
    end
    local function saidElsewhere(ui, object)
        return M.SAID_ELSEWHERE[typeOf(ui, object) or ""] == true
    end
    local function textsIn(ui, object, out, banners)
        ui.walk(object, function(child)
            if banners and saidElsewhere(ui, child) then return true end
            if ui.class(child):match("TextBlock$") then
                local value = clean(ui.renderedText(child))
                if value then out[#out + 1] = value end
                return true
            end
        end, 4000, 48)
    end
    -- Everything visible over the characters on screen: barks, status messages, damage
    -- numbers, the targeting text and passive rolls. A finished passive roll's own text says its
    -- outcome: the game keeps its result texts side by side, "Saved!", "Save Failed!", "[1]
    -- Successful", "[1] Failed" and "Initiative: [1]", which has none. Until 2026-12-10 a word of
    -- ours followed from the view model, and "Saving throw succeeded!. (Spread Infestation).
    -- Success" said the outcome twice.
    -- Parts joined as sentences, a part's own "!" kept without a full stop after it.
    local sentences = host.sentences or function(parts) return table.concat(parts, ". ") end
    local translate = host.translate or function(_, fallback) return fallback end
    local format = host.format or function(_, fallback, ...) return string.format(fallback, ...) end
    local function named(owner, word, ended)
        if ended then
            return owner and format("OverheadEnded", "%s: %s ended", owner, word) or format("OverheadEndedUnnamed", "%s ended", word)
        end
        return owner and format("OverheadNamed", "%s: %s", owner, word) or word
    end
    -- Whose overhead a roll is on: the roll shows over the character who rolls, and a sighted
    -- player sees whom; heard without it, five "Initiative: 6. Success" at a fight's start and
    -- "Armor of Agathys. Saving throw succeeded!" with no name (2026-12-09). Each character's
    -- overheads are one ls:LocalPlayerEntityOverheads (OverheadInfo.xaml, the presenter that
    -- holds EntityOverheads), whose only fields are EntityOverheads and IsOnScreen (the game's
    -- reflection strings). The character is the ls.EntityOverheads' TargetObject, the one the
    -- page itself asks whether it is in a fight (TargetObject.Combat); its name is read as the
    -- turn order reads a combatant's, by Name or else its EntityUUID. Until 2026-12-10 the
    -- presenter itself was asked, and seven sessions said every roll without a name.
    local OWNER_FIELDS = { "Name", "DisplayName", "EntityUUID", "Entity", "EntityHandle" }
    local function ownerOf(ui, data)
        local overheads = ui.read(data, "EntityOverheads")
        local character = overheads and ui.read(overheads, "TargetObject")
        if character == nil then return nil end
        for _, field in ipairs(OWNER_FIELDS) do
            local value = ui.read(character, field)
            local name
            if type(value) == "string" and not value:find("^%x+%-%x+%-") then name = ui.text(value)
            elseif value ~= nil and type(value) ~= "boolean" and type(value) ~= "number" then name = host.nameOf and host.nameOf(value) end
            if name and name ~= "" then
                if not N.ownerField then N.ownerField = field; host.log("[notices] a roll's character is read from " .. tostring(ui.class(character)) .. "." .. field) end
                return name
            end
        end
        if not N.ownerUnread then
            N.ownerUnread = true
            host.log("[notices] a roll's character is unread; tried " .. table.concat(OWNER_FIELDS, ", ") .. " on " .. tostring(ui.class(character)))
        end
    end
    -- heads collects the words said with a name, by the line said for them.
    local function overheads(ui, widget, out, subtitles, unsaid, heads)
        local owner
        ui.walk(widget, function(object)
            local kind = ui.class(object)
            if kind:match("ContentPresenter$") then
                local data = ui.read(object, "DataContext")
                if data and ui.read(data, "EntityOverheads") ~= nil then owner = ownerOf(ui, data) end
            end
            local said = kind:match("ContentPresenter$") and typeOf(ui, object)
            local talk = ui.read(object, "Name") == M.SUBTITLE and "subtitle" or M.TALK[said or ""] and said
            if talk and not subtitles then
                local words = {}
                textsIn(ui, object, words)
                for _, value in ipairs(words) do unsaid[value] = talk end
                return true
            end
            if talk == "subtitle" then textsIn(ui, object, out); return true end
            if said and M.OVERHEAD_ELSEWHERE[said] then return true end
            if said and M.OVERHEAD_NAMED[said] then
                local words, ended = {}, crossedOut(ui, object)
                textsIn(ui, object, words)
                for _, word in ipairs(words) do
                    local line = named(owner, word, ended)
                    out[#out + 1] = line
                    heads[line] = { owner = owner, word = word, ended = ended }
                end
                return true
            end
            if kind:match("ContentPresenter$") then
                local roll = ui.read(object, "DataContext")
                local finished = roll and ui.read(roll, "Finished")
                if finished ~= nil and ui.read(roll, "Successful") ~= nil then
                    if finished ~= true then return true end
                    local words = { owner }
                    textsIn(ui, object, words)
                    if #words > 0 then
                        local line, rolled = sentences(words), typeOf(ui, object)
                        out[#out + 1] = line
                        -- Saving throws are in the combat log too: said once in a fight, a death save by
                        -- these words, any other by the log's (a11y-combat).
                        if rolled == "SavingThrow" then heads[line] = { owner = owner, save = true }
                        elseif rolled == "DeathSavingThrow" then heads[line] = { owner = owner, death = true } end
                    end
                    return true
                end
            end
            if kind:match("TextBlock$") then
                local value = clean(ui.renderedText(object))
                if value then out[#out + 1] = value end
                return true
            end
        end, 12000, 64)
    end
    local function scan(ui)
        local root = host.root()
        local widgets, texts, unsaid, heads = {}, {}, {}, {}
        if not root then return texts, unsaid, heads end
        ui.walk(root, function(object)
            if ui.class(object):match("UIWidget$") then
                local name = ui.text(ui.read(object, "ContextName")) or ui.text(ui.read(object, "Name"))
                if name and M.WATCHED[name] then widgets[name] = object end
                return true
            end
        end, 256, 16)
        local overhead = widgets[M.OVERHEADS]
        if overhead then
            -- Unreadable counts as on: better a bark too many than a warning shout lost.
            local subtitles = path(ui, ui.read(overhead, "DataContext"), "CurrentPlayer.UIOptions.ShowSubtitles")
            if subtitles == nil and not N.optionUnread then
                N.optionUnread = true
                host.log("[notices] the Subtitles option is unreadable; talk overhead is read")
            end
            overheads(ui, overhead, texts, subtitles ~= false, unsaid, heads)
        end
        local dialogue = widgets.Dialogue and ui.read(widgets.Dialogue, "DataContext")
        local body = dialogue and clean(ui.text(path(ui, dialogue,
            "CurrentPlayer.SelectedCharacter.PlayerCharacterProperties.ActiveDialogue.BodyText")))
        if body then
            local kept = {}
            for _, value in ipairs(texts) do
                if not value:find(body, 1, true) then kept[#kept + 1] = value end
            end
            texts = kept
        end
        -- Another player's conversation, as its portrait shows it: "Gale is talking to someone.
        -- Ctrl+Shift+L listens in."
        --
        -- Only while players on other computers are in the game: the ear shows only then (its
        -- trigger in DataTemplates_k.xaml compares the widget's Data.LocalPlayers.Count with
        -- Data.Players.Count), and unreadable counts walk anyway. With a pcall of its own, so a
        -- tree past the walk's limit costs only this line, not the whole pass with its toasts,
        -- barks and tutorial texts (blindadventurer, review of #11, 2026-12-21); logged once
        -- while it lasts.
        local portraits = widgets.PlayerPortraits
        local data = portraits and path(ui, ui.read(portraits, "DataContext"), "Data")
        -- Counted by their length: a Noesis collection has no Count the graph's read can ask for
        -- ("number expected, got string", which ended the whole pass, 625 times in a session of
        -- 2026-12-21); its length is its size (one ls.LocalPlayer, logged the same day).
        local function size(collection)
            local ok, n = pcall(function() return #collection end)
            return ok and tonumber(n) or nil
        end
        local players = data and size(path(ui, data, "Players"))
        local localPlayers = data and size(path(ui, data, "LocalPlayers"))
        local others = players == nil or localPlayers == nil or players ~= localPlayers
        local walked, failed = true, nil
        if portraits and others then
            walked, failed = pcall(ui.walk, portraits, function(object)
                if ui.read(object, "Name") ~= M.LISTEN then return end
                local character = ui.read(object, "DataContext")
                local name = character and (ui.text(ui.read(character, "Name")) or (host.nameOf and host.nameOf(ui.read(character, "EntityUUID"))))
                local key = host.listenKey and host.listenKey() or "Ctrl+Shift+L"
                texts[#texts + 1] = format("ListenInAvailable", "%s is talking to someone. %s listens in.",
                    name or translate("AnotherPlayer", "Another player"), key)
                return true
            end, 8000, 64)
        end
        if not walked and not N.portraitsUnread then host.log("[notices] the portraits cannot be looked through for another player's talk: " .. tostring(failed)) end
        N.portraitsUnread = not walked
        local widget = widgets[M.WIDGET]
        if widget then
            ui.walk(widget, function(object)
                if not M.REGIONS[ui.read(object, "Name")] then return end
                textsIn(ui, object, texts, true)
                return true
            end, 4000, 48)
        end
        return texts, unsaid, heads
    end
    -- Words over a head in a fight wait for the combat log's next two reads, 0.4 seconds at the
    -- most, which says most of them itself (a11y-combat overheadLogged); the others are said then.
    -- One that left the head before the log was read is said too.
    local function settle(combat)
        if #N.held == 0 then return end
        local held, lines = {}, {}
        for _, item in ipairs(N.held) do
            local told = combat and combat.overheadLogged(item)
            if told == nil and combat and not item.gone then held[#held + 1] = item
            elseif not told then lines[#lines + 1] = item.line end
        end
        N.held = held
        if #lines > 0 then host.speak(sentences(lines), false) end
    end
    function N.tick()
        local now = host.time()
        local combat = host.combat and host.combat()
        settle(combat)
        if now - N.lastScan < M.INTERVAL then return end
        N.lastScan = now
        if not host.available() then N.shown = {}; N.unsaid = {}; return end
        local ok, texts, unsaid, heads = pcall(scan, host.ui())
        if not ok then host.log(texts); return end
        -- Each line left unsaid is logged once while it shows, with how it was known as talk.
        for value, how in pairs(unsaid) do
            if not N.unsaid[value] then host.log("[notices] subtitles off, unsaid (" .. how .. "): " .. value) end
        end
        N.unsaid = unsaid
        -- A bark that repeats the subtitle beside it is said once, with the speaker. Words on a
        -- character are no repetition: "Wyll: Bless" stands in "Wyll: Bless ended" as well.
        local present, fresh = {}, {}
        for _, value in ipairs(texts) do
            if not present[value] then
                present[value] = true
                local repeated = false
                for _, said in ipairs(fresh) do
                    if not heads[value] and said:find(value, 1, true) then repeated = true; break end
                end
                if not N.shown[value] and not repeated then fresh[#fresh + 1] = value end
            end
        end
        N.shown = present
        for _, item in ipairs(N.held) do item.gone = not present[item.line] end
        if combat then
            local read, kept = combat.logRead, {}
            for _, value in ipairs(fresh) do
                local item, told = heads[value], false
                if item and item.death then combat.deathSaid(item.owner)
                elseif item then
                    item.line, item.from, item.seen = value, N.logRead or read, read
                    told = combat.overheadLogged(item)
                    if told == nil then N.held[#N.held + 1] = item end
                end
                if told == false then kept[#kept + 1] = value end
            end
            fresh, N.logRead = kept, read
        end
        if #fresh > 0 then host.speak(sentences(fresh), false) end
    end
    return N
end

-- Listen in on another player's conversation, as a click on the ear of their portrait does: the
-- button's own command, given the character (ListenToDialog, CommandParameter the character).
-- The first conversation shown is joined; nil when none is shown, else the character's name.
-- Review of the multiplayer branch (2026-12-20): the command ran straight from Lua, past the
-- button's IsEnabled (the game turns the ear off while the player's own panels are open) and
-- past CanExecute; every other command the layer runs goes through the fork's
-- Ext.Graph.RunCommand, which checks both and passes the button's own boxed parameter, so this
-- one does too. And the search walked the whole interface under a limit of 20000 inside a
-- pcall, so a tree past that limit was heard as "no other player is talking": it looks inside
-- PlayerPortraits now, found as the notices pass finds it, and a walk that cannot finish is its
-- own answer. Returns false and why when there is no listening in: "refused" (the game said no)
-- or "unread" (the portraits could not be looked through; logged).
function M.listenIn()
    if not Ext.Graph or not _G.GraphHost then return nil end
    local H = _G.GraphHost
    local ui = H.ui()
    local function trace(message) if H.trace then H.trace("[notices] listen in: " .. message) end end
    local root = Ext.Graph.GetRoot()
    if not root then trace("no interface root"); return false, "unread" end
    local portraits, found = {}, nil
    local looked, err = pcall(ui.walk, root, function(object)
        if ui.class(object):match("UIWidget$") then
            local name = ui.text(ui.read(object, "ContextName")) or ui.text(ui.read(object, "Name"))
            if name == "PlayerPortraits" then portraits[#portraits + 1] = object end
            return true
        end
    end, 256, 16)
    for _, widget in ipairs(portraits) do
        if found or not looked then break end
        looked, err = pcall(ui.walk, widget, function(object)
            if found then return true end
            if ui.read(object, "Name") == M.LISTEN then found = object; return true end
        end, 8000, 64)
    end
    if not found and not looked then trace(tostring(err)); return false, "unread" end
    if not found then return nil end
    local character = ui.read(found, "DataContext")
    if ui.read(found, "IsEnabled") == false then trace("the ear is disabled"); return false, "refused" end
    if not Ext.Graph.RunCommand then trace("no RunCommand in this extender build"); return false, "unread" end
    local ok, done = pcall(Ext.Graph.RunCommand, found)
    if not ok or done ~= true then trace(ok and "command refused" or tostring(done)); return false, "refused" end
    return ui.text(ui.read(character, "Name")) or true
end

local instance, subscription
function M.start()
    if subscription or not Ext.Graph or not _G.GraphHost then return false end
    local H = _G.GraphHost
    instance = M.new({
        ui = H.ui, speak = H.speak, log = H.log, time = H.time, sentences = H.sentences,
        translate = H.translate, format = H.format,
        -- The world's listenIn binding as printed on the keyboard (rebindable).
        listenKey = function()
            local world = _G.WorldUI and _G.WorldUI.nav
            local chord = world and world.chordOf and world.chordOf("listenIn")
            return chord and _G.WorldKeys and _G.WorldKeys.label(chord) or nil
        end,
        -- A character's name from an entity or its UUID.
        nameOf = function(value)
            local ok, name = pcall(function()
                local entity = type(value) == "string" and value:find("^%x+%-%x+%-") and Ext.Entity.Get(value) or value
                if type(entity) == "string" then return nil end
                return entity and _G.Nav and _G.Nav.nameOf(entity)
            end)
            return ok and name or nil
        end,
        format = H.format,
        combat = function() return _G.WorldUI and _G.WorldUI.combat end,
        root = function() return Ext.Graph.GetRoot() end,
        available = function() return Ext.Graph.IsAvailable() end,
    })
    subscription = Ext.Events.Tick:Subscribe(function() instance.tick() end)
    return true
end
function M.running() return subscription ~= nil end
function M.stop()
    if subscription then Ext.Events.Tick:Unsubscribe(subscription); subscription = nil end
    instance = nil
end
return M
