local root = assert(arg[1])
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Notices = assert(loadfile(root .. "/lua/a11y-notices.lua"))()
-- The words over the characters' heads (a11y-notices), with objects that behave as the game's do.
-- The shape is OverheadInfo.xaml's: one presenter per character on an ls:LocalPlayerEntityOverheads,
-- its EntityOverheads.TargetObject the character ("ls.Character.Name" in the logs of 2026-12), and in
-- it one presenter per ls:OverheadMessage (OverheadPassives.xaml, TextTemplate: Type, Text,
-- TextAnimation). The enum's name and labels are those the triggers there compare with.
local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local canvas = game.view("Canvas")
Ext = { Graph = game.graph(function() return canvas end), Loca = { GetTranslatedString = function(handle) return handle end } }
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()

local function enum(name, label) return game.enum("ls::" .. name, "ls::" .. name .. "::" .. label, 0) end
local function word(text, crossed, kind)
    return game.view("ContentPresenter", { DataContext = game.view("ls.OverheadMessage", {
        Type = enum("OverheadMessageType", kind or "Status"), Text = text,
        TextAnimation = enum("OverheadTextAnimation", crossed and "Strikethrough" or "None") }) },
        { game.view("Grid", {}, { game.view("TextBlock", { Name = "TextContent", Text = text }) }) })
end
local function head(name, ...)
    return game.view("ContentPresenter", { DataContext = game.view("ls.LocalPlayerEntityOverheads", {
        EntityOverheads = game.view("ls.EntityOverheads", { TargetObject = game.view("ls.Character", { Name = name }) }) }) },
        { game.view("Canvas", {}, { game.view("ItemsControl", {}, { ... }) }) })
end
-- A roll over a head (OverheadPassives.xaml, Overhead.PassiveRoll: Type, Finished, Successful).
local function roll(kind, success, ...)
    local texts = {}
    for i, text in ipairs({ ... }) do texts[i] = game.view("TextBlock", { Text = text }) end
    return game.view("ContentPresenter", { DataContext = game.view("ls.OverheadPassiveRoll", {
        Type = enum("OverheadPassiveRollType", kind), Finished = true, Successful = success }) }, { game.view("Grid", {}, texts) })
end
local heads = game.view("ItemsControl")
canvas.children = { game.view("ls.UIWidget", { Name = "OverheadInfo", ContextName = "Overheads",
    DataContext = game.view("ls.DCOverheads", { CurrentPlayer = game.view("Player", {
        UIOptions = game.view("ls.UIOptions", { ShowSubtitles = true }) }) }) }, { heads }) }

local now, spoken = 0, {}
local notices = Notices.new({ ui = Host.ui, time = function() return now end, sentences = Host.sentences,
    log = function(line) if not tostring(line):find("[notices]", 1, true) then error(line, 0) end end,
    speak = function(line) spoken[#spoken + 1] = line end,
    root = function() return Ext.Graph.GetRoot() end, available = function() return true end })
-- What one look at the heads says, "" for nothing.
local function look(...)
    heads.children = { ... }
    now, spoken = now + 300, {}
    game.update(notices.tick)
    return table.concat(spoken, " | ")
end

check(look(head("Shadowheart", word("Guidance"))) == "Shadowheart: Guidance", "an effect names whom it comes to")
check(look(head("Shadowheart", word("Guidance"))) == "", "and is said once while it shows")
check(look() == "" and look(head("Shadowheart", word("Guidance", true))) == "Shadowheart: Guidance ended",
    "an effect the game crosses out says that it ended, and for whom")
look()
-- Heard 2026-12-26 as one bare "Schläft" for three goblin children.
check(look(head("Zanna", word("Asleep", true)), head("Klaw", word("Asleep", true))) == "Zanna: Asleep ended. Klaw: Asleep ended",
    "the same word over two characters is said for both: " .. table.concat(spoken, " | "))
look()
check(look(head("Wyll", word("Bless", true), word("Bless"))) == "Wyll: Bless ended. Wyll: Bless",
    "an effect ending and coming again at once says both: " .. table.concat(spoken, " | "))
look()
check(look(head(game.none, word("Guidance", true))) == "Guidance ended", "without a readable name the end is still said")
look()
-- What must stay: barks are talk, without a name of ours.
check(look(head("Zanna", word("Go away!", false, "DialogueNPC"))) == "Go away!", "a bark is said as it stands")
look()

-- In a fight the combat log's own line is said and the word over the head is not, whichever of the
-- two readers looks first. The log's lines and kinds are those of the combat trace of 2026-12-11
-- (ls.VMStatusAddedEntry, ls.VMStatusRemovedEntry, ls.VMHitFailedEntry); the fight is the real module.
do
    local log = { lines = {}, kinds = {} }
    local clock, inCombat = 0, true
    local core = assert(loadfile(root .. "/lua/a11y-combat.lua"))().new({
        time = function() return clock end,
        translate = function(_, fallback) return fallback end,
        format = function(_, fallback, ...) return string.format(fallback, ...) end,
        speak = function(line) spoken[#spoken + 1] = line end,
        state = function() return { inCombat = inCombat, acting = {}, resources = {} } end,
        armed = function() end, preview = function() end, party = function() return {} end,
        logSince = function(seen)
            if log.hidden then return nil end
            local lines, kinds = {}, {}
            for i = (seen or #log.lines) + 1, #log.lines do lines[#lines + 1], kinds[#kinds + 1] = log.lines[i], log.kinds[i] end
            return #log.lines, lines, kinds
        end })
    local combat = core
    local fought = Notices.new({ ui = Host.ui, time = function() return clock * 1000 end, sentences = Host.sentences,
        log = function(line) if not tostring(line):find("[notices]", 1, true) then error(line, 0) end end,
        speak = function(line) spoken[#spoken + 1] = line end, combat = function() return combat end,
        root = function() return Ext.Graph.GetRoot() end, available = function() return true end })
    local function add(kind, line) log.lines[#log.lines + 1], log.kinds[#log.kinds + 1] = line, "ls.VM" .. kind .. "Entry" end
    -- Time passes in frames; the log is read every 0.2 s and the heads every 0.25 s.
    local function run(seconds)
        spoken = {}
        for _ = 1, math.floor(seconds / 0.02 + 0.5) do
            clock = clock + 0.02
            core.tick()
            game.update(fought.tick)
        end
        return table.concat(spoken, " | ")
    end
    local function clear() heads.children = {}; run(1) end
    run(1)

    -- The two polls stand differently each time, so both orders come up.
    local first = { log = 0, head = 0 }
    for step = 1, 20 do
        run(0.02 * step)
        add("StatusAdded", "Astarion received condition: Bless.")
        heads.children = { head("Astarion", word("Bless")) }
        spoken = {}
        local logAt, headAt
        for frame = 1, 30 do
            local reads, scan = core.logRead, fought.lastScan
            clock = clock + 0.02; core.tick(); game.update(fought.tick)
            if not logAt and core.logRead > reads then logAt = frame end
            if not headAt and fought.lastScan > scan then headAt = frame end
        end
        if logAt < headAt then first.log = first.log + 1 elseif headAt < logAt then first.head = first.head + 1 end
        check(table.concat(spoken, " | ") == "Astarion received condition: Bless.",
            "an effect the log tells is said once: " .. table.concat(spoken, " | "))
        clear()
    end
    check(first.log > 0 and first.head > 0, "with the log first and with the head first")

    add("StatusRemoved", "Astarion lost condition: Bless.")
    heads.children = { head("Astarion", word("Bless", true)) }
    check(run(1) == "Astarion lost condition: Bless.", "so is its end: " .. table.concat(spoken, " | "))
    clear()
    -- The word first, the log's line a good fifth of a second after (2026-12-28, 529794.015 and .213).
    for step = 1, 10 do
        run(0.02 * step)
        heads.children = { head("Zurk", word("Dash", true)) }
        local before = run(0.24)
        add("StatusRemoved", "Zurk lost condition: Dash.")
        check(before == "" and run(1) == "Zurk lost condition: Dash.", "said once when the log comes after the word: " .. before .. " | " .. table.concat(spoken, " | "))
        clear()
    end
    add("HitFailed", "Wyll missed: Harpy.")
    heads.children = { head("Harpy", word("Miss!", false, "Default")) }
    check(run(1) == "Wyll missed: Harpy.", "and a miss: " .. table.concat(spoken, " | "))
    clear()

    -- What the log does not tell is heard from the head (the harpies' "Singend", 2026-12-27).
    heads.children = { head("Harpy", word("Singing")) }
    check(run(0.7) == "Harpy: Singing", "an effect without a line in the log is said from the head: " .. table.concat(spoken, " | "))
    clear()
    add("StatusAdded", "Gale received condition: Lured.")
    heads.children = { head("Wyll", word("Lured")) }
    check(run(1):find("Wyll: Lured", 1, true), "another's line does not stand for it: " .. table.concat(spoken, " | "))
    clear()
    add("StatusRemoved", "Wyll lost condition: Lured.")
    heads.children = { head("Wyll", word("Lured")) }
    check(run(1):find("Wyll: Lured", 1, true), "nor does the end of an effect for its coming: " .. table.concat(spoken, " | "))
    clear()
    -- A line whose word was off screen does not swallow a later one that has no line.
    add("StatusAdded", "Harpy received condition: Singing.")
    run(1)
    heads.children = { head("Harpy", word("Singing")) }
    check(run(1) == "Harpy: Singing", "an old line does not stand for a new word: " .. table.concat(spoken, " | "))
    clear()
    -- "Critical" is only over the head; the log's line says a miss like any other.
    add("HitFailed", "Vrak missed: Wyll.")
    heads.children = { head("Wyll", word("Critical Miss!", false, "Default")) }
    check(run(1):find("Wyll: Critical Miss!", 1, true), "a critical miss is said beside the log's line: " .. table.concat(spoken, " | "))
    clear()
    -- Saving throws: the log's sentence alone, whichever comes first (529798.274 and .374 of 2026-12-28,
    -- ls.VMHitResistedEntry), and the head where the log has none.
    for step = 1, 10 do
        run(0.02 * step)
        heads.children = { head("lenar", roll("SavingThrow", true, "Saving throw succeeded! (Stinging Hairs)")) }
        local before = run(0.1)
        add("HitResisted", "lenar succeeded a saving throw against: Stinging Hairs.")
        check(before == "" and run(1) == "lenar succeeded a saving throw against: Stinging Hairs.",
            "a saving throw is said once, by the log: " .. before .. " | " .. table.concat(spoken, " | "))
        clear()
    end
    heads.children = { head("lenar", roll("SavingThrow", true, "Saving throw succeeded! (Web)")) }
    check(run(1) == "lenar. Saving throw succeeded! (Web)", "one the log does not tell is heard from the head: " .. table.concat(spoken, " | "))
    clear()
    -- A death save by the head (531147.122, ls.VMRollFinishedEntry a moment after), before or after the log.
    local DEATH = "The Death Saving Throw saving throw of lenar failed."
    for step = 1, 10 do
        run(0.02 * step)
        if step % 2 == 0 then add("RollFinished", DEATH); run(0.06) end
        heads.children = { head("lenar", roll("DeathSavingThrow", false, "Death Saving Throw", "failed")) }
        local first = table.concat(spoken, " | ")
        if step % 2 == 1 then run(0.06); first = table.concat(spoken, " | "); add("RollFinished", DEATH) end
        local rest = run(1)
        check(first .. rest == "lenar. Death Saving Throw. failed", "a death save is said once, by the head: " .. first .. " | " .. rest)
        clear()
    end
    add("RollFinished", DEATH)
    check(run(1.5) == DEATH, "with no head to tell it, the log's sentence is said: " .. table.concat(spoken, " | "))
    -- Another roll of that kind in the log is not held back, and a check over a head stays.
    add("RollFinished", "lenar passed a Perception check.")
    heads.children = { head("Vrak", roll("SkillCheck", true, "Athletics succeeded")) }
    check(run(1):find("Vrak. Athletics succeeded", 1, true) and table.concat(spoken, " | "):find("lenar passed a Perception check.", 1, true),
        "other rolls are said as before: " .. table.concat(spoken, " | "))
    clear()
    log.hidden = true
    heads.children = { head("Harpy", word("Singing")) }
    check(run(1) == "Harpy: Singing", "with the log out of reach the head is said: " .. table.concat(spoken, " | "))
    log.hidden = nil
    clear()

    -- Out of a fight nothing waits: said in the look that sees it, with a line in the log or not.
    inCombat = false
    run(2)
    add("StatusAdded", "Astarion received condition: Bless.")
    heads.children = { head("Astarion", word("Bless")) }
    check(run(0.25) == "Astarion: Bless", "out of a fight the head is said as before: " .. table.concat(spoken, " | "))
    clear()
    heads.children = { head("lenar", roll("SavingThrow", true, "Saving throw succeeded! (Web)")) }
    check(run(0.25) == "lenar. Saving throw succeeded! (Web)", "and so is a saving throw")
    clear()
    combat = nil
    heads.children = { head("Astarion", word("Bless")) }
    check(run(0.25) == "Astarion: Bless", "and without the combat module")
end
print(string.format("%d notices checks passed", checks))
