-- What the server hears of the story and what the client says of it (a11y-nav-server, a11y-nav):
-- both halves joined by a net of the test's own. How the store is kept is nav-quests.lua's.
local root = assert(arg[1])
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
_P = function() end
local sent = {}
Ext = { IO = { LoadFile = function() end, SaveFile = function() end }, Utils = { MonotonicTime = function() return 0 end },
    Json = { Stringify = function(t) sent[#sent + 1] = t; return "#" .. #sent end,
        Parse = function(s) return sent[tonumber(s:sub(2))] end },
    Entity = { GetAllEntitiesWithComponent = function() return {} end } }
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
local nav = assert(loadfile(root .. "/lua/a11y-nav.lua"))()
local store = { quests = {} }
nav.questStoreLoad, nav.questStoreSave = function() return store end, function() end

-- What the story asks for and what the game does (2026-12-28). The events, their arguments and
-- their order are the ones of the Osiris logs of 2026-12-07 11-38 and 2026-12-26 14-56-23:
-- QuestAccepted, by which the story fills DB_QuestIsAccepted, then QuestUpdateUnlocked once for
-- each character of the party; at a quest's end QuestClosed, then the last step's event.
local osiris, story, spoken = {}, { DB_QuestIsAccepted = {}, DB_QuestIsClosed = {} }, {}
Osi = {}
for name, rows in pairs(story) do
    Osi[name] = { Get = function(_, quest)
        local out = {}
        for id in pairs(rows) do if quest == nil or id == quest then out[#out + 1] = { id } end end
        return out
    end }
end
local halves = {}
Ext.Osiris = { RegisterListener = function(event, arity, _, fn) osiris[event] = { arity = arity, fn = fn } end }
Ext.Events = {
    NetMessage = { Subscribe = function(_, fn) halves[#halves + 1] = fn; return #halves end, Unsubscribe = function() end },
    Tick = { Subscribe = function() return 1 end, Unsubscribe = function() end } }
Ext.Net = {
    BroadcastMessage = function(channel, body) halves[2]({ Channel = channel, Payload = body }) end,
    PostMessageToServer = function(channel, body) halves[1]({ Channel = channel, Payload = body }) end }
QuestData = assert(loadfile(root .. "/lua/a11y-questdata.lua"))()
Pad = { findWidgets = function() return {} end, loca = function(handle) return "text " .. handle end,
    say = function(text) spoken[#spoken + 1] = text end }
assert(loadfile(root .. "/lua/a11y-nav-server.lua"))().listen()
nav.listen()
local PARTY = { "S_Player_Gale", "S_Player_Wyll", "S_Player_Astarion" }
local function event(name, ...)
    local listener = osiris[name]
    if listener then
        check(listener.arity == select("#", ...), name .. " is listened to with its own arguments")
        listener.fn(...)
    end
end
local function unlocked(quest, step)
    event("QuestUpdateUnlocked", "Elves_Female_Drow_Seldarine_Player", quest, step)
    for _, character in ipairs(PARTY) do event("QuestUpdateUnlocked", character, quest, step) end
end
local function accept(quest) story.DB_QuestIsAccepted[quest] = true; event("QuestAccepted", "Elves_Female_Drow_Seldarine_Player", quest) end
local function close(quest) story.DB_QuestIsClosed[quest] = true; event("QuestClosed", quest) end
-- What the once-a-second pass says of the quests now.
local function heard() local before = #spoken; nav.questTick(); return spoken[before + 1] end
local function objective(id) return "text " .. QuestData.obj[id][2] end

check(heard() == nil, "a game without quests announces nothing")
accept("CHA_Chapel")
unlocked("CHA_Chapel", "BanditTalking")
local first = heard()
check(first and first:find(objective("CHA_Chapel_FindWay"), 1, true), "a new step says its objective: " .. tostring(first))
check(heard() == nil, "once, though the event came for each of the four")
unlocked("CHA_Chapel", "AccessedTemple")
heard()
event("QuestUpdate", "Elves_Female_Drow_Seldarine_Player", "CHA_Chapel", "BanditTalking")
check(heard() == nil, "the story asking again for a step long reached changes nothing")
unlocked("ORI_Avatar_ShadowHeart", "AbsoluteBox")
check(heard() == nil and nav.questStoreLoad().quests.ORI_Avatar_ShadowHeart == nil, "a quest of another hero is not announced")
check(nav.stepsHeard["ORI_Avatar_ShadowHeart/AbsoluteBox"], "the step itself is known to be reached")
accept("HIDDEN_WLD_Rewards")
unlocked("HIDDEN_WLD_Rewards", QuestData.steps.HIDDEN_WLD_Rewards[1][1])
check(heard() == nil, "a quest the journal never shows is not announced")

accept("DEN_SnakeCourt")
unlocked("DEN_SnakeCourt", "MetParent")
check(heard() ~= nil, "a second quest moves and is announced")
close("DEN_SnakeCourt")
unlocked("DEN_SnakeCourt", "ParentThankful")
local after = nav.questStoreLoad()
check(after.quests.DEN_SnakeCourt == nil and after.last == "CHA_Chapel", "a closed quest leaves the store, the one before it is the last again")
check(heard() == nil, "which is no news")

-- A step of a sub quest comes under its parent's name, which has no such step, and its own
-- (Osiris log 2026-12-07 15-48-24, DEN_Conflict and DEN_Conflict_SUB_Halsin).
accept("DEN_Conflict"); accept("DEN_Conflict_SUB_Halsin")
for _, character in ipairs(PARTY) do
    event("QuestUpdateUnlocked", character, "DEN_Conflict", "LearnedBear")
    event("SubQuestUpdateUnlocked", character, "DEN_Conflict_SUB_Halsin", "LearnedBear")
end
local halsin = heard()
local bear
for _, row in ipairs(QuestData.steps.DEN_Conflict_SUB_Halsin) do if row[1] == "LearnedBear" then bear = row[3] end end
check(halsin and halsin:find(objective(bear), 1, true), "a sub quest's step says its objective: " .. tostring(halsin))
check(nav.stepsHeard["DEN_Conflict_SUB_Halsin/LearnedBear"], "and is known under the sub quest's own name")
close("DEN_Conflict")
check(nav.questStoreLoad().last == "CHA_Chapel" and heard() == nil, "a quest that closes takes its sub quests along")

-- A load: the client starts anew, and the store holds a quest since closed and, from before this
-- change, one the player never had, as the last. The game is asked before anything is said.
local function reload()
    nav.questOpen, nav.questsAskedAt, nav.questAnnounced = {}, nil, nil
end
after.quests.ORI_COM_Gale = { title = "Gale", tasks = { { handle = "hgale", text = "Stabilise the orb" } } }
after.quests.DEN_SnakeCourt = { title = "Arabella", tasks = { { handle = "hsnake", text = "Rescue Arabella" } } }
after.last = "ORI_COM_Gale"
reload()
heard()
local again = heard() or spoken[#spoken]
check(again:find(objective(nav.objectiveId(after.quests.CHA_Chapel.tasks[1])), 1, true), "after a load the newest quest still open is said: " .. again)
local kept = nav.questStoreLoad().quests
check(kept.CHA_Chapel and not kept.ORI_COM_Gale and not kept.DEN_SnakeCourt, "and the others are forgotten")
reload()
local answer = Ext.Net.PostMessageToServer
Ext.Net.PostMessageToServer = function() end
check(heard() == nil, "without the game's answer a remembered objective is not said")
Ext.Net.PostMessageToServer = answer
reload()
local accepted = story.DB_QuestIsAccepted
for id in pairs(accepted) do accepted[id] = nil end
check(heard() == nil and nav.questStoreLoad().quests.CHA_Chapel, "a story still loading makes nothing forgotten")
accepted.CHA_Chapel = true

-- A ready check: the game's own question is its box's to say, which the graph reads; a mod's
-- question (Trials of Tav, notes/trials.md) comes as its text and is still said here.
do
    ReadyData = assert(loadfile(root .. "/lua/a11y-rcdata.lua"))()
    local before = #spoken
    event("ReadyCheckGlobal", "ReadyCheck_EndNight", "ReadyCheck_EndNight_TalksLeft", 1, "S_Player_Gale")
    check(#spoken == before and nav.readyPending == "ReadyCheck_EndNight", "the game's question is left to its box")
    event("ReadyCheckFailed", "ReadyCheck_EndNight")
    check(#spoken == before + 1 and nav.readyPending == nil, "a refusal is still said, another player's too")
    event("ReadyCheckSpecific", "TOT_Start", "Start playing?", 1, "host", "", "", "")
    check(spoken[#spoken]:find("Start playing?", 1, true), "a mod's question is said: " .. spoken[#spoken])
end

-- The place the party is in, as the minimap writes it (Minimap.xaml binds CurrentPlayer
-- .SelectedCharacter.PlayerCharacterProperties.CurrentSubregionName; a translated string reaches
-- Lua as its handle, NsHelpers.inl). The game's banner says a place entered, ours only what no
-- banner says: after a load, and back out in the larger place.
do
    local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
    local function vm(name, props)
        local d = game.view(name, props)
        d.GetAllProperties = function(object)
            local out = {}
            for key, value in pairs(game.behind(object).props) do out[key] = game.hand(value) end
            return out
        end
        return d
    end
    local where = vm("ls.VMPlayerCharacterProperties", { CurrentSubregionName = "hgrove" })
    local minimap = vm("ls.UIWidget", { DataContext = vm("ls.DCMinimap", { CurrentPlayer = vm("ls.VMPlayer",
        { SelectedCharacter = vm("ls.VMCharacter", { PlayerCharacterProperties = where }) }) }) })
    local clock = 100000
    Ext.Utils.MonotonicTime = function() return clock end
    local me = game.entity({ Transform = game.struct("TransformComponent", { Transform = game.struct("Transform", { Translate = game.raw({ 0, 0, 0 }) }) }) })
    nav.me = function() return game.hand(me) end
    nav.myLevel = function() return "WLD_Main_A" end
    Pad.findWidgets = function() return { { name = "Minimap", node = game.hand(minimap) } } end
    -- The seconds after a change: what is said of the place in them, and after how many.
    local function pass(seconds)
        local before = #spoken
        for second = 1, seconds do
            clock = clock + 1000
            game.call(nav.placeTick)
            if #spoken > before then return spoken[#spoken], second end
        end
    end
    local said = pass(8)
    check(said and said:find("text hgrove", 1, true), "after a load the place is said: " .. tostring(said))
    where.props.CurrentSubregionName = "hchambers"
    pass(2)
    nav.placeBanner = { name = "text hchambers", at = clock }
    check(pass(10) == nil, "a place the banner named is not said again")
    where.props.CurrentSubregionName = "hgrove"
    local back, after = pass(10)
    check(back and back:find("text hgrove", 1, true) and after >= 5, "back out, without a banner, ours says it once the banner's time is over: " .. tostring(back))
    where.props.CurrentSubregionName = "ls::TranslatedStringRepository::s_HandleUnknown"
    Pad.loca = function(handle) return handle:find("^h") and "text " .. handle or nil end
    check(pass(10) == nil, "in no named place nothing is said")
    -- The banner can be the first of the two to be seen.
    nav.placeBanner = { name = "text hcamp", at = clock }
    where.props.CurrentSubregionName = "hcamp"
    check(pass(10) == nil, "a banner seen before the change counts as well")
end
print("Nav story: " .. checks .. " checks passed")
