-- What the layer remembers of a game, kept inside the save (2026-12-19).
--
-- Until now every memory was a file on the player's own disk, named by level or by the party's
-- avatar: the objects seen, the ways out, the marks, the quests heard, the places stood in. A
-- file does not go back when an earlier save is loaded, so the earlier save heard quest targets
-- of later play and was offered a way out found only later; and in a multiplayer game each
-- player's disk held a different memory of the one game. The save is the one record that does
-- both right: it goes back with a load, it moves with the file when a host hands a save over,
-- and in a multiplayer game it is the host's, as the party's knowledge is.
--
-- The extender writes a mod variable into the save, on the server only (Ext.Vars,
-- RegisterModVariable; the server's Lua starts fresh with every load). So the server half keeps
-- the store and is the only writer: a client asks for the whole store once after a load (sent
-- in pieces below the extender's message limit), keeps its own copy, and sends what it learns
-- in batches; the server files each batch, writes the variable, and passes it on to the other
-- players. What the party learns, every player knows, as the game's own map does.
--
-- A store is a tree: Knowledge.get("objects", level) is a table, Knowledge.set({"objects",
-- level, id}, row) files one entry (nil removes it). Names are the stores listed in STORES.
--
-- An entry is always one thing, never a whole list (review of the multiplayer branch,
-- 2026-12-20). The first version let callers file a whole table - all the quests, all the marks
-- of a level - and a table filed before the store had come from the server was this player's
-- empty or partial copy, which replaced the save's table on the server and, laid over the store
-- when it came, on the client too; in a multiplayer game every player heard every quest step
-- and sent their own whole quest table, overwriting each other. Filed one key at a time, two
-- writers only ever meet on the same key, and the later wins there alone.
local M = { channel = "A11yKnowledge", VAR = "A11yKnowledge" }
M.MOD = (type(ModuleUUID) == "string" and ModuleUUID) or "0541fc3e-d292-4ff9-b352-9e3ab8b09a82"
-- The stores a client may write, and how deep a path may go.
M.STORES = { objects = true, marks = true, seen = true, levels = true, places = true, regions = true,
    wayBack = true, follow = true, quests = true, explored = true, imported = true }
M.DEPTH = 4
M.SEND_MS = 1000         -- a client's batch goes at most this often
M.HELLO_MS = 5000        -- the whole store is asked again while it has not come
M.HELLO_TRIES = 12       -- after a minute of asking, ask only every HELLO_SLOW_MS, and say so once
M.HELLO_SLOW_MS = 60000
M.PIECE = 400000         -- bytes per piece of the whole store and per batch, far below the limit
M.LIMIT = 1000000        -- the extender drops a message of 0xff000 bytes or more (ExtenderNet.h)

local function soft(fn, ...)
    local ok, value = pcall(fn, ...)
    if ok then return value end
end
local function clock() return soft(function() return Ext.Utils.MonotonicTime() end) or 0 end
local function say(text) soft(function() Ext.Utils.Print("[a11y] knowledge: " .. text) end) end
local function warn(text) soft(function() Ext.Utils.PrintWarning("[a11y] knowledge: " .. text) end) end
local function stringify(v) return soft(function() return Ext.Json.Stringify(v) end) end
local function named(path)
    local parts = {}
    for i, key in ipairs(type(path) == "table" and path or {}) do parts[i] = tostring(key) end
    return table.concat(parts, "/")
end

local function validPath(path)
    if type(path) ~= "table" or #path < 1 or #path > M.DEPTH or not M.STORES[path[1]] then return false end
    for i = 1, #path do
        local key = path[i]
        if type(key) ~= "string" and type(key) ~= "number" then return false end
    end
    return true
end
-- Copy src into dst in place: tables the layer already holds stay the tables it holds.
local function mergeInto(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" and type(dst[k]) == "table" then mergeInto(dst[k], v)
        elseif type(v) == "table" then local t = {}; mergeInto(t, v); dst[k] = t
        else dst[k] = v end
    end
end
local function apply(root, path, value)
    local t = root
    for i = 1, #path - 1 do
        local key = path[i]
        if type(t[key]) ~= "table" then t[key] = {} end
        t = t[key]
    end
    local last = path[#path]
    if type(value) == "table" then
        local copy = {}; mergeInto(copy, value); t[last] = copy
    else
        t[last] = value
    end
end
M.apply = apply

-- Entries waiting to go, one per path (2026-12-20). The first version kept every entry ever
-- filed while the store was on its way, and a host without the server half never answered, so
-- that list grew for as long as the game ran. Kept by path, a newer entry takes the place of
-- an older one at the same path and moves to the end, so the order a parent and its child were
-- filed in still holds; the queue can never hold more than the store itself.
local function pathKey(path)
    local parts = {}
    for i = 1, #path do parts[i] = (type(path[i]) == "number" and "#" or "$") .. tostring(path[i]) end
    return table.concat(parts, "\1")
end
local function queue() return { list = {}, at = {}, live = 0 } end
local function entries(q)
    local out = {}
    for _, entry in ipairs(q.list) do if entry then out[#out + 1] = entry end end
    return out
end
local function enqueue(q, entry)
    local key = pathKey(entry.path)
    local old = q.at[key]
    if old then q.list[old] = false; q.live = q.live - 1 end
    q.list[#q.list + 1] = entry
    q.at[key] = #q.list
    q.live = q.live + 1
    if #q.list > 64 and q.live * 2 < #q.list then
        local live = entries(q)
        q.list, q.at = {}, {}
        for i, e in ipairs(live) do q.list[i] = e; q.at[pathKey(e.path)] = i end
    end
end
-- Entries older than everything held: put first, and dropped where a newer one is held.
local function enqueueOlder(q, list)
    local fresh = queue()
    for _, entry in ipairs(list) do enqueue(fresh, entry) end
    for _, entry in ipairs(entries(q)) do enqueue(fresh, entry) end
    q.list, q.at, q.live = fresh.list, fresh.at, fresh.live
end

-- Client --------------------------------------------------------------------------------------
M.data = {}
M.pending = queue()
M.sinceHello = queue()
M.ready = false
M.token = nil
M.asked = 0

--- The table at a path, made empty when it is not there yet (made here only, not sent).
function M.get(...)
    local t = M.data
    for i = 1, select("#", ...) do
        local key = select(i, ...)
        if type(t[key]) ~= "table" then t[key] = {} end
        t = t[key]
    end
    return t
end

--- File one entry: kept here at once, sent with the next batch.
---
--- The one way into the store from this computer: anything brought in from elsewhere later (the
--- old files in Script Extender/A11y, if they are ever read once more) comes through here too.
function M.set(path, value)
    if not validPath(path) then return false end
    apply(M.data, path, value)
    local entry = { path = path, value = value }
    enqueue(M.pending, entry)
    if not M.ready then enqueue(M.sinceHello, entry) end
    return true
end

--- What is filed and not yet sent, oldest first.
function M.unsent() return entries(M.pending) end

local function post(msg)
    local body = stringify(msg)
    return body ~= nil and soft(function() Ext.Net.PostMessageToServer(M.channel, body); return true end) == true
end

--- Send what is pending, at most once in SEND_MS unless forced.
---
--- In messages below PIECE (2026-12-20). The extender drops a message at its limit with a line
--- in its own log and returns as if it had been sent, so one large batch - the first seconds of
--- a level, every object and every place - was lost whole and never tried again. And an entry
--- JSON cannot take (a value of a kind it does not write) made every batch fail to stringify,
--- so nothing was sent again until the game closed. Each entry is now written on its own first:
--- one that cannot be is dropped with its path named, the others go.
function M.flush(force)
    if M.pending.live == 0 then return end
    local now = clock()
    if not force and M.sentAt and now - M.sentAt < M.SEND_MS then return end
    local chunks, chunk, size = {}, {}, 0
    for _, entry in ipairs(entries(M.pending)) do
        local body = stringify(entry)
        if body == nil then
            warn("an entry at " .. named(entry.path) .. " cannot be written as JSON and is dropped")
        elseif #body >= M.LIMIT then
            warn("an entry at " .. named(entry.path) .. " is " .. #body .. " bytes, over the message limit, and is dropped")
        else
            if size + #body > M.PIECE and #chunk > 0 then chunks[#chunks + 1] = chunk; chunk, size = {}, 0 end
            chunk[#chunk + 1] = entry
            size = size + #body
        end
    end
    if #chunk > 0 then chunks[#chunks + 1] = chunk end
    for i, list in ipairs(chunks) do
        if not post({ cmd = "set", list = list, token = M.token }) then
            -- Not sent: this and the rest stay for the next time.
            local rest = queue()
            for j = i, #chunks do for _, entry in ipairs(chunks[j]) do enqueue(rest, entry) end end
            M.pending = rest
            return
        end
    end
    M.pending = queue()
    M.sentAt = now
    if M.importWaiting then M.importSent() end
end

function M.hello()
    M.helloAt = clock()
    M.asked = M.asked + 1
    if M.asked == M.HELLO_TRIES and not M.toldSilent then
        -- A host without the server half, or on a build before it, never answers (2026-12-20).
        -- What this player learns stays in this copy for this session; the asking goes on slowly.
        M.toldSilent = true
        warn("the save's store has not come after " .. M.HELLO_TRIES .. " questions; is the host's"
            .. " server half running? Asking every " .. math.floor(M.HELLO_SLOW_MS / 1000) .. " s now")
    end
    post({ cmd = "hello", token = M.token })
end

function M.onMessage(payload)
    local msg = type(payload) == "table" and payload or soft(function() return Ext.Json.Parse(payload) end)
    if type(msg) ~= "table" then return end
    if msg.cmd == "piece" then
        if type(msg.path) ~= "table" or not (#msg.path == 0 or validPath(msg.path)) then
            warn("a piece of the store at " .. named(msg.path) .. " has no place here and is not kept")
            return
        end
        -- A piece of the whole store: merged where the layer may already hold the table.
        local t = M.data
        for _, key in ipairs(msg.path) do
            if type(t[key]) ~= "table" then t[key] = {} end
            t = t[key]
        end
        if type(msg.values) == "table" then mergeInto(t, msg.values) end
    elseif msg.cmd == "ready" then
        -- What this player learnt while the store was on its way is newer than the save's copy.
        for _, entry in ipairs(entries(M.sinceHello)) do apply(M.data, entry.path, entry.value) end
        M.sinceHello = queue()
        M.ready, M.asked = true, 0
        M.importAsk, M.importTriedAt = true, nil
        M.importTick()
    elseif msg.cmd == "again" and msg.token == M.token then
        -- The server does not know this player (its Lua began again, 2026-12-20): the batch it
        -- refused comes back, goes first, and is sent again once the store has come anew.
        local back = {}
        for _, entry in ipairs(type(msg.list) == "table" and msg.list or {}) do
            if type(entry) == "table" and validPath(entry.path) then back[#back + 1] = entry end
        end
        enqueueOlder(M.pending, back)
        enqueueOlder(M.sinceHello, back)
        if M.ready then
            M.ready = false
            say("the server asked for a new hello; " .. #back .. " entries go again")
            M.hello()
        end
    elseif msg.cmd == "set" and msg.token ~= M.token and type(msg.list) == "table" then
        -- Another player's batch.
        for _, entry in ipairs(msg.list) do
            if type(entry) == "table" and validPath(entry.path) then apply(M.data, entry.path, entry.value) end
        end
    end
end

-- The old files, copied once into each save of a playthrough (2026-12-20) --------------------
-- Until this change every memory was a file in Script Extender/A11y on the player's computer.
-- So an update does not start everyone from nothing, the old files are copied into the save:
-- each save made before it takes them in, once, when it is loaded. A playthrough is the party's
-- avatar, as the old files were named (A11y/seen-<avatar>.json, quests-<avatar>,
-- way-back-<avatar>; the lowest UUID with the game's Avatar component): a save takes only its
-- own avatar's files, never another playthrough's. The first version copied every avatar's
-- files into whichever save loaded first, once per computer, so that save took another game's
-- sights, levels and last quest, and every later playthrough started empty (blindadventurer,
-- review of #11, 2026-12-21). The files kept per level or for the whole computer (the marks,
-- the remembered objects, the followed quests, the explored anchors, the oldest way-back.json)
-- were shown in every save before the update, so every playthrough takes them in. The retired
-- A11y/quest_state.json is never read: main stopped reading it on 2026-12-13, because it spoke
-- a quest of another save. What the save already holds wins. The files stay where they are;
-- the store itself says that it took them ("imported", by avatar), so the note is saved with the
-- entries or lost with them. The first version noted it in a file on the computer as soon as the
-- entries were sent: a player who died or quit before saving had lost them, and only the first
-- save loaded ever got them (blindadventurer, review of #11, 2026-12-22). This exists for the
-- update that brings the change, and can be deleted a couple of releases later, with its call in
-- onMessage, tick and flush.
M.IMPORT_TRY_MS = 1000   -- while a load has no avatar yet, asked again this often
local OLD_FIXED = { "quest-follow.json", "way-back.json", "explored.json" }
local function readOld(name)
    local body = soft(function() return Ext.IO.LoadFile("A11y/" .. name) end)
    if type(body) ~= "string" or body == "" then return nil end
    local t = soft(function() return Ext.Json.Parse(body) end)
    return type(t) == "table" and t or nil
end
local function oldFiles()
    local names, seen = {}, {}
    local function add(name)
        if type(name) == "string" and not seen[name] then seen[name] = true; names[#names + 1] = name end
    end
    local found = soft(function() return Ext.IO.FindFiles("A11y", "*.json") end)
    local n = soft(function() return #found end)
    -- The per-level and per-avatar files are found only by listing the folder.
    if n == nil then return nil end
    for i = 1, n do add(soft(function() return found[i] end)) end
    for _, name in ipairs(OLD_FIXED) do add(name) end
    return names
end
local function heldAt(path)
    local t = M.data
    for i = 1, #path do
        if type(t) ~= "table" then return nil end
        t = t[path[i]]
    end
    return t
end
--- The playthrough's key, as the old files were named: the lowest UUID carrying the game's
--- Avatar component, or nil while a load is still building the party.
function M.avatarKey()
    local ids = {}
    local found = soft(function() return Ext.Entity.GetAllEntitiesWithComponent("Avatar") end)
    for _, e in ipairs(type(found) == "table" and found or {}) do
        local id = soft(function() return e.Uuid.EntityUuid end)
        if id ~= nil then ids[#ids + 1] = tostring(id) end
    end
    table.sort(ids)
    return ids[1]
end
--- Every old file of this avatar, and the ones kept for every save, as entries of the store,
--- counted by kind.
function M.oldEntries(avatar)
    local out = {}
    local function add(kind, path, value)
        if value == nil or not validPath(path) then return end
        out[#out + 1] = { kind = kind, path = path, value = value }
    end
    local function keys(kind, store, t)
        for k, v in pairs(type(t) == "table" and t or {}) do if v then add(kind, { store, tostring(k) }, true) end end
    end
    local files, names = 0, oldFiles()
    if names == nil then return nil end
    for _, name in ipairs(names) do
        local level = name:match("^marks%-(.+)%.json$")
        local seenOf = name:match("^seen%-(.+)%.json$")
        local wayOf = name:match("^way%-back%-(.+)%.json$")
        local questsOf = name:match("^quests%-(.+)%.json$")
        local isAvatar = seenOf and seenOf:match("^%x+%-%x+%-%x+%-%x+%-%x+$") ~= nil
        -- Another playthrough's files are not this save's.
        local mine = (questsOf == nil or questsOf == avatar) and (wayOf == nil or wayOf == avatar)
            and (not isAvatar or seenOf == avatar)
        -- Only the memory's own files are read; settings and logs beside them are not.
        local ours = mine and (level or seenOf or wayOf or questsOf or name == "quest-follow.json"
            or name == "way-back.json" or name == "explored.json")
        local t = ours and readOld(name) or nil
        if t then files = files + 1 end
        if not t then
        elseif level then
            -- {next, rows = {{id = "mark/3", name, position}}}: each its own row, numbered as it was.
            for i, row in pairs(type(t.rows) == "table" and t.rows or {}) do
                if type(row) == "table" and type(row.position) == "table" then
                    local number = tonumber(row.number) or tonumber(type(row.id) == "string" and row.id:match("^mark/(%d+)$")) or i
                    local id = "mark/" .. tostring(number) .. "-old"
                    add("marks", { "marks", level, "rows", id }, { id = id, number = number, name = row.name, position = row.position })
                end
            end
        elseif isAvatar then
            -- Per avatar: everything in sight, the levels, places and islands stood in.
            keys("seen", "seen", t.rows); keys("levels", "levels", t.levels)
            keys("places", "places", t.places); keys("regions", "regions", t.regions)
        elseif seenOf then
            -- Per level: the remembered objects, by id.
            for id, row in pairs(type(t.rows) == "table" and t.rows or {}) do
                if type(row) == "table" then add("objects", { "objects", seenOf, "rows", tostring(id) }, row) end
            end
        elseif questsOf then
            for key, entry in pairs(type(t.quests) == "table" and t.quests or {}) do
                if type(entry) == "table" then add("quests", { "quests", "quests", tostring(key) }, entry) end
            end
            if type(t.last) == "string" then add("quests", { "quests", "last" }, t.last) end
        elseif name == "quest-follow.json" then
            keys("follow", "follow", t.quests)
        elseif wayOf then
            -- Per playthrough: {level = {island = {row, source}}}.
            for lvl, islands in pairs(t) do
                for island, back in pairs(type(islands) == "table" and islands or {}) do
                    if type(back) == "table" and type(back.row) == "number" then
                        add("wayBack", { "wayBack", tostring(lvl), tostring(island) }, { row = back.row, source = back.source })
                    end
                end
            end
        elseif name == "way-back.json" then
            -- The oldest: one door per level, with its island.
            for lvl, back in pairs(t) do
                if type(back) == "table" and back.region ~= nil and type(back.row) == "number" then
                    add("wayBack", { "wayBack", tostring(lvl), tostring(back.region) }, { row = back.row, source = back.source })
                end
            end
        elseif name == "explored.json" then
            keys("explored", "explored", t)
        end
    end
    return out, files
end
--- Copy this playthrough's old files into the save, if the save has not taken them yet.
--- Only the host's computer copies: a guest's files were kept in the guest's own games, never in
--- the save the host has loaded (review of the multiplayer branch, 2026-12-20). A guest's files
--- stay unread, for the guest's own next game as host or alone.
--- Answers true once settled for this load (copied, already taken, or a guest), false while the
--- avatar or the folder cannot be read yet, to be asked again.
function M.importOld()
    local host = soft(function() return Ext.Net.IsHost() end)
    if host == false then
        say("the old files on this computer are not copied: this computer is a guest in another player's game")
        return true
    end
    local avatar = M.avatarKey()
    if avatar == nil then return false end
    if heldAt({ "imported", avatar }) then return true end
    local list, files = M.oldEntries(avatar)
    if list == nil then
        if not M.importListWarned then
            M.importListWarned = true
            warn("the folder A11y cannot be listed (Ext.IO.FindFiles); the old files are not copied yet, and are asked for again")
        end
        return false
    end
    local counts, total = {}, 0
    for _, entry in ipairs(list) do
        if heldAt(entry.path) == nil and M.set(entry.path, entry.value) then
            counts[entry.kind] = (counts[entry.kind] or 0) + 1
            total = total + 1
        end
    end
    -- Last, so it never reaches the save without the entries before it.
    M.set({ "imported", avatar }, true)
    M.importTotal, M.importWaiting = total, true
    local parts = {}
    for kind, n in pairs(counts) do parts[#parts + 1] = kind .. " " .. n end
    table.sort(parts)
    say("the old files on this computer for avatar " .. avatar .. ": " .. files .. " read, " .. total
        .. " entries copied into this save" .. (#parts > 0 and (" (" .. table.concat(parts, ", ") .. ")") or ""))
    M.flush(true)
    return true
end
--- The import's entries are sent: the player is told once.
function M.importSent()
    M.importWaiting = false
    if (M.importTotal or 0) > 0 then
        local text = (_G.Lang and _G.Lang.t("KnowledgeImported", "Memory from before the update copied into this save"))
            or "Memory from before the update copied into this save"
        soft(function() _G.A11y.say(text, false) end)
    end
end
-- Asked after each store that arrives, until this load's avatar can be read.
function M.importTick()
    if not M.importAsk or not M.ready then return end
    local now = clock()
    if M.importTriedAt and now - M.importTriedAt < M.IMPORT_TRY_MS then return end
    M.importTriedAt = now
    if soft(M.importOld) ~= false then M.importAsk = false end
end

function M.tick()
    M.flush()
    M.importTick()
    if not M.ready then
        local wait = M.asked >= M.HELLO_TRIES and M.HELLO_SLOW_MS or M.HELLO_MS
        if not M.helloAt or clock() - M.helloAt >= wait then M.hello() end
    end
end

function M.start()
    M.token = M.token or (tostring(clock()) .. "-" .. tostring(math.random(1, 1e9)))
    if _G.A11Y_KNOWLEDGE_NET then soft(function() Ext.Events.NetMessage:Unsubscribe(_G.A11Y_KNOWLEDGE_NET) end) end
    if _G.A11Y_KNOWLEDGE_TICK then soft(function() Ext.Events.Tick:Unsubscribe(_G.A11Y_KNOWLEDGE_TICK) end) end
    if _G.A11Y_KNOWLEDGE_STATE then soft(function() Ext.Events.GameStateChanged:Unsubscribe(_G.A11Y_KNOWLEDGE_STATE) end) end
    _G.A11Y_KNOWLEDGE_NET = Ext.Events.NetMessage:Subscribe(function(e)
        if soft(function() return e.Channel end) ~= M.channel then return end
        M.onMessage(soft(function() return e.Payload end))
    end)
    _G.A11Y_KNOWLEDGE_TICK = Ext.Events.Tick:Subscribe(function() soft(M.tick) end)
    -- A save or a load: what waits for the next second goes now (2026-12-20), as the log's
    -- buffer does (a11y-log). Whether a batch sent as the client enters "Save" reaches the
    -- server before it writes the file only the game can tell.
    _G.A11Y_KNOWLEDGE_STATE = soft(function()
        return Ext.Events.GameStateChanged:Subscribe(function() soft(M.flush, true) end)
    end)
    M.hello()
    return true
end
-- The off switch (review of the multiplayer branch, 2026-12-20): a layer switched off asks the
-- server nothing. What is still waiting goes first, so the save keeps it; started again, the
-- client asks for the whole store anew, which holds what others learnt in the meantime.
function M.stop()
    M.flush(true)
    if _G.A11Y_KNOWLEDGE_NET then soft(function() Ext.Events.NetMessage:Unsubscribe(_G.A11Y_KNOWLEDGE_NET) end) end
    if _G.A11Y_KNOWLEDGE_TICK then soft(function() Ext.Events.Tick:Unsubscribe(_G.A11Y_KNOWLEDGE_TICK) end) end
    _G.A11Y_KNOWLEDGE_NET, _G.A11Y_KNOWLEDGE_TICK = nil, nil
    M.ready = false
end

-- Server --------------------------------------------------------------------------------------
--- Registered while the module loads: the extender reads a mod variable out of the save only
--- when it is known before the session loads. On the server only, and persistent.
function M.register()
    return soft(function()
        Ext.Vars.RegisterModVariable(M.MOD, M.VAR, { Server = true, Client = false, Persistent = true })
        return true
    end) == true
end

local function vars() return soft(function() return Ext.Vars.GetModVariables(M.MOD) end) end
function M.store()
    if M.saved == nil then
        local held = soft(function() return vars()[M.VAR] end)
        M.saved = {}
        if type(held) == "table" then mergeInto(M.saved, held) end
    end
    return M.saved
end
function M.write()
    local v = vars()
    if not v then return false end
    return soft(function() v[M.VAR] = M.saved; return true end) == true
end
--- Write the variable if a batch changed the store since the last write: only as the server's
--- game state turns to Save, or the session goes.
---
--- An assigned table is turned into JSON whole on the next tick (CachedModVariableManager::Flush
--- from State::OnUpdate; a table always counts as changed, LikelyChanged). The first version
--- assigned it after every batch, the second once a second, and with a store of 775 kB
--- (2026-12-21) that was all of it, every second something was learnt, for a value nothing reads
--- before the save: it reaches the disk with the save file alone, and after a crash the game is
--- back at that save too. The extender turns a changed variable into JSON before it writes the
--- save (SavegameVisit flushes the cache first). The size is logged here and as the save is read
--- (sessionLoaded): the two differ if the state came too late for the save.
function M.writeDue(why)
    if not M.dirty then return end
    if not M.write() then
        if not M.writeWarned then M.writeWarned = true; warn("the save's store could not be written") end
        return
    end
    M.dirty = false
    say("the save's store written as the game turned to " .. why .. " (" .. #(stringify(M.saved) or "") .. " bytes)")
end

-- Sends one message to one player, unless it cannot be written or is too large to go: the
-- extender drops a message at its limit with a line in its own log and no error (Net.inl
-- BuildMessage), so the size is checked here and the loss named in ours.
local function send(user, msg, path)
    local body = stringify(msg)
    if body == nil then
        warn("the store at " .. named(path) .. " cannot be written as JSON and is not sent")
        return 0
    end
    if #body >= M.LIMIT then
        warn("the store at " .. named(path) .. " is " .. #body .. " bytes, over the message limit, and is not sent")
        return 0
    end
    soft(function() Ext.Net.PostMessageToUser(user, M.channel, body) end)
    return #body
end
-- About how many bytes of JSON a value takes, every table's size kept in sizes: worked out
-- once for the whole store (2026-12-20; the first version turned each table into JSON again at
-- every level it went down, and counted a plain value as its key alone).
local function sizeOf(v, sizes)
    if type(v) ~= "table" then return #tostring(v) + 2 end
    local n = 2
    for k, x in pairs(v) do n = n + #tostring(k) + 4 + sizeOf(x, sizes) end
    sizes[v] = n
    return n
end
-- The whole store to one player, in pieces: a table too large for one message is sent key by
-- key, its plain values gathered into pieces and its tables sent the same way. A table at the
-- deepest path a client takes (DEPTH) is one entry and goes whole: a path one longer would be
-- refused there (2026-12-20: it was, in silence).
local function sendTable(user, path, t, sizes)
    if sizes[t] <= M.PIECE or #path >= M.DEPTH then return send(user, { cmd = "piece", path = path, values = t }, path) end
    local piece, size, sent = {}, 0, 0
    for k, v in pairs(t) do
        local child = {}
        for i, key in ipairs(path) do child[i] = key end
        child[#child + 1] = k
        if type(v) == "table" then
            sent = sent + sendTable(user, child, v, sizes)
        else
            local n = #tostring(k) + 4 + sizeOf(v, sizes)
            if size + n > M.PIECE and next(piece) then
                sent = sent + send(user, { cmd = "piece", path = path, values = piece }, path); piece, size = {}, 0
            end
            piece[k] = v; size = size + n
        end
    end
    if next(piece) then sent = sent + send(user, { cmd = "piece", path = path, values = piece }, path) end
    return sent
end
local function sendStore(user, store)
    local sizes = {}
    sizeOf(store, sizes)
    return sendTable(user, {}, store, sizes)
end

-- The save's variable is read only once the session has loaded. Before the session loads the
-- extender does not know the module (ModVariableManager::OnSessionLoading builds the index of
-- loaded modules; GetModVariables before that fails "Module ... is not loaded"), and the save's
-- values arrive only when the save file is read (ModVariableManager::SavegameVisit empties every
-- mod's variables, ClearVars, and fills them from the file), between the two and SessionLoaded.
-- A client's first question can arrive before that, and a store read then was empty, kept, and
-- written back over the save's (heard 2026-12-19: 56 bytes after a reload). The first version
-- said the extender empties the variables as the session starts loading
-- (ExtensionStateBase::OnGameSessionLoading); it rebuilds the module index there, and the
-- emptying is the save's read (review of the multiplayer branch, 2026-12-20). Until then
-- questions and batches wait, in order, and a player asking again while waiting is answered once.
M.loaded = false
M.waiting = {}
M.waitingHello = {}
-- The players that said hello to this server's Lua, by token: only their batches are filed.
M.hellos = {}
local function running()
    return soft(function() return Ext.Utils.GetGameState() end) == "Running"
end
function M.sessionLoaded()
    M.saved, M.loaded = nil, true
    local waiting = M.waiting
    M.waiting, M.waitingHello = {}, {}
    local held = M.store()
    local bytes = #(stringify(held) or "")
    say("the save's store read after loading (" .. bytes .. " bytes), " .. #waiting .. " waiting")
    for _, w in ipairs(waiting) do M.serve(w.user, w.msg) end
end

function M.serve(user, payload)
    local msg = type(payload) == "table" and payload or soft(function() return Ext.Json.Parse(payload) end)
    if type(msg) ~= "table" or user == nil then return end
    if not M.loaded then
        if not running() then
            local again = msg.cmd == "hello" and tostring(user) .. "/" .. tostring(msg.token)
            if again and M.waitingHello[again] then return end
            if again then M.waitingHello[again] = true end
            M.waiting[#M.waiting + 1] = { user = user, msg = msg }
            return
        end
        M.loaded = true
    end
    if msg.cmd == "hello" then
        if msg.token ~= nil then M.hellos[msg.token] = true end
        local bytes = sendStore(user, M.store())
        send(user, { cmd = "ready" })
        say("the save's store sent to player " .. tostring(user) .. " (" .. bytes .. " bytes)")
    elseif msg.cmd == "set" and type(msg.list) == "table" then
        -- Only from a player that said hello to this Lua (2026-12-20). A batch sent in the last
        -- second of one session arrived in the next, after a load, and was filed into the newly
        -- loaded save: a client's Lua begins again with the load too and says hello under a new
        -- token, so a token this server has not heard is from before. Refused, it goes back to
        -- the sender; a client still holding that token (only this Lua began again) sends it
        -- once more after a new hello, and a client that began again does not know the token.
        if msg.token == nil or not M.hellos[msg.token] then
            say("a batch of " .. #msg.list .. " entries from player " .. tostring(user)
                .. " under a token this session has not heard is not filed")
            send(user, { cmd = "again", token = msg.token, list = msg.list })
            return
        end
        local store, kept = M.store(), {}
        for _, entry in ipairs(msg.list) do
            if type(entry) == "table" and validPath(entry.path) then
                apply(store, entry.path, entry.value)
                kept[#kept + 1] = entry
            end
        end
        if #kept == 0 then return end
        M.dirty = true
        if not M.filedOnce then
            M.filedOnce = true
            local bytes = #(stringify(store) or "")
            say("first batch from player " .. tostring(user) .. " filed (" .. #kept
                .. " entries), the save's store is " .. bytes .. " bytes")
        end
        local body = stringify({ cmd = "set", list = kept, token = msg.token })
        if body then soft(function() Ext.Net.BroadcastMessage(M.channel, body) end) end
    end
end

--- The server's game state changed: before a save, and before the session goes, write.
function M.stateChanged(to)
    if to == "Save" or to == "UnloadSession" then M.writeDue(to) end
end

function M.listen()
    if _G.A11Y_KNOWLEDGE_LOADED then soft(function() Ext.Events.SessionLoaded:Unsubscribe(_G.A11Y_KNOWLEDGE_LOADED) end) end
    _G.A11Y_KNOWLEDGE_LOADED = soft(function() return Ext.Events.SessionLoaded:Subscribe(function() M.sessionLoaded() end) end)
    -- Loaded again into a running game (a Lua push): the session is there already.
    if running() then M.loaded = true end
    if _G.A11Y_KNOWLEDGE_SERVER_STATE then
        soft(function() Ext.Events.GameStateChanged:Unsubscribe(_G.A11Y_KNOWLEDGE_SERVER_STATE) end)
    end
    -- The state is an extender enum: its name through tostring, never compared with a string.
    _G.A11Y_KNOWLEDGE_SERVER_STATE = soft(function()
        return Ext.Events.GameStateChanged:Subscribe(function(e)
            soft(M.stateChanged, soft(function() return tostring(e.ToState) end))
        end)
    end)
    if _G.A11Y_KNOWLEDGE_SERVER then soft(function() Ext.Events.NetMessage:Unsubscribe(_G.A11Y_KNOWLEDGE_SERVER) end) end
    _G.A11Y_KNOWLEDGE_SERVER = Ext.Events.NetMessage:Subscribe(function(e)
        if soft(function() return e.Channel end) ~= M.channel then return end
        M.serve(soft(function() return e.UserID end), soft(function() return e.Payload end))
    end)
    return _G.A11Y_KNOWLEDGE_SERVER ~= nil
end

return M
