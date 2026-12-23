-- The door router (Nav.routesFrom / Nav.routeTo) on the game's own portal data: one search
-- answers every goal, and every named place of the big levels gets a door chain or is one of
-- the few islands the game reaches only by its story (checked 2026-12-12).
local root = assert(arg[1])
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
_P = function() end
Ext = { IO = { LoadFile = function() return nil end, SaveFile = function() end },
        Utils = { MonotonicTime = function() return 0 end } }
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
_G.PortalData = assert(loadfile(root .. "/lua/a11y-portaldata.lua"))()
local places = assert(loadfile(root .. "/lua/a11y-placedata.lua"))()
local nav = assert(loadfile(root .. "/lua/a11y-nav.lua"))()

-- A small level: A and B joined both ways, C entered from B only.
_G.PortalData.pt.TST = {
    { 10, 0, 0, 100, 0, 0, 1, 2 }, { 100, 0, 2, 10, 0, 2, 2, 1 },
    { 120, 0, 0, 300, 0, 0, 2, 3 } }
nav.myLevel = function() return "TST" end
local routes = nav.routesFrom({ 0, 0, 0 })
check(routes({ 5, 0, 0 }) == nil, "the same island needs no door")
local b = routes({ 110, 0, 0 })
check(b and b.firstIndex == 1 and b.hops == 1, "the next island is through its door")
local c = routes({ 310, 0, 0 }, { uncapped = true })
check(c and c.firstIndex == 1 and c.hops == 2, "two doors: the first is the one to walk to")
check(nav.routeTo({ 310, 0, 0 }, { 0, 0, 0 }, { uncapped = true }).firstIndex == 1, "routeTo answers as routesFrom")
check(nav.routesFrom({ 310, 0, 0 })({ 5, 0, 0 }) == nil, "no door back is no route")
nav.myLevel = function() return "WLD_Main_A" end
local first = nav.regionOf({ 280, 100, 0 }); nav.portalTables()
check(first == nav.regionOf({ 280, 100, 0 }), "a region is asked of the level now, not of the level before")

-- Every place of the big levels, at the point the places list routes to (the host's place
-- centre), asked from the island where most places stand.
_G.PlaceData = places
local host = assert(loadfile(root .. "/lua/a11y-world-host.lua"))().new()
local story = { BGO_Main_A = { WYR_Jungle_SUB = true }, CTY_Main_A = { LOW_DjinniTrap_Lamp_SUB = true },
    SCL_Main_A = { SHA_Temple_SUB_NightsongPrison = true } }
for _, level in ipairs({ "WLD_Main_A", "SCL_Main_A", "BGO_Main_A", "CTY_Main_A" }) do
    nav.myLevel = function() return level end
    local groups = host.placeGroupsOf(level)
    local count, home, from = {}, nil, nil
    for _, g in ipairs(groups) do
        local r = nav.regionOf(g.center)
        if r then count[r] = (count[r] or 0) + 1; if not home or count[r] > count[home] then home = r end end
    end
    for _, g in ipairs(groups) do if nav.regionOf(g.center) == home then from = g.center; break end end
    local routes = nav.routesFrom(from)
    local lost = {}
    for _, g in ipairs(groups) do
        local r = nav.regionOf(g.center)
        if r and r ~= home and not routes(g.center, { uncapped = true }) and not (story[level] or {})[g.id] then
            lost[#lost + 1] = g.id
        end
    end
    check(#lost == 0, level .. ": places with no door chain: " .. table.concat(lost, ", "))
end

-- The level index (found 2026-12-13: the server never wrote the "#level" line the client
-- requires, so every index was discarded since 2026-08-06): what the server builds, the client
-- reads as this level's. It goes to the player who asked, whose client keeps it on its own
-- disk: written on the server, it reached only the host (multiplayer, 2026-12-19).
do
    local saved, tick, sent, listener = nil, nil, {}, nil
    local entity = { Uuid = { EntityUuid = "hatch-uuid" }, Transform = { Transform = { Translate = { 1, 2, 3 } } } }
    Ext.IO.SaveFile = function(_, text) saved = text end
    Ext.Entity = { GetAllEntities = function() return { entity } end }
    Ext.Events = { Tick = { Subscribe = function(_, fn) tick = fn; return 1 end, Unsubscribe = function() end },
        NetMessage = { Subscribe = function(_, fn) listener = fn; return 2 end, Unsubscribe = function() end } }
    local net = Ext.Net
    Ext.Net = { PostMessageToUser = function(user, channel, body) sent[#sent + 1] = { user = user, body = body } end,
        PostMessageToServer = function() end, BroadcastMessage = function() end }
    local json = Ext.Json
    Ext.Json = { Stringify = function(t) return t end, Parse = function(t) return t end }
    local osi = _G.Osi
    _G.Osi = { GetTemplate = function() return "CONT_Wooden_Hatch_A_1" end }
    local server = assert(loadfile(root .. "/lua/a11y-nav-server.lua"))()
    server.levelOf = function() return "TST" end
    check(not server.buildIndex(true, nil, 65536), "no index for a sender who steers no character")
    -- Refused out loud, so the client can ask again later (review of the multiplayer branch,
    -- 2026-12-20: the refusal sent nothing, and the client never asked twice).
    check(#sent == 1 and sent[1].user == 65536 and sent[1].body.cmd == "index" and sent[1].body.refused,
        "a refused index request is answered with a refusal to its sender")
    sent = {}
    check(server.buildIndex(true, "guest-hero", 131072) and tick, "the server walks the asker's level for its index")
    check(not server.buildIndex(false, "guest-hero", 65536), "a second asker of the same level waits for the same walk")
    tick()
    check(#sent == 2 and saved == nil, "the index goes to both askers and is not written on the server's disk")
    local text = sent[1].body.text
    check(text and text:match("^#level\tTST\n"), "the index says whose level it is on its first line")
    nav.listen()
    listener({ Channel = nav.CHANNEL, Payload = sent[1].body })
    check(saved == text, "the client keeps the index it was sent on its own disk")
    Ext.IO.LoadFile = function() return saved end
    nav.myLevel = function() return "TST" end
    nav.index, nav.indexMiss = nil, 0
    local index = nav.levelIndex()
    check(index and index["hatch-uuid"] and index["hatch-uuid"].kind == "hatch" and index["hatch-uuid"].x == 1,
        "the client keeps the server's index for this level")
    -- Two players in two levels: the second level is walked after the first, not dropped.
    sent = {}
    local levels = { ["a-hero"] = "A", ["b-hero"] = "B" }
    server.levelOf = function(who) return levels[who] or "A" end
    server.buildIndex(true, "a-hero", 65536)
    check(not server.buildIndex(false, "b-hero", 131072), "another level waits while one is walked")
    tick()
    check(#sent == 1 and sent[1].user == 65536 and sent[1].body.level == "A", "the first level goes to its asker")
    tick()
    check(#sent == 2 and sent[2].user == 131072 and sent[2].body.level == "B", "then the waiting level is walked for its asker")
    -- Walking acts for the sender's own character, and a refusal goes to the sender alone.
    local moved
    _G.Osi.CharacterMoveTo = function(who, target) moved = who end
    _G.Osi.PurgeOsirisQueue = function() end
    _G.Osi.FlushOsirisQueue = function() end
    Ext.Entity.Get = function(id) return { Uuid = { EntityUuid = id } } end
    sent = {}
    check(server.moveToObject("hatch-uuid", nil, "guest-hero", 131072) and moved == "guest-hero",
        "a walk moves the sender's character")
    moved = nil
    check(not server.moveToObject("hatch-uuid", nil, nil, 131072) and moved == nil
        and #sent == 1 and sent[1].user == 131072 and sent[1].body.why == "character",
        "a sender who steers no such character is refused, and told alone")
    _G.WorldServer = { sendersCharacter = function(id, user) return user == 131072 and id == "guest-hero"
        and { Uuid = { EntityUuid = id } } or nil end }
    check(server.sendersCharacter({ actor = "guest-hero" }, 131072) == "guest-hero"
        and server.sendersCharacter({ actor = "host-hero" }, 131072) == nil,
        "a message's character is believed only when its sender owns it")
    _G.WorldServer = nil
    check(server.sendersCharacter({ actor = "guest-hero" }, 131072) == nil,
        "without the world bridge nothing can be checked, so nothing is believed")

    -- Review of the multiplayer branch, 2026-12-20. A walk that cannot start goes on to the
    -- level waiting behind it, and tells its askers there is no index.
    sent = {}
    server.indexing, server.indexWaiting = nil, {}
    local getAll = Ext.Entity.GetAllEntities
    local failNext = true
    Ext.Entity.GetAllEntities = function() if failNext then failNext = false; return nil end; return getAll() end
    server.indexWaiting = { B = { [131072] = true } }
    server.walkIndex("A", { [65536] = true })
    local refusedA, walkingB = false, server.indexing ~= nil and server.indexing.level == "B"
    for _, m in ipairs(sent) do if m.user == 65536 and m.body.refused then refusedA = true end end
    check(refusedA and walkingB, "a walk that cannot start refuses its askers and starts a level waiting")
    Ext.Entity.GetAllEntities = getAll
    server.indexing, server.indexWaiting = nil, {}
    -- A slice that raises ends the walk with a log line and a refusal, and the next level goes.
    sent = {}
    local printed = {}
    _P = function(line) printed[#printed + 1] = line end
    local levelOf = server.levelOf
    server.buildIndex(true, "a-hero", 65536)
    server.buildIndex(false, "b-hero", 131072)
    -- A position with no numbers: the row's format raises, outside every soft read.
    entity.Transform.Transform.Translate = {}
    tick()
    entity.Transform.Transform.Translate = { 1, 2, 3 }
    local failed = false
    for _, line in ipairs(printed) do if line:find("failed at entity", 1, true) then failed = true end end
    check(failed and #sent == 1 and sent[1].user == 65536 and sent[1].body.refused
        and server.indexing and server.indexing.level == "B", "a slice that raises ends its walk, refuses, and walks the next level")
    tick()
    check(#sent == 2 and sent[2].user == 131072 and sent[2].body.text, "the next level's index still comes")
    _P = function() end
    server.levelOf = levelOf

    -- A stop refused for ownership is its own answer, and said as a refusal, not as a build that
    -- cannot clear the queue.
    sent = {}
    check(not server.stop(false, nil, 131072) and #sent == 1 and sent[1].body.cmd == "stopped"
        and sent[1].body.refused == "character" and sent[1].body.how == nil,
        "a refused stop answers with its reason")
    local clock, spoken = 0, {}
    Ext.Utils.MonotonicTime = function() return clock end
    local pad = _G.Pad
    _G.Pad = { say = function(text) spoken[#spoken + 1] = text end }
    local here = { Uuid = { EntityUuid = "guest-hero" }, Transform = { Transform = { Translate = { 0, 0, 0 } } } }
    local me = nav.me
    nav.me = function() return here end
    nav.stop()
    listener({ Channel = nav.CHANNEL, Payload = sent[1].body })
    here.Transform.Transform.Translate = { 10, 0, 0 }
    clock = clock + nav.STOP_CHECK_MS + 1
    nav.stopTick()
    check(spoken[#spoken] == "Not stopping: you do not steer this character",
        "a refused stop still moving says the refusal")
    nav.me = me; _G.Pad = pad

    -- A refused index: the client asks again, but only after INDEX_RETRY_MS.
    Ext.IO.LoadFile = function() return nil end
    local asked = 0
    local toServer = nav.toServer
    nav.toServer = function(msg) if msg.cmd == "index" then asked = asked + 1 end; return { ok = true } end
    nav.index, nav.indexMiss, nav.indexAsked, nav.indexRefusedAt = nil, 0, false, nil
    nav.levelIndex()
    check(asked == 1 and nav.indexAsked, "a missing index is asked for once")
    listener({ Channel = nav.CHANNEL, Payload = { cmd = "index", refused = true } })
    nav.indexMiss = 0; nav.levelIndex()
    check(asked == 1, "a refusal is not asked again at once")
    clock = clock + nav.INDEX_RETRY_MS
    nav.indexMiss = 0; nav.levelIndex()
    check(asked == 2, "after a refusal the index is asked again once the retry time has passed")
    -- An index too large for one message (review of #11, 2026-12-21): the server says so and
    -- sends nothing the extender would drop, and the client does not ask again on this level.
    sent = {}
    server.indexing, server.indexWaiting = nil, {}
    server.INDEX_LIMIT = 20
    server.buildIndex(true, "guest-hero", 131072)
    tick()
    check(#sent == 1 and sent[1].body.refused and sent[1].body.tooLarge and sent[1].body.text == nil,
        "an index over the message limit is refused with its size, not sent")
    server.INDEX_LIMIT = 1000000
    listener({ Channel = nav.CHANNEL, Payload = sent[1].body })
    clock = clock + nav.INDEX_RETRY_MS
    nav.indexMiss = 0; nav.levelIndex()
    check(asked == 2, "a client told its index is too large does not ask again on this level")
    nav.toServer = toServer
    Ext.Utils.MonotonicTime = function() return 0 end
    _G.Osi = osi; Ext.Entity = nil; Ext.Events = nil; Ext.Net = net; Ext.Json = json
end
print("Nav routes: " .. checks .. " checks passed")
