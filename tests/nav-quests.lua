-- The quest store is kept in the save (a11y-knowledge, 2026-12-19): a quest heard in one save
-- must not be spoken after loading another, nor after loading an earlier save of the same game.
-- Until 2026-12-13 one file served every save; then one file per avatar, which an earlier save
-- of the same playthrough still shared.
local root = assert(arg[1])
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
_P = function() end
local files = {}
Ext = {
    IO = { LoadFile = function(path) return files[path] end, SaveFile = function(path, text) files[path] = text end },
    Utils = { MonotonicTime = function() return 0 end },
    Json = { Stringify = function(t) return t end, Parse = function(t) return t end },
    Net = { PostMessageToServer = function() end },
    Entity = { GetAllEntitiesWithComponent = function() return {} end },
}
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
-- A save, as the client holds it once the server sent it: the knowledge module's data.
local function loadSave(data)
    _G.Knowledge = assert(loadfile(root .. "/lua/a11y-knowledge.lua"))()
    _G.Knowledge.data = data or {}
end
local nav = assert(loadfile(root .. "/lua/a11y-nav.lua"))()
local function copy(t)
    if type(t) ~= "table" then return t end
    local out = {}; for k, v in pairs(t) do out[k] = copy(v) end; return out
end

-- A new game hears the escape quest.
loadSave()
local s = nav.questStoreLoad()
s.quests.TUT_Escape = { title = "Escape", tasks = { { handle = "hesc", text = "escape" } } }
s.last = "TUT_Escape"
nav.questStoreSave("TUT_Escape")
local sent = _G.Knowledge.unsent()
check(#sent == 2 and sent[1].path[2] == "last" and sent[2].path[2] == "quests" and sent[2].path[3] == "TUT_Escape",
    "the quest store goes to the save, one quest at a time")
check(next(files) == nil, "no file is written on this computer")
local early = copy(_G.Knowledge.data)

-- Much later in the same game: Gale's objective from far ahead.
s = nav.questStoreLoad()
s.quests.ORI_Avatar_Gale = { title = "Gale", tasks = { { handle = "hgale", text = "far ahead" } } }
s.last = "ORI_Avatar_Gale"
nav.questStoreSave("ORI_Avatar_Gale")
local late = copy(_G.Knowledge.data)

-- The earlier save: only what was heard by then.
loadSave(copy(early))
check(nav.questStoreLoad().last == "TUT_Escape", "an earlier save recalls its own last quest")
check(nav.questStoreLoad().quests.ORI_Avatar_Gale == nil, "an earlier save of the same game does not know a later quest")

-- Another game: nothing of this one.
loadSave()
check(next(nav.questStoreLoad().quests) == nil and nav.questStoreLoad().last == nil, "another save remembers no quest of this one")

-- The later save again: its quest is there.
loadSave(copy(late))
local q = nav.questStoreLoad().quests.ORI_Avatar_Gale
check(q and q.tasks[1].handle == "hgale" and nav.questStoreLoad().last == "ORI_Avatar_Gale", "the later save keeps its quest")
-- One quest at a time, never the whole table (review of the multiplayer branch, 2026-12-20):
-- filed before the save's store came, the whole table was this player's empty copy and replaced
-- the save's quests, and in a multiplayer game each player sent theirs over the others'.
loadSave()
_G.QuestData = { steps = { TUT_Escape = { { "Run", nil, "TUT_Escape_Run" } } }, obj = { TUT_Escape_Run = { nil, "hrun" } },
    q = { TUT_Escape = { nil } } }
check(nav.questStep("TUT_Escape", "Run"), "a quest step is filed")
for _, entry in ipairs(_G.Knowledge.unsent()) do
    check(#entry.path == 2 and entry.path[2] == "last" or #entry.path == 3 and entry.path[3] == "TUT_Escape",
        "a quest step sends only that quest and the last one heard")
end
local early2 = _G.Knowledge.unsent()
loadSave({ quests = { quests = { TUT_Other = { title = "Other", tasks = { { handle = "hother" } } } } } })
for _, entry in ipairs(early2) do _G.Knowledge.apply(_G.Knowledge.data, entry.path, entry.value) end
check(nav.questStoreLoad().quests.TUT_Other and nav.questStoreLoad().quests.TUT_Escape,
    "a quest filed before the store came sits beside the save's quests, it does not replace them")
-- A quest the journal finished is removed under its own key.
nav.questBook = { at = 1, title = "Other", tasks = {} }
nav.questFold()
local removed = false
for _, entry in ipairs(_G.Knowledge.unsent()) do
    if entry.path[3] == "TUT_Other" and entry.value == nil then removed = true end
end
check(removed and nav.questStoreLoad().quests.TUT_Other == nil and nav.questStoreLoad().quests.TUT_Escape,
    "a finished quest is removed by its key, the others stay")
-- The minimap is read from the data it binds, never walked (2026-12-21): the walk read every
-- element's whole property list once a second, and the map control's and a toggle's could not
-- be fetched. The region title is the place; the names the map writes (waypoints, ways out,
-- named places) are the marker labels; people and quest marks are not.
do
    local function object(values)
        return { GetAllProperties = function() return values end, GetProperty = function(_, name) return values[name] end }
    end
    Ext.Loca = { GetTranslatedString = function(h) return "Localized " .. h end }
    local markers = {
        object({ Type = "Waypoint", Name = "hruins" }),
        object({ Type = "Portal", Name = "hdoor" }),
        object({ Type = "LocationMarker", Name = "hgrove" }),
        object({ Type = "CharacterNeutral", Name = "hperson" }),
        object({ Type = "QuestMarker", Name = "hhelm" }),
    }
    local model = object({ CurrentPlayer = object({
        SelectedCharacter = object({ PlayerCharacterProperties = object({ CurrentSubregionName = "hbeach" }) }),
        WorldMap = object({ Markers = markers }) }) })
    local walked = false
    local node = { GetProperty = function(_, name) if name == "DataContext" then return model end end,
        GetAllProperties = function() walked = true; return {} end }
    _G.Pad = { findWidgets = function() return { { name = "Minimap", node = node, visible = true } } end,
        visibleScan = function() walked = true; return { texts = {} } end }
    local obj = nav.objective()
    check(not walked, "the minimap's widget tree is not walked")
    check(obj and obj.place == "Localized hbeach", "the region title is the place: " .. tostring(obj and obj.place))
    check(obj and #obj.markers == 3 and obj.markers[1] == "Localized hruins" and obj.markers[2] == "Localized hdoor"
        and obj.markers[3] == "Localized hgrove", "the waypoint, way out and named place are the map's labels, people and quest marks not")
    -- No minimap (a full-screen panel is up): the journal's task still answers.
    _G.Pad.findWidgets = function() return {} end
    check(nav.objective() == nil or #nav.objective().markers == 0, "without the minimap there are no labels")
    _G.Pad, Ext.Loca = nil, nil
end
print("Nav quests: " .. checks .. " quest store checks passed")
