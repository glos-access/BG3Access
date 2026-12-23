-- What the layer remembers is kept in the save (a11y-knowledge, 2026-12-19): an earlier save
-- brings back what was known then, another save knows nothing of this one, and in a multiplayer
-- game every player shares the party's memory. The server half holds the store in a mod
-- variable; clients ask for it after a load and send what they learn.
local root = assert(arg[1])
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
_P = function() end

-- A small serialiser standing in for the extender's JSON: tables become Lua source.
local function encode(v)
    if type(v) == "table" then
        local parts = {}
        for k, x in pairs(v) do
            local key = type(k) == "number" and ("[" .. k .. "]") or ("[" .. string.format("%q", k) .. "]")
            parts[#parts + 1] = key .. "=" .. encode(x)
        end
        return "{" .. table.concat(parts, ",") .. "}"
    elseif type(v) == "string" then return string.format("%q", v)
    elseif type(v) == "function" then error("no JSON for a function") end
    return tostring(v)
end
local function decode(s) return assert(load("return " .. s))() end

-- The game: a save is a mod variable; the server and each client are their own module.
local save, inbox, users = nil, {}, {}
local gameState = "Running"
local function newServer()
    Ext = { Utils = { MonotonicTime = function() return 0 end, Print = function() end, PrintWarning = function() end,
            GetGameState = function() return gameState end },
        Json = { Stringify = encode, Parse = decode },
        Vars = { RegisterModVariable = function() end, GetModVariables = function() return save end },
        Net = { PostMessageToUser = function(user, _, body) inbox[#inbox + 1] = { user = user, body = body } end,
            BroadcastMessage = function(_, body) for user in pairs(users) do inbox[#inbox + 1] = { user = user, body = body } end end } }
    local server = assert(loadfile(root .. "/lua/a11y-knowledge.lua"))()
    check(server.register(), "the save's store is registered")
    return server
end
local server
local clock = 0
local function newClient(user)
    local client = assert(loadfile(root .. "/lua/a11y-knowledge.lua"))()
    client.token = "client-" .. user
    client.user = user
    users[user] = client
    return client
end
-- Messages go both ways until none are left; a client's posts go to the server as that user.
local function deliver()
    for _ = 1, 100 do
        if #inbox == 0 then return end
        local m = table.remove(inbox, 1)
        users[m.user].onMessage(m.body)
    end
end
local function connect(client)
    Ext.Net.PostMessageToServer = function(_, body) server.serve(client.user, body) end
    Ext.Utils.MonotonicTime = function() return clock end
end
-- The game saves, and what the save then holds.
local function inSave() server.stateChanged("Save"); return save.A11yKnowledge end
local function talk(client, fn) connect(client); fn(); deliver() end
local function loadSave(var)
    save = { A11yKnowledge = var }
    users, inbox = {}, {}
    server = newServer()
end

-- A new game: nothing known. The player sees a door and steps into a place.
loadSave(nil)
local me = newClient(65536)
talk(me, function() me.hello() end)
check(me.ready and next(me.get("seen")) == nil, "a new game knows nothing")
talk(me, function()
    me.set({ "seen", "door-1" }, true)
    me.set({ "objects", "WLD_A", "rows", "door-1" }, { name = "Door", kind = "doors" })
    me.flush(true)
end)
check(inSave() and inSave().seen["door-1"] == true, "what the player learns is written into the save")
local early = decode(encode(inSave()))

-- Later in the same game: a way out found, a quest heard.
talk(me, function()
    me.set({ "wayBack", "WLD_A" }, { row = 7, region = 2 })
    me.set({ "quests", "last" }, "ORI_Gale")
    clock = clock + 2000; me.flush()
end)
check(inSave().wayBack.WLD_A.row == 7 and inSave().quests.last == "ORI_Gale", "later knowledge is in the later save")
local late = decode(encode(inSave()))

-- The earlier save is loaded: the client's state starts fresh, and so does the server's.
loadSave(early)
me = newClient(65536)
talk(me, function() me.hello() end)
check(me.get("seen")["door-1"] and me.get("objects", "WLD_A", "rows")["door-1"].name == "Door",
    "an earlier save brings back what was known then")
check(me.get("wayBack").WLD_A == nil and me.get("quests").last == nil,
    "and nothing learnt after it: no later way out, no later quest")

-- Another game entirely knows nothing of this one.
loadSave(nil)
me = newClient(65536)
talk(me, function() me.hello() end)
check(next(me.get("seen")) == nil and me.get("quests").last == nil, "another save knows nothing of this game")

-- Back to the later save: all of it.
loadSave(late)
me = newClient(65536)
talk(me, function() me.hello() end)
check(me.get("wayBack").WLD_A.row == 7, "the later save keeps its way out")

-- What a player learns while the store is still on its way is not lost when it comes.
loadSave(late)
me = newClient(65536)
connect(me)
me.hello()
me.set({ "seen", "chest-9" }, true)
me.set({ "quests", "last" }, "TUT_Escape")
me.flush(true)
deliver()
check(me.ready and me.get("seen")["chest-9"] and me.get("seen")["door-1"] and me.get("quests").last == "TUT_Escape",
    "what was learnt before the store came stays, beside what the save held")
check(inSave().quests.last == "TUT_Escape", "and reaches the save")

-- Multiplayer: what one player learns, the other knows; each keeps its own copy.
loadSave(nil)
local host, guest = newClient(65536), newClient(131072)
talk(host, function() host.hello() end)
talk(guest, function() guest.hello() end)
talk(guest, function() guest.set({ "seen", "trader" }, true); guest.flush(true) end)
check(host.get("seen").trader and guest.get("seen").trader and inSave().seen.trader,
    "a guest's sight joins the party's memory and reaches the host")

-- A store larger than one message goes in pieces and arrives whole.
loadSave(nil)
me = newClient(65536)
talk(me, function() me.hello() end)
connect(me)
for i = 1, 300 do me.set({ "seen", "thing-" .. i }, true) end
for i = 1, 40 do me.set({ "objects", "WLD_B", "rows", "obj-" .. i }, { name = string.rep("x", 40) }) end
me.flush(true); deliver()
local whole = decode(encode(inSave()))
loadSave(whole)
server.PIECE = 600
me = newClient(65536)
local pieces = 0
talk(me, function() me.hello() end)
for _ in pairs(me.get("seen")) do pieces = pieces + 1 end
local objects = 0
for _ in pairs(me.get("objects", "WLD_B", "rows")) do objects = objects + 1 end
check(pieces == 300 and objects == 40, "a store larger than one message arrives whole, in pieces")

-- A question asked while the save is still loading waits: the extender empties the variable as
-- a session starts loading and fills it from the save during the load (heard 2026-12-19: an
-- empty store read then, kept and written back over the save's).
loadSave(nil)
gameState = "LoadSession"
me = newClient(65536)
talk(me, function() me.hello() end)
check(not me.ready, "no answer while the session is still loading")
save.A11yKnowledge = decode(encode(late))
gameState = "Running"
server.sessionLoaded()
deliver()
check(me.ready and me.get("wayBack").WLD_A and me.get("wayBack").WLD_A.row == 7,
    "once loaded, the save's store is read and the waiting question answered with it")
talk(me, function() me.set({ "seen", "new-thing" }, true); me.flush(true) end)
check(inSave().wayBack.WLD_A.row == 7 and inSave().seen["new-thing"],
    "a batch after loading adds to the save's store, it does not replace it")

-- Only the layer's own stores, and short paths, are written.
check(not me.set({ "settings", "x" }, true) and not me.set({ "seen", "a", "b", "c", "d" }, true)
    and not me.set({ "seen", {} }, true), "a path outside the stores is refused")

-- Review of the multiplayer branch, 2026-12-20 ------------------------------------------------
local function count(t) local n = 0; for _ in pairs(t or {}) do n = n + 1 end; return n end
local function sentTo(user, cmd)
    local n = 0
    for _, m in ipairs(inbox) do if m.user == user and decode(m.body).cmd == cmd then n = n + 1 end end
    return n
end

-- One entry at a time: what a player files before the store came sits beside the save's.
loadSave({ marks = { WLD_A = { rows = { ["mark/1"] = { id = "mark/1", name = "Mark 1" } } } },
    quests = { quests = { TUT_Escape = { title = "Escape", tasks = { { handle = "h1" } } } } } })
me = newClient(65536)
connect(me)
me.hello()
inbox = {}  -- the store is still on its way
me.set({ "marks", "WLD_A", "rows", "mark/2-x" }, { id = "mark/2-x", name = "Mark 2" })
me.set({ "quests", "quests", "ORI_Gale" }, { title = "Gale", tasks = { { handle = "h2" } } })
me.flush(true)
check(inSave().marks.WLD_A.rows["mark/1"] and inSave().marks.WLD_A.rows["mark/2-x"]
    and inSave().quests.quests.TUT_Escape and inSave().quests.quests.ORI_Gale,
    "entries filed before the store came join the save's, they do not replace its lists")

-- A batch from before a load is not filed into the newly loaded save; a batch from a player the
-- server does not know goes back to it, and comes again after a new hello.
loadSave(decode(encode(late)))
me = newClient(65536)
talk(me, function() me.hello() end)
inbox = {}
server.serve(65536, encode({ cmd = "set", token = "client-before-the-load", list = { { path = { "seen", "stale" }, value = true } } }))
check(inSave().seen.stale == nil, "a batch under a token this session has not heard is not filed")
check(sentTo(65536, "again") == 1, "and goes back to its sender")
deliver()
check(me.ready and #me.unsent() == 0, "a client under another token ignores it")
server = newServer()  -- only the server's Lua began again (a push)
talk(me, function() me.set({ "seen", "after-push" }, true); me.flush(true) end)
check(inSave().seen["after-push"] == nil and #me.unsent() == 1 and me.unsent()[1].path[2] == "after-push",
    "the client still holding the token says hello again and keeps the refused batch to send")
talk(me, function() me.flush(true) end)
check(me.ready and inSave().seen["after-push"] == true and me.get("seen")["after-push"],
    "after the new hello the refused batch is filed")

-- The variable is written only as the game saves (or the session goes), whole and with the last
-- batch in it, never while the player learns.
loadSave(nil)
local writes = 0
local write = server.write
server.write = function() writes = writes + 1; return write() end
me = newClient(65536)
talk(me, function() me.hello() end)
talk(me, function() me.set({ "seen", "a" }, true); me.flush(true) end)
clock = clock + 5000
talk(me, function() me.set({ "seen", "b" }, true); me.flush(true) end)
check(writes == 0 and server.dirty and server.store().seen.b == true, "learning writes nothing, the store holds it")
server.stateChanged("Running")
check(writes == 0, "nor does any other game state")
server.stateChanged("Save")
check(writes == 1 and not server.dirty and save.A11yKnowledge.seen.a and save.A11yKnowledge.seen.b, "the save takes all of it")
server.stateChanged("Save")
check(writes == 1, "nothing is written again when nothing changed")
talk(me, function() me.set({ "seen", "c" }, true); me.flush(true) end)
server.stateChanged("UnloadSession")
check(writes == 2, "the session's end writes what is left")

-- A question asked again while the save loads is answered once.
loadSave(decode(encode(late)))
gameState = "LoadSession"
me = newClient(65536)
connect(me)
me.hello(); me.hello(); me.hello()
gameState = "Running"
server.sessionLoaded()
check(sentTo(65536, "ready") == 1, "three hellos while loading are answered with the store once")
deliver()

-- A batch too large for one message goes in several; an entry JSON cannot take is dropped with
-- its path named, the others go.
loadSave(nil)
me = newClient(65536)
talk(me, function() me.hello() end)
connect(me)
local posts = {}
local toServer = Ext.Net.PostMessageToServer
Ext.Net.PostMessageToServer = function(channel, body) posts[#posts + 1] = #body; toServer(channel, body) end
local warned = {}
Ext.Utils.PrintWarning = function(text) warned[#warned + 1] = text end
me.PIECE = 300
for i = 1, 30 do me.set({ "seen", "split-" .. i }, true) end
me.set({ "seen", "bad" }, function() end)
me.flush(true); deliver()
local biggest = 0
for _, n in ipairs(posts) do biggest = math.max(biggest, n) end
check(#posts > 1 and biggest < 600, "a large batch goes in several messages, each below the piece size")
check(count(inSave().seen) == 30 and inSave().seen.bad == nil and #me.unsent() == 0,
    "every entry arrives but the one JSON cannot take, and nothing is left waiting")
check(warned[1] and warned[1]:find("seen/bad", 1, true), "the dropped entry is named with its path")
Ext.Utils.PrintWarning = function() end

-- With no server half answering, nothing grows without end and the asking slows down.
loadSave(nil)
me = newClient(65536)
local hellos = 0
connect(me)
Ext.Net.PostMessageToServer = function(_, body) if decode(body).cmd == "hello" then hellos = hellos + 1 end end
clock = 0
me.hello()
for _ = 1, 1000 do me.set({ "seen", "same" }, true) end
for i = 1, 200 do me.set({ "seen", "thing-" .. (i % 20) }, i) end
check(me.sinceHello.live == 21 and #me.sinceHello.list <= 65, "what waits for the store is kept once per path")
check(me.get("seen")["thing-0"] == 200, "and holds the newest value")
for _ = 1, 11 do clock = clock + 5000; me.tick() end
check(hellos == 12, "the store is asked every five seconds for a minute")
clock = clock + 5000; me.tick()
check(hellos == 12, "then more slowly")
clock = clock + 55000; me.tick()
check(hellos == 13, "but still asked")
clock = 0

-- A table at the deepest path goes whole however large; plain values are counted by their length.
loadSave({ objects = { WLD_C = { rows = { big = { name = string.rep("y", 900), kind = "items" } } } },
    seen = { long1 = string.rep("z", 250), long2 = string.rep("z", 250), long3 = string.rep("z", 250) } })
server.PIECE = 400
me = newClient(65536)
local biggestPiece = 0
connect(me)
me.hello()
for _, m in ipairs(inbox) do
    local msg = decode(m.body)
    if msg.cmd == "piece" and msg.path[1] == "seen" then biggestPiece = math.max(biggestPiece, #m.body) end
end
deliver()
check(me.get("objects", "WLD_C", "rows").big and #me.get("objects", "WLD_C", "rows").big.name == 900,
    "a row larger than a piece arrives whole at its own path")
check(me.get("seen").long3 and biggestPiece < 700, "long plain values are split by their length")

-- A save or a load sends what waits at once.
do
    loadSave(nil)
    me = newClient(65536)
    local handlers = {}
    local function event(name)
        return { Subscribe = function(_, fn) handlers[name] = fn; return name end, Unsubscribe = function() end }
    end
    Ext.Events = { NetMessage = event("net"), Tick = event("tick"), GameStateChanged = event("state") }
    connect(me)
    me.start()
    deliver()
    me.set({ "seen", "x" }, true); me.flush(true)
    me.set({ "seen", "y" }, true)
    me.flush()
    check(inSave().seen.y == nil, "a batch within the second waits")
    handlers.state({ FromState = "Running", ToState = "Save" })
    check(inSave().seen.y == true, "and goes as the game state changes")
    Ext.Events = nil
end

-- The old files on this computer go into the first save loaded of each playthrough, once: its
-- own avatar's files and the ones every save showed, never another avatar's, never the retired
-- quest_state.json (review of #11, 2026-12-21).
local files = {}
local said = {}
_G.A11y = { say = function(text) said[#said + 1] = text end }
local avatar = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
local other = "11111111-2222-3333-4444-555555555555"
local party = { avatar }
-- The server's Ext is made anew with each load; the computer's files stay.
local function installIO() Ext.IO = { LoadFile = function(path) return files[path] end,
    SaveFile = function(path, body) files[path] = body; return true end,
    FindFiles = function(dir, glob)
        local out = {}
        for path in pairs(files) do
            local name = path:match("^A11y/([^/]+%.json)$")
            if name then out[#out + 1] = name end
        end
        return out
    end }
    Ext.Entity = { GetAllEntitiesWithComponent = function(name)
        check(name == "Avatar", "the playthrough is read from the Avatar component")
        local out = {}
        for i, id in ipairs(party) do out[i] = { Uuid = { EntityUuid = id } } end
        return out
    end }
end
local function json(t) return encode(t) end
files["A11y/world-navigation.json"] = json({ wallTones = "changes" })
files["A11y/marks-WLD_A.json"] = json({ next = 3, rows = { { id = "mark/1", name = "Mark 1", position = { 1, 0, 1 } },
    { id = "mark/2", name = "Mark 2, chest", position = { 2, 0, 2 } } } })
files["A11y/seen-WLD_A.json"] = json({ rows = { ["door-9"] = { name = "Door", kind = "doors" } } })
files["A11y/seen-" .. avatar .. ".json"] = json({ rows = { ["door-1"] = true, trader = true },
    levels = { WLD_A = true }, places = { ["WLD_A/1"] = true }, regions = { ["WLD_A/2"] = true } })
files["A11y/quests-" .. avatar .. ".json"] = json({ last = "TUT_Escape",
    quests = { TUT_Escape = { title = "Escape", tasks = { { handle = "hold" } } } } })
files["A11y/seen-" .. other .. ".json"] = json({ rows = { ["mind-flayer-colony"] = true }, levels = { WLD_Colony = true } })
files["A11y/quests-" .. other .. ".json"] = json({ last = "ORI_Colony", quests = { ORI_Colony = { title = "Colony", tasks = {} } } })
files["A11y/way-back-" .. other .. ".json"] = json({ WLD_Colony = { ["5"] = { row = 1, source = { 0, 0, 0 } } } })
files["A11y/quest_state.json"] = json({ last = "ORI_Old", quests = { ORI_Old = { title = "Old", tasks = {} } } })
files["A11y/quest-follow.json"] = json({ quests = { TUT_Escape = true } })
files["A11y/way-back.json"] = json({ WLD_B = { row = 4, region = 7, source = { 1, 2, 3 } } })
files["A11y/way-back-" .. avatar .. ".json"] = json({ WLD_A = { ["2"] = { row = 9, source = { 4, 5, 6 } } } })
files["A11y/explored.json"] = json({ anchor1 = true })
-- A guest's computer copies nothing into the host's save, and keeps its files for later.
loadSave(nil)
installIO()
Ext.Net.IsHost = function() return false end
me = newClient(131072)
talk(me, function() me.hello() end)
check(next(me.get("seen")) == nil and next(me.get("marks")) == nil and #said == 0
    and next(me.get("imported")) == nil, "a guest copies nothing, says nothing and leaves the import for later")
Ext.Net.IsHost = function() return true end
-- A load still building the party has no avatar: nothing is copied yet, and it is asked again.
loadSave({ seen = { ["door-1"] = "saved" }, quests = { last = "ORI_Gale", quests = { TUT_Escape = { title = "Escape", tasks = { { handle = "hsave" } } } } } })
installIO()
party = {}
me = newClient(65536)
talk(me, function() me.hello() end)
check(next(me.get("marks")) == nil and next(me.get("imported")) == nil, "with no avatar yet nothing is copied")
party = { avatar, "ffffffff-0000-0000-0000-000000000000" }
clock = clock + 2000
talk(me, function() me.tick() end)
local held = inSave()
check(held.marks and held.marks.WLD_A.rows["mark/1-old"] and held.marks.WLD_A.rows["mark/2-old"].name == "Mark 2, chest"
    and held.marks.WLD_A.rows["mark/2-old"].number == 2, "once the avatar is known, old marks are copied into the save, each its own row")
check(held.objects.WLD_A.rows["door-9"].name == "Door" and held.seen.trader == true and held.levels.WLD_A
    and held.places["WLD_A/1"] and held.regions["WLD_A/2"], "old objects, sights, levels, places and islands are copied")
check(held.follow.TUT_Escape and held.explored.anchor1
    and held.wayBack.WLD_B["7"].row == 4 and held.wayBack.WLD_A["2"].row == 9,
    "followed quests, explored anchors and both kinds of way back are copied")
check(held.seen["mind-flayer-colony"] == nil and held.levels.WLD_Colony == nil and held.wayBack.WLD_Colony == nil
    and held.quests.quests.ORI_Colony == nil, "another playthrough's sights, levels, way back and quests are not copied")
check(held.quests.quests.ORI_Old == nil and held.quests.last == "ORI_Gale", "the retired quest_state.json is never read")
check(held.seen["door-1"] == "saved" and held.quests.last == "ORI_Gale" and held.quests.quests.TUT_Escape.tasks[1].handle == "hsave",
    "what the save already holds wins over the old files")
check(me.get("marks", "WLD_A", "rows")["mark/1-old"] and me.get("seen").trader, "the player's own copy holds them too")
check(held.imported[avatar] and held.imported[other] == nil and #said == 1
    and said[1] == "Memory from before the update copied into this save", "the save itself says it took them, for this avatar, and it is said once")
check(files["A11y/marks-WLD_A.json"] ~= nil, "the old files are left in place")
-- That save loaded again takes nothing more: a mark the player removed since stays removed.
local kept = held
kept.marks.WLD_A.rows["mark/1-old"] = nil
loadSave(kept)
installIO()
party = { avatar }
me = newClient(65536)
talk(me, function() me.hello() end)
check(me.get("marks", "WLD_A", "rows")["mark/1-old"] == nil and me.get("seen").trader and #said == 1, "the save that took them is not offered them again")
-- The player quits without saving, or loads an older save: it has no note, and takes them (review
-- of #11, 2026-12-22: it stayed empty for good).
loadSave(nil)
installIO()
me = newClient(65536)
talk(me, function() me.hello() end)
check(me.get("seen").trader and me.get("marks", "WLD_A", "rows")["mark/1-old"] and inSave().imported[avatar] and #said == 2,
    "a save that never kept them is offered them again")
-- The other playthrough's first save takes its own files, and the ones every save showed.
loadSave(nil)
installIO()
party = { other }
me = newClient(65536)
talk(me, function() me.hello() end)
held = inSave()
check(held.seen["mind-flayer-colony"] and held.levels.WLD_Colony and held.wayBack.WLD_Colony["5"].row == 1
    and held.quests.last == "ORI_Colony" and held.marks.WLD_A.rows["mark/1-old"], "another playthrough takes its own files later, and the shared ones")
check(held.seen.trader == nil and held.wayBack.WLD_A == nil and held.quests.quests.TUT_Escape == nil and held.quests.quests.ORI_Old == nil,
    "and none of the first playthrough's")
check(held.imported[other] and held.imported[avatar] == nil and #said == 3, "its save says so for its own avatar")
-- A computer with nothing to bring: nothing said, and done.
files = {}
loadSave(nil)
installIO()
me = newClient(65536)
talk(me, function() me.hello() end)
check(#said == 3 and inSave().imported[other], "with no old files nothing is said, and the save is marked done")
Ext.IO, Ext.Entity, _G.A11y = nil, nil, nil

print("Knowledge: " .. checks .. " save store checks passed")
