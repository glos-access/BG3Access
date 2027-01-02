-- Load for the path search of the running test game: does the search of the mod meet the game's own? (notes/macos-port.md, "The tick")
--   python3 probes/macos/console.py lua "$(sed 's/--.*//' probes/macos/path-stress.lua | tr '\n' ' ')" 2     starts it; the same again stops it
-- Every tick PER searches from the character to points around it, as h.path does, and always WAITING of the kind the game gives its
-- worker thread, as it does for creatures that walk. A line "[stress]" every ten seconds.
local PER, WAITING = 6, 6
if _G.PATH_STRESS then Ext.Events.Tick:Unsubscribe(_G.PATH_STRESS) _G.PATH_STRESS = nil Ext.Utils.Print("[stress] off") return end
local n, found, open, answered = 0, 0, 0, 0
local began, said = Ext.Utils.MonotonicTime(), Ext.Utils.MonotonicTime()
local function set(path) path.CanUseLadders = true path.IsBidirectionalSearch = true path.SearchHorizon2 = 0 path.SearchHorizon = 32000 path.CloseEnoughMin = 0 path.CloseEnoughMax = 3 end
_G.PATH_STRESS = Ext.Events.Tick:Subscribe(function()
    local me = Ext.Entity.GetAllEntitiesWithComponent("ClientControl")[1]
    if not me or not me.Transform then return end
    local at = me.Transform.Transform.Translate
    local function near(far) local a, r = math.random() * 6.2832, 3 + math.random() * far return { at[1] + math.sin(a) * r, at[2], at[3] + math.cos(a) * r } end
    while open < WAITING do
        local path = Ext.Level.BeginPathfinding(me, near(60), function() open = open - 1 answered = answered + 1 end)
        if not path then break end
        set(path) open = open + 1
    end
    for _ = 1, PER do
        local path = Ext.Level.BeginPathfindingImmediate(me, near(30))
        if path then
            set(path)
            n = n + 1 if Ext.Level.FindPath(path) then found = found + 1 end
            Ext.Level.ReleasePath(path)
        end
    end
    local now = Ext.Utils.MonotonicTime()
    if now - said > 10000 then said = now Ext.Utils.Print(string.format("[stress] %d searches, %d found, %d by the worker, %d s", n, found, answered, (now - began) // 1000)) end
end)
Ext.Utils.Print("[stress] on")
