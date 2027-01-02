local root = assert(arg[1])
local function module(name) return assert(loadfile(root .. "/lua/" .. name .. ".lua"))() end
_G.Reasons = module("a11y-reasons")
local Combat, Keys, Core, Audio = module("a11y-combat"), module("a11y-world-keys"), module("a11y-world"), module("a11y-world-audio")
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

-- A fake game: the state, the readied action and the preview are plain tables.
local function fixture(extra)
    local f = { clock = 0, spoken = {}, queued = {}, aimed = {}, used = {}, cancelled = 0, hud = 0,
        lines = {}, kinds = {}, logCount = 0, walks = {} }
    f.state = { inCombat = false, acting = {}, actor = { name = "Tav", health = { hp = 20, max = 30 } },
        resources = { action = 1, bonus = 1, reaction = 1, movement = 9 } }
    f.preview = { canExecute = true, hit = 85, base = 85, min = 2, max = 7, info = {},
        advantages = { "Hidden" }, disadvantages = {}, modifiers = {} }
    local host = {
        time = function() return f.clock end,
        translate = function(_, fallback) return fallback end,
        format = function(_, fallback, ...) return string.format(fallback, ...) end,
        speak = function(text, interrupt)
            f.spoken[#f.spoken + 1] = text
            if not interrupt then f.queued[#f.queued + 1] = text end
        end,
        state = function() return f.state end,
        order = function() return f.order or {} end,
        armed = function() return f.armed end,
        preview = function() return f.preview end,
        -- The game's preview task names whatever is aimed at, unless a test says otherwise.
        previewMatches = function(entity, spell) if f.taskMatch == nil then return true, spell, entity end; return f.taskMatch end,
        walkPreviewMatches = function(point) if f.walkMatch == nil then return true, "MoveTo", point end; return f.walkMatch end,
        aim = function(entity) f.aimed[#f.aimed + 1] = entity or false end,
        hover = function(entity) f.hovered = entity end,
        -- The click goes at once, unless a test holds it (f.clicks keeps the outcome's callback).
        useOn = function(entity, clicked)
            f.used[#f.used + 1] = entity
            if f.clicks then f.clicks[#f.clicks + 1] = clicked elseif clicked then clicked(true) end
            return true
        end,
        useAt = function(point, clicked)
            f.used[#f.used + 1] = point
            if f.clicks then f.clicks[#f.clicks + 1] = clicked elseif clicked then clicked(true) end
            return true
        end,
        previewWalk = function(point) f.walks[#f.walks + 1] = point or false end,
        cancel = function() f.cancelled = f.cancelled + 1; f.armed = nil; return true end,
        logSince = function(seen)
            local fresh, kinds = {}, {}
            if seen then for i = seen + 1, #f.lines do fresh[#fresh + 1] = f.lines[i]; kinds[#kinds + 1] = f.kinds[i] or "" end end
            return #f.lines, fresh, kinds
        end,
        party = function() return f.party end,
        danger = function() f.dangers = (f.dangers or 0) + 1; return f.walking == true end,
        whereIs = function(line) if line:find("^Statue") then return "Statue, northwest, 6.0 m" end end,
        worldActive = function() return true end,
        logLines = function() return f.lines end,
        openHud = function() f.hud = f.hud + 1; return true end,
        position = function() return f.position end,
        -- The aim's readings, all the aimed creature's unless a test says otherwise.
        aimReadings = function()
            return { preview = f.preview, previewSpellFor = f.previewSpellFor, firing = f.firing, shot = f.shot }
        end,
        logAim = function(row) f.aimLog = row end,
        previewFrom = function(target, spell, point, base)
            f.askedFrom = { target = target, spell = spell, point = point }
            return f.fromThere
        end,
    }
    for k, v in pairs(extra or {}) do host[k] = v end
    f.combat = Combat.new(host)
    function f.tick(dt) f.clock = f.clock + (dt or 0.25); f.combat.tick() end
    function f.last() return f.spoken[#f.spoken] or "" end
    return f
end

-- Fight start, then the player's turn with what is left, queued (not interrupting).
local f = fixture()
f.lines = { "old 1", "old 2" }
f.tick()
f.state.inCombat = true; f.state.acting = { "Tav" }; f.state.myTurn = true
f.tick()
check(f.queued[1] == "Combat", "a fight starting is announced: " .. tostring(f.queued[1]))
check(f.queued[2] == "Your turn, Tav, action, bonus action, reaction, 9 m movement",
    "the player's turn names what is left: " .. tostring(f.queued[2]))
f.tick()
check(#f.queued == 2, "the same turn is not announced again")
f.state.acting = { "Tav", "Shadowheart" }; f.tick()
check(f.queued[3] == "Your turn: Tav, Shadowheart. Tav: action, bonus action, reaction, 9 m movement",
    "a shared party turn names everyone in it: " .. tostring(f.queued[3]))
table.remove(f.queued, 3)
-- One of them downed is named with the game's word, so it does not sound as if it could act.
f.state.acting = { "Tav", "Gale" }; f.state.downed = { Gale = true }; f.tick()
check(f.queued[3] == "Your turn: Tav, Gale Downed. Tav: action, bonus action, reaction, 9 m movement",
    "a downed one in the turn is marked: " .. tostring(f.queued[3]))
table.remove(f.queued, 3); f.state.downed = nil
f.state.partyTurn = true; f.state.myTurn = false; f.state.acting = { "Shadowheart" }; f.tick()
check(f.queued[3] == "Your turn: Shadowheart", "after the selected one ends its turn, who is left: " .. tostring(f.queued[3]))
table.remove(f.queued, 3); f.state.partyTurn = nil
-- Multiplayer: a turn of other players' characters only is theirs, not "your turn".
f.state.partyTurn = true; f.state.othersTurn = true; f.state.myTurn = false; f.state.acting = { "Gale" }; f.tick()
check(f.queued[3] == "Gale's turn", "another player's turn is not said as ours: " .. tostring(f.queued[3]))
table.remove(f.queued, 3); f.state.partyTurn = nil; f.state.othersTurn = nil
f.state.acting = { "Imp" }; f.state.myTurn = false; f.state.actingEnemy = true
f.tick()
check(f.queued[3] == "Imp's turn, enemy", "another combatant's turn: " .. tostring(f.queued[3]))
-- One of ours acts before the HUD lists the party in turn (2026-12-04): nothing until it does,
-- then our turn, said once, as ours.
do
    local p = fixture(); p.tick()
    p.state.inCombat = true; p.state.acting = { "Imp" }; p.state.actingEnemy = true; p.tick()
    local said = #p.queued
    p.state.acting = { "Lae'zel" }; p.state.actingEnemy = nil; p.state.partyPending = true; p.tick()
    check(#p.queued == said, "one of ours acting before the party's list fills is not said yet: " .. tostring(p.queued[#p.queued]))
    p.state.partyPending = nil; p.state.myTurn = true; p.state.actor.name = "Lae'zel"; p.tick()
    check(#p.queued == said + 1 and p.queued[#p.queued]:find("^Your turn, Lae'zel"), "then it is said as our turn: " .. tostring(p.queued[#p.queued]))
    -- A list that never fills is waited for a second, no longer.
    p.state.acting = { "Imp" }; p.state.myTurn = false; p.state.actingEnemy = true; p.tick()
    said = #p.queued
    p.state.acting = { "Minthara" }; p.state.actingEnemy = nil; p.state.partyPending = true; p.tick()
    p.clock = p.clock + 1.5; p.tick()
    check(#p.queued == said + 1 and p.queued[#p.queued]:find("Minthara", 1, true), "a party turn the list never shows is said after a second: " .. tostring(p.queued[#p.queued]))
end

-- The combat log: the first read is a baseline; new lines queue in order.
f.tick()
check(#f.queued == 3, "lines already in the log when it is first read are not spoken")
f.lines[#f.lines + 1] = "Imp hits Tav for 4"
f.lines[#f.lines + 1] = "Tav is bleeding"
f.tick()
check(f.queued[4] == "Imp hits Tav for 4" and f.queued[5] == "Tav is bleeding", "new log lines queue in order")
-- However many lines come at once, all are said (2026-12-06: an Ice Knife's eight-plus lines,
-- a death among them, were all lost to a cap). The refill after a load is the host's to leave out.
for i = 1, 20 do f.lines[#f.lines + 1] = "refill " .. i end
f.tick()
check(#f.queued == 25 and f.queued[6] == "refill 1" and f.queued[25] == "refill 20", "a burst of twenty lines is read in full: " .. #f.queued)
check(f.combat.action("combatLog") and f.last() == "refill 20", "L reads the newest line")
f.combat.action("combatLog")
check(f.last() == "refill 19", "L again goes one older")
f.combat.action("combatLogNewer"); f.combat.action("combatLogNewer")
check(f.last():find("^Newest line"), "Shift+L stops at the newest line: " .. f.last())

-- Readying an action, aiming through the scanner, the delayed preview, details, use.
f.armed = { key = "Target_MainHandAttack/0", name = "Main Hand Attack" }
f.tick()
check(f.last() == "Aiming Main Hand Attack", "readying announces what is aimed: " .. f.last())
local imp = { id = "imp", entity = "IMP", name = "Imp", kind = "enemies", position = { 1, 0, 1 } }
f.combat.review(imp)
check(f.aimed[#f.aimed] == "IMP", "a reviewed creature is aimed at")
f.tick(0.05)
check(f.last():find("^Aiming"), "the preview waits for the game to rebuild it")
f.tick(0.1)
check(f.last() == "85% to hit", "the preview follows the name: " .. f.last())
check(f.combat.action("aimDetails") and f.last() == "Main Hand Attack, Imp, 85% to hit, advantage: Hidden",
    "O gives the breakdown: " .. f.last())
-- The preview is read once the game's preview task names the aimed target and the readied
-- action, a tick after it first does; an old target's numbers are never read (2026-12-05:
-- Command on Mari with the ranged attack's damage). A second without it says so.
do
    local game = {}
    local g = fixture({ previewMatches = function() return game.match, "Projectile_Fireball", "Mari" end })
    g.armed = { key = "Target_Command/1", name = "Command", spell = "Target_Command" }
    g.tick()
    game.match = false
    g.combat.review(imp); g.tick(0.5)
    check(g.last() == "Aiming Command", "an old target's preview is not read: " .. g.last())
    game.match = true; g.tick(0.02)
    check(g.last() == "Aiming Command", "the match is given a tick for the numbers to follow: " .. g.last())
    g.tick(0.02)
    check(g.last() == "85% to hit", "then the preview is read: " .. g.last())
    game.match = false
    g.combat.review(imp); g.tick(0.5); g.tick(0.6)
    check(g.last() == "No preview for this target", "a preview that never comes is said as none: " .. g.last())
end
-- After the match, the answer is read only once a frame has changed none of it
-- (host.answerSettled): a jump's passing "Path is interrupted!" was said a tick after the match
-- (2026-12-10). One still changing a second after the match is read as it stands, and traced.
do
    local game = { quiet = false }
    local traced
    local g = fixture({ answerSettled = function() return game.quiet end, trace = function(line) traced = line end })
    g.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }
    g.tick()
    g.combat.review(imp); g.tick(0.02); g.tick(0.02); g.tick(0.02)
    check(g.last() == "Aiming Fire Bolt", "a changing answer is waited for: " .. g.last())
    game.quiet = true; g.tick(0.02)
    check(g.last() == "85% to hit", "a settled answer is read: " .. g.last())
    game.quiet = false
    g.combat.review(imp); g.tick(0.02); g.tick(0.5)
    check(g.last() == "85% to hit" and not traced, "still waiting within the second")
    g.tick(0.6)
    check(traced and traced:find("still changing"), "an answer that never settles is traced: " .. tostring(traced))
end
-- Where the game would have the character stand first is said after the preview.
f.firing = { distance = 12, rise = 2 }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "firing spot 12 m, 2 m higher, 85% to hit", "the game's firing spot first: " .. f.last())
f.firing = { distance = 12, walk = 14.5, rise = 2 }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "firing spot route 14.5 m, 2 m higher, 85% to hit", "by the game's walking route when it has one: " .. f.last())
f.firing = { distance = 12, walk = 14.5, rise = 2, hazard = { name = "Grease", ends = true, at = 14 } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "firing spot route 14.5 m, 2 m higher, ends in Grease, 85% to hit", "what the walk there goes through: " .. f.last())
f.firing = { distance = 12, walk = 14.5, rise = 2, hazard = { begins = "Grease" } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "firing spot route 14.5 m, 2 m higher, begins in Grease, 85% to hit", "the hazard the walk begins in: " .. f.last())
f.firing = { distance = 12, walk = 14.5, rise = 2, hazard = { name = "Fire", at = 3, begins = "Grease" } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "firing spot route 14.5 m, 2 m higher, begins in Grease, on the way: Fire, in 3 m, 85% to hit", "another further on beside it: " .. f.last())
f.firing = nil
-- A tooltip still for the action readied before is waited for; its damage is never said for this one.
f.previewSpellFor = false
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
local spokenBefore = #f.spoken
f.tick(0.25)
check(#f.spoken == spokenBefore, "nothing is said while the tooltip is the last action's")
f.previewSpellFor = true; f.tick(0.02)
check(f.last() == "85% to hit", "once it is this action's it is said: " .. f.last())
f.previewSpellFor = nil
-- A planned spot (the pad's stick at rest, the first Delete): the game's answer from there,
-- said as such; it goes once the character moves.
f.position = { 0, 0, 0 }
f.armed.spell = "Projectile_MainHandAttack"
f.combat.planSpot({ 5, 0, 5 })
f.fromThere = { canExecute = false, info = { "Target is out of sight!" }, hit = 30, base = 55, disadvantage = true, min = 2, max = 7 }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "From there, Target is out of sight!, 30% to hit, Disadvantage",
    "the preview answers from the planned spot: " .. f.last())
check(f.askedFrom.target == "IMP" and f.askedFrom.spell == "Projectile_MainHandAttack" and f.askedFrom.point[1] == 5,
    "asked for the aimed creature, the readied spell and the planned spot")
-- A free target check with a blocked flight from there: what blocks it, from the planned spot.
f.fromThere = { canExecute = true, info = {}, hit = 45, base = 45, min = 2, max = 7,
    shot = { interrupted = true, blockers = {}, finish = { 5, 3, 15 } } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "From there, blocked, 10 m, 3 m higher, 45% to hit",
    "a blocked flight from the planned spot is said from there: " .. f.last())
f.fromThere.shot = { interrupted = true, blockers = { "Andorn" }, finish = { 5, 1, 7 } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "From there, blocked by Andorn, 45% to hit", "and a creature in the way by name: " .. f.last())
f.position = { 2, 0, 0 }; f.tick(0.3)
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "85% to hit", "once the character has moved the planned spot is gone: " .. f.last())
-- What blocks the shot replaces the game's "Path is interrupted!": a thing in the way by name,
-- else the metres to the cut-off point and how far up.
f.position = { 0, 0, 0 }
f.preview = { canExecute = false, info = { "Path is interrupted!" }, hit = 30, min = 2, max = 7 }
f.shot = { interrupted = true, blockers = { "Crate" }, finish = { 3, 2, 0 } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "blocked by Crate, 30% to hit", "the thing in the way, in place of the game's line: " .. f.last())
f.shot = { interrupted = true, blockers = {}, finish = { 3, 2, 0 } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "blocked, 3 m, 2 m higher, 30% to hit", "a wall or ledge by distance and height: " .. f.last())
-- The height is from where the flight starts, not from the feet.
f.shot = { interrupted = true, blockers = {}, launch = { 0, 1.5, 0 }, finish = { 3, 1.25, 0 } }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "blocked, 3 m, 30% to hit", "a wall level with the caster is not higher: " .. f.last())
f.shot.finish = { 3, 3.5, 0 }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "blocked, 3 m, 2 m higher, 30% to hit", "one above the start of the flight is: " .. f.last())
f.shot = { interrupted = false, blockers = {}, finish = { 3, 2, 0 } }
f.preview = { canExecute = true, hit = 85, base = 85, min = 2, max = 7, info = {} }
f.fromThere, f.position, f.armed.spell, f.shot = nil, nil, nil, nil
do
    local turn = { acting = f.state.acting, myTurn = f.state.myTurn, actingEnemy = f.state.actingEnemy }
    f.position = { 0, 0, 0 }; f.combat.planSpot({ 5, 0, 5 })
    f.state.acting = { "Imp" }; f.state.myTurn = false; f.state.actingEnemy = true; f.tick(0.3)
    f.state.acting = { "Tav", "Gale" }; f.state.myTurn = true; f.state.actingEnemy = nil; f.tick(0.3)
    f.combat.review(imp); f.tick(0.2); f.tick(0.02)
    check(f.last() == "85% to hit", "a spot planned in one turn is gone in the next, though the character stood still: " .. f.last())
    f.state.acting, f.state.myTurn, f.state.actingEnemy = turn.acting, turn.myTurn, turn.actingEnemy; f.tick(0.3)
    f.position = { 2, 0, 0 }
end
f.preview = { canExecute = false, info = { "Out of range" }, hit = 0, min = 0, max = 0 }
f.combat.review(imp); f.tick(0.2); f.tick(0.02)
check(f.last() == "Out of range", "a refused preview gives the game's reason: " .. f.last())
check(f.combat.action("interactReview", { item = imp }) and #f.used == 0 and f.last() == "Not your turn",
    "a turn that is not ours refuses use: " .. f.last())
f.state.myTurn = true; f.state.actingEnemy = false; f.state.acting = { "Tav" }
check(f.combat.action("interactReview", { item = imp }) and #f.used == 0 and f.last() == "Out of range",
    "I with a refused preview says the game's reason and does not click: " .. f.last())
-- The pad's A on the game's own target says the game's reason; a target it takes says nothing.
local before = #f.spoken
f.combat.padConfirm()
check(#f.spoken == before + 1 and f.last() == "Out of range", "the pad's A on a refused target gives the game's reason: " .. f.last())
-- A click the game accepted with its firing spot a walk away is followed by the same look: one
-- that moved nobody and drew no log line says nothing happened (a web 37.7 m of way off,
-- 2026-12-11: "Main Hand Attack on Web", and lenar stood still); one that walked says nothing more.
do
    local traced, spot = {}, { 0, 0, 30 }
    local a = fixture({ trace = function(line) traced[#traced + 1] = line end, firingSpot = function() return spot end })
    a.tick(1)
    a.armed = { key = "Target_MainHandAttack/0", name = "Main Hand Attack", spell = "Target_MainHandAttack" }; a.tick()
    local web = { id = "web", entity = "WEB", name = "Web", kind = "objects", breakable = true, position = { 0, 0, 38 } }
    a.combat.review(web); a.tick(0.2); a.tick(0.02)
    a.preview = { canExecute = true, hit = 100, info = {} }
    a.position = { 0, 0, 0 }; a.lines = { "earlier" }
    a.combat.action("interactReview", { item = web })
    check(a.used[#a.used] == "WEB" and a.last() == "Main Hand Attack on Web", "the accepted click is said: " .. a.last())
    a.tick(1.1)
    check(a.last() == "Nothing happened" and traced[#traced]:find("nothing happened, said", 1, true),
        "a click that moved nobody and drew no log line says nothing happened: " .. a.last())
    a.combat.action("interactReview", { item = web })
    local said = #a.spoken
    a.position = { 0, 0, 3 }
    a.tick(1.1)
    check(#a.spoken == said, "a click that walked says nothing more")
    spot = { 0, 0, 3.1 }
    a.combat.action("interactReview", { item = web })
    said = #a.spoken
    a.tick(1.1)
    check(#a.spoken == said, "a click from where the character stands is not followed")
end
-- A refusal the game's own click walks past (too far, out of sight, path interrupted) is
-- clicked through; the click is followed and logged, since the game decides where to walk.
-- Mixed with a real refusal it stays refused.
do
    local traced = {}
    local w = fixture({ trace = function(line) traced[#traced + 1] = line end })
    w.tick(1)
    w.state.inCombat = true; w.state.acting = { "Tav" }; w.state.myTurn = true; w.tick()
    w.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; w.tick()
    local spider = { id = "spider", entity = "SPIDER", name = "Spider", kind = "enemies", position = { 0, 0, 12 } }
    w.combat.review(spider); w.tick(0.2); w.tick(0.02)
    w.preview = { canExecute = false, info = { "Target is too far!", "Path is interrupted!" } }
    w.position = { 0, 0, 0 }; w.lines = { "earlier" }
    w.combat.action("interactReview", { item = spider })
    check(w.used[1] == "SPIDER" and w.last() == "Fire Bolt on Spider", "a target the game walks to is clicked: " .. w.last())
    w.position = { 0, 0, 4 }; w.state.resources.movement = 5; w.lines = { "earlier", "Tav casts Fire Bolt" }
    w.tick(1.1)
    check(#traced == 1 and traced[1]:find("walk-first 1s: Projectile_FireBolt on Spider", 1, true)
        and traced[1]:find("moved 4.0 m, movement 9 -> 5; log: Tav casts Fire Bolt", 1, true),
        "and what came of it is logged: " .. tostring(traced[1]))
    w.tick(7)
    check(#traced == 2 and traced[2]:find("walk-first 8s", 1, true), "once more later: " .. tostring(traced[2]))
    w.preview = { canExecute = false, info = { "Must have advantage on the target.", "Path is interrupted!" } }
    w.combat.action("interactReview", { item = spider })
    check(#w.used == 1 and w.last() == "Must have advantage on the target., Path is interrupted!",
        "a real refusal beside it is said and not clicked: " .. w.last())
    local said = #w.spoken
    w.preview = { canExecute = false, info = { "Target is out of sight!" } }
    w.combat.padConfirm()
    check(#w.spoken == said, "the pad's A through such a refusal is the game's to carry out, unsaid")
    -- A click through it that moved nobody, cost nothing and drew no log line by the first
    -- look did nothing: the game's reason is said after all, once.
    w.tick(1.1)
    check(#w.spoken == said + 1 and w.last() == "Target is out of sight!"
        and traced[#traced]:find("nothing happened, said", 1, true),
        "a click the game did not carry out says its reason: " .. w.last())
    w.tick(7)
    check(#w.spoken == said + 1 and not traced[#traced]:find("walk-first 8s", 1, true),
        "and is not followed further")
    -- Enter at the cursor holds to the same rule, on the game's settled answer for that point
    -- (2026-12-13: the Jump to a landing behind a wall, "Jump at the cursor" said four times),
    -- waited for as Enter on a creature waits (review of #6, 2026-12-19).
    do
        local j, jtraced, zoneAsked = nil, {}, nil
        j = fixture({ trace = function(line) jtraced[#jtraced + 1] = line end,
            pointPreviewMatches = function(_, _, zone) zoneAsked = zone; return j.pointMatch, "previews another point" end,
            answerSettled = function() return j.quiet ~= false end,
            areaKind = function() return j.area end,
            firingSpot = function() return j.spot end })
        local function settle() j.tick(0.05); j.tick(0.05) end
        j.tick(1)
        j.armed = { key = "Projectile_Jump/0", name = "Jump", spell = "Projectile_Jump" }; j.tick()
        j.position = { 0, 0, 0 }
        j.pointMatch = true
        j.preview = { canExecute = false, info = { "Must have advantage on the target." } }
        j.combat.action("interactCursor", { cursor = { 3, 0, 1 } })
        check(#j.used == 0 and j.last() == "Aiming Jump", "Enter on a point waits for the game's answer there: " .. j.last())
        settle()
        check(#j.used == 0 and j.last() == "Must have advantage on the target.",
            "a settled refusal is said and not clicked: " .. j.last())
        local said = #j.spoken
        j.combat.action("interactCursor", { cursor = { 3, 0, 1 } })
        check(#j.used == 0 and #j.spoken == said + 1 and j.last() == "Must have advantage on the target.",
            "an answer already settled for the point and still the game's is used at once: " .. j.last())
        -- A passing refusal is not final: the game's answer still changing when Enter is
        -- pressed is waited for (review of #6, 2026-12-19).
        j.quiet = false
        j.preview = { canExecute = false, info = { "Not enough space" } }
        j.combat.action("interactCursor", { cursor = { 4, 0, 1 } })
        settle()
        check(#j.used == 0 and j.last() ~= "Not enough space", "an answer still changing is not taken: " .. j.last())
        j.preview = { canExecute = true, info = {} }; j.quiet = nil
        j.tick(0.05)
        check(#j.used == 1 and j.last() == "Jump at the cursor", "the answer it settles on decides: " .. j.last())
        j.preview = { canExecute = false, info = { "Path is interrupted!" } }
        j.combat.action("interactCursor", { cursor = { 3, 0, 1 } })
        settle()
        check(#j.used == 2 and j.last() == "Jump at the cursor", "a refusal the game's click walks past is clicked: " .. j.last())
        j.tick(1.1)
        check(j.last() == "Path is interrupted!", "and when nothing came of it, the game's reason is said: " .. j.last())
        -- No answer for the point within PREVIEW_GIVE_UP: clicked, as on main, and followed. The
        -- host says so for both of the review's cases (a preview for a point 3 m out on the same
        -- line with the cursor 8 m out; one for the floor with the cursor 5 m up; the host's
        -- part below), so neither is refused.
        said = #j.spoken
        j.pointMatch = false
        j.preview = { canExecute = false, info = { "Not enough space", "Path is interrupted!" } }
        j.combat.action("interactCursor", { cursor = { 8, 0, 0 } })
        settle()
        check(#j.used == 2 and #j.spoken == said, "a preview not for this point is no refusal: " .. j.last())
        j.tick(1)
        check(#j.used == 3 and #j.spoken == said + 1 and j.last() == "Jump at the cursor",
            "and the click goes once the game never answered for the point: " .. j.last())
        check(zoneAsked == false, "a jump takes no point on the line from the caster for the cursor's")
        j.tick(1.1)
        check(j.last() == "Not enough space, Path is interrupted!",
            "but when nothing came of it, the game's reason is said (2026-12-13, the Jump in place): " .. j.last())
        local why
        for _, line in ipairs(jtraced) do if line:find("cursor preview not for", 1, true) then why = why or line end end
        check(why and why:find("cursor preview not for 8.0/0.0/0.0: previews another point", 1, true),
            "why a preview did not count is traced: " .. tostring(why))
        j.preview = { canExecute = true, info = {} }
        j.combat.action("interactCursor", { cursor = { 5, 0, 1 } })
        j.tick(1.1); j.tick(1.1)
        check(j.last() == "Nothing happened", "with no reason given, that nothing happened: " .. j.last())
        j.combat.action("interactCursor", { cursor = { 5, 0, 1 } })
        j.tick(1.1)
        said = #j.spoken
        j.position = { 4, 0, 1 }
        j.tick(1.1)
        check(#j.spoken == said and j.last() == "Jump at the cursor", "a click that moved the character says nothing more")
        j.position = { 0, 0, 0 }
        -- A cone or a square takes its target pulled in toward the caster for the point's, as for I.
        j.area = "zone"; j.pointMatch = true
        j.combat.action("interactCursor", { cursor = { 6, 0, 1 } })
        check(zoneAsked == true, "a cone or square counts its target pulled in toward the caster")
        settle(); j.area = nil
        -- A new press ends the watch on the click before: its refusal is not followed by that
        -- click's "Nothing happened" (review, 2026-12-18).
        j.pointMatch = false; j.preview = { canExecute = true, info = {} }
        j.combat.action("interactCursor", { cursor = { 6, 0, 1 } })
        j.tick(1.1)
        j.pointMatch = true; j.preview = { canExecute = false, info = { "Not enough space" } }
        j.combat.action("interactCursor", { cursor = { 6, 0, 1 } })
        settle()
        said = #j.spoken
        j.tick(1.1)
        check(#j.spoken == said and j.last() == "Not enough space", "the refusal is the last word: " .. j.last())
        -- With no input controller nothing is checked or followed, as before.
        j.pointMatch = nil; j.preview = { canExecute = false, info = { "Not enough space" } }
        local used = #j.used
        j.combat.action("interactCursor", { cursor = { 6, 0, 1 } })
        check(#j.used == used + 1, "no controller: the click goes at once")
        said = #j.spoken
        j.tick(1.1)
        check(j.last() == "Jump at the cursor" and #j.spoken == said, "and unfollowed")
        -- Accepted, but its firing spot a walk away: followed, and nothing coming of it is said.
        j.pointMatch = true; j.preview = { canExecute = true, info = {} }; j.spot = { 5, 0, 0 }
        j.combat.action("interactCursor", { cursor = { 6, 0, 1 } })
        settle(); j.tick(1.1)
        check(j.last() == "Nothing happened", "a click whose firing spot was a walk away and that did nothing: " .. j.last())
        j.spot = nil
        -- The cursor moved on before the answer came: the press is let go, as for a creature.
        j.pointMatch = false
        used = #j.used
        j.combat.action("interactCursor", { cursor = { 7, 0, 1 } })
        j.combat.restAt({ 9, 0, 1 })
        j.tick(1.1); j.tick(1.1)
        check(#j.used == used, "a press on a point the cursor has left is not clicked")
    end
    -- A new click ends the watch on the one before.
    w.combat.padConfirm()
    w.preview = { canExecute = true, hit = 85, info = {} }
    w.combat.padConfirm()
    local looks = #traced
    w.tick(1.1)
    check(#traced == looks and #w.spoken == said + 1, "a later click is not traced as the earlier one's result")
end
local refused = f.preview -- restored for the attack checks below
f.preview = { canExecute = true, hit = 85, base = 85, min = 2, max = 7, info = {} }
check(f.combat.action("interactReview", { item = imp }) and f.used[1] == "IMP",
    "I uses the readied action on the aimed creature")
before = #f.spoken
f.combat.padConfirm()
check(#f.spoken == before, "the pad's A on a target the game takes adds nothing")
check(f.last() == "Main Hand Attack on Imp", "use is confirmed: " .. f.last())
check(f.aimed[#f.aimed] == "IMP" and f.combat.status().aim == "Imp", "the aim stays for another attack")
local imp2 = { id = "imp2", entity = "IMP2", name = "Imp 2", kind = "enemies" }
do
    local used, said = #f.used, f.last()
    check(f.combat.action("interactReview", { item = imp2 }) and f.aimed[#f.aimed] == imp2.entity and #f.used == used and f.last() == said,
        "I on a selected creature not aimed at aims at it, and waits for the game's preview")
    f.combat.review(imp)
end
check(f.combat.action("interactCursor", { cursor = { 1, 2, 3 } }) and f.used[2][3] == 3,
    "Enter uses the readied action at the cursor")
f.combat.review({ id = "door", entity = "DOOR", name = "Door", kind = "doors" })
check(f.aimed[#f.aimed] == false, "an object without hit points is not aimed at")
-- An object with hit points the game lets be targeted is aimed at like a creature, by I from the
-- scanner and by Enter with the cursor on it (Fire Bolt at an oil barrel, 2026-12-15).
do
    local barrel = { id = "barrel", entity = "BARREL", name = "Oil Barrel", kind = "items", targetable = true, position = { 4, 0, 4 } }
    f.combat.review(barrel); f.tick(0.1); f.tick(0.1)
    check(f.aimed[#f.aimed] == "BARREL" and f.combat.status().aim == "Oil Barrel", "a targetable object is aimed at")
    local n = #f.used
    check(f.combat.action("interactReview", { item = barrel }) and f.used[n + 1] == "BARREL"
        and f.last() == "Main Hand Attack on Oil Barrel", "I uses the readied action on it: " .. f.last())
    check(f.combat.action("interactCursor", { cursor = { 4, 0, 4 }, under = barrel }) and f.used[n + 2] == "BARREL"
        and f.last() == "Main Hand Attack on Oil Barrel", "Enter with the cursor on it uses the action on it, not the ground: " .. f.last())
    local rug = { id = "rug", entity = "RUG", name = "Rug", kind = "items", position = { 4, 0, 4 } }
    check(f.combat.action("interactCursor", { cursor = { 4, 0, 4 }, under = rug }) and type(f.used[n + 3]) == "table"
        and f.last() == "Main Hand Attack at the cursor", "Enter on an item that cannot be targeted stays a click on the place: " .. f.last())
    -- An enemy remembered out of sight is listed without the live creature (a11y-world-host
    -- scan): stepping onto it with an action readied aims at nothing, and Enter on it is a
    -- click on the place.
    local remembered = { id = "goblin", name = "Goblin", kind = "enemies", remembered = true, position = { 5, 0, 5 } }
    f.combat.review(remembered)
    check(f.aimed[#f.aimed] == false and f.combat.status().aim == nil, "a remembered enemy is not aimed at")
    check(f.combat.action("interactCursor", { cursor = { 5, 0, 5 }, under = remembered }) and type(f.used[n + 4]) == "table",
        "Enter on a remembered enemy is a click on the place: " .. f.last())
    f.combat.review({ id = "door", entity = "DOOR", name = "Door", kind = "doors" })
end
check(f.combat.action("move", {}) and f.cancelled == 1 and f.last() == "Action cancelled", "Delete cancels the readied action")
f.tick()
check(not f.combat.status().armed, "after cancel nothing is readied")
-- The game's cursor shows one word under the hit chance; the short preview says it too.
local short = f.combat.previewText({ canExecute = true, hit = 30, min = 2, max = 7, info = {}, disadvantage = true })
check(short == "30% to hit, Disadvantage", "disadvantage is said as the cursor shows it: " .. short)
short = f.combat.previewText({ canExecute = true, hit = 91, min = 2, max = 7, info = {}, advantage = true, disadvantage = true })
check(short == "91% to hit", "neither when both apply, as the game's cursor hides both (CursorText.xaml): " .. short)
short = f.combat.previewText({ canExecute = true, hit = 91, info = {}, advantage = true, disadvantage = true, advantages = { "Hidden" }, disadvantages = { "Too far" } }, true)
check(short == "91% to hit, advantage: Hidden, disadvantage: Too far", "the reasons of both in the full form, as the target's panel lists them: " .. short)
short = f.combat.previewText({ canExecute = false, hit = 20, min = 2, max = 7, info = { "Path is interrupted!" } })
check(short == "Path is interrupted!, 20% to hit", "the game's refusal comes first: " .. short)

-- I on an enemy with nothing readied attacks it; on anyone else the world interacts.
f.preview = refused
local usedBefore = #f.used
check(f.combat.action("interactReview", { item = imp2 }) and f.hovered == "IMP2" and #f.used == usedBefore,
    "I on an enemy with nothing readied hovers it first")
f.tick(0.2); f.tick(0.02)
check(#f.used == usedBefore and f.last() == "Out of range", "the game's reason instead of a dead click: " .. f.last())
f.preview = { canExecute = true, hit = 70, min = 1, max = 8, info = {} }
f.combat.action("interactReview", { item = imp2 }); f.tick(0.2); f.tick(0.02)
check(f.used[#f.used] == "IMP2" and f.last() == "Attacking Imp 2", "then it clicks: " .. f.last())
f.armed = { key = "Target_MainHandAttack/0", name = "Main Hand Attack" }; f.tick(0.25)
check(f.last() == "Attacking Imp 2" and not f.combat.status().armed, "the game readying its attack under that hover is not aiming")
f.armed = nil; f.clock = f.clock + 2; f.tick()
check(f.combat.action("interactReview", { item = { id = "ally", entity = "ALLY", name = "Lae'zel", kind = "allies" } }) == false,
    "I on an ally with nothing readied is the world's interaction")

-- Two-press movement in combat.
local planned = 0
local ctx = { cursor = { 3, 0, 4 }, route = function() planned = planned + 1; return { reached = true, cost = 5 } end }
check(f.combat.action("move", ctx) and f.last() == "Reachable, costs 5 m, 4 m left after",
    "first Delete plans: " .. f.last())
check(f.combat.action("move", ctx) == false, "second Delete on the same spot lets the world walk")
ctx.route = function() return { reached = true, cost = 12 } end
check(f.combat.action("move", ctx) and f.last() == "Too far, 12 m, 9 m left", "too far is said and not walked: " .. f.last())

-- Beyond this turn: the click goes on the goal, the game walks as far as the movement goes; the goal is kept.
local walked = {}
local far; far = { cursor = { 0, 0, 12 }, from = { 0, 0, 0 }, name = "Transponder",
    route = function() return { reached = true, cost = 12, nodes = { { 0, 0, 6 }, { 0, 0, 12 } } } end,
    routeTo = function(point, entity) return { reached = true, cost = entity and 15 or 3.3,
        nodes = { { 0, 0, 15 } } } end,
    ground = function(p) return p end,
    walkTo = function(p, done) walked[#walked + 1] = p; done(not far.refused, far.refused); return true end }
check(f.combat.action("move", far) and f.last() == "Too far, 12 m. This turn 9 m of the way, 3 m still to go",
    "first Delete beyond reach plans this turn's part: " .. f.last())
check(f.combat.action("move", far) and #walked == 1 and walked[1][3] == 12
    and f.last() == "Moving 9 m toward Transponder, 3 m still to go",
    "the second is sent to the goal itself: " .. f.last())
f.combat.action("combatStatus")
f.state.acting = { "Imp" }; f.state.myTurn = false; f.tick()
f.state.acting = { "Tav" }; f.state.myTurn = true; f.tick()
check(f.queued[#f.queued] == "Your turn, Tav, action, bonus action, reaction, 9 m movement, to Transponder: 3.3 m, about 1 turns",
    "the next turn says how far the kept goal is: " .. tostring(f.queued[#f.queued]))
-- Every plan and question with a walk in it names the hazard on it, the walk itself no more
-- (Astarion ran into grease on Delete's walk, 2026-12-28).
do
    local met = { name = "Grease", at = 3, begins = "Fire" }
    local w = fixture({ hazardOnRoute = function() return met end })
    w.state.inCombat = true; w.state.acting = { "Tav" }; w.state.myTurn = true; w.tick()
    local near = { cursor = { 0, 0, 5 }, from = { 0, 0, 0 }, route = function() return { reached = true, cost = 5, nodes = { { 0, 0, 5 } } } end }
    local said = ", begins in Fire, on the way: Grease, in 3 m"
    w.combat.action("move", near)
    check(w.last() == "Reachable, costs 5 m, 4 m left after" .. said, "Delete within reach: " .. w.last())
    w.combat.action("move", far)
    check(w.last() == "Too far, 12 m. This turn 9 m of the way, 3 m still to go" .. said, "and beyond it: " .. w.last())
    w.combat.action("move", far)
    check(w.last() == "Moving 9 m toward Transponder, 3 m still to go", "the walk does not say it again: " .. w.last())
    w.preview = { canExecute = false, info = { "Out of range" } }
    local enemy = { item = { id = "e", entity = "E", name = "Imp", kind = "enemies", position = { 0, 0, 15 } }, from = { 0, 0, 0 },
        routeTo = far.routeTo, walkTo = far.walkTo }
    w.combat.action("interactReview", enemy); w.tick(0.2); w.tick(0.02)
    check(w.last() == "Too far, 15 m. This turn 9 m of the way, 6 m still to go" .. said, "Enter on an enemy too far away: " .. w.last())
    -- And the game's own warning follows, for this turn's part: until 2027-01-01 only the hazard did.
    w.preview = { task = true, aoo = true, info = {} }; for _ = 1, 4 do w.tick() end
    check(w.last() == "provokes attacks of opportunity" and w.walks[#w.walks] == false, "the attack of opportunity on the way too: " .. w.last())
    walked = {}
end
-- Who attacks on the way is asked for the way itself, for the movement left, and said with it; the
-- game's preview of the walk, which comes later, does not say it a second time.
do
    local asked, attacks = nil, { { name = "Imp" } }
    local w = fixture({ opportunityAttacks = function(route, left) asked = { route = route, left = left }; return attacks end,
        lastAttacks = function() return attacks end })
    w.state.inCombat = true; w.state.acting = { "Tav" }; w.state.myTurn = true; w.tick()
    w.preview = { task = true, aoo = true, info = {} }
    w.combat.action("move", far)
    check(w.last() == "Too far, 12 m. This turn 9 m of the way, 3 m still to go, provokes attacks of opportunity from Imp" and asked.left == 9,
        "the way says who attacks: " .. w.last())
    local said = #w.spoken; for _ = 1, 6 do w.tick() end
    check(#w.spoken == said, "and the preview not again: " .. w.last())
    attacks = {}; w.combat.plan = nil; w.combat.action("move", far)
    check(w.last() == "Too far, 12 m. This turn 9 m of the way, 3 m still to go", "a way nobody attacks on: " .. w.last())
    said = #w.spoken; for _ = 1, 6 do w.tick() end
    check(#w.spoken == said, "the game's answer for the way stands over its preview's: " .. w.last())
    walked = {}
end
-- Every use is the player's own click (host.useOn): the game casts and charges for it. Beyond
-- this turn's reach, I walks this turn's part of the route toward the enemy, as a move, and
-- keeps the enemy as the goal; nothing is clicked.
local g = fixture()
g.state.inCombat = true; g.state.acting = { "Tav" }; g.state.myTurn = true; g.tick()
local imp3 = { id = "imp3", entity = "IMP3", name = "Imp 3", kind = "enemies", position = { 0, 0, 15 } }
local approach = {}
g.preview = { canExecute = false, info = { "Out of range" } }
local toImp3 = { item = imp3, from = { 0, 0, 0 }, routeTo = far.routeTo, ground = function(p) return p end,
    walkTo = function(p, done) approach[#approach + 1] = p; done(true); return true end }
g.combat.action("interactReview", toImp3)
g.tick(0.2); g.tick(0.02)
check(#g.used == 0 and #approach == 0 and g.last() == "Too far, 15 m. This turn 9 m of the way, 6 m still to go",
    "the first I on an enemy beyond reach plans the walk toward it and walks nothing: " .. g.last())
g.combat.action("interactReview", toImp3)
g.tick(0.2); g.tick(0.02)
check(#g.used == 0 and #approach == 1 and approach[1][3] == 15
    and g.last() == "Moving 9 m toward Imp 3, 6 m still to go",
    "the second walks this turn's part toward it and uses nothing: " .. g.last())
-- Enter and Delete each take back the other's first press (2026-12-28: a Delete, Enter's
-- question, and the next Delete set off at once).
do
    walked, approach = {}, {}
    far.ground = function(p) return p end
    g.combat.action("move", far)
    g.combat.action("interactReview", toImp3); g.tick(0.2); g.tick(0.02)
    check(#approach == 0 and #walked == 0, "Enter after a Delete says its own first press: " .. g.last())
    g.combat.action("move", far)
    check(#walked == 0 and g.last():find("^Too far, 12 m"), "Delete after Enter says the way again: " .. g.last())
    g.combat.action("interactReview", toImp3); g.tick(0.2); g.tick(0.02)
    check(#approach == 0 and g.last():find("^Too far, 15 m"), "and Enter after that Delete its own again: " .. g.last())
    g.combat.action("move", far); g.combat.action("move", far)
    check(#walked == 1, "two Deletes in a row walk")
    -- A part of the way the game refuses is not said to be under way (2026-12-28, four times).
    far.refused = "Target point is not reachable"
    g.combat.action("move", far); g.combat.action("move", far)
    check(g.last() == "Target point is not reachable", "the game's reason instead: " .. g.last())
    far.refused = nil
end
-- No movement left and the enemy beside: the game's preview says it can attack, so it does,
-- even though the approach route is a few centimetres long (live 2026-11-30).
do
    local h = fixture()
    h.state.inCombat = true; h.state.acting = { "Tav" }; h.state.myTurn = true
    h.state.resources.movement = 0; h.tick()
    local near = { id = "imp4", entity = "IMP4", name = "Imp 4", kind = "enemies", position = { 0, 0, 1.6 } }
    h.preview = { canExecute = true, info = {} }
    local function routeTo() return { reached = true, cost = 0.4, nodes = { { 0, 0, 0.4 } } } end
    h.combat.action("interactReview", { item = near, from = { 0, 0, 0 }, routeTo = routeTo })
    h.tick(0.2); h.tick(0.02)
    check(#h.used == 0, "a yes against the route is not taken at once")
    h.tick(0.3); h.tick(0.3)
    check(#h.used == 1 and h.used[1] == "IMP4" and h.last() == "Attacking Imp 4",
        "with no movement left the game's preview, held, not the route length, decides an attack: " .. h.last())
    h.preview = { canExecute = false, info = { "Out of range" } }
    h.combat.action("interactReview", { item = near, from = { 0, 0, 0 }, routeTo = routeTo })
    h.tick(0.2); h.tick(0.02)
    check(#h.used == 1 and h.last():find("Too far", 1, true), "out of reach with no movement it says too far: " .. h.last())
    -- The attack is said once its click has gone; a click the host could not make (the game's
    -- pointer on its interface) says why instead (2026-12-10: "Attacking", then no click).
    h.preview = { canExecute = true, info = {} }
    h.clicks = {}
    local said = #h.spoken
    h.combat.action("interactReview", { item = near, from = { 0, 0, 0 }, routeTo = routeTo })
    h.tick(0.2); h.tick(0.02); h.tick(0.3); h.tick(0.3)
    check(#h.used == 2 and #h.clicks == 1 and #h.spoken == said, "the attack is not said before its click has gone")
    h.clicks[1](false, "The game's pointer lies on its interface, with no free spot to rest it")
    check(h.last() == "The game's pointer lies on its interface, with no free spot to rest it" and #h.spoken == said + 1,
        "a click not made says why, and no attack: " .. h.last())
    h.clicks = nil
end
-- I on a breakable object with nothing readied attacks it as a sighted click does, out of a fight
-- too, once a press (a spider-silk cocoon, 2026-12-11: the world's interaction readied the attack
-- and never struck). An object the game offers no attack on is not clicked; any other object is
-- the world's interaction.
do
    local b = fixture()
    b.tick()
    local cocoon = { id = "cocoon", entity = "COCOON", name = "Cocoon", kind = "objects", breakable = true, position = { 0, 0, 2.9 } }
    b.preview = { canExecute = true, info = {} }
    check(b.combat.action("interactReview", { item = cocoon, from = { 0, 0, 0 } }) == true and b.hovered == "COCOON",
        "I on a breakable object out of a fight is the combat layer's attack, hovered first")
    for _ = 1, 8 do b.tick(0.25) end
    check(#b.used == 1 and b.used[1] == "COCOON" and b.last() == "Attacking Cocoon",
        "then the game's click attacks it: " .. b.last())
    for _ = 1, 8 do b.tick(0.25) end
    check(#b.used == 1, "one press is one attack")
    b.taskMatch = false
    b.combat.action("interactReview", { item = cocoon, from = { 0, 0, 0 } })
    for _ = 1, 12 do b.tick(0.25) end
    check(#b.used == 1 and b.last() == "The game offers no attack on Cocoon",
        "an object the game offers no attack on is not clicked: " .. b.last())
    b.taskMatch = nil
    -- Out of a fight an object the game calls too far is no turn plan: the first press says the
    -- game's reason and how far, the second lets go of the hover and walks the game's route
    -- (a web 13.8 m off, 2026-12-11: "this turn 7.9 m", then the walk refused twice).
    local web = { id = "web", entity = "WEB", name = "Web", kind = "objects", breakable = true, position = { 0, 0, 14 } }
    local walked = {}
    local wctx = { item = web, from = { 0, 0, 0 },
        routeTo = function() return { reached = true, cost = 14.3, nodes = { { 0, 0, 7 }, { 0, 0, 13 } } } end,
        walkTo = function(point) walked[#walked + 1] = point; return #walked >= 2 end }
    b.preview = { canExecute = false, info = { "Target is too far away!" } }
    local usedBeforeWeb = #b.used
    b.combat.action("interactReview", wctx)
    for _ = 1, 8 do b.tick(0.25) end
    check(#b.used == usedBeforeWeb and b.last() == "Target is too far away. 14.3 m away, Enter again walks there",
        "out of a fight, too far says the game's reason and the distance: " .. b.last())
    b.aimed = {}
    b.combat.action("interactReview", wctx)
    check(b.aimed[#b.aimed] == false, "the second press lets go of the hover first")
    for _ = 1, 6 do b.tick(0.25) end
    check(#walked == 2 and walked[2][3] == 13 and b.last() == "Walking to Web" and #b.used == usedBeforeWeb,
        "then walks the game's route, tried again while the preview holds, and attacks nothing: " .. b.last())
    b.preview = { canExecute = true, info = {} }
    local crate = { id = "crate", entity = "CRATE", name = "Crate", kind = "objects", position = { 0, 0, 2 } }
    check(b.combat.action("interactReview", { item = crate, from = { 0, 0, 0 } }) == false,
        "an object that cannot be broken stays the world's interaction")
    local barrel = { id = "barrel", entity = "BARREL", name = "Barrel", kind = "objects", targetable = true, position = { 0, 0, 2 } }
    check(b.combat.action("interactReview", { item = barrel, from = { 0, 0, 0 } }) == false,
        "with nothing readied a barrel that can be targeted stays the world's interaction too")
end
-- A preview that flickers between yes and no on an enemy the route puts beyond reach (a phase
-- spider up in its web, 2026-12-10) is not an attack: one no after the yes, and the route stands.
do
    local k = fixture()
    k.state.inCombat = true; k.state.acting = { "Tav" }; k.state.myTurn = true; k.tick()
    local spider = { id = "spider", entity = "SPIDER", name = "Spider", kind = "enemies", position = { 0, 0, 15 } }
    local walkedTo = {}
    local toSpider = { item = spider, from = { 0, 0, 0 }, routeTo = far.routeTo, ground = function(p) return p end,
        walkTo = function(p, done) walkedTo[#walkedTo + 1] = p; done(true); return true end }
    k.preview = { canExecute = true, info = { "?" } }
    k.combat.action("interactReview", toSpider)
    k.tick(0.2); k.tick(0.02)
    k.preview = { canExecute = false, info = {} }
    k.tick(0.1)
    check(#k.used == 0 and #walkedTo == 0 and k.last():find("This turn 9 m", 1, true),
        "a flickering yes beyond reach plans the walk, it does not attack: " .. tostring(k.last()))
end
g.preview = { canExecute = true, info = {} }
g.armed = { key = "Projectile_Shortbow/0", name = "Shortbow", spell = "Projectile_Shortbow" }
g.tick(2); g.combat.review(imp3); g.tick(0.1); g.tick(0.1)
g.combat.action("interactReview", { item = imp3 })
check(g.used[#g.used] == "IMP3" and g.last() == "Shortbow on Imp 3",
    "a readied action is used by the player's click on the aimed creature: " .. g.last())
-- What the game refuses is said, and nothing is clicked (Piercing Shot on cooldown, 2026-12-08).
g.preview = { canExecute = false, info = { "On cooldown" } }
local usedBefore = #g.used
g.combat.action("interactReview", { item = imp3 })
check(#g.used == usedBefore and g.last():find("On cooldown", 1, true), "the game's refusal is said, not clicked: " .. g.last())
-- A readied action refused because its firing spot lies beyond this turn's movement: the first
-- press says the refusal, this turn's share of the route there and the hazard in that share;
-- the second is sent there, as far as the movement goes, clicks nothing and keeps the spot as the goal (Fire Bolt on
-- a spider in its web, 2026-12-20). A firing spot within the movement keeps the refusal alone.
do
    local fs
    local walkedTo, fireAt = {}, 8
    fs = fixture({ takeoff = function() return fs and fs.off end,
        hazardOnRoute = function() return { name = "Fire", at = fireAt } end })
    fs.state.inCombat = true; fs.state.acting = { "Tav" }; fs.state.myTurn = true; fs.tick()
    local spider = { id = "spider", entity = "SPIDER", name = "Spider", kind = "enemies", position = { 0, 0, 12 } }
    fs.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }
    fs.tick(2); fs.combat.review(spider); fs.tick(0.2); fs.tick(0.2)
    fs.preview = { canExecute = false, info = { "Not enough movement." } }
    fs.off = { point = { 0, 0, 15 }, distance = 15, walk = 15 }
    local toSpot = { item = spider, from = { 0, 0, 0 }, ground = function(p) return p end,
        routeTo = function(point) return { reached = true, cost = point[3], nodes = { { 0, 0, point[3] } } } end,
        walkTo = function(p, done) walkedTo[#walkedTo + 1] = p; done(true); return true end }
    local usedAtStart = #fs.used
    fs.combat.action("interactReview", toSpot)
    check(#fs.used == usedAtStart and #walkedTo == 0
        and fs.last() == "Not enough movement. firing spot route 15 m, this turn 9 m, 6 m still to go, on the way: Fire, in 8 m",
        "the first press says the refusal and this turn's share of the way to the firing spot: " .. fs.last())
    fs.combat.action("interactReview", toSpot)
    check(#fs.used == usedAtStart and #walkedTo == 1 and walkedTo[1][3] == 15
        and fs.last() == "Moving 9 m toward the firing spot for Spider, 6 m still to go",
        "the second walks that share and clicks nothing: " .. fs.last())
    fireAt = 12
    fs.combat.action("interactReview", toSpot)
    check(fs.last():find("6 m still to go, on the way: Fire, in 12 m$"), "a hazard beyond this turn's share too: " .. fs.last())
    fs.state.acting = { "Imp" }; fs.state.myTurn = false; fs.tick()
    fs.state.acting = { "Tav" }; fs.state.myTurn = true; fs.tick()
    check(fs.queued[#fs.queued]:find("to the firing spot for Spider: 15 m", 1, true),
        "the next turn says how far the firing spot is: " .. tostring(fs.queued[#fs.queued]))
    fs.off = { point = { 0, 0, 5 }, distance = 5, walk = 5 }
    fs.combat.action("interactReview", toSpot)
    check(#walkedTo == 1 and fs.last() == "Not enough movement.", "a firing spot within the movement keeps the refusal alone: " .. fs.last())
end
-- The plan is for the action readied: another readied between the presses is planned again,
-- not walked toward; the same one again walks.
do
    local fs
    local walkedTo = {}
    fs = fixture({ takeoff = function() return fs and fs.off end })
    fs.state.inCombat = true; fs.state.acting = { "Tav" }; fs.state.myTurn = true; fs.tick()
    local spider = { id = "spider", entity = "SPIDER", name = "Spider", kind = "enemies", position = { 0, 0, 12 } }
    fs.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }
    fs.tick(2); fs.combat.review(spider); fs.tick(0.2); fs.tick(0.2)
    fs.preview = { canExecute = false, info = { "Not enough movement." } }
    fs.off = { point = { 0, 0, 15 }, distance = 15, walk = 15 }
    local toSpot = { item = spider, from = { 0, 0, 0 }, ground = function(p) return p end,
        routeTo = function(point) return { reached = true, cost = point[3], nodes = { { 0, 0, point[3] } } } end,
        walkTo = function(p, done) walkedTo[#walkedTo + 1] = p; done(true); return true end }
    fs.combat.action("interactReview", toSpot)
    fs.armed = { key = "Projectile_RayOfFrost/0", name = "Ray of Frost", spell = "Projectile_RayOfFrost" }
    fs.tick(0.2); fs.combat.review(spider); fs.tick(0.2); fs.tick(0.2)
    fs.preview = { canExecute = false, info = { "Not enough movement." } }
    fs.combat.action("interactReview", toSpot)
    check(#walkedTo == 0 and fs.last():find("^Not enough movement%. firing spot route 15 m"),
        "another action readied between the presses is planned again: " .. fs.last())
    fs.combat.action("interactReview", toSpot)
    check(#walkedTo == 1, "and its second press walks")
end
g.preview = { canExecute = true, info = {} }
-- An action chosen in the action bar that the game never shows readied (the main-hand attack
-- out of a fight, live 2026-11-30) is clicked only when the game's preview under the hover is
-- that action on that creature, and only once.
do
    local held
    local k = fixture({ holds = function(spell) return held ~= nil and spell == held end })
    k.tick(1)
    k.combat.chose("Target_MainHandAttack", "Main Hand Attack"); k.tick(0.25)
    check(k.last() == "Aiming Main Hand Attack", "a chosen action is announced as readied: " .. k.last())
    local boar = { id = "boar", entity = "BOAR", name = "Boar", kind = "neutrals", position = { 0, 0, 2 } }
    k.combat.review(boar); k.tick(0.1); k.tick(0.1)
    k.taskMatch = false
    k.combat.action("interactReview", { item = boar })
    check(#k.used == 0 and k.last() == "The game has not readied Main Hand Attack",
        "a chosen action the game does not preview on the creature is not clicked, and said not readied: " .. k.last())
    k.taskMatch = nil
    k.combat.action("interactReview", { item = boar })
    check(#k.used == 1 and k.used[1] == "BOAR", "I clicks the chosen action on the aimed creature when the game previews it")
    k.tick(0.25)
    k.combat.action("interactReview", { item = boar })
    check(#k.used == 1, "a chosen action is used once")
    k.combat.chose("Zone_Cleave", "Cleave"); k.tick(0.25)
    k.combat.action("move", {})
    check(k.last() == "Action cancelled", "Delete cancels a chosen action")
    k.tick(0.25)
    k.combat.review(boar); k.combat.action("interactReview", { item = boar })
    check(#k.used == 1, "and it is not used afterwards")
    k.combat.chose("Zone_Cleave", "Cleave"); k.clock = k.clock + 61; k.tick(0.25)
    check(not k.combat.status().armed, "a choice older than a minute is forgotten")
    -- One the game still holds is not: the ranged attack stands in slot -1, which host.armed leaves
    -- out, and was forgotten while aimed (2026-12-28).
    held = "Projectile_MainHandAttack"
    k.combat.chose("Projectile_MainHandAttack", "Ranged Attack"); k.tick(0.25)
    k.clock = k.clock + 40; k.tick(0.25); k.clock = k.clock + 40; k.tick(0.25)
    check(k.combat.status().armed == "Ranged Attack", "a choice the game still holds outlasts the minute")
    held = nil; k.tick(0.25)
    check(not k.combat.status().armed, "once the game lets it go, it is gone here too")
end
-- Too far out of a fight: "Enter again walks there" is for the character that heard it, where it
-- stood then, and for as long as that holds (2026-12-28: Gale walked to the spot worked out for Tav,
-- and the same character was asked again after 30 s).
do
    local function asked()
        local b = fixture({ firingSpot = function() return { 11, 0, 0 } end })
        b.position, b.state.actor.id = { 0, 0, 0 }, "tav"; b.tick()
        b.preview = { canExecute = false, info = { "Target is too far away." } }
        local ctx = { item = { id = "web", entity = "WEB", name = "Web", kind = "objects", breakable = true, position = { 14, 0, 0 } }, from = { 0, 0, 0 },
            routeTo = function() return { reached = true, cost = 14.3, nodes = { { 7, 0, 0 }, { 12, 0, 0 } } } end,
            walkTo = function(point) b.walked = point; return true end }
        function b.press() b.combat.action("interactReview", ctx); for _ = 1, 8 do b.tick(0.25) end end
        b.press(); return b
    end
    local b = asked()
    for _ = 1, 240 do b.tick(0.25) end
    b.press(); check(b.walked and b.last() == "Walking to Web", "a minute later the same character still walks: " .. b.last())
    b = asked()
    b.state.actor = { id = "gale", name = "Gale", health = { hp = 20, max = 20 } }; b.tick(0.25)
    b.press(); check(not b.walked and b.last():find("Enter again walks there", 1, true), "another one is asked anew: " .. b.last())
    b = asked()
    b.position = { 3, 0, 0 }
    b.press(); check(not b.walked, "so is the same one from elsewhere: " .. b.last())
end
-- An enemy the game never previews its attack on is not clicked: "Attacking" was said with nothing
-- known of what the click would do (2026-12-28). One beyond reach is planned as ever.
do
    local b = fixture(); b.position = { 0, 0, 0 }
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true; b.tick()
    local imp = { id = "imp", entity = "IMP", name = "Imp", kind = "enemies", position = { 3, 0, 0 } }
    b.taskMatch = false
    b.combat.action("interactReview", { item = imp }); for _ = 1, 8 do b.tick(0.25) end
    check(#b.used == 0 and b.last() == "The game offers no attack on Imp", "no answer, no click: " .. b.last())
    b.combat.action("interactReview", { item = imp, from = { 0, 0, 0 }, routeTo = function()
        return { reached = true, cost = 20, destination = { 20, 0, 0 }, nodes = { { 20, 0, 0 } } } end })
    for _ = 1, 8 do b.tick(0.25) end
    check(b.last():find("^Too far, 20"), "one beyond this turn's reach is still planned: " .. b.last())
    b.taskMatch = nil
    b.combat.action("interactReview", { item = imp }); for _ = 1, 8 do b.tick(0.25) end
    check(#b.used == 1 and b.last() == "Attacking Imp", "with its answer the attack goes: " .. b.last())
end
-- An action chosen in the bar and then shown readied by the game is one action, said once
-- (heard 2026-12-09: "Aiming Hold Person" twice for every choice); the game's record takes over.
do
    local k = fixture()
    k.tick(1)
    k.combat.chose("Target_HoldPerson", "Hold Person", 2); k.tick(0.25)
    local said = #k.spoken
    k.armed = { key = "Target_HoldPerson/2", name = "Hold Person", spell = "Target_HoldPerson" }; k.tick(0.25)
    check(#k.spoken == said and k.last() == "Aiming Hold Person", "the game's readied action is the choice, not said again: " .. k.last())
    check(k.combat.status().armed == "Hold Person", "and stays readied as the game's")
    k.armed = { key = "Target_HoldPerson/3", name = "Hold Person", spell = "Target_HoldPerson" }; k.tick(0.25)
    check(#k.spoken == said + 1, "another level of it is another action")
end
-- An action aimed at the ground only (Jump: it cannot target a character or an item) takes no
-- creature as its target, and where the cursor rests gets the game's own answer for that point.
do
    local traced = {}
    local j
    j = fixture({ groundOnly = function(spell) return spell == "Projectile_Jump" end,
        aimArea = function() return true end, trace = function(line) traced[#traced + 1] = line end,
        pointPreviewMatches = function() return j and j.pointMatch end, takeoff = function() return j and j.off end })
    j.tick(1)
    j.state.inCombat = true; j.state.acting = { "Tav" }; j.state.myTurn = true; j.tick()
    j.armed = { key = "Projectile_Jump/0", name = "Jump", spell = "Projectile_Jump" }; j.tick()
    check(j.combat.aimsAtGround(), "Jump is aimed at the ground")
    local aimedBefore = #j.aimed
    j.combat.review({ id = "spider", entity = "SPIDER", name = "Spider", kind = "enemies", position = { 0, 0, 5 } })
    j.tick(0.2); j.tick(2)
    check(j.combat.status().aim == nil and not j.last():find("No preview", 1, true),
        "a creature is not aimed at with it, and no preview is waited for: " .. j.last())
    j.pointMatch = true
    j.preview = { canExecute = false, info = { "Not enough space" } }
    -- The match, the answer standing still, then the three updates the game's warning takes.
    local function answered() for _ = 1, 5 do j.tick(0.05) end end
    j.combat.restAt({ 4, 0, 4 }); answered()
    check(j.last() == "Not enough space", "a refused point says the game's reason: " .. j.last())
    j.preview = { canExecute = true, info = {} }
    j.combat.restAt({ 5, 0, 5 }); answered()
    check(j.last() == "can be used here" and #traced == 2, "a point it takes says so: " .. j.last())
    j.preview = { canExecute = true, aoo = true, info = {} }
    j.combat.restAt({ 6, 0, 6 }); answered()
    check(j.last() == "can be used here, provokes attacks of opportunity",
        "and the game's warning when the way there provokes: " .. j.last())
    -- Still the last point's when the answer has settled, gone two updates later.
    j.combat.restAt({ 6, 0, 7 }); j.tick(0.05); j.tick(0.05); j.tick(0.05); j.preview = { canExecute = true, info = {} }; answered()
    check(j.last() == "can be used here", "not the last point's warning: " .. j.last())
    j.preview = { canExecute = true, aoo = true, info = {} }
    -- Beyond the jump's own reach the game walks to a take-off spot first: the walk is said
    -- instead, with the hazard on it, and no jump reach (Gale through a burning web, 2026-12-20).
    j.off = { point = { 7, 0, 3 }, distance = 2.5, walk = 2.9, hazard = { name = "Fire", at = 1.1 } }
    j.combat.restAt({ 7, 0, 7 }); answered()
    check(j.last() == "walk 2.9 m, then jump, on the way: Fire, in 1.1 m, provokes attacks of opportunity",
        "a jump that walks first says the walk and the fire on it: " .. j.last())
    j.preview = { canExecute = true, info = {} }
    j.off = { point = { 8, 0, 3 }, distance = 3, hazard = { name = "Fire", at = 3, ends = true } }
    j.combat.restAt({ 8, 0, 8 }); answered()
    check(j.last() == "walk 3 m, then jump, ends in Fire", "without a route, the straight line: " .. j.last())
    j.preview = { canExecute = false, info = { "Not enough movement." } }
    j.combat.restAt({ 9, 0, 9 }); answered()
    check(j.last() == "Not enough movement.", "a refused point keeps the game's reason alone: " .. j.last())
    j.off = nil
end
-- The game's preview still for the last point, within a metre beside the new one and less than
-- the high ground's height above or below, is not the new point's: the foot of a refused ledge
-- answered for the floor above it (blindadventurer, review of #6, 2026-12-20). The game here
-- takes three frames to move its preview; the host's match rule is the real one's.
do
    local j
    j = fixture({ groundOnly = function(spell) return spell == "Projectile_Jump" end,
        aimArea = function() return true end,
        pointPreviewMatches = function(point)
            local t = j.target
            local near = math.abs(t[2] - point[2]) <= 2.3 and math.sqrt((t[1] - point[1]) ^ 2 + (t[3] - point[3]) ^ 2) <= 1
            return near, not near and "elsewhere" or nil, { t[1], t[2], t[3] }
        end })
    local function frames(n) for _ = 1, n do j.tick(0.05) end end
    j.tick(1)
    j.state.inCombat = true; j.state.acting = { "Tav" }; j.state.myTurn = true; j.tick()
    j.armed = { key = "Projectile_Jump/0", name = "Jump", spell = "Projectile_Jump" }; j.tick()
    local ledge, floor = { 4, 0, 4 }, { 4.4, 2, 4.3 }
    j.target, j.preview = { 0, 0, 0 }, { canExecute = true, info = {} }
    j.combat.restAt(ledge); frames(1)
    j.target, j.preview = { 4, 0, 4 }, { canExecute = false, info = { "Not enough space" } }
    frames(5)
    check(j.last() == "Not enough space", "the ledge's foot is refused: " .. j.last())
    local said = #j.spoken
    j.combat.restAt(floor); frames(3)
    check(#j.spoken == said, "the floor above is not answered with the ledge's refusal: " .. j.last())
    j.target, j.preview = { 4.4, 2, 4.3 }, { canExecute = true, info = {} }
    frames(5)
    check(j.last() == "can be used here", "it is answered once the game's preview is there: " .. j.last())
    -- The other way round: Enter on the refused ledge while the preview is still the floor's.
    local used = #j.used
    j.combat.action("interactCursor", { cursor = ledge }); frames(3)
    check(#j.used == used, "Enter on the ledge is not clicked on the floor's answer: " .. j.last())
    j.target, j.preview = { 4, 0, 4 }, { canExecute = false, info = { "Not enough space" } }
    frames(2)
    check(#j.used == used and j.last() == "Not enough space", "the ledge's own refusal decides: " .. j.last())
end
-- A cone aimed beyond its reach, Enter right after the cursor rested there: the game pulls its
-- target in along the line and keeps it there, already the point's answer; Enter says the
-- game's refusal at once and clicks nothing (review of #6, 2026-12-21: it waited a second for
-- the target to move and clicked with only "Action at the cursor").
do
    local j
    j = fixture({ areaKind = function(spell) return spell == "Zone_Cone" and "zone" or nil end,
        caught = function() return {}, 0 end,
        aimArea = function(point) if point then j.target = { 5, 0, 0 } end; return true end,
        watchArea = function() return true end,
        pointPreviewMatches = function(point, spell, zone)
            local t = j.target
            local near = math.sqrt((t[1] - point[1]) ^ 2 + (t[3] - point[3]) ^ 2) <= 1
            local onLine = zone == true and t[3] == point[3]
            return near or onLine, not (near or onLine) and "elsewhere" or nil, { t[1], t[2], t[3] }
        end })
    local function frames(n) for _ = 1, n do j.tick(0.05) end end
    j.tick(1)
    j.state.inCombat = true; j.state.acting = { "Tav" }; j.state.myTurn = true; j.tick()
    j.armed = { key = "Zone_Cone/0", name = "Cone", spell = "Zone_Cone" }; j.tick()
    j.target, j.preview = { 0, 0, 0 }, { canExecute = false, info = { "Not enough space" } }
    local beyond = { 8, 0, 0 }
    j.combat.restAt(beyond); frames(2)
    local used = #j.used
    j.combat.action("interactCursor", { cursor = beyond }); frames(3)
    check(#j.used == used and j.last() == "Not enough space",
        "Enter on a cone beyond its reach after the rest says the game's refusal at once: " .. j.last())
end
-- The cursor rested at a point, then the scanner aimed the game at a creature within a metre of
-- it: Enter back at the point is a new aim there, and the creature's answer is not taken for it
-- (review of #6, 2026-12-22: a legal point was refused, a refused one clicked).
do
    local j
    j = fixture({ areaKind = function(spell) return spell == "Target_Shatter" and "area" or nil end,
        caught = function() return {}, 0 end,
        aimArea = function() return true end,
        watchArea = function() return true end,
        pointPreviewMatches = function(point)
            local t = j.target
            local near = math.sqrt((t[1] - point[1]) ^ 2 + (t[3] - point[3]) ^ 2) <= 1
            return near, not near and "elsewhere" or nil, { t[1], t[2], t[3] }
        end })
    local function frames(n) for _ = 1, n do j.tick(0.05) end end
    j.tick(1)
    j.state.inCombat = true; j.state.acting = { "Tav" }; j.state.myTurn = true; j.tick()
    j.armed = { key = "Target_Shatter/0", name = "Shatter", spell = "Target_Shatter" }; j.tick()
    local point = { 4, 0, 4 }
    j.target, j.preview = { 4, 0, 4 }, { canExecute = true, info = {} }
    j.combat.restAt(point); frames(2)
    j.combat.review({ id = "g", entity = "g", name = "Goblin", kind = "enemies", position = { 4.6, 0, 4 } })
    j.target, j.preview = { 4.6, 0, 4 }, { canExecute = false, info = { "Not enough space" } }
    frames(2)
    local used, said = #j.used, #j.spoken
    j.combat.action("interactCursor", { cursor = point }); frames(3)
    for i = said + 1, #j.spoken do
        check(j.spoken[i] ~= "Not enough space", "the creature's refusal is not the point's: " .. j.spoken[i])
    end
    check(#j.used == used, "nothing is clicked before the game has answered for the point")
    j.target, j.preview = { 4, 0, 4 }, { canExecute = true, info = {} }
    frames(2)
    check(#j.used == used + 1, "the legal point is used once the game's preview is there: " .. j.last())
end
-- The walk's own jump (c.useAtPoint, a11y-world autoJump): readied from the bar, aimed at the
-- landing, used there once the game's preview for that point allows it, unsaid as an aim; a
-- point the game refuses is cancelled and its reason handed back. Not in a fight.
do
    local readied, j = {}, nil
    j = fixture({ groundOnly = function(spell) return spell == "Projectile_Jump" end,
        aimArea = function(point) j.aimedAt = point; return true end,
        readyAction = function(spell) readied[#readied + 1] = spell; j.armed = { key = spell .. "/0", name = "Jump", spell = spell }; return true end,
        pointPreviewMatches = function(point) return j.aimedAt ~= nil and point[3] == j.aimedAt[3] end })
    j.tick(1)
    local results = {}
    local said = #j.spoken
    check(j.combat.useAtPoint("Projectile_Jump", { 0, 0, 17 }, function(ok, why) results[#results + 1] = { ok, why } end),
        "the walk's jump starts")
    for _ = 1, 10 do j.tick(0.1) end
    check(readied[1] == "Projectile_Jump" and j.used[#j.used] and j.used[#j.used][3] == 17 and results[1] and results[1][1] == true,
        "it is readied, aimed at the landing and used there")
    for i = said + 1, #j.spoken do check(not j.spoken[i]:find("Aiming", 1, true), "its aim is not said: " .. j.spoken[i]) end
    j.armed = nil; j.tick(0.3); j.aimedAt = nil
    j.preview = { canExecute = false, info = { "Target is too far!" } }
    local used = #j.used
    j.combat.useAtPoint("Projectile_Jump", { 0, 0, 30 }, function(ok, why) results[#results + 1] = { ok, why } end)
    for _ = 1, 10 do j.tick(0.1) end
    check(#j.used == used and results[2] and results[2][1] == false and results[2][2] == "Target is too far!" and j.cancelled > 0,
        "a landing the game refuses is not jumped to, and its reason comes back")
    j.armed = nil; j.tick(0.3); j.aimedAt = nil
    j.preview = { canExecute = true, info = {} }
    local cancelled = j.cancelled
    j.combat.useAtPoint("Projectile_Jump", { 0, 0, 17 }, function() error("cancelled jump completed") end)
    j.tick(0.1); j.combat.cancelAuto()
    for _ = 1, 10 do j.tick(0.1) end
    check(j.cancelled == cancelled + 1 and #j.used == used, "stopping a pending jump cancels it before the click")
    j.state.inCombat = true; j.tick(0.3)
    check(not j.combat.useAtPoint("Projectile_Jump", { 0, 0, 17 }, function() end), "and never in a fight")
end
-- A breakable object is aimed at and struck like a creature (a cage's weak bottom, 2026-11-30).
local bottom = { id = "bottom", entity = "BOTTOM", name = "Weak bottom", kind = "objects", breakable = true, position = { 0, 0, 1 } }
g.tick(2); g.combat.review(bottom); g.tick(0.1); g.tick(0.1)
g.combat.action("interactReview", { item = bottom })
check(g.used[#g.used] == "BOTTOM" and g.last() == "Shortbow on Weak bottom", "a readied attack strikes a breakable object: " .. g.last())
local lever = { id = "lever", entity = "LEVER", name = "Lever", kind = "objects", position = { 0, 0, 1 } }
g.combat.review(lever)
g.combat.action("interactReview", { item = lever })
check(g.used[#g.used] == "BOTTOM" and g.last() == "No target", "an object that cannot be broken is not aimed at: " .. g.last())
-- A reason the game does not name (an attack with the action used up, lenar on the ledge,
-- 2026-12-23): what lacks for the action, from the shared reasons; without one the plain word.
do
    local lacking, asked
    local r = fixture({ lacking = function(spell) return lacking and lacking(spell) end })
    r.tick(1); r.state.inCombat = true; r.state.acting = { "Tav" }; r.state.myTurn = true; r.tick()
    local text = r.combat.previewText({ canExecute = false, info = {} })
    check(text == "cannot be used here", "no reason known: " .. text)
    lacking = function(spell) asked = spell; return spell and "needs action" or nil end
    text = r.combat.previewText({ canExecute = false, info = {}, spell = "Target_MainHandAttack" })
    check(text == "needs action" and asked == "Target_MainHandAttack", "what lacks for the refused action is said: " .. text)
    text = r.combat.previewText({ canExecute = false, info = { "Out of range" }, spell = "Target_MainHandAttack" })
    check(text == "Out of range", "the game's own reason goes first: " .. text)
end

-- Answer keys.
f.order = { { name = "Tav", current = false, health = { hp = 20, max = 30 } },
    { name = "Imp", enemy = true, current = true, health = { hp = 7, max = 13 } } }
f.combat.action("combatStatus")
check(f.last() == "Tav, 20 of 30 health, action, bonus action, reaction, 9 m movement", "R: " .. f.last())
-- R ends with the character's effects, as the icons under its portrait show them.
f.state.actor.conditions = { "Bless", "Poisoned" }
f.combat.action("combatStatus")
check(f.last() == "Tav, 20 of 30 health, action, bonus action, reaction, 9 m movement, Bless, Poisoned", "R with effects: " .. f.last())
f.state.actor.conditions = nil
f.combat.action("combatOrder")
check(f.last() == "Tav 20 of 30 health; Imp enemy acting now 7 of 13 health", "Shift+R: " .. f.last())
check(f.combat.action("combatHud") and f.hud == 1, "Tab opens the action bar")
-- The blow that ends the fight is in the log with its end, a death by it a moment after: both are
-- said, the blow before "Combat over"; later lines are quiet, as outside any fight (2026-12-27).
f.lines[#f.lines + 1] = "Imp takes 15 damage."; f.kinds[#f.lines] = ""
f.state.inCombat = false; f.tick()
check(f.queued[#f.queued] == "Combat over", "the end of a fight is announced")
check(f.queued[#f.queued - 1] == "Imp takes 15 damage.", "after the blow that ended it: " .. tostring(f.queued[#f.queued - 1]))
f.lines[#f.lines + 1] = "Summoned Spider vanished."; f.kinds[#f.lines] = ""
f.tick()
check(f.queued[#f.queued] == "Summoned Spider vanished.", "a death just after the end is said too: " .. f.queued[#f.queued])
for _ = 1, 20 do f.tick() end
f.lines[#f.lines + 1] = "Halsin ended Wild Shape."; f.kinds[#f.lines] = ""
f.tick()
check(f.queued[#f.queued] ~= "Halsin ended Wild Shape.", "the log is quiet again after that")

-- A planned walk is shown to the game as a resting cursor would be; when the game's move
-- preview says it provokes attacks of opportunity, that follows the route, queued.
do
    local p = fixture(); p.tick()
    p.state.inCombat = true; p.state.myTurn = true; p.state.acting = { "Tav" }; p.tick()
    local walks = p.walks
    p.preview = { task = true, aoo = true, info = {} }
    local ctx = { cursor = { 3, 0, 4 }, route = function() return { reached = true, cost = 5 } end }
    check(p.combat.action("move", ctx) and p.last() == "Reachable, costs 5 m, 4 m left after", "the plan is said first: " .. p.last())
    check(walks[1] and walks[1][1] == 3, "the planned spot is shown to the game")
    local said = #p.queued
    p.tick(0.05)
    check(#p.queued == said, "the warning waits for the game's preview")
    for _ = 1, 3 do p.tick(0.02) end
    check(p.queued[#p.queued] == "provokes attacks of opportunity", "the game's warning follows, queued: " .. tostring(p.queued[#p.queued]))
    p.tick(0.3)
    check(#p.queued == said + 1, "and is said once")
    p.combat.clearSpot()
    check(walks[#walks] == false, "giving the spot up gives the hover back")
    -- No warning from the game, nothing said.
    p.preview = { task = true, aoo = false, info = {} }
    p.combat.planSpot({ 6, 0, 1 }); for _ = 1, 5 do p.tick(0.05) end
    check(#p.queued == said + 1, "a walk the game does not warn about adds nothing")
    -- With an action readied the walk is not previewed; readying one gives the hover back.
    p.armed = { key = "Target_MainHandAttack/0", name = "Main Hand Attack" }; p.tick(0.3)
    check(walks[#walks] == false, "readying an action gives the walk's hover back")
    local count = #walks
    p.combat.planSpot({ 7, 0, 1 })
    check(#walks == count, "with an action readied the spot is not previewed as a walk")
    -- The warning is read when the game's move preview is for the spot and its path worked out,
    -- three updates after, not after a fixed wait; a preview that never comes says nothing.
    p.armed = nil; p.tick(0.3)
    p.preview = { task = true, aoo = true, info = {} }
    p.walkMatch = false
    said = #p.queued
    p.combat.planSpot({ 8, 0, 1 }); p.tick(0.5)
    check(#p.queued == said, "the warning waits for the game's move preview of the spot, however long")
    p.walkMatch = true; p.tick(0.02); p.tick(0.02); p.tick(0.02)
    check(#p.queued == said, "and is given three updates once it is there")
    p.tick(0.02)
    check(p.queued[#p.queued] == "provokes attacks of opportunity", "then read: " .. tostring(p.queued[#p.queued]))
    p.walkMatch = false; said = #p.queued
    p.combat.planSpot({ 9, 0, 1 }); p.tick(0.5); p.tick(0.6); p.tick(0.5)
    check(#p.queued == said, "a move preview that never comes says nothing")
end

-- The warning a planned walk hears, frame by frame as the game gave it (aim-frames of 2026-12-10,
-- log-109): the preview task has finished its search for the point while the interface still shows the
-- last point's warning for two updates. Until 2026-12-28 it was read one update after the search: a
-- warning said that the game took back, and one left out.
do
    -- 67747.341: finished with the last goal's warning still on, gone two updates later; the point is safe.
    -- 67748.199: the mirror, off when the search ended, on two updates later; the walk provokes.
    -- 67762.608: a search still open for the point, then finished, and the warning two updates on.
    local W = "provokes attacks of opportunity"
    local function heard(frames)
        local p = fixture(); p.tick()
        p.state.inCombat = true; p.state.myTurn = true; p.state.acting = { "Tav" }; p.tick()
        p.walkMatch = false
        p.combat.planSpot({ 3, 0, 4 })
        local before, at = #p.queued, nil
        for i = 1, 12 do
            local f = frames[math.min(i, #frames)]
            p.walkMatch, p.preview = f[1], { task = true, aoo = f[2], info = {} }
            p.tick(0.015)
            if #p.queued > before and not at then at = i end
        end
        return p.queued[before + 1], at
    end
    local said = heard({ { false, true }, { true, true }, { true, true }, { true, false } })
    check(said == nil, "a warning the game takes back is not said: " .. tostring(said))
    local late, at = heard({ { false, false }, { true, false }, { true, false }, { true, true } })
    check(late == W and at == 5, "one that comes two updates after the search is: " .. tostring(late) .. " " .. tostring(at))
    late, at = heard({ { false, false }, { false, false }, { true, false }, { true, false }, { true, true } })
    check(late == W and at == 6, "counted from the end of the search: " .. tostring(at))
    check(heard({ { true, true }, { false, true }, { true, true }, { true, true }, { true, false } }) == nil,
        "and anew when the game searches again")
end

-- A spot no walk of this turn reaches (a jump away): answers come from there, no walk to it is
-- previewed, and the last spot's walk is let go.
do
    local b = fixture(); b.position = { 0, 0, 0 }
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true; b.tick()
    b.combat.planSpot({ 3, 0, 3 }); check(#b.walks == 1 and b.walks[1], "a reachable spot previews the walk")
    b.combat.planSpot({ 20, 0, 3 }, true)
    check(b.walks[#b.walks] == false and b.combat.walk == nil, "one beyond it previews none")
    b.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; b.tick()
    b.fromThere = { canExecute = true, info = {}, hit = 70 }
    b.combat.review({ id = "imp", entity = "IMP", name = "Imp", kind = "enemies" }); b.tick(0.1); b.tick(0.1)
    check(b.last() == "From there, 70% to hit" and b.askedFrom.point[1] == 20, "and a target answers from it: " .. b.last())
end

-- The host's answer from a planned spot: the fork's hit chance, left out only where the game allows
-- the action and shows no chance itself; an enemy too far from where the character stands shows
-- none, and has one from the spot. And which area spells strike their target, by their own roll.
do
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    local tav = { Uuid = { EntityUuid = "tav" } }
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local player = vm({ SelectedCharacter = vm({ EntityUUID = "tav" }), UIData = vm({}) })
    local bar = { Type = "ls::UIWidget", VisualChildrenCount = 0, GetProperty = function(_, key)
        return ({ Name = "HotBar", DataContext = vm({ CurrentPlayer = player }) })[key] end }
    local root = { Type = "Canvas", VisualChildrenCount = 1, VisualChild = function() return bar end }
    local rolls = { Projectile_IceKnife = "Attack(AttackType.RangedSpellAttack)",
        Projectile_Fireball = "not SavingThrow(Ability.Dexterity, SourceSpellDC()) " }
    _G.Ext = { UI = { GetRoot = function() return root end }, Entity = { Get = function() return tav end },
        StaticData = { GetAll = function() return {} end },
        Stats = { Get = function(id) return { SpellRoll = { Default = rolls[id] } } end },
        Navigation = { GetHitChance = function() return { Total = 70, Advantage = false, Disadvantage = false } end,
            ValidateFrom = function() return { Valid = true, Code = 1 } end } }
    _G.Nav = { nameOf = function(e) return e.Uuid.EntityUuid end, positionOf = function() return { 0, 0, 0 } end }
    local h = module("a11y-combat-host").new()
    local function hit(base) local p = h.previewFrom({}, "Projectile_EldritchBlast", { 5, 0, 5 }, base); return p and p.canExecute and p.hit end
    local far, silent, shows = hit({ canExecute = false, info = {} }), hit({ canExecute = true, info = {} }), hit({ canExecute = true, hit = 40 })
    _G.Ext.Navigation.ValidateFrom = function() return { Valid = false, Code = 6 } end
    local corpse = h.previewFrom({}, "Projectile_EldritchBlast", { 5, 0, 5 }, { canExecute = false, info = {} })
    local ice, fire = h.strikesTarget("Projectile_IceKnife"), h.strikesTarget("Projectile_Fireball")
    -- Meant for a creature or for a place, by the stats of Patch 8 (Spell_Target.txt, Spell_Zone.txt).
    do
        local get, stats = _G.Ext.Stats.Get, { Target_Bless = { SpellType = "Target", TargetConditions = "Character() and not Dead() and not Enemy()" },
            Target_MistyStep = { SpellType = "Target", TargetConditions = "CanStand('') and not Character() and not Self()" },
            Zone_Cleave = { SpellType = "Zone", SpellRoll = { Default = "Attack(AttackType.MeleeWeaponAttack)" } } }
        _G.Ext.Stats.Get = function(id) return stats[id] end
        check(h.creatureSpell("Target_Bless") and not h.creatureSpell("Target_MistyStep") and not h.creatureSpell("Zone_Cleave"),
            "only what is meant for a creature is said to go to the ground")
        _G.Ext.Stats.Get = get
    end
    -- A flight blocked from the spot itself is asked again from the places beside it, as the game
    -- moves the character there itself; never from one that cannot be stood on, on another floor
    -- or further off (2026-12-27: blocked at an edge, clear 2 cm beside it).
    local nav, flags, height, asked = _G.Ext.Navigation, {}, 0, 0
    nav.ValidateFrom = function() return { Valid = true, Code = 1 } end
    local open = function() return false end
    nav.ProjectilePathFrom = function(_, _, _, p) asked = asked + 1; return { Interrupted = not open(p), BlockedByRoof = false } end
    nav.SampleTile = function(p) return { Flags = flags, MaxHeight = height } end
    local function shot() asked = 0; return h.previewFrom({}, "Projectile_EldritchBlast", { 5.1, 0, 5.1 }, nil).shot end
    open = function() return true end; local clear, once = shot(), asked
    open = function(p) return p[1] > 5.6 end; local beside = shot()
    open = function(p) return p[1] > 6 end; local farther = shot()
    open = function(p) return p[1] > 5.6 end
    flags = { "WalkBlock" }; local wall = shot(); flags, height = {}, 3; local ledge = shot(); height = 0
    nav.SampleTile = nil; local older = shot()
    _G.Ext, _G.Nav = saved.Ext, saved.Nav
    check(clear.interrupted == false and clear.beside == nil and once == 1, "a free flight is asked once: " .. once)
    check(beside.interrupted == false and beside.beside == true, "a free one from beside the spot is the answer")
    check(farther.interrupted and wall.interrupted and ledge.interrupted, "not a metre off, in a wall or on another floor")
    check(older.interrupted == true, "an extender without the tiles answers as before")
    check(far == 70, "refused from here, allowed from the spot: its chance from the spot: " .. tostring(far))
    check(corpse and corpse.canExecute == false and corpse.hit == nil, "refused from the spot as well (a corpse): no chance is made up")
    check(silent == nil and shows == 70, "a chance the game keeps to itself is not said: " .. tostring(silent))
    check(ice and not fire, "Ice Knife strikes its target, Fireball only bursts")
end

-- A shot from a planned spot: whether an enemy other than the target threatens it is asked at the
-- spot, not where the character stands, and the one disadvantage that makes goes in or out of the
-- game's chance. Components by the extender's headers (Combat.h, Data.h, RootTemplates.h); the
-- rule and the 2.3 m read in the executable and Data.txt (2026-12-29).
do
    local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
    local saved = { Ext = _G.Ext, Nav = _G.Nav, WorldUI = _G.WorldUI }
    local places, range = {}, 1.5
    local function creature(id, at, more)
        local parts = { Uuid = game.struct("ls::uuid::Component", { EntityUuid = id }), CombatIsThreatened = game.none,
            ThreatRange = range and game.struct("eoc::combat::ThreatRangeComponent", { Range = range, TargetCeiling = 0, TargetFloor = 0 }) or game.none,
            StatusIncapacitated = game.none, Invisibility = game.none }
        for k, v in pairs(more or {}) do parts[k] = v end
        places[id] = at
        return game.entity(parts)
    end
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local bar = { Type = "ls::UIWidget", VisualChildrenCount = 0, GetProperty = function(_, key)
        return ({ Name = "HotBar", DataContext = vm({ CurrentPlayer = vm({ SelectedCharacter = vm({ EntityUUID = "tav" }), UIData = vm({}) }) }) })[key] end }
    local canvas = { Type = "Canvas", VisualChildrenCount = 1, VisualChild = function() return bar end }
    local function body() return game.struct("eoc::BoundComponent", { Bound = game.struct("Bound", { Scale = 1,
        AIBounds = game.map("AIBounds", { Hit = game.struct("BoundData", { Size = 0.5 }) }) }) }) end
    local target, other = creature("target", { 20, 0, 0 }), nil
    -- by: who threatens where the character stands; hit: the game's answer for the spot.
    local function ask(by, hit, spot, roll, planned)
        local tav = creature("tav", { 0, 0, 0 }, { Bound = body(),
            CombatIsThreatened = by and game.struct("eoc::combat::IsThreatenedComponent", { ThreatenedBy = game.list("Array", by) }) or game.none })
        hit.Total = math.floor(hit.Probability * 100 + 0.5)
        _G.WorldUI = nil
        _G.Ext = { UI = { GetRoot = function() return canvas end }, Entity = { Get = function() return game.hand(tav) end },
            StaticData = { GetAll = function() return {} end },
            Stats = { Get = function() return { SpellRoll = { Default = roll or "Attack(AttackType.RangedWeaponAttack);CastOffhand[Attack(AttackType.RangedOffHandWeaponAttack)]" } } end },
            Navigation = { GetHitChance = function() return hit end, ValidateFrom = function() return { Valid = true, Code = 1 } end } }
        _G.Nav = { nameOf = function(e) return e.Uuid.EntityUuid end, positionOf = function(e) return places[e.Uuid.EntityUuid] end }
        local h = module("a11y-combat-host").new()
        h.enemies = function()
            local out = { { name = "Target", entity = game.hand(target) } }
            if other then out[2] = { name = "Imp", entity = game.hand(other) } end
            return out
        end
        local p = game.call(h.previewFrom, game.hand(target), "Projectile_MainHandAttack", spot, nil, planned ~= false)
        _G.Ext, _G.Nav, _G.WorldUI = saved.Ext, saved.Nav, saved.WorldUI
        return p
    end
    local function plain() return { Probability = 0.7, Advantage = false, Disadvantage = false, DisadvantageCount = 0 } end
    local function worse() return { Probability = 0.49, Advantage = false, Disadvantage = true, DisadvantageCount = 1 } end
    local spot = { 10, 0, 0 }
    other = creature("imp", { 12, 0, 0 })
    local p = ask(nil, plain(), spot)
    check(p.hit == 49 and p.disadvantage and p.threat.by == "Imp", "a spot 2 m from another enemy: at a disadvantage: " .. tostring(p.hit))
    p = ask(nil, plain(), spot, nil, false)
    check(p.hit == 70 and not p.disadvantage and p.threat == nil, "the game's own firing spot stays as the game says it")
    p = ask(nil, plain(), spot, "Attack(AttackType.MeleeWeaponAttack)")
    check(p.hit == 70 and not p.disadvantage, "a melee attack has none for it")
    p = ask(nil, plain(), spot, "not SavingThrow(Ability.Dexterity, SourceSpellDC())")
    check(p.hit == 70 and not p.disadvantage, "nor has a saving throw")
    p = ask(nil, { Probability = 0.91, Advantage = true, Disadvantage = false, DisadvantageCount = 0 }, spot)
    check(p.hit == 70 and p.advantage and p.disadvantage, "with an advantage the two cancel out: " .. tostring(p.hit))
    p = ask(nil, worse(), spot)
    check(p.hit == 49 and p.disadvantage, "a second disadvantage changes nothing")
    for what, enemy in pairs({ ["2.02 m off"] = creature("imp", { 12.02, 0, 0 }), ["2.4 m below"] = creature("imp", { 11, -2.4, 0 }),
        ["stunned"] = creature("imp", { 11, 0, 0 }, { StatusIncapacitated = game.struct("eoc::status::IncapacitatedComponent", {}) }),
        ["invisible"] = creature("imp", { 11, 0, 0 }, { Invisibility = game.struct("eoc::InvisibilityComponent", {}) }) }) do
        local at = what == "2.02 m off" and { 12.02, 0, 0 } or what == "2.4 m below" and { 11, -2.4, 0 } or { 11, 0, 0 }
        other = enemy; places.imp = at
        p = ask(nil, plain(), spot)
        check(p.hit == 70 and not p.disadvantage, "an enemy " .. what .. " threatens nobody there: " .. tostring(p.hit))
    end
    -- Out of a melee: threatened where the character stands, not at the spot.
    other = creature("imp", { 1, 0, 0 })
    p = ask({ other }, worse(), spot)
    check(p.hit == 70 and not p.disadvantage and p.threat.now and not p.threat.there, "a spot out of the melee has none: " .. tostring(p.hit))
    local two = worse(); two.DisadvantageCount = 2
    p = ask({ other }, two, spot)
    check(p.hit == 49 and p.disadvantage, "another disadvantage stays")
    p = ask({ other }, { Probability = 0.7, Advantage = true, Disadvantage = true, DisadvantageCount = 1 }, spot)
    check(p.hit == 91 and p.advantage and not p.disadvantage, "and an advantage it hid counts: " .. tostring(p.hit))
    p = ask({ target }, worse(), spot)
    check(p.hit == 49 and p.disadvantage, "the target itself is the game's to count, by the distance from the spot")
    -- No threat range to be read: the game's answer is left alone.
    range = nil
    target, other = creature("target", { 20, 0, 0 }), creature("imp", { 1, 0, 0 })
    p = ask({ other }, worse(), spot)
    check(p.hit == 49 and p.disadvantage and p.threat == nil, "nothing known, nothing changed")
end

-- An action allowed from the planned spot with no chance to name is said as allowed.
do
    local b = fixture(); b.position = { 0, 0, 0 }
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true
    b.armed = { key = "Target_Bless/1", name = "Bless", spell = "Target_Bless" }; b.tick()
    b.combat.planSpot({ 5, 0, 5 }); b.fromThere = { canExecute = true, info = {} }
    b.combat.review({ id = "gale", entity = "GALE", name = "Gale", kind = "allies" }); b.tick(0.1); b.tick(0.1)
    check(b.last() == "From there, can be used here", "allowed without a chance: " .. b.last())
end

-- Enter on a creature under the cursor with an area spell: one that strikes its target (Ice
-- Knife) is used on the creature, one that only bursts (Fireball) at the cursor's point.
do
    local b = fixture({ areaKind = function() return "area" end, strikesTarget = function(s) return s == "Projectile_IceKnife" end,
        watchArea = function() return true end, aimArea = function() return true end })
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true
    b.armed = { key = "Projectile_IceKnife/1", name = "Ice Knife", spell = "Projectile_IceKnife" }; b.tick()
    local gob = { id = "gob", entity = "GOB", name = "Goblin", kind = "enemies" }
    b.combat.action("interactCursor", { cursor = { 1, 0, 1 }, under = gob }); b.tick(0.1); b.tick(0.1)
    check(#b.used == 1 and b.used[1] == "GOB", "Ice Knife strikes the creature under the cursor")
    b.combat.action("interactCursor", { cursor = { 4, 0, 1 } }); b.tick(0.1); b.tick(0.1)
    check(#b.used == 2 and b.used[2][1] == 4, "and bare ground at the cursor")
    b.armed = { key = "Projectile_Fireball/3", name = "Fireball", spell = "Projectile_Fireball" }; b.tick(0.3)
    b.combat.action("interactCursor", { cursor = { 1, 0, 1 }, under = gob }); b.tick(0.1); b.tick(0.1)
    check(#b.used == 3 and type(b.used[3]) == "table" and b.used[3][1] == 1, "Fireball bursts at the point itself")
end

-- A creature only seen earlier is no target, and the press says why.
do
    local b = fixture()
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true
    b.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; b.tick()
    b.combat.action("interactReview", { item = { id = "fezk", name = "Fezk", kind = "enemies", remembered = true } })
    check(b.last() == "not visible" and #b.used == 0, "a remembered enemy: " .. b.last())
    b.combat.action("interactReview", {}); check(b.last() == "No target", "nothing picked at all: " .. b.last())
end

-- An answer heard for a planned spot: Enter says what the click will really do, and asks first
-- even with the question switched off.
do
    for _, asks in ipairs({ true, false }) do
        local b = fixture(); b.combat.asks = function() return asks end
        b.position = { 0, 0, 0 }
        b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true
        b.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; b.tick()
        local gob = { id = "gob", entity = "GOB", name = "Goblin", kind = "enemies" }
        b.preview = { canExecute = true, hit = 65, info = {} }
        b.firing = { distance = 3, walk = 3, rise = 0 }
        b.fromThere = { canExecute = true, info = {}, hit = 70 }
        b.combat.planSpot({ 5, 0, 5 }); b.combat.review(gob); b.tick(0.1); b.tick(0.1)
        check(b.last() == "From there, 70% to hit", "stepping answers from the planned spot: " .. b.last())
        b.combat.action("interactReview", { item = gob })
        check(#b.used == 0 and b.last() == "Fire Bolt on Goblin, firing spot route 3 m, 65% to hit, press again to confirm",
            "Enter asks with the real shot: " .. b.last())
        b.combat.action("interactReview", { item = gob }); check(#b.used == 1, "the second press uses it")
        -- The neighbour: an answer from where the character stands needs no question with it off.
        b.combat.clearSpot(); b.combat.review(gob); b.tick(0.1); b.tick(0.1)
        b.combat.action("interactReview", { item = gob })
        check(#b.used == (asks and 1 or 2), "with no planned spot the setting decides")
    end
end

-- An action meant for a creature, used at bare ground, says so; one meant for a place does not.
do
    local b = fixture({ creatureSpell = function(s) return s == "Projectile_FireBolt" end })
    b.combat.asks = function() return true end
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true
    local function enter() b.combat.action("interactCursor", { cursor = { 4, 0, 1 } }); b.tick(0.1); b.tick(0.1) end
    b.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; b.tick()
    enter(); check(b.last() == "Fire Bolt on the ground at the cursor, press again to confirm", "the question names the ground: " .. b.last())
    enter(); check(#b.used == 1 and b.last() == "Fire Bolt on the ground at the cursor", "and it can still be cast there: " .. b.last())
    b.armed = { key = "Projectile_Jump/0", name = "Jump", spell = "Projectile_Jump" }; b.tick(0.3)
    enter(); check(b.last() == "Jump at the cursor, press again to confirm", "a jump is meant for a place: " .. b.last())
end

-- An enemy selected, then an action readied, then Enter: it is still the selection.
do
    local b = fixture()
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true; b.tick()
    local nrog = { id = "nrog", entity = "NROG", name = "Nrog", kind = "enemies" }
    b.combat.review(nrog)
    b.armed = { key = "Target_MainHandAttack/0", name = "Main Hand Attack", spell = "Target_MainHandAttack" }; b.tick()
    local said = #b.spoken
    b.tick(0.5); check(#b.spoken == said, "readying says nothing more about it")
    b.combat.action("interactReview", { item = nrog }); b.tick(0.1); b.tick(0.1)
    check(#b.used == 1 and b.used[1] == "NROG" and b.last() == "Main Hand Attack on Nrog", "Enter uses the action on it: " .. b.last())
    b.preview = { canExecute = false, info = { "Not enough movement" } }
    b.combat.action("interactReview", { item = { id = "gob", entity = "GOB", name = "Goblin", kind = "enemies" } }); b.tick(0.1); b.tick(0.1)
    check(#b.used == 1 and b.last() == "Not enough movement", "a refusal is still said, and nothing clicked: " .. b.last())
    b.combat.action("interactReview", { item = { id = "door", entity = "DOOR", name = "Exit", kind = "exits" } })
    check(b.last() == "No target", "an exit is no target: " .. b.last())
end

-- Enter's question names the caster's own side the area catches, and only them.
do
    local b
    b = fixture({ areaKind = function(s) return s ~= "Projectile_FireBolt" and "area" or nil end,
        strikesTarget = function(s) return s == "Projectile_IceKnife" end,
        caught = function(except) b.except = except; return b.caught end,
        watchArea = function() return true end, aimArea = function() return true end })
    b.combat.asks = function() return true end
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true
    local gob = { id = "gob", entity = "GOB", name = "Goblin", kind = "enemies" }
    local function enter(ctx) b.combat.action(ctx.item and "interactReview" or "interactCursor", ctx); b.tick(0.1); b.tick(0.1) end
    b.caught = { { name = "Archer", side = "enemies" }, { name = "lenar", side = "allies" } }
    b.armed = { key = "Projectile_IceKnife/1", name = "Ice Knife", spell = "Projectile_IceKnife" }; b.tick(); b.combat.review(gob); b.tick(0.1); b.tick(0.1)
    enter({ item = gob })
    check(b.last() == "Ice Knife on Goblin, 85% to hit, hits allies: lenar, press again to confirm" and b.except == "GOB", "at a creature: " .. b.last())
    b.armed = { key = "Projectile_Fireball/3", name = "Fireball", spell = "Projectile_Fireball" }; b.tick(0.3)
    enter({ cursor = { 4, 0, 1 } })
    check(b.last() == "Fireball at the cursor, hits allies: lenar, press again to confirm", "at a point: " .. b.last())
    b.caught = { { name = "Archer", side = "enemies" } }
    enter({ cursor = { 8, 0, 1 } })
    check(b.last() == "Fireball at the cursor, press again to confirm", "enemies alone are not listed again: " .. b.last())
end

-- A shot that is only blocked: Enter says what is in the way, asks nothing and clicks nothing. One
-- too far as well is still the game's to walk to, and out of a fight the click goes as ever.
do
    local b = fixture(); b.combat.asks = function() return true end; b.position = { 0, 0, 0 }
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true
    b.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; b.tick()
    local gob = { id = "gob", entity = "GOB", name = "Goblin", kind = "enemies" }
    b.preview = { canExecute = false, hit = 60, info = { "Path is interrupted!" } }
    b.shot = { interrupted = true, blockers = { "Heavy Oak Door" }, finish = { 3, 1, 0 } }
    b.combat.review(gob); b.tick(0.1); b.tick(0.1)
    for _ = 1, 2 do
        b.combat.action("interactReview", { item = gob })
        check(#b.used == 0 and b.last() == "blocked by Heavy Oak Door", "blocked by a thing: " .. b.last())
    end
    b.shot = { interrupted = true, blockers = {}, launch = { 0, 1.3, 0 }, finish = { 7, 1.3, 0 } }
    b.combat.action("interactReview", { item = gob }); check(b.last() == "blocked, 7 m", "by a wall: " .. b.last())
    b.preview = { canExecute = false, info = { "Target is too far!", "Path is interrupted!" } }
    b.combat.action("interactReview", { item = gob })
    check(b.last():find("press again to confirm$"), "too far as well: the click may walk, so it is asked: " .. b.last())
    b.preview = { canExecute = false, info = { "Path is interrupted!" } }
    b.state.inCombat = false; b.tick(0.3); b.combat.review(gob); b.tick(0.1); b.tick(0.1)
    b.combat.action("interactReview", { item = gob }); check(#b.used == 1, "out of a fight it is clicked as before")
end

-- Nothing left to take of a spell's several targets: the refusal names the key that casts with those
-- taken. Not before one is taken, for another refusal, or for one target.
do
    local tg, key
    local b = fixture({ targeting = function() return tg end })
    b.combat.keyName = function(id) return id == "castNow" and key or nil end
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true
    local gob = { id = "gob", entity = "GOB", name = "Goblin", kind = "enemies" }
    b.armed = { key = "Target_Sleep/1", name = "Sleep", spell = "Target_Sleep" }
    local function enter(targeting, reason, chord)
        tg, key = targeting, chord
        b.preview = { canExecute = false, info = { reason } }
        b.tick(0.3); b.combat.review(gob); b.tick(0.1); b.tick(0.1)
        b.combat.action("interactReview", { item = gob })
        return b.last()
    end
    local three = { max = 6, pool = 24, left = 6, chosen = 3, names = { "A", "B", "C" }, canForce = true }
    check(enter(three, "No target.", "Shift+Enter") == "No target. Finish Selection, Shift+Enter" and #b.used == 0,
        "all taken: how to go on: " .. b.last())
    check(enter({ max = 6, pool = 24, left = 24, chosen = 0, names = {}, canForce = false }, "No target.", "Shift+Enter") == "No target.",
        "none taken yet: only the reason: " .. b.last())
    check(enter(three, "Too many Hit Points", "Shift+Enter") == "Too many Hit Points", "another refusal stands alone: " .. b.last())
    check(enter({ max = 1, chosen = 1, names = { "A" }, canForce = true }, "No target.", "Shift+Enter") == "No target.", "one target: " .. b.last())
    check(enter(three, "No target.", nil) == "No target.", "no key to name, only the reason: " .. b.last())
    -- The pad's A is the game's own confirm: refused, it names the held A.
    key = "hold A"; b.combat.padConfirm()
    check(b.last() == "No target. Finish Selection, hold A", "on the pad the held A: " .. b.last())
end

-- A new planned spot is heard as sounds: what can be attacked from there first, then the
-- safe tock.
do
    local sounds, logged = {}, nil
    local r
    r = fixture({
        reachFrom = function() return r.reach end,
        -- Safe: no enemy; not safe: one that walks into melee.
        enemies = function() return r.safe and {} or { { name = "Imp" } } end,
        enemyReading = function() return { at = { 0, 0, 0 }, move = 9, walk = 2 } end,
        lineClear = function() return true end,
        reachSound = function(kind) sounds[#sounds + 1] = kind; return true end,
        logReach = function(row) logged = row end,
        hazardAt = function() return r.hazard end,
    })
    r.reach, r.safe = { melee = true, ranged = true }, true
    r.state.inCombat = true
    r.combat.planSpot({ 3, 0, 3 }); r.tick(0.05)
    check(sounds[1] == "melee" and #sounds == 1, "melee in reach: the sword first, alone: " .. table.concat(sounds, ","))
    r.tick(0.2); check(#sounds == 1, "the next waits until the first has played")
    r.tick(0.3); check(sounds[2] == "safe", "then the safe tock")
    r.tick(0.5); r.tick(0.5); check(#sounds == 2 and r.combat.cues == nil, "then nothing more")
    check(logged and logged.safe == true and logged.cues[1] == "melee", "each spot's answer is logged")
    sounds = {}
    r.reach, r.safe = { ranged = true }, false
    r.combat.planSpot({ 9, 0, 3 }); r.tick(0.05); r.tick(1); r.tick(1)
    check(#sounds == 1 and sounds[1] == "ranged", "only a bow in reach, not safe: the bow alone")
    sounds = {}
    r.reach, r.safe = { spell = "Projectile_FireBolt", school = "Evocation", spellReach = true }, false
    r.combat.planSpot({ 9, 0, 4 }); r.tick(0.05); r.tick(1)
    check(#sounds == 1 and sounds[1] == "Evocation", "a readied spell in reach: its school's cue")
    sounds = {}
    r.reach, r.safe = {}, false
    r.combat.planSpot({ 9, 0, 5 }); r.tick(0.05); r.tick(1)
    check(#sounds == 0, "nothing in reach and not safe: silence")
    sounds = {}
    r.reach, r.safe, r.hazard = { melee = true }, true, "Fire"
    r.combat.planSpot({ 9, 0, 6 }); r.tick(0.05); r.tick(1); r.tick(1)
    check(#sounds == 1 and sounds[1] == "melee" and logged.hazard == "Fire", "a spot in fire is never safe: " .. table.concat(sounds, ","))
end

-- With an enemy picked for the readied action, the spot's sound is for that enemy alone.
do
    local sounds, hittable, live = {}, { GUTT = true }, nil
    local gutt, shekt = { name = "Gutt", entity = "GUTT" }, { name = "Shekt", entity = "SHEKT" }
    live = { gutt, shekt }
    local r = fixture({
        reachFrom = function(_, armed, enemies)
            local out = { spell = armed and armed.spell, school = armed and "Conjuration" }
            for _, who in ipairs(enemies) do if hittable[who.entity] then out.spellReach = true end end
            return out
        end,
        enemies = function() return live end,
        enemyReading = function() return { at = { 0, 0, 0 }, move = 9, walk = 2 } end,
        lineClear = function() return true end,
        reachSound = function(kind) sounds[#sounds + 1] = kind; return true end,
    })
    r.state.inCombat, r.state.acting, r.state.myTurn = true, { "Tav" }, true
    r.state.actor.id = "tav"
    r.armed = { key = "Projectile_IceKnife/1", name = "Ice Knife", spell = "Projectile_IceKnife" }
    r.tick()
    local x = 0
    local function heard()
        sounds, x = {}, x + 1
        r.combat.planSpot({ x, 0, 3 }); r.tick(0.05); r.tick(0.5)
        return table.concat(sounds, ",")
    end
    local function item(who, kind) return { id = who.entity, entity = who.entity, name = who.name, kind = kind or "enemies", targetable = true } end
    check(heard() == "Conjuration", "nobody picked: any enemy that can be hit sounds")
    r.combat.review(item(shekt)); r.tick(0.1); r.tick(0.1)
    check(heard() == "", "the picked one behind a wall: no sound for another in the open")
    r.combat.review(item({ name = "Barrel", entity = "BARREL" }, "objects"))
    r.combat.review(item({ name = "Gale", entity = "GALE" }, "allies"))
    check(heard() == "", "a barrel and an ally looked at on the way leave the pick")
    hittable.SHEKT = true
    check(heard() == "Conjuration", "a spot the picked one can be hit from sounds")
    hittable.SHEKT = nil
    r.combat.review(item(gutt))
    check(heard() == "Conjuration", "another enemy picked is the one asked about")
    r.combat.review(item(shekt)); live = { gutt }
    check(heard() == "Conjuration", "the picked one dead: any enemy again")
    live = { gutt, shekt }
    check(heard() == "", "the pick stands while it is there")
    r.state.actor.id = "gale"; r.tick(0.3)
    check(heard() == "Conjuration", "another character has picked nobody")
    r.state.actor.id = "tav"; r.tick(0.3); r.combat.review(item(shekt))
    r.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; r.tick(0.3)
    check(heard() == "", "another action readied keeps the pick")
    r.armed = nil; r.tick(0.3); r.combat.review(item(gutt)); r.combat.review(item(shekt))
    r.armed = { key = "Projectile_IceKnife/1", name = "Ice Knife", spell = "Projectile_IceKnife" }; r.tick(0.3)
    check(heard() == "", "so does an enemy picked before anything was readied")
    r.state.acting = { "Imp" }; r.state.myTurn = false; r.tick(0.3)
    r.state.acting = { "Tav" }; r.state.myTurn = true; r.tick(0.3)
    check(heard() == "Conjuration", "a pick does not outlast the turn")
end

-- An action with no target to choose (Blade Ward): the game asks only for a confirmation and
-- casts it from the character wherever the click falls. No other creature is aimed at, and Enter
-- and I use it on the character.
do
    local w = fixture({ selfCast = function(spell) return spell == "Shout_BladeWard" end })
    w.state.inCombat, w.state.acting, w.state.myTurn = true, { "Tav" }, true
    w.state.actor.id, w.state.actor.entity = "tav", "TAV"
    local astarion = { id = "astarion", entity = "ASTARION", name = "Astarion", kind = "allies" }
    local tav = { id = "tav", entity = "TAV", name = "Tav", kind = "allies" }
    local ward = { key = "Shout_BladeWard/0", name = "Blade Ward", spell = "Shout_BladeWard" }
    w.armed = ward; w.tick()
    check(w.last() == "Confirm Blade Ward", "readied, it asks to be confirmed, as the game does: " .. w.last())
    local said = #w.spoken
    w.combat.review(astarion); w.tick(0.1); w.tick(0.1); w.tick(1.2)
    check(#w.spoken == said and w.aimed[#w.aimed] ~= "ASTARION", "a companion is not aimed at, and no chance is said: " .. w.last())
    w.combat.action("interactCursor", { cursor = { 9, 0, 9 }, under = astarion }); w.tick(0.1); w.tick(0.1)
    check(#w.used == 1 and w.used[1] == "TAV" and w.last() == "Blade Ward on Tav",
        "Enter on the companion casts it on the character, and says so: " .. w.last())
    w.combat.action("interactReview", { item = astarion }); w.tick(0.1); w.tick(0.1)
    check(#w.used == 2 and w.used[2] == "TAV", "so does I")
    w.combat.review(tav); w.tick(0.1); w.tick(0.1)
    check(w.last() == "can be used here", "the character itself is answered without a hit chance: " .. w.last())
    w.preview = { canExecute = false, info = { "Silenced" } }
    w.combat.action("interactCursor", { cursor = { 9, 0, 9 } }); w.tick(0.1); w.tick(0.1)
    check(#w.used == 2 and w.last() == "Silenced", "a refusal is said and nothing is clicked: " .. w.last())
    w.preview = { canExecute = true, hit = 85, info = {} }
    w.state.acting, w.state.myTurn = { "Imp" }, false; w.tick(0.3)
    w.combat.action("interactCursor", { cursor = { 9, 0, 9 } }); w.tick(0.1); w.tick(0.1)
    check(#w.used == 2 and w.last() == "Not your turn", "not in another's turn: " .. w.last())
    w.state.acting, w.state.myTurn = { "Tav" }, true; w.tick(0.3)
    -- The neighbour: an action with a target is aimed as ever, and readying the ward lets go of it.
    w.armed = { key = "Target_Guidance/0", name = "Guidance", spell = "Target_Guidance" }; w.tick(0.3)
    check(w.last() == "Aiming Guidance", "an action with a target is aimed: " .. w.last())
    w.combat.review(astarion); w.tick(0.1); w.tick(0.1)
    check(w.aimed[#w.aimed] == "ASTARION" and w.last() == "85% to hit", "and takes the companion: " .. w.last())
    w.armed = ward; w.tick(0.3); w.tick(1.2)
    check(w.aimed[#w.aimed] == false and w.last() == "Confirm Blade Ward", "readying the ward lets the companion go: " .. w.last())
end

-- Who an area catches, from the game's own outline set: where the cursor rests with an area
-- spell readied (WrathAccess's readout on the stop), and after an aimed creature's preview
-- (Ice Knife's blast). Said when the game has answered for the aim (watchArea), not after a
-- wait. Allies first by name; the same set twice in a row is said once.
do
    local a
    local areas = { Projectile_Fireball = "area", Projectile_IceKnife = "area" }
    a = fixture({
        areaKind = function(spell) return areas[spell] end,
        caught = function() return a.caught, a.caught and #a.caught end,
        aimArea = function(point) a.areaAims[#a.areaAims + 1] = point or false; return true end,
        watchArea = function(want, done) a.watch = want and { want = want, done = done } or nil; return true end,
        logArea = function(row) a.areaLog = row end,
        pointPreviewMatches = function(point, spell, zone) a.pointAsked = { point = point, zone = zone }; return a.pointMatch end,
    })
    -- The game's preview has worked out the aim: the host calls back with its set.
    function a.answer(list) local w = a.watch; a.watch = nil; w.done(list, #list, { off = 0.2 }) end
    a.areaAims = {}
    a.armed = { key = "Projectile_Fireball/3", name = "Fireball", spell = "Projectile_Fireball" }; a.tick()
    local said = #a.spoken
    a.combat.restAt({ 5, 0, 5 })
    check(a.areaAims[1] and a.areaAims[1][3] == 5, "resting with an area spell aims the game at the point")
    check(a.watch and a.watch.want.point[3] == 5, "and waits for the game's answer for that point")
    a.tick(0.5); check(#a.spoken == said, "nothing until the game has answered, however long")
    a.answer({ { name = "Goblin", side = "enemies" }, { name = "Lae'zel", side = "allies" }, { name = "Tav", side = "self" } })
    a.tick(0.02)
    check(a.last() == "hits allies: Lae'zel, you, catches Goblin" and a.queued[#a.queued] == a.last(),
        "allies first by name, then the rest, queued: " .. a.last())
    check(a.areaLog and #a.areaLog.caught == 3 and a.areaLog.game.off == 0.2, "each answer is logged with the game's aim")
    said = #a.spoken
    a.combat.restAt({ 5, 0, 6 })
    a.answer({ { name = "Goblin", side = "enemies" }, { name = "Lae'zel", side = "allies" }, { name = "Tav", side = "self" } })
    a.tick(0.02)
    check(#a.spoken == said, "the same set at the next rest is not said again")
    a.combat.restAt({ 9, 0, 9 }); a.answer({}); a.tick(0.02)
    check(a.last() == "catches nobody", "an empty area says so: " .. a.last())
    local many = {}
    for i = 1, 6 do many[i] = { name = "Candle " .. i, side = "neutrals" } end
    a.combat.restAt({ 9, 0, 10 }); a.answer(many); a.tick(0.02)
    check(a.last() == "catches 6 others", "many objects are counted: " .. a.last())
    -- The creatures among them are named, however many things there are (2026-12-27: "catches 7
    -- others" was two goblins among candles and fish).
    table.insert(many, 2, { name = "Zurk", side = "enemies" }); many[#many + 1] = { name = "Tale", side = "enemies" }
    many[#many + 1] = { name = "Sheep", side = "neutrals", creature = true }
    a.combat.restAt({ 9, 0, 11 }); a.answer(many); a.tick(0.02)
    check(a.last() == "catches Zurk, Tale, Sheep, catches 6 others", "creatures by name, objects counted: " .. a.last())
    a.combat.restAt({ 9, 0, 13 }); a.answer({ { name = "Candle", side = "neutrals" }, { name = "Zurk", side = "enemies" } }); a.tick(0.02)
    check(a.last() == "catches Zurk, Candle", "few objects are named, after the creatures: " .. a.last())
    -- No answer from the game (no preview there): nothing is said, the old set is not read.
    said = #a.spoken
    a.combat.restAt({ 9, 0, 12 }); a.tick(0.5); a.tick(0.6)
    check(#a.spoken == said and a.watch == nil and a.areaLog.gaveUp, "a point the game never answers for is only logged")
    -- A spell without an area: resting aims nothing and says nothing.
    a.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; a.tick()
    local aims = #a.areaAims; said = #a.spoken
    a.combat.restAt({ 2, 0, 2 }); a.tick(0.15)
    check(#a.areaAims == aims and #a.spoken == said and a.watch == nil, "a single-target spell does not aim at the resting point")
    -- Ice Knife on a goblin: the preview waits for the game's answer for the goblin, then the
    -- blast's others follow it.
    a.armed = { key = "Projectile_IceKnife/1", name = "Ice Knife", spell = "Projectile_IceKnife" }; a.tick()
    said = #a.spoken
    a.combat.review({ id = "gob", entity = "GOB", name = "Goblin", kind = "enemies", position = { 1, 0, 1 } })
    a.tick(0.05); a.tick(0.1)
    check(a.watch and a.watch.want.entity == "GOB" and #a.spoken == said, "the preview waits for the game's answer for the creature")
    a.answer({ { name = "Goblin archer", side = "enemies" }, { name = "Lae'zel", side = "allies" } }); a.tick(0.02)
    check(a.last() == "85% to hit, hits allies: Lae'zel, catches Goblin archer",
        "the blast's others after the preview: " .. a.last())
    -- The cursor coming to rest on the goblin aimed at keeps its preview, the area's others
    -- after it: the point's aim cleared it (2026-12-10).
    local aimsBefore = #a.areaAims
    a.combat.review({ id = "gob", entity = "GOB", name = "Goblin", kind = "enemies", position = { 1, 0, 1 } })
    a.combat.restAt({ 1, 0, 1 }, "gob"); a.tick(0.05); a.tick(0.1)
    check(#a.areaAims == aimsBefore and a.watch and a.watch.want.entity == "GOB",
        "resting on the creature aimed at leaves its aim alone")
    a.answer({ { name = "Goblin archer", side = "enemies" } }); a.tick(0.02)
    check(a.last() == "85% to hit, catches Goblin archer", "and its preview is said: " .. a.last())
    -- No answer: the preview alone, after the give-up.
    a.combat.review({ id = "gob", entity = "GOB", name = "Goblin", kind = "enemies", position = { 1, 0, 1 } })
    a.tick(0.05); a.tick(0.1); a.tick(0.6); a.tick(0.5)
    check(a.last() == "85% to hit", "without the game's answer the preview is said alone: " .. a.last())
    -- A zone (Thunderwave) on a goblin: the game's preview of a zone names no creature, so it is
    -- aimed at the goblin's place, the answer for that direction is said each time, a silence
    -- says "No preview", and I uses it at that place (2026-12-10: "No preview" on every target).
    areas.Zone_Thunderwave = "zone"
    a.armed = { key = "Zone_Thunderwave/1", name = "Thunderwave", spell = "Zone_Thunderwave" }; a.tick()
    local zoneGob = { id = "gob", entity = "GOB", name = "Goblin", kind = "enemies", position = { 3, 0, 4 } }
    a.combat.review(zoneGob)
    check(a.areaAims[#a.areaAims] and a.areaAims[#a.areaAims][3] == 4, "a zone is aimed at the creature's place")
    check(a.watch and a.watch.want.zone and a.watch.want.point[1] == 3, "and waits for the game's answer that way")
    a.answer({ { name = "Goblin", side = "enemies" } }); a.tick(0.02)
    check(a.last() == "catches Goblin", "who the zone catches is said: " .. a.last())
    said = #a.spoken
    a.combat.review(zoneGob); a.answer({ { name = "Goblin", side = "enemies" } }); a.tick(0.02)
    check(#a.spoken == said + 1, "the same set on a chosen creature is said again")
    a.combat.review(zoneGob); a.tick(0.5); a.tick(0.6)
    check(a.last() == "No preview for this target", "no answer for a zone says so: " .. a.last())
    a.combat.review(zoneGob); a.answer({}); a.tick(0.02)
    local usedBeforeZone = #a.used
    a.combat.action("interactReview", { item = zoneGob })
    check(#a.used == usedBeforeZone + 1 and type(a.used[#a.used]) == "table" and a.used[#a.used][3] == 4,
        "I uses the zone at the creature's place")
    -- Cancelling the spell gives the point aim back and stops waiting.
    a.combat.restAt({ 4, 0, 4 })
    a.armed = nil; a.tick()
    check(a.areaAims[#a.areaAims] == false and a.watch == nil, "unreadying gives the point back to the game")
    -- Chosen in the bar, not readied: I asks for the game's preview at the creature's place, as
    -- aimed, not on the creature, which a zone's preview never names (2026-12-10: "The game
    -- refused the action" on every target).
    a.combat.chose("Zone_Thunderwave", "Thunderwave", 1); a.tick()
    a.combat.review(zoneGob); a.answer({}); a.tick(0.02)
    a.taskMatch, a.pointMatch = false, false
    local usedBeforeChosen = #a.used
    a.combat.action("interactReview", { item = zoneGob })
    check(#a.used == usedBeforeChosen and a.last() == "The game has not readied Thunderwave",
        "a chosen zone the game does not preview there is not clicked: " .. a.last())
    a.pointMatch = true
    a.combat.action("interactReview", { item = zoneGob })
    check(#a.used == usedBeforeChosen + 1 and a.pointAsked.zone == true and a.pointAsked.point[3] == 4,
        "a chosen zone is clicked once the game previews it at the creature's place")
    a.taskMatch = nil
end

-- Enter on a creature with a cone readied (Cleave) asks with whoever it catches, nobody too: the
-- question said "No preview for this target", and the action was spent on air (2026-12-27).
do
    local b
    b = fixture({ areaKind = function() return "zone" end, caught = function() return b.caught end,
        aimArea = function() return true end, watchArea = function(want, done) if want then b.watched = done end; return true end })
    b.combat.asks = function() return true end
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true
    local zurk = { id = "zurk", entity = "ZURK", name = "Zurk", kind = "enemies", position = { 9, 0, 9 } }
    b.preview = { canExecute = true, info = {} }
    b.armed = { key = "Zone_Cleave/0", name = "Cleave", spell = "Zone_Cleave" }; b.tick(); b.combat.review(zurk)
    b.caught = {}; b.watched({}, 0, {}); b.tick(0.02)
    b.combat.action("interactReview", { item = zurk })
    check(b.last() == "Cleave on Zurk, catches nobody, press again to confirm" and #b.used == 0, "nobody: " .. b.last())
    b.tick(0.1); b.combat.action("aimDetails"); b.combat.review(zurk)
    b.caught = { { name = "lenar", side = "allies" }, { name = "Zurk", side = "enemies" } }
    b.watched(b.caught, 2, {}); b.tick(0.02)
    b.combat.action("interactReview", { item = zurk })
    check(b.last() == "Cleave on Zurk, hits allies: lenar, catches Zurk, press again to confirm", "each once: " .. b.last())
    b.combat.action("interactReview", { item = zurk })
    check(#b.used == 1, "the second press uses it")
    b.preview = { canExecute = false, info = { "Not enough actions" } }
    b.combat.action("interactReview", { item = zurk })
    check(#b.used == 1 and b.last() == "Not enough actions", "a refusal stays the game's: " .. b.last())
    -- Enter while the character still turns: no old answer in the question, the new one follows.
    b.preview, b.caught = { canExecute = true, info = {} }, {}
    b.combat.review(zurk); b.combat.action("interactReview", { item = zurk })
    check(b.last() == "Cleave on Zurk, press again to confirm", "nothing is claimed yet: " .. b.last())
    b.watched({ { name = "Zurk", side = "enemies" } }, 1, {}); b.tick(0.02)
    check(b.last() == "catches Zurk", "who it catches is said once known: " .. b.last())
end

-- A target of several that is too far is refused at once: the click walks nowhere (Bless on Wyll,
-- 2026-12-27). The neighbour, an action with one target, still walks there.
do
    local tg = { max = 3, chosen = 0, names = {} }
    local b = fixture({ targeting = function() return tg end }); b.combat.asks = function() return true end
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true
    local wyll = { id = "wyll", entity = "WYLL", name = "Wyll", kind = "allies" }
    b.preview = { canExecute = false, info = { "Target is too far!" } }
    b.armed = { key = "Target_Bless/1", name = "Bless", spell = "Target_Bless" }; b.tick(); b.combat.review(wyll); b.tick(0.1); b.tick(0.1)
    for _ = 1, 2 do
        b.combat.action("interactReview", { item = wyll })
        check(#b.used == 0 and b.last() == "Target is too far!", "refused, not asked: " .. b.last())
    end
    tg = { max = 1, chosen = 0, names = {} }
    b.combat.action("interactReview", { item = wyll })
    check(b.last():find("press again to confirm", 1, true), "one target is asked about, as ever: " .. b.last())
end

-- The level a spell is really cast at: chosen in the bar, or the game's own step up once the
-- lowest has no slots left (Magic Missile at level 2 was said with three darts, 2026-12-27).
do
    local tg = { max = 3, chosen = 0, names = {} }
    local b = fixture({ targeting = function() return tg end }); b.tick(1)
    local said = #b.spoken
    local function missile(cast) return { key = "Projectile_MagicMissile/1", name = "Magic Missile", spell = "Projectile_MagicMissile",
        level = 1, levels = true, castLevel = cast } end
    b.armed = missile(nil); b.tick(0.25)
    check(#b.spoken == said, "it waits for the game's cast")
    tg.max = 4; b.armed = missile(2); b.tick(0.25)
    check(#b.spoken == said + 1 and b.last() == "Aiming Magic Missile, level 2 spell, targets: 4", "the level and its count: " .. b.last())
    b.tick(0.25); b.armed = missile(nil); b.tick(0.25); b.armed = missile(2); b.tick(0.25)
    check(#b.spoken == said + 1, "once")
    tg.max = 3; b.armed = missile(1); b.tick(0.25)
    check(b.last() == "Aiming Magic Missile, targets: 3", "a level changed while readied is said: " .. b.last())
    b.armed = nil; b.tick(0.25); b.armed = missile(1); b.tick(0.25)
    check(b.last() == "Aiming Magic Missile, targets: 3", "the slot's own level is not named: " .. b.last())
    -- No cast to read: said after a moment all the same. And a spell of one level does not wait.
    b.armed = nil; b.tick(0.25); said = #b.spoken
    b.armed = missile(nil); b.tick(0.25); check(#b.spoken == said, "waiting"); b.tick(0.25); b.tick(0.25)
    check(#b.spoken == said + 1 and b.last() == "Aiming Magic Missile, targets: 3", "it is said without the level: " .. b.last())
    tg.max = 1; b.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt", level = 0 }; b.tick(0.25)
    check(b.last() == "Aiming Fire Bolt", "at once: " .. b.last())
end

-- A spell with several levels or targets, chosen in the bar, is said once, when the game's own slot
-- knows them ("Aiming Guiding Bolt" came first and again with its level, 2026-12-27).
do
    local b = fixture({ targeting = function() return nil end }); b.tick(1)
    local bolt = { key = "Projectile_GuidingBolt/1", name = "Guiding Bolt", spell = "Projectile_GuidingBolt", level = 1, levels = true, castLevel = 2 }
    local said = #b.spoken
    b.combat.chose(bolt.spell, bolt.name, 1, true); b.tick(0.25)
    check(#b.spoken == said, "the choice waits for the game: " .. b.last())
    b.armed = bolt; b.tick(0.25); b.tick(0.25); b.tick(0.25)
    check(#b.spoken == said + 1 and b.last() == "Aiming Guiding Bolt, level 2 spell", "once, with the level: " .. b.last())
    -- A game that shows nothing readied: the choice is said all the same.
    b.armed = nil; b.combat.action("cancel"); b.tick(1.5); said = #b.spoken
    b.combat.chose(bolt.spell, bolt.name, 1, true); b.tick(0.25); b.tick(0.25); b.tick(0.25)
    check(#b.spoken == said + 1 and b.last() == "Aiming Guiding Bolt", "said without the game: " .. b.last())
end

-- A goal is the walking character's: another one's turn does not tell it, nor gives it up.
do
    local b = fixture(); b.position = { 0, 0, 0 }
    local function turn(id, name) b.state.acting, b.state.myTurn = { name }, true; b.state.actor.id, b.state.actor.name = id, name; b.tick(0.25) end
    b.state.inCombat = true; turn("wyll", "Wyll")
    local ctx = { routeTo = function() return { reached = true, cost = 20, nodes = {} } end }
    b.combat.keepGoal(ctx, { 20, 0, 0 }, "Harpy")
    turn("astarion", "Astarion")
    check(b.last():find("Your turn, Astarion", 1, true) and not b.last():find("Harpy", 1, true), "not in Astarion's turn: " .. b.last())
    b.combat.keepGoal(ctx, { 5, 0, 5 }, "Lever")
    turn("wyll", "Wyll"); check(b.last():find("to Harpy: 20", 1, true), "Wyll's own is kept: " .. b.last())
    turn("astarion", "Astarion"); check(b.last():find("to Lever: 20", 1, true), "and Astarion's beside it: " .. b.last())
end

-- A choice from the bar ends with its use, its turn and its character; one on oneself is the
-- game's alone. Hex came back after its cast, and Astarion's Hide was aimed in Wyll's turn, "No
-- preview for this target" on every enemy (2026-12-27).
do
    local function fight(extra)
        local b = fixture(extra)
        b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Wyll" }, true
        b.state.actor.id = "wyll"; b.tick(1); return b
    end
    local gob = { id = "gob", entity = "GOB", name = "Goblin", kind = "enemies" }
    local b = fight()
    b.combat.chose("Target_Hex_Strength_2", "Hex (Strength)", 2)
    b.armed = { key = "Target_Hex_2/2", name = "Hex", spell = "Target_Hex_2" }; b.tick(); b.combat.review(gob); b.tick(0.1); b.tick(0.1)
    b.combat.action("interactReview", { item = gob })
    check(#b.used == 1, "the variant is used through its container's slot")
    b.armed = nil; b.tick(); local said = #b.spoken
    b.combat.review(gob); b.tick(0.6); b.tick(0.6)
    check(#b.spoken == said, "and is not aimed again after it: " .. b.last())
    -- Not used: gone with the turn.
    b.combat.chose("Target_MainHandAttack", "Main Hand Attack"); b.tick()
    check(b.last() == "Aiming Main Hand Attack", "a choice stands in its turn: " .. b.last())
    b.state.acting, b.state.actor.id, b.state.actor.name = { "Gale" }, "gale", "Gale"; b.tick(); b.tick()
    said = #b.spoken; b.combat.review(gob); b.tick(0.6); b.tick(0.6)
    check(#b.spoken == said, "the next character does not aim it: " .. b.last())
    -- On oneself: no word until the game readies it.
    b = fight({ selfCast = function(spell) return spell:find("^Shout_") ~= nil end })
    said = #b.spoken
    b.combat.chose("Shout_Hide_BonusAction", "Hide"); b.tick(0.1); b.tick(0.5); b.combat.review(gob); b.tick(0.6); b.tick(0.6)
    check(#b.spoken == said, "Hide, done at once, is not to be confirmed: " .. b.last())
    b.combat.chose("Shout_BladeWard", "Blade Ward"); b.tick(0.1)
    b.armed = { key = "Shout_BladeWard/0", name = "Blade Ward", spell = "Shout_BladeWard" }; b.tick(0.1)
    check(#b.spoken == said + 1 and b.last() == "Confirm Blade Ward", "Blade Ward, which waits, is: " .. b.last())
end

-- A jump's preview that never moves is the answer after a moment: beside a door or a creature the
-- game keeps the place it has, and the rest ended in "No preview for this target" (2026-12-27).
do
    local j
    j = fixture({ groundOnly = function() return true end, aimArea = function() return true end,
        pointPreviewMatches = function() return true, nil, { 4, 0, 4 } end })
    j.armed = { key = "Projectile_Jump/0", name = "Jump", spell = "Projectile_Jump" }; j.tick()
    j.preview = { canExecute = true, info = {} }
    local said = #j.spoken
    j.combat.restAt({ 4.4, 0, 4.3 })
    for _ = 1, 4 do j.tick(0.05) end
    check(#j.spoken == said, "not at once, the preview may still be the last point's")
    for _ = 1, 9 do j.tick(0.05) end
    check(j.last() == "can be used here", "then it is said: " .. j.last())
    -- Slow frames: the time alone is not enough.
    said = #j.spoken; j.combat.restAt({ 4.3, 0, 4.4 }); j.tick(0.2); j.tick(0.2)
    check(#j.spoken == said, "two slow frames do not make it settled")
end

-- A cone's set is taken once the character has turned to the aim: read before, "catches nobody" was
-- said of a goblin a step away (2026-12-27, the facings of that log).
do
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    local now, post, vrak = 0, nil, { Uuid = { EntityUuid = "vrak" }, Health = { Hp = 23, MaxHp = 27 }, IsCharacter = {} }
    local set, aimed = {}, { 393.25, 33, -31.75 }
    local function facing(y, w) return { 0, y, 0, w } end
    local me = { Uuid = { EntityUuid = "wyll" }, Transform = { Transform = { RotationQuat = facing(0.5296, 0.8482) } },
        SpellCastIsCasting = { Cast = { ClientSpellCastTargeting = { Target = { Position = aimed } },
            ClientSpellPreviewHighlights = { Highlights = set } } } }
    local player = vm({ SelectedCharacter = vm({ EntityUUID = "wyll", Name = "Wyll" }), UIData = vm({}) })
    local hud = { Type = "ls::UIWidget", GetProperty = function(_, key) return ({ Name = "HotBar", DataContext = vm({ CurrentPlayer = player }) })[key] end }
    _G.Ext = { UI = { GetRoot = function() return { Type = "Canvas", VisualChildrenCount = 1, VisualChild = function() return hud end } end },
        Entity = { Get = function(id) return id == "wyll" and me or nil end, Unsubscribe = function() post = nil end,
            OnSystemPostUpdate = function(name, fn) assert(name == "ClientSpellPreview"); post = fn; return 1 end },
        Utils = { MonotonicTime = function() return now end, PrintError = function(line) error(line) end } }
    _G.Nav = { nameOf = function(e) return e.Uuid.EntityUuid end, positionOf = function(e) return e == me and { 392.25, 33, -31.25 } or { 393.25, 33, -31.75 } end }
    local h = module("a11y-combat-host").new()
    local answer
    local function frame(dt) now = now + (dt or 16); if post then post() end end
    local function watch(want) answer = nil; h.watchArea(want, function(list, raw, info) answer = { n = #list, info = info } end) end
    watch({ point = aimed, zone = true, turn = true }); frame()
    check(answer == nil, "not while it faces elsewhere")
    me.Transform.Transform.RotationQuat = facing(0.8, 0.6); frame(); check(answer == nil, "nor half-way")
    -- Turned: facing = the bearing of the aim, 116.6 degrees, on the model's -z.
    local yaw = math.rad(116.565 - 180) / 2
    me.Transform.Transform.RotationQuat = facing(math.sin(yaw), math.cos(yaw)); frame()
    check(answer == nil, "the set of the first turned frame may still be the last one's")
    set[1] = vrak; frame(); check(answer == nil, "a set that changed is looked at again"); frame()
    check(answer and answer.n == 1, "then the goblin is caught")
    -- One still turning, however long, names nobody of the last direction (answered as it stood
    -- after 0.8 s until 2026-12-28); a11y-combat gives the watch up.
    me.Transform.Transform.RotationQuat = facing(0.5296, 0.8482)
    watch({ point = aimed, zone = true, turn = true }); for _ = 1, 90 do frame() end; check(answer == nil, "never before it has turned")
    -- The game's own aim, up to a metre beside ours, is what it turns to: 27 degrees apart here.
    me.Transform.Transform.RotationQuat = facing(math.sin(yaw), math.cos(yaw))
    watch({ point = { 393.25, 33, -31.25 }, zone = true, turn = true }); frame(); frame()
    check(answer and answer.n == 1, "turned to the game's aim, not to our point beside it")
    -- The neighbour: a blast at a point does not depend on the facing.
    watch({ point = aimed }); frame(); check(answer and answer.n == 1, "an area at a point answers at once")
    _G.Ext, _G.Nav = saved.Ext, saved.Nav
end

-- The opportunity attack warning of the walk to a firing spot comes late from the game, and may
-- still be the last target's at first: it is said once it has stood for the three updates the game
-- needs to work it out, however slow they are, and only for a walk (2026-12-27:
-- three walks that provoked had none at the step, two shots with no walk had one).
do
    local W = "provokes attacks of opportunity"
    local b = fixture({ firingSpot = function() return nil end }); b.position = { 0, 0, 0 }; b.combat.asks = function() return true end
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true
    local zurk = { id = "zurk", entity = "ZURK", name = "Zurk", kind = "enemies" }
    b.armed = { key = "Projectile_EldritchBlast/0", name = "Eldritch Blast", spell = "Projectile_EldritchBlast" }; b.tick()
    b.preview = { canExecute = true, hit = 42, info = {} }
    b.firing = { point = { 2, 0, 0 }, distance = 2, walk = 2.2, rise = 0 }
    local function step() b.combat.review(zurk); b.tick(0.25); b.tick(0.25) end
    step(); check(b.last() == "firing spot route 2.2 m, 42% to hit", "the answer: " .. b.last())
    b.preview.aoo = true; b.tick(0.25); b.tick(0.01); b.tick(0.01); check(b.last() ~= W, "not before three updates")
    b.tick(0.01); check(b.last() == W and b.queued[#b.queued] == W, "then it follows: " .. b.last())
    local said = #b.spoken; for _ = 1, 6 do b.tick(0.25) end; check(#b.spoken == said, "once")
    b.combat.action("interactReview", { item = zurk })
    check(b.last():find(W, 1, true), "the question names it as ever: " .. b.last())
    -- Left over from the target before: gone before it has held.
    step(); check(not b.last():find(W, 1, true), "not in the step's own answer: " .. b.last())
    said = #b.spoken; b.preview.aoo = nil; for _ = 1, 4 do b.tick(0.25) end
    check(#b.spoken == said, "one that goes away is not said: " .. b.last())
    -- With no walk nothing provokes, nor with an action the game refuses.
    b.firing, b.preview.aoo = nil, true; step(); said = #b.spoken; for _ = 1, 4 do b.tick(0.25) end
    check(#b.spoken == said and b.last() == "42% to hit", "no walk, no warning: " .. b.last())
    b.firing = { point = { 9, 0, 0 }, distance = 9, walk = 9.5, rise = 0 }
    b.preview = { canExecute = false, aoo = true, info = { "Not enough movement" } }; step(); said = #b.spoken
    for _ = 1, 4 do b.tick(0.25) end
    check(#b.spoken == said and not b.last():find(W, 1, true), "nor when refused: " .. b.last())
end

-- The character the game selects as a fight ends is named after the fight's last lines, not over
-- them ("lenar" cut off the kill, 2026-12-27); one picked later interrupts as ever.
do
    local b = fixture()
    b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Wyll" }, true
    b.state.actor.id, b.state.actor.name = "wyll", "Wyll"; b.tick(1); b.tick(3)
    b.lines[1], b.kinds[1] = "Bear killed Zurk.", ""
    b.state.inCombat = false; b.tick(0.25)
    b.state.actor.id, b.state.actor.name = "lenar", "lenar"; b.tick(0.4); b.tick(0.4)
    check(b.last() == "lenar" and b.queued[#b.queued] == "lenar", "the name waits its turn: " .. b.last())
    local queued = #b.queued
    b.tick(3); b.state.actor.id, b.state.actor.name = "gale", "Gale"; b.tick(0.4); b.tick(0.4)
    check(b.last() == "Gale" and #b.queued == queued, "a later choice is said at once: " .. b.last())
end

-- A landing the game moves aside, off a creature, is answered; one still far off is not taken for it.
do
    local j
    j = fixture({ groundOnly = function() return true end, aimArea = function() return true end,
        pointPreviewMatches = function(p) local t = j.target; return math.sqrt((t[1] - p[1]) ^ 2 + (t[3] - p[3]) ^ 2) <= 1, "elsewhere", { t[1], t[2], t[3] } end })
    j.armed = { key = "Projectile_Jump/0", name = "Jump", spell = "Projectile_Jump" }; j.tick()
    j.preview, j.target = { canExecute = true, info = {} }, { 382.8, 33, -24.2 }
    local said = #j.spoken
    j.combat.restAt({ 383.9, 33, -24.2 }); for _ = 1, 4 do j.tick(0.05) end
    check(#j.spoken == said, "not at once")
    for _ = 1, 9 do j.tick(0.05) end; check(j.last() == "can be used here", "1.1 m aside, resting there: " .. j.last())
    j.combat.restAt({ 387, 33, -24.2 }); for _ = 1, 24 do j.tick(0.05) end
    check(j.last() == "No preview for this target", "4 m off is another spot's: " .. j.last())
    j.target = { 387, 36, -24.2 }; j.combat.restAt({ 388.5, 33, -24.2 }); said = #j.spoken; for _ = 1, 15 do j.tick(0.05) end
    check(#j.spoken == said, "nor is one on another level")
end

-- The threat key: who can attack the planned spot next turn, else the character's own, by name.
do
    local asked
    local t
    -- Each enemy's readings by name: { at, move, walk, reach }, and whether its line is clear.
    t = fixture({
        enemies = function() local out = {}; for _, row in ipairs(t.rows) do out[#out + 1] = { name = row.name } end; return out end,
        enemyReading = function(who, point)
            asked = point
            for _, row in ipairs(t.rows) do if row.name == who.name then return row.reading end end
        end,
        lineClear = function(from) for _, row in ipairs(t.rows) do if row.reading and row.reading.at == from then return row.line end end end })
    local function melee() return { at = { 0, 0, 0 }, move = 9, walk = 6 } end
    local function bow() return { at = { 20, 0, 0 }, move = 9, walk = 30, reach = 18 } end
    t.position = { 1, 0, 1 }
    t.combat.action("combatThreat", {})
    check(t.last() == "Not in combat", "out of a fight: " .. t.last())
    t.state.inCombat = true
    t.rows = { { name = "Andorn", reading = melee() }, { name = "Mari", reading = bow(), line = true },
        { name = "Haseid", reading = melee() }, { name = "Barton", reading = { at = { 80, 0, 0 }, move = 9, reach = 1.5 } } }
    t.combat.action("combatThreat", {})
    check(asked[1] == 1 and t.last() == "Melee: Andorn, Haseid. Ranged: Mari", "no planned spot, the character's own: " .. t.last())
    t.combat.planSpot({ 6, 0, 2 })
    t.rows = { { name = "Barton" } }
    t.combat.action("combatThreat", {})
    check(t.last() == "No enemy can reach", "an enemy whose place cannot be read reaches nothing: " .. t.last())
    t.rows = { { name = "Barton", reading = { at = { 80, 0, 0 }, move = 9, reach = 1.5 } } }
    t.combat.action("combatThreat", {})
    check(asked[1] == 6 and t.last() == "No enemy can reach", "from the planned spot: " .. t.last())
    -- The rule: a walk longer than its movement is no melee; a reach after walking needs a clear
    -- line; a spell book that cannot be read counts as a bow's reach.
    t.rows = { { name = "Lae'zel", reading = { at = { 20, 0, 0 }, move = 9, walk = 15, reach = 1.5 }, line = true } }
    t.combat.action("combatThreat", {})
    check(t.last() == "No enemy can reach", "a walk past its movement, a sword's reach: " .. t.last())
    t.rows[1].reading.walk = 8.9
    t.combat.action("combatThreat", {})
    check(t.last() == "Melee: Lae'zel", "a walk within its movement: " .. t.last())
    t.rows = { { name = "Mari", reading = bow(), line = false } }
    t.combat.action("combatThreat", {})
    check(t.last() == "No enemy can reach", "a bow behind a wall: " .. t.last())
    t.rows = { { name = "Mari", reading = { at = { 20, 0, 0 }, move = 9, walk = 30 }, line = true } }
    t.combat.action("combatThreat", {})
    check(t.last() == "Ranged: Mari", "an unread spell book counts as a bow: " .. t.last())
    t.rows = { { name = "Mari", reading = { at = { 40, 0, 0 }, move = 9, walk = 50, reach = 18 }, line = true } }
    t.combat.action("combatThreat", {})
    check(t.last() == "No enemy can reach", "out of walk and reach: " .. t.last())
end

-- The bindings build without conflicts and the world hands combat keys over.
local list, map = Keys.build()
check(list and map[Keys.chord("TAB")].id == "combatHud" and map[Keys.chord("L", 1)].id == "combatLogNewer",
    "combat keys are bound")
local handled = {}
local fake = { action = function(id) handled[#handled + 1] = id; return id == "combatStatus" end, review = function() end }
local held, queue = {}, {}
local actor = { context = "A/p", position = { 0, 0, 0 }, entity = "p", name = "P" }
local context
local host = { time = function() return 0 end, context = function() return actor end, translate = function(_, fb) return fb end,
    format = function(_, fb, ...) return string.format(fb, ...) end, speak = function() end,
    loadConfig = function() return {} end, saveConfig = function() end,
    publish = function(c) context = c end, release = function() queue = {} end,
    poll = function() local e = table.remove(queue, 1); if e then return table.unpack(e) end end,
    held = function() return held end, scan = function() return {} end, surface = function(p) return p end,
    heights = function() return {} end, trace = function(a, b) return b end, path = function() return { reached = true, cost = 1 } end,
    resolve = function() end, act = function() return true end, inspect = function() return true end,
    place = function() return "Place" end, description = function() return "" end,
    cue = function() return true end, loop = function() return true end, audioActive = function() end, stopAudio = function() end, tone = function() end }
local nav = Core.new(host, Keys, Audio, fake)
nav.tick()
queue[#queue + 1] = { context, Keys.chord("R"), false }; nav.tick()
check(handled[#handled] == "combatStatus", "the world passes R to combat")
-- The turn order overlay names itself by its ContextName, Combatants (CombatantsOverlay.xaml).
do
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local function widget(name, context, data)
        return { Type = "ls::UIWidget", GetProperty = function(_, key)
            return ({ Name = name, ContextName = context, DataContext = data })[key] end }
    end
    local fight = { CombatState = { Participants = {} } }
    local function fighter(uuid, roll, team)
        local e = { Uuid = { EntityUuid = uuid }, TurnBased = { CombatTeam = team or "1" },
            CombatParticipant = { CombatHandle = fight, Flags = "CanFight", InitiativeRoll = roll } }
        fight.CombatState.Participants[#fight.CombatState.Participants + 1] = e
        return e
    end
    local entities = { early = fighter("early", 20), late = fighter("late", 5), wyll = fighter("wyll", 4, "2"),
        goblin = fighter("goblin", 3, "3"), bandit = fighter("bandit", 2, "4"), tiefling = fighter("tiefling", 1, "5") }
    local hotbar = vm({ CurrentPlayer = vm({ SelectedCharacter = vm({ EntityUUID = "early" }) }) })
    local overlay = vm({ Combatants = {
        vm({ Order = 1, CurrentCombatant = vm({ EntityUUID = "late" }) }),
        vm({ Order = 2, CurrentCombatant = vm({ EntityUUID = "early" }) }),
        vm({ Order = 3, CurrentCombatant = vm({ EntityUUID = "wyll", PlayerRelation = "Ally" }) }),
        vm({ Order = 4, CurrentCombatant = vm({ EntityUUID = "goblin", PlayerRelation = "Enemy" }) }) } })
    local children = { widget("HotBar", "HotBar", hotbar), widget("CombatantsOverlay", "Combatants", overlay) }
    local root = { Type = "Canvas", VisualChildrenCount = #children, VisualChild = function(_, i) return children[i] end }
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    _G.Ext = { UI = { GetRoot = function() return root end }, Entity = { Get = function(uuid) return entities[uuid] end } }
    _G.Nav = { nameOf = function(e) return e.Uuid.EntityUuid end }
    -- The world's last scan: the server called the tiefling an ally.
    -- The world's side (the server's relation): the bandit's is not answered yet.
    local relations = { tiefling = "allies" }
    _G.WorldUI = { host = { side = function(id) return relations[id] end } }
    _G.Shown = module("a11y-shown")
    -- The game hides these two: the one its overlay lists stays in the order, the other is out.
    entities.goblin.StatusContainer = { Statuses = { [{}] = "SNEAKING" } }
    fighter("lurker", 30, "6").Ambushing = true
    local combatHost = module("a11y-combat-host").new()
    local order = combatHost.order()
    relations.bandit = "enemies"
    local enemies = {}
    for _, who in ipairs(combatHost.enemies()) do enemies[#enemies + 1] = who.name end
    -- The turn said by itself follows the same rule (review of #28): each acts in turn, read by the
    -- real host and spoken by the reader.
    local turns = fixture({ state = combatHost.state })
    local lurker = fight.CombatState.Participants[#fight.CombatState.Participants]
    local function turnOf(e)
        e.TurnBased.IsActiveCombatTurn = true
        local before = #turns.queued
        turns.tick()
        local state = combatHost.state()
        e.TurnBased.IsActiveCombatTurn = nil
        return turns.queued[before + 1], state
    end
    turns.tick()
    local lurkerSaid, lurkerState = turnOf(lurker)
    local goblinSaid = turnOf(entities.goblin)
    local banditSaid = turnOf(entities.bandit)
    lurker.Ambushing = nil
    local foundSaid = turnOf(lurker)
    lurker.PartyMember, lurker.Invisibility = {}, {}
    local _, ourState = turnOf(lurker)
    _G.Shown = nil
    _G.Ext, _G.Nav, _G.WorldUI = saved.Ext, saved.Nav, nil
    check(#order == 6 and order[1].name == "late" and order[1].order == 1,
        "the turn order comes from the overlay found by its ContextName, not from initiative")
    local enemy = {}
    for _, who in ipairs(order) do enemy[who.name] = who.enemy end
    check(enemy.wyll == false and enemy.goblin == true,
        "the side is the game's portrait tint, not the combat team: an ally in a team of its own is no enemy")
    check(enemy.tiefling == false, "with no tint the server's relation decides")
    check(enemy.bandit == false and enemy.late == false, "with neither yet, nobody is called an enemy for a team of their own")
    check(enemy.lurker == nil, "one the game hides and its overlay does not list is not in the order")
    check(lurkerSaid == nil and #lurkerState.acting == 0 and not lurkerState.actingEnemy,
        "nor is their turn said, or that an enemy acts: " .. tostring(lurkerSaid))
    check(goblinSaid == "goblin's turn, enemy", "a sneaking one with a portrait in the overlay is: " .. tostring(goblinSaid))
    check(banditSaid == "bandit's turn, enemy", "and one in plain sight the overlay leaves out: " .. tostring(banditSaid))
    check(foundSaid == "lurker's turn", "once the game shows them, their turn is said: " .. tostring(foundSaid))
    check(ourState.acting[1] == "lurker", "one of ours is never held back, invisible or not")
    check(table.concat(enemies, ",") == "bandit",
        "the enemies asked for reach are those the game shows, by the server's answer once it is there: " .. table.concat(enemies, ","))
end

-- The readings an aim's answer is built from (h.aimReadings): the tooltip says whether it is the
-- readied action's; firing spot and flight are taken as the settled answer leaves them.
do
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local imp, mari = { Uuid = { EntityUuid = "imp" } }, { Uuid = { EntityUuid = "mari" } }
    local entry = { PathInterrupted = false, BlockedByRoof = false, ReachesTarget = true, EndPosition = { 10, 0, 0 },
        LaunchPosition = { 0, 1, 0 }, AimPosition = { 10, 1, 0 }, Target = imp, Blockers = {} }
    local targeting = { Target = { Target = imp }, CastStartPosition = { 0, 0, 0 } }
    local cast = { ClientSpellCastTargeting = targeting, ClientSpellPreviewTargeting = { CurrentIndex = 0 },
        ClientSpellPreviewProjectilePath = { Entries = { entry } } }
    local me = { Uuid = { EntityUuid = "tav" }, SpellCastIsCasting = { Cast = cast } }
    local task = { TaskTarget = vm({ EntityUUID = "imp" }), RootCastSpell = vm({ PrototypeID = "Projectile_FireBolt" }) }
    local uiProps = { ActiveTask = vm(task) }
    local player = vm({ SelectedCharacter = vm({ EntityUUID = "tav" }), UIData = vm(uiProps) })
    local hotbar = { Type = "ls::UIWidget", GetProperty = function(_, key)
        return ({ Name = "HotBar", ContextName = "HotBar", DataContext = vm({ CurrentPlayer = player }) })[key] end }
    local root = { Type = "Canvas", VisualChildrenCount = 1, VisualChild = function() return hotbar end }
    local entities = { tav = me, imp = imp, mari = mari }
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    local routes = 0
    _G.Ext = { UI = { GetRoot = function() return root end }, Entity = { Get = function(u) return entities[u] end },
        Stats = { Get = function() return nil end }, Utils = { MonotonicTime = function() return 1000 end } }
    _G.Nav = { nameOf = function(e) return e.Uuid.EntityUuid end,
        positionOf = function(e) return e == me and { 0, 0, 0 } or { 10, 0, 0 } end }
    _G.WorldUI = { host = { path = function() routes = routes + 1; return { reached = true, cost = 7 } end } }
    local h = module("a11y-combat-host").new()
    local r = h.aimReadings(imp, "Projectile_FireBolt")
    check(r.previewSpellFor == true and r.shot and r.shot.reaches == true and r.firing == nil,
        "the tooltip is the readied action's, the flight is read, and no firing spot where the character stands")
    task.RootCastSpell = vm({ PrototypeID = "Target_MainHandAttack" })
    r = h.aimReadings(imp, "Projectile_FireBolt")
    check(r.previewSpellFor == false, "a tooltip still for the last action says so")
    -- An item's slot (a scroll) names no spell, and its task's root spell is not the cast's:
    -- the answer is taken all the same (Scroll of Revivify, 2026-12-15).
    uiProps.ActiveSlot = vm({ Content = vm({ Name = "Scroll of Revivify" }) })
    r = h.aimReadings(imp, "Projectile_FireBolt")
    check(r.previewSpellFor == nil, "an item's slot does not throw the answer away")
    uiProps.ActiveSlot = nil
    targeting.CastStartPosition = { 6, 2, 0 }
    r = h.aimReadings(imp, "Projectile_FireBolt")
    check(r.firing and r.firing.walk == 7 and r.firing.rise == 2, "a firing spot 6 m off, walked 7 m")
    r = h.aimReadings(imp, "Projectile_FireBolt")
    check(routes == 1, "the walk there is asked once")
    check(r.firing.hazard == nil, "a clean walk names no hazard")
    -- Grease poured on the way while nobody moved: found once the kept route is a second old.
    local clock, realTime = h.time(), h.time
    h.time = function() return clock end
    _G.WorldUI.host.path = function() routes = routes + 1; return { reached = true, cost = 7, nodes = { { 6, 2, 0 } } } end
    _G.WorldUI.host.hazardOnRoute = function() return { name = "Grease", ends = true, at = 7 } end
    clock = clock + 1.5
    r = h.aimReadings(imp, "Projectile_FireBolt")
    check(routes == 2 and r.firing.hazard and r.firing.hazard.name == "Grease" and r.firing.walk == 7,
        "the hazard on the walk to the firing spot")
    h.time = realTime
    -- An action aimed at a point walks to the cast's start first (h.takeoff): the game's route
    -- there and the hazard on it; nothing when it goes from where the character stands.
    _G.WorldUI.host.path = function() return { reached = true, cost = 6.5, nodes = { { 6, 2, 0 } } } end
    _G.WorldUI.host.hazardOnRoute = function(nodes, from)
        return nodes[1][1] == 6 and from[1] == 0 and { name = "Fire", at = 1 } or nil
    end
    local off = h.takeoff()
    check(off and off.walk == 6.5 and off.distance == 6 and off.hazard and off.hazard.name == "Fire",
        "a take-off spot 6 m off, walked 6.5 m, through fire")
    _G.WorldUI.host.path = function() return { reached = false } end
    off = h.takeoff()
    check(off and off.walk == nil and off.hazard == nil and off.distance == 6, "without a route, only the straight line")
    -- Outside a fight the length is the game's own, when its walk ends at the spot: Speak with Dead
    -- of 2026-12-11 (log-127-aim-frames, 118325.850), PathDistance 1.64, PathId -1337 once searched,
    -- where our route said 7.4. Task and character as CharacterTask.h and the recording have them.
    do
        local game = assert(loadfile(arg[1] .. "/tests/game-fixture.lua"))().new()
        local stop = game.struct("ecl::CharacterTaskData", { PreviewPosition = game.raw({ 6, 2, 0 }) })
        local spellTask = game.struct("ecl::CharacterTask_Spell", { PathId = -1337, PathDistance = 1.64, EndData = stop })
        me.ClientCharacter = game.hand(game.struct("ecl::Character", { InputController =
            game.struct("ecl::InputController", { PreviewTask = spellTask }) }))
        _G.WorldUI.host.path = function() return { reached = true, cost = 7.4, nodes = { { 6, 2, 0 } } } end
        local function lengths() return h.aimReadings(imp, "Projectile_FireBolt").firing.walk, h.takeoff().walk end
        local shot, jump = lengths()
        check(shot == 1.64 and jump == 1.64, "outside a fight the walk is as long as the game says: " .. tostring(shot) .. ", " .. tostring(jump))
        check(h.takeoff().hazard and h.takeoff().hazard.name == "Fire", "the hazard on it is still found on our route")
        clock = clock + 2; h.time = function() return clock end
        spellTask.props.PathId = 738; shot, jump = lengths()
        check(shot == 7.4 and jump == 7.4, "a search under way still holds the last length")
        spellTask.props.PathId = -1337; stop.props.PreviewPosition = game.raw({ 6, 2, 6.7 }); shot, jump = lengths()
        check(shot == 7.4 and jump == 7.4, "nor a walk that ends 6.7 m beside the spot")
        stop.props.PreviewPosition = game.raw({ 6, 2, 0 }); me.CombatParticipant = { CombatHandle = "fight" }; shot, jump = lengths()
        check(shot == 7.4 and jump == 7.4, "in a fight ours stands, to compare with the movement left")
        me.CombatParticipant, me.ClientCharacter, h.time = nil, nil, realTime
    end
    targeting.CastStartPosition = { 0.5, 0, 0 }
    check(h.takeoff() == nil, "a take-off where the character stands is none")
    targeting.CastStartPosition = { 6, 2, 0 }
    -- The game's preview task: a readied action is previewed as a Spell task; the default
    -- attack's hover preview counts only while nothing is readied (h.previewMatches).
    local preview = { TaskType = "DefaultTargetAction", Target = { Target = imp } }
    me.ClientCharacter = { InputController = { PreviewTask = preview } }
    check(h.previewMatches(imp, "Projectile_FireBolt") == false, "the hover's default attack is no preview of a readied spell")
    check(h.previewMatches(imp, nil) == true, "with nothing readied it is the preview")
    preview.TaskType, preview.Spell = "Spell", { Prototype = "Projectile_FireBolt" }
    check(h.previewMatches(imp, "Projectile_FireBolt") == true, "the readied spell's own task is")
    check(h.previewMatches(mari, "Projectile_FireBolt") == false, "but not for another creature")
    -- Magic Missile looks for a way round what blocks it, and shows the blocked flight until it
    -- is found: that "blocked" waits until the game's search is over; another spell's does not.
    do
        local clock, realTime = 50, h.time
        h.time = function() return clock end
        preview.TaskType, preview.Target, preview.Result = "Spell", { Target = imp }, { Target = { Target = imp } }
        preview.TaskInfo = { Succeeded = true, Error = 0, Texts = {} }
        preview.MoveInSpellRangeCache = { Solution = {} }
        targeting.CastStartPosition = { 0, 1, 0 }
        local function frame(at) clock = at; h.frame(true); h.frame(false); return h.answerSettled() end
        preview.Spell = { Prototype = "Projectile_MagicMissile" }
        entry.PathInterrupted, entry.field_9 = true, false
        frame(50); frame(50.02)
        check(frame(50.1) == false and frame(50.7) == false, "Magic Missile's blocked flight waits while the game searches")
        entry.PathInterrupted, entry.field_9 = false, true
        frame(50.72)
        check(frame(50.74) == true, "and the answer is taken as soon as the way is found")
        entry.PathInterrupted, entry.field_9 = true, false
        check(frame(60) == false and frame(60.02) == false, "a second block waits on its own")
        entry.field_9 = true
        check(frame(60.04) == true, "the search over with no way found, it is blocked at once")
        preview.Spell = { Prototype = "Projectile_FireBolt" }
        frame(70)
        check(frame(70.02) == true, "a spell with one straight flight, which searches none, as well")
        entry.PathInterrupted, entry.field_9 = false, nil
        targeting.CastStartPosition = { 6, 2, 0 }
        h.time = realTime
        preview.Result, preview.TaskInfo, preview.MoveInSpellRangeCache = nil, nil, nil
    end
    -- A cast with no phase to read is not one under way; a preparing phase is a readied action.
    check(h.casting() == false, "a cast without a phase is not under way")
    cast.ClientSpellCastState = { CastPhase = "PrepareUpdate" }
    check(h.casting() == false, "a preparing phase is an action still readied")
    cast.ClientSpellCastState.CastPhase = "MovementUpdate"
    check(h.casting() == true, "a later phase is a cast under way")
    cast.ClientSpellCastState = nil
    -- An item thrown from its own slot: the game's Throw at its second step, the item already
    -- taken as what is thrown (Caustic Bulb, 2026-12-17).
    uiProps.ActiveSlot = vm({ Content = vm({ Name = "Caustic Bulb" }) })
    targeting.SpellTargetingState = 2
    targeting.Targets = { { TargetingType = "Throw", Target2 = { Target = mari } } }
    local thrown = h.targeting()
    check(thrown and thrown.throw == true and thrown.step == 2 and thrown.max == 1 and thrown.chosen == 1,
        "a thrown item's targeting is marked a throw")
    targeting.Targets = { { TargetingType = "Target", Target = imp } }
    check(h.targeting().throw == nil, "another action's target is not")
    uiProps.ActiveSlot = nil; targeting.SpellTargetingState = nil; targeting.Targets = nil
    -- A spell readied at a higher level is previewed under that level's own id (2026-12-09: Cure
    -- Wounds at level 2 had no preview); the stats name the spell it is cast from.
    _G.Ext.Stats.Get = function(id) if id == "Target_CureWounds_2" then return { RootSpellID = "Target_CureWounds" } end end
    preview.Spell = { Prototype = "Target_CureWounds_2" }
    check(h.previewMatches(imp, "Target_CureWounds") == true, "a higher level of the readied spell is its preview")
    check(h.previewMatches(imp, "Projectile_FireBolt") == false, "and no other spell's")
    _G.Ext.Stats.Get = function() return nil end
    -- A zone aimed at a creature's place: the game pulls its target in along the line from the
    -- caster, and that counts as the preview there (h.pointPreviewMatches, zone).
    preview.Spell, preview.Target = { Prototype = "Zone_Thunderwave" }, { Position = { 4, 0, 0.3 } }
    check(h.pointPreviewMatches({ 10, 0, 0 }, "Zone_Thunderwave", true) == true, "a zone's target pulled in along the line matches")
    check(h.pointPreviewMatches({ 10, 0, 0 }, "Zone_Thunderwave") == false, "but not for a point aimed at")
    check(h.pointPreviewMatches({ 0, 0, 10 }, "Zone_Thunderwave", true) == false, "nor another way from the caster")
    -- A jump is no zone: a preview for a point 3 m out on the line from the caster is not one for
    -- the cursor 8 m out on it, nor one for the floor for the same spot 5 m up; within the game's
    -- high ground it is the same point (blindadventurer, review of #6, 2026-12-19).
    preview.Spell, preview.Target = { Prototype = "Projectile_Jump" }, { Position = { 3, 0, 0 } }
    check(h.pointPreviewMatches({ 8, 0, 0 }, "Projectile_Jump", false) == false, "a jump's preview 3 m out is not the cursor's 8 m out")
    preview.Target = { Position = { 4, 0, 0.3 } }
    check(h.pointPreviewMatches({ 4, 5, 0.3 }, "Projectile_Jump") == false, "nor the floor's for the spot 5 m up")
    check(h.pointPreviewMatches({ 4, 1, 0.3 }, "Projectile_Jump") == true, "a metre up is the same point")
    preview.Target = { Target = imp }
    preview.Spell = { Prototype = "Projectile_FireBolt" }
    -- The preview says what the cursor shows: the hit chance only while the game shows it, no
    -- damage (the game shows none, and its field keeps the last damaging action's numbers), and
    -- "cannot be healed" with its cause.
    task.CanExecute, task.LethalOutcome, task.Info = true, true, {}
    uiProps.HitChanceDesc = vm({ ShowDescription = true, TotalHitChance = 65, BaseHitChance = 70, Advantages = {}, Disadvantages = {} })
    uiProps.DamagePreviewWithResistances = vm({ Min = 4, Max = 7 })
    local p = h.preview()
    check(p.hit == 65 and p.lethal == true and p.min == nil and p.max == nil, "a shown hit chance is read, the damage never")
    uiProps.HitChanceDesc = vm({ ShowDescription = false, TotalHitChance = 100 })
    p = h.preview()
    check(p.hit == nil, "a hit chance the cursor does not show (a heal's 100%) is not said")
    task.TargetCanBeHealed, task.TargetHealBlockCause = false, "Undead"
    p = h.preview()
    check(#p.info == 2 and p.info[1] == "Target cannot be healed" and p.info[2] == "Undead",
        "a target that cannot be healed says so, with the game's cause: " .. table.concat(p.info, " | "))
    -- The answer for using what is hovered (h.hoverAnswer): taken once the preview task names that
    -- very thing, whichever field it names it in, and nothing changes any more; the last thing's
    -- refusal, still shown for longer than the old 0.15 s, is not this one's (2026-12-28).
    do
        local kept = { h.hover, h.time, _G.Ext.OnNextTick, me.ClientCharacter, me.SpellCastIsCasting }
        me.SpellCastIsCasting = nil
        local clock, ticks, got, times = 10, {}, nil, 0
        _G.Ext.OnNextTick = function(fn) ticks[#ticks + 1] = fn end
        h.hover = function() end; h.time = function() return clock end
        local function look(count)
            for _ = 1, count do
                clock = clock + 0.02; h.frame(true); h.frame(false)
                local q = ticks; ticks = {}; for _, fn in ipairs(q) do fn() end
            end
        end
        local chest, lever = { Uuid = { EntityUuid = "chest" } }, { Uuid = { EntityUuid = "lever" } }
        local use = { TaskType = "Loot", Target = chest, TaskInfo = { Texts = {} } }
        me.ClientCharacter = { InputController = { PreviewTask = use } }
        task.TargetCanBeHealed, task.TargetHealBlockCause = nil, nil
        task.CanExecute, task.Info = false, { vm({ Text = "Too far" }) }
        local function ask(what) got, times = nil, 0; h.hoverAnswer(what, function(answer) got, times = answer, times + 1 end) end
        ask(lever); look(20)
        check(times == 0, "the last thing's refusal is not this one's")
        me.ClientCharacter.InputController.PreviewTask = { TaskType = "ItemUse", Item = lever, TaskInfo = { Texts = {} } }
        task.CanExecute, task.Info = true, {}
        look(6)
        check(times == 1 and got and got.canExecute == true, "its own answer is, named under its own field")
        ask(chest); look(60)
        check(times == 1 and got == nil, "none within a second is no answer, given once")
        h.hover, h.time, _G.Ext.OnNextTick, me.ClientCharacter, me.SpellCastIsCasting = kept[1], kept[2], kept[3], kept[4], kept[5]
    end
    _G.Ext, _G.Nav, _G.WorldUI = saved.Ext, saved.Nav, nil
end

-- The controller HUD has no HotBar: the player comes from the Minimap (or ActionResources_c).
do
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local function widget(name, context, data)
        return { Type = "ls::UIWidget", GetProperty = function(_, key)
            return ({ Name = name, ContextName = context, DataContext = data })[key] end }
    end
    local fight = { CombatState = { Participants = {} } }
    local me = { Uuid = { EntityUuid = "tav" }, TurnBased = { CombatTeam = "1", IsActiveCombatTurn = true },
        CombatParticipant = { CombatHandle = fight, Flags = "CanFight", InitiativeRoll = 10 } }
    fight.CombatState.Participants[1] = me
    local pcp = { EndTurnRequested = true }
    local slotContent = vm({ Name = "Fire Bolt", PrototypeID = "Projectile_FireBolt", SpellSlotLevel = 0 })
    local uiData = { ActiveSlot = vm({ SlotIndex = 3, Content = slotContent }), CurrentPartyCharactersInTurn = {} }
    local player = vm({ SelectedCharacter = vm({ EntityUUID = "tav", Name = "Tav", PlayerCharacterProperties = vm(pcp),
            StatusEffects = { vm({ Name = "Bless" }), vm({ Name = "" }), vm({ Name = "Poisoned" }) } }),
        UIData = vm(uiData) })
    local children = { widget("Minimap", nil, vm({ CurrentPlayer = player })) }
    local root = { Type = "Canvas", VisualChildrenCount = #children, VisualChild = function(_, i) return children[i] end }
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    local subscribed, keyboardMode, postUpdate, hovers = 0, false, nil, {}
    local picking = { Activated = true }
    _G.Ext = { UI = { GetRoot = function() return root end }, Entity = { Get = function(uuid) return uuid == "tav" and me or nil end,
        OnSystemPostUpdate = function(_, fn) subscribed = subscribed + 1; postUpdate = fn; return 1 end, Unsubscribe = function() end },
        ClientUI = { GetPickingHelper = function() return picking end },
        Navigation = { WriteHover = function(p, e) hovers[#hovers + 1] = { p = p, e = e }; return true, "hover written" end,
            CanOwnInput = function() return keyboardMode end },
        Utils = { PrintError = function(line) error(line) end },
        -- The graph's own flag stays on the pad until an arrow, Enter, Tab or Space: the world's
        -- device (Ext.Navigation.CanOwnInput) is the one that counts.
        Graph = { IsKeyboardMode = function() return false end, CanOwnPad = function() return true end },
        Input = { InjectRawInput = function() error("no click on the pad") end }, StaticData = { GetAll = function() return {} end } }
    _G.Nav = { nameOf = function(e) return e.Uuid.EntityUuid end, positionOf = function() return { 1, 2, 3 } end }
    local h = module("a11y-combat-host").new()
    local state = h.state()
    check(state and state.inCombat and state.actor.name == "Tav", "the fight is read from the Minimap's player on the controller HUD")
    check(state.endTurnRequested == true, "the end-turn request is read from the character")
    check(table.concat(state.actor.conditions, ",") == "Bless,Poisoned",
        "the effects are the portrait's, by name, an unnamed one left out: " .. table.concat(state.actor.conditions, ","))
    -- Multiplayer: a turn of another player's characters alone is not this player's (OwnerUserID
    -- against CurrentPlayer.UserId, as the game tints their frame); names stay plain names.
    local galeTurn = vm({ Name = "Gale", IsCurrentTurn = true, PlayerCharacterProperties = vm({ OwnerUserID = 131072 }) })
    local tavTurn = vm({ Name = "Tav", EntityUUID = "tav", IsCurrentTurn = true, PlayerCharacterProperties = vm({ OwnerUserID = 65536 }) })
    local coop = vm({ UserId = 65536, SelectedCharacter = vm({ EntityUUID = "tav", Name = "Tav", PlayerCharacterProperties = vm(pcp) }),
        UIData = vm({ CurrentPartyCharactersInTurn = { galeTurn } }) })
    local keep = children[1]
    children[1] = widget("Minimap", nil, vm({ CurrentPlayer = coop }))
    local theirs = h.state()
    check(theirs.othersTurn and not theirs.myTurn and theirs.acting[1] == "Gale",
        "a turn of another player's character alone is theirs: " .. tostring(theirs.acting[1]))
    children[1] = widget("Minimap", nil, vm({ CurrentPlayer = vm({ UserId = 65536,
        SelectedCharacter = vm({ EntityUUID = "tav", Name = "Tav", IsCurrentTurn = true, PlayerCharacterProperties = vm(pcp) }),
        UIData = vm({ CurrentPartyCharactersInTurn = { tavTurn, galeTurn } }) }) }))
    local shared = h.state()
    check(not shared.othersTurn and shared.myTurn and shared.acting[2] == "Gale",
        "a shared turn is ours, the other player's character said by name: " .. tostring(shared.acting[2]))
    children[1] = keep
    local armed = h.armed()
    check(armed and armed.name == "Fire Bolt", "the readied action is read without a HotBar")
    local spellSlot = uiData.ActiveSlot
    uiData.ActiveSlot = vm({ SlotIndex = 3, Content = vm({ Name = "Bardic Roll" }) })
    check(h.armed() == nil, "a reaction left in the active slot does not put movement in aiming mode")
    uiData.ActiveSlot = vm({ SlotIndex = 3, SlotType = "Item", Content = vm({ Name = "Potion" }) })
    armed = h.armed()
    check(armed and armed.name == "Potion", "an item can still be aimed without a spell prototype")
    uiData.ActiveSlot = vm({ SlotIndex = 3, SlotType = "Item", Content = vm({ Name = "Scroll of Revivify" }) })
    local scrollKey = h.armed().key
    me.SpellCastIsCasting = { Cast = { ClientSpellCastState = { Spell = { Prototype = "Teleportation_Revivify_Scroll" } } } }
    armed = h.armed()
    check(armed and armed.key == scrollKey and armed.spell == "Teleportation_Revivify_Scroll",
        "a scroll aims with the cast's spell and keeps its slot key")
    -- A spell cast at a higher level: the slot keeps the lowest, the cast names the spell of the
    -- level, whose own count of targets counts.
    local stats = { Projectile_MagicMissile_2 = { RootSpellID = "Projectile_MagicMissile", PowerLevel = 2, AmountOfTargets = "4" },
        Projectile_Scorch_2 = { RootSpellID = "Projectile_Scorch", PowerLevel = 2, AmountOfTargets = "LevelMapValue(Scorch)" } }
    _G.Ext.Stats = { Get = function(id) return stats[id] end }
    local function missile(id, cast)
        uiData.ActiveSlot = vm({ SlotIndex = 3, Content = vm({ Name = "Magic Missile", PrototypeID = id, SpellSlotLevel = 1,
            MaxTargets = 3, SpellUpcast = { vm({}), vm({}) } }) })
        me.SpellCastIsCasting = cast and { Cast = { ClientSpellCastState = { Spell = { Prototype = cast } } } } or nil
        local a, t = h.armed(), h.targeting()
        return a.key, a.spell, a.levels, a.level, a.castLevel, t.max
    end
    local function row(...) local t = table.pack(...); for i = 1, t.n do t[i] = tostring(t[i]) end; return table.concat(t, " ") end
    local MM = "Projectile_MagicMissile"
    check(row(missile(MM, MM .. "_2")) == MM .. "/1 " .. MM .. " true 1 2 4", "level 2: " .. row(missile(MM, MM .. "_2")))
    check(row(missile(MM, MM)) == MM .. "/1 " .. MM .. " true 1 1 3", "level 1: " .. row(missile(MM, MM)))
    check(row(missile(MM, nil)) == MM .. "/1 " .. MM .. " true 1 nil 3", "no cast yet: " .. row(missile(MM, nil)))
    check(row(missile(MM, "Target_MainHandAttack")) == MM .. "/1 " .. MM .. " true 1 nil 3", "another action's cast is not its level")
    check(row(missile("Projectile_Scorch", "Projectile_Scorch_2")):find("2 3$"), "a count given as a formula stays the slot's")
    _G.Ext.Stats = nil
    me.SpellCastIsCasting = nil
    uiData.ActiveSlot = spellSlot
    h.aim(me)
    check(subscribed == 0, "on the pad the layer never installs its aim override over the game's own hover")
    local ok, reason = h.useOn(me)
    check(not ok and reason == "On the pad, A uses the readied action", "on the pad the layer's click is refused, saying why")
    keyboardMode = true
    h.aim(me); check(subscribed == 1, "the keyboard still installs its aim override, though the graph still counts the pad")
    postUpdate()
    check(#hovers == 1 and hovers[1].e == me and hovers[1].p[3] == 3,
        "each frame the fork builds the hover for the aimed entity, at its position (one rule with ActAt)")
    -- The game's own aim point missing is noted in the trace, once an aim, and the hover stands.
    local said, writeHover, savedLog = {}, _G.Ext.Navigation.WriteHover, _G.Log
    _G.Log = { channel = function() return { line = function(line) said[#said + 1] = line end } end }
    _G.Ext.Navigation.WriteHover = function() return true, "hover written, aimed at the floor: no aim point from the game" end
    postUpdate(); postUpdate()
    check(#said == 1 and said[1]:find("aimed at the floor", 1, true), "an aim at the floor is traced once: " .. #said)
    _G.Ext.Navigation.WriteHover, _G.Log = writeHover, savedLog
    h.aimPoint({ 4, 5, 6 }); postUpdate()
    check(hovers[2].e == nil and hovers[2].p[1] == 4, "a point is aimed with no entity")
    -- On the pad, a d-pad target said (h.aim) leaves the flick cell's point aimed.
    keyboardMode = false
    h.aim(me); postUpdate()
    check(hovers[3] and hovers[3].e == nil and hovers[3].p[1] == 4, "on the pad an entity aim leaves the stepped point in place")
    -- On the pad the game's cursor is at a planned spot already; a way asked about in passing ends
    -- elsewhere (beside the one the stick is on), so there the hover names its end.
    h.aimPoint(nil)
    local before = #hovers
    h.previewWalk({ 6, 0, 3 }); postUpdate(); check(#hovers == before, "on the pad a planned spot is the game's own")
    h.previewWalk({ 7, 0, 3 }, true); postUpdate()
    check(hovers[#hovers].p[1] == 7 and hovers[#hovers].e == nil, "a way in passing is hovered at its end")
    h.previewWalk(nil); before = #hovers; postUpdate(); check(#hovers == before, "and let go")
    keyboardMode = true
    -- A click is the game's own Action1 event, pressed and a frame later released, on what the
    -- hover names; no raw click is injected (it dies while the keyboard and mouse belong to no
    -- player, after the pad), so the game casts and charges for it itself.
    local nextTicks, injected = {}, {}
    Ext.OnNextTick = function(fn) nextTicks[#nextTicks + 1] = fn end
    local function frame() local run = nextTicks; nextTicks = {}; for _, fn in ipairs(run) do fn() end end
    local fired = {}
    Ext.Input = { InjectRawInput = function(input) injected[#injected + 1] = input; return true end,
        FireInputEvent = function(name, pressed) fired[#fired + 1] = name .. (pressed and "+" or "-"); return true, "id=1" end }
    Ext.Utils.Print, Ext.Utils.MonotonicTime = function() end, function() return 1000 end
    Ext.IO = { SaveFile = function() end }
    check(h.useOn(me), "the keyboard clicks")
    frame(); frame(); frame()
    check(table.concat(fired, " ") == "Action1+ Action1-" and #injected == 0,
        "Action1 is fired, pressed then released, nothing injected: " .. table.concat(fired, " "))
    -- The game's pointer on its interface with no free spot to rest it: no click, and the caller
    -- is told why instead of the click going (fireOn's settled).
    fired = {}
    local rests, outcome = 0, nil
    Ext.Graph.MouseOver = function() return { OverUI = true, Element = {}, Width = 1000, Height = 800 } end
    Ext.Input.RestCursor = function() rests = rests + 1; return true, true, "rested" end
    check(h.useOn(me, function(ok, why) outcome = { ok = ok, why = why } end), "a click with the pointer covered is under way")
    for _ = 1, 20 do frame() end
    check(rests == 6 and #fired == 0 and outcome and outcome.ok == false
        and outcome.why == "The game's pointer lies on its interface, with no free spot to rest it",
        "every spot tried, nothing clicked, and the caller told why: " .. rests .. " " .. tostring(outcome and outcome.why))
    -- A hover on the ground takes the pointer off the interface too (2026-12-28: on the minimap after
    -- another window, no spot had a preview); one on a creature leaves it where it lies.
    do
        local at, over = nil, function(x) return x == nil or x == 500 end
        Ext.Graph.MouseOver = function() return { OverUI = over(at), Element = over(at) and {} or nil, Width = 1000, Height = 800 } end
        Ext.Input.RestCursor = function(x) at = x; rests = rests + 1; return true, true, "rested" end
        rests = 0
        h.aim(me); for _ = 1, 6 do frame() end
        check(rests == 0, "a creature is hovered with the pointer where it lies")
        h.previewWalk({ 3, 0, 3 }); for _ = 1, 10 do frame() end
        check(rests == 2 and at == 350, "for a spot it goes to the first free place of the world: " .. rests .. " " .. tostring(at))
        h.previewWalk({ 4, 0, 3 }); for _ = 1, 6 do frame() end
        check(rests == 2, "and stays there for the next spot")
        at, over = nil, function() return true end; rests = 0
        h.previewWalk({ 5, 0, 3 }); for _ = 1, 40 do frame() end
        check(rests == 6 and #nextTicks == 0, "with no free place it is tried once each, and ends: " .. rests)
        h.previewWalk(nil); h.aim(nil)
    end
    Ext.Graph.MouseOver, Ext.Input.RestCursor = nil, nil
    outcome = nil
    check(h.useOn(me, function(ok) outcome = ok end), "the keyboard clicks again")
    frame(); frame(); frame()
    check(outcome == true and table.concat(fired, " ") == "Action1+ Action1-", "and the caller is told the click went")
    fired = {}
    -- Whether the game took the click, by the states logged on 2026-12-28 (asks, 529737.144 to
    -- 531109.638): a target more in the cast's list at update 2, or the running task at 3; one it
    -- refuses changes nothing. An older extender's or a character that cannot be read: as before.
    do
        local kept = { me.ClientCharacter, me.SpellCastIsCasting, h.time }
        local clock = 1000
        h.time = function() clock = clock + 0.001; return clock end
        local controller, targets = { IsNewTaskStarted = false }, {}
        me.ClientCharacter = { InputController = controller }
        me.SpellCastIsCasting = { Cast = { ClientSpellCastTargeting = { Targets = targets } } }
        local told
        local function use() told = {}; check(h.useOn(me, function(ok, why, sure) told[#told + 1] = { ok = ok, why = why, sure = sure } end), "a click") end
        local function frames(n) for _ = 1, n do frame() end end
        use(); frames(4); check(#told == 0, "a click that has gone says nothing yet")
        targets[1] = {}; frames(1); check(#told == 1 and told[1].ok == true and told[1].sure == true, "a target taken is the game's yes")
        frames(80); check(#told == 1, "told once")
        use(); frames(4); controller.RunningTask = { Flags = "ecl::CharacterTaskFlags(IgnoreAP,IsExecuting)" }; controller.IsNewTaskStarted = true
        frames(1); check(#told == 1 and told[1].ok, "and so is the task it became")
        -- The attack before still running: only a new task or target is this click's.
        controller.IsNewTaskStarted = false
        use(); frames(12); check(#told == 0, "the last attack still running is no sign")
        controller.RunningTask = nil; frames(10)
        check(#told == 1 and told[1].ok == false and told[1].sure == true and told[1].why == nil, "one that changes nothing was not taken")
        frames(5); targets[2] = {}; frames(1)
        check(#told == 2 and told[2].ok == true, "a sign that comes late is still told")
        use(); frames(3); local older = told; use(); frames(3); targets[3] = {}; frames(30)
        check(#older == 0 and #told == 1, "a newer click takes the watch over")
        use(); frames(3); clock = clock + 5; frames(40); check(#told == 1 and #nextTicks == 0, "and the watch ends")
        -- Refused, and then something else is ordered: its task is not the click's (review, 2026-12-28).
        use(); frames(19); check(#told == 1 and told[1].ok == false, "refused")
        h.moveTo({ 9, 0, 9 }); controller.RunningTask = { Flags = "ecl::CharacterTaskFlags(IsExecuting)" }; controller.IsNewTaskStarted = true
        frames(12); check(#told == 1, "a walk ordered after it is not the attack: " .. #told)
        controller.RunningTask, controller.IsNewTaskStarted = nil, false; h.aim(nil); frames(5)
        -- A walk still waiting for its answer gives way to a newer aim, at once and without a word.
        do
            local matches, walk = h.walkPreviewMatches, nil
            h.walkPreviewMatches = function() return false, "MoveTo", nil, {} end
            h.moveTo({ 7, 0, 7 }, function(ok, why) walk = { ok, why } end); frames(3); check(walk == nil, "the walk waits")
            h.aim(me); frames(2); check(walk and walk[1] == false and walk[2] == "", "a newer aim takes its place")
            h.walkPreviewMatches = matches; h.aim(nil); frames(5)
        end
        me.ClientCharacter, me.SpellCastIsCasting, h.time = kept[1], kept[2], kept[3]
        fired = {}
    end
    -- The menu: the game's ContextMenu event, the same way out of a fight.
    fired = {}
    local fighting = me.CombatParticipant; me.CombatParticipant = nil
    check(h.contextMenu(me), "the keyboard asks for the menu")
    frame(); frame(); frame()
    me.CombatParticipant = fighting
    check(table.concat(fired, " ") == "ContextMenu+ ContextMenu-" and #injected == 0,
        "ContextMenu is fired, pressed then released, nothing injected: " .. table.concat(fired, " "))
    -- In a fight it waits for the game's answer on what is hovered (the barrel of 2026-12-28,
    -- 527721.835: preview Spell, its target only in the cast's targeting); a second press takes the
    -- first one's place, and a target the game never answers for is still asked for its menu.
    do
        local clock, kept = 1000, { h.answerSettled, h.preview, h.time, me.ClientCharacter, me.CombatParticipant, me.SpellCastIsCasting }
        local barrel = { Uuid = { EntityUuid = "barrel" } }
        local target, still = {}, false
        me.CombatParticipant = { CombatHandle = "fight" }
        me.ClientCharacter = { InputController = { PreviewTask = { TaskType = "Spell" } } }
        me.SpellCastIsCasting = { Cast = { ClientSpellCastTargeting = { Target = target } } }
        h.time = function() clock = clock + 0.001; return clock end
        h.answerSettled = function() return still end
        h.preview = function() return { canExecute = true, info = {} } end
        fired = {}
        check(h.contextMenu(barrel), "the menu is asked for in a fight"); for _ = 1, 8 do frame() end
        check(#fired == 0, "not while the game still works out what is hovered: " .. table.concat(fired, " "))
        target.Target, still = barrel, true
        check(h.contextMenu(barrel), "pressed again meanwhile"); for _ = 1, 10 do frame() end
        check(table.concat(fired, " ") == "ContextMenu+ ContextMenu-", "once it stands the event goes, one for both presses: " .. table.concat(fired, " "))
        fired, still = {}, false
        h.contextMenu(barrel); frame(); clock = clock + 1.1; for _ = 1, 8 do frame() end
        check(table.concat(fired, " ") == "ContextMenu+ ContextMenu-", "with no answer in a second it goes as before")
        h.answerSettled, h.preview, h.time, me.ClientCharacter, me.CombatParticipant, me.SpellCastIsCasting = table.unpack(kept, 1, 6)
        fired = {}
    end
    -- A move in a fight: the readied action is cancelled first, then Action1 on the point.
    fired = {}
    local cancelled = 0
    uiData.ActiveSlot = vm({ SlotIndex = 3, Content = slotContent })
    children[2] = widget("HotBar", nil, vm({ ActionCancelCommand = { CanExecute = function() return true end,
        Execute = function() cancelled = cancelled + 1; uiData.ActiveSlot = nil end } }))
    root.VisualChildrenCount = #children
    check(h.moveTo({ 7, 0, 8 }), "the keyboard moves")
    frame(); frame(); frame()
    check(cancelled == 1 and table.concat(fired, " ") == "Action1+ Action1-",
        "the readied action is cancelled and the point clicked: " .. cancelled .. " " .. table.concat(fired, " "))
    postUpdate()
    check(hovers[#hovers].e == nil and hovers[#hovers].p[1] == 7, "the hover names the point walked to")
    -- With someone to tell, the game's answer for the walk comes first, and only once it has finished
    -- its search for this very point (PathId, StartTargetInfo); the HUD's copy only once it agrees with
    -- the task's own verdict. Refused, nothing is clicked and the reason is told.
    do
        local kept, clock = { h.answerSettled, h.preview, h.time, selected = me.ClientCharacter }, 1000
        local task = { TaskType = "MoveTo", Target = { Position = { 3, 0.2, 4 } }, StartTargetInfo = { Position = { 9, 0, 9 } },
            PathId = -1337, CanReachTarget = false, TaskInfo = { Succeeded = false } }
        local hud, told = { canExecute = false, info = { "Not enough movement" } }, nil
        me.ClientCharacter = { InputController = { PreviewTask = task } }
        h.time = function() return clock end
        h.answerSettled = function() return true end
        h.preview = function() return hud end
        local function frames(n) for _ = 1, n do frame() end end
        local function go() fired, told = {}, nil; return h.moveTo({ 3, 0, 4 }, function(ok, why, noWay) told = { ok = ok, why = why, noWay = noWay } end) end
        check(go(), "a walk with someone to tell is under way")
        frames(5); check(#fired == 0 and told == nil, "the last goal's answer is not taken for this one's")
        task.StartTargetInfo, task.PathId = { Position = { 3, 0.2, 4 } }, 77
        frames(5); check(#fired == 0 and told == nil, "nor any while the game still searches")
        task.PathId = -1337
        frames(2); check(#fired == 0 and told and told.ok == false and told.noWay == true and told.why == "Target point is not reachable",
            "the search done, no way there: " .. tostring(told and told.why))
        task.CanReachTarget, task.TaskInfo.Succeeded = true, true
        go(); frames(5); check(#fired == 0 and told == nil, "the HUD's old no against the task's yes is not taken")
        hud = { canExecute = true, info = { "Not enough movement" } }
        frames(6); check(told and told.ok == true and table.concat(fired, " ") == "Action1+ Action1-", "one it allows is clicked")
        task.TaskInfo.Succeeded, hud = false, { canExecute = false, info = { "Not enough movement" } }
        go(); frames(3); check(#fired == 0 and told and told.ok == false and told.why == "Not enough movement" and not told.noWay, "another reason is the HUD's")
        task.PathId = 78
        go(); frames(3); clock = clock + 1.1; frames(3)
        check(#fired == 0 and told and told.ok == false, "a search that never ends is not clicked either")
        h.answerSettled, h.preview, h.time, me.ClientCharacter = kept[1], kept[2], kept[3], kept.selected
    end
    -- On the pad a move is the pad's own A on the point.
    keyboardMode = false
    local taps = {}
    Ext.Graph.TapPad = function(button) taps[#taps + 1] = button; return true end
    local savedKeys = _G.WorldKeys; _G.WorldKeys = { padButtons = { A = 0, X = 2 } }
    fired = {}
    check(h.moveTo({ 9, 0, 9 }), "the pad moves")
    frame(); frame(); frame()
    check(#taps == 1 and taps[1] == 0 and #fired == 0, "on the pad the move is A, no event fired")
    _G.WorldKeys = savedKeys
    _G.Ext, _G.Nav = saved.Ext, saved.Nav
end
-- Examine through the game's own menu, on the character the player steers: the row is known by its
-- kind (TargetActionType 22), not by its words, nor by its number in this menu, which another row
-- could have. Rows and numbers from the log of 2026-12-10 ("Gruppierung aufheben=0,
-- Taschendiebstahl=1, Untersuchen=2"); the kinds from the program's table of names and the fields from
-- the row's view model there (Header a String, ActionId an Int32, TargetActionType a UInt32).
do
    local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
    local function element(name, props, children)
        local e = game.view(name, props, children)
        e.props.VisualChildrenCount = #(children or {})
        e.VisualChild = function(_, i) return game.hand(children[i]) end
        return e
    end
    local rows
    local function menuRow(words, id, kind, enabled)
        return element("ls.ContextMenuItem", { IsEnabled = enabled ~= false,
            Header = game.view("the row's view model", { Header = words, ActionId = id, TargetActionType = kind }) })
    end
    local menu = element("ls.ContextMenu", { IsOpen = true }, {})
    menu.VisualChild = function(_, i) return game.hand(rows[i]) end
    local world = element("ls::UIWidget", { Name = "WorldContextMenu", ContextName = game.none }, {
        element("Grid", { Name = "WorldContextEntity", ContextMenu = menu }) })
    local canvas = element("Canvas", {}, { world })
    local gale = game.entity({ Uuid = game.struct("Uuid", { EntityUuid = "gale" }) })
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    local ran, said, nextTicks = {}, {}, {}
    _G.Ext = { UI = { GetRoot = function() return game.hand(canvas) end }, Entity = { OnSystemPostUpdate = function() return 1 end },
        Navigation = { CanOwnInput = function() return true end }, Graph = { CanOwnPad = function() return false end,
            RunCommand = function(row) ran[#ran + 1] = game.behind(row); return true end,
            Read = function(object, name) local value = game.behind(object).props[name]; return value ~= nil, value end,
            SetControlValue = function(object, name, value) game.behind(object).props[name] = value; return true end },
        Input = { FireInputEvent = function() return true, "id=1" end }, Loca = { GetTranslatedString = function() return "" end },
        Utils = { Print = function() end, PrintError = function(line) error(line) end, MonotonicTime = function() return 1000 end },
        OnNextTick = function(fn) nextTicks[#nextTicks + 1] = fn end }
    _G.Nav = { say = function(line) said[#said + 1] = line end, nameOf = function() return "Gale" end, positionOf = function() return { 0, 0, 0 } end }
    local savedInventory = _G.InventoryGraph
    _G.InventoryGraph = module("a11y-graph-inventory")
    local h = module("a11y-combat-host").new()
    local function examine(list)
        rows, ran, said = list, {}, {}
        menu.props.IsOpen = true
        menu.props.VisualChildrenCount = #rows
        game.update(function() check(h.examine(game.hand(gale)), "examining is under way") end)
        for _ = 1, 10 do
            local run = nextTicks; nextTicks = {}
            game.update(function() for _, fn in ipairs(run) do fn() end end)
        end
    end
    local ungroup, steal = menuRow("Gruppierung aufheben", 0, 14), menuRow("Taschendiebstahl", 1, 15)
    local inspect = menuRow("Untersuchen", 2, 22)
    examine({ ungroup, steal, inspect })
    check(menu.props.IsOpen == false, "and the menu it came from is closed")
    check(#ran == 1 and ran[1] == inspect and #said == 0, "the row whose kind is Examine is run: " .. #ran .. " " .. tostring(said[1]))
    examine({ menuRow("Untersuchen", 22, 15), inspect })
    check(#ran == 1 and ran[1] == inspect, "neither the words nor the row's number make it one")
    examine({ ungroup, menuRow("Untersuchen", 2, 22, false) })
    check(#ran == 0 and said[1] == "Inspection unavailable", "one switched off is not run, and that is said: " .. tostring(said[1]))
    _G.Ext, _G.Nav, _G.InventoryGraph = saved.Ext, saved.Nav, savedInventory
end
-- A fighter out of sight is examined by the portrait: the turn order's command makes it the target, then
-- the examine key's own command runs, if the game has it enabled. Fields from TurnOrderLib.xaml
-- (ShowGameobjectInTarget, HideGameobjectInTarget with the portrait's own data) and CursorText.xaml.
do
    local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
    local function element(name, props, children)
        local e = game.view(name, props, children)
        e.props.VisualChildrenCount = #(children or {})
        e.VisualChild = function(_, i) return game.hand(children[i]) end
        return e
    end
    local done, ran, said, nextTicks, clock = {}, 0, {}, {}, 1000
    local zurk = game.view("ls.VMCharacter", { EntityUUID = "zurk", PlayerRelation = "Enemy" })
    local player = game.view("ls.VMPlayer", { CurrentRegularOrCombatTurnTarget = game.none, SelectedCharacter = game.none })
    local answers = true
    local function command(kind)
        return game.raw({ CanExecute = function() return true end, Execute = function(_, who)
            done[#done + 1] = kind .. " " .. tostring(who:GetProperty("EntityUUID"))
            if answers then player.props.CurrentRegularOrCombatTurnTarget = kind == "show" and zurk or game.none end
        end })
    end
    local order = game.view("ls.DCCombatants", { ShowGameobjectInTarget = command("show"), HideGameobjectInTarget = command("hide"),
        Combatants = game.list("Noesis::BaseCollection", { game.view("ls.VMCombatant", { CurrentCombatant = zurk, Order = 1 }) }) })
    local input = element("ls.LSInputBinding", { Name = "ExamineInput", IsEnabled = true })
    local canvas = element("Canvas", {}, {
        element("ls::UIWidget", { Name = "Combatants", ContextName = "Combatants", DataContext = order }),
        element("ls::UIWidget", { Name = "HotBar", ContextName = "HotBar", DataContext = game.view("ls.DCHotBar", { CurrentPlayer = player }) }),
        element("ls::UIWidget", { Name = "CursorText", ContextName = "CursorText" }, { input }) })
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    _G.Ext = { UI = { GetRoot = function() return game.hand(canvas) end }, Entity = { OnSystemPostUpdate = function() return 1 end, Get = function() end },
        Navigation = { CanOwnInput = function() return true end }, Graph = { CanOwnPad = function() return false end,
            RunCommand = function(o) ran = ran + 1; return game.behind(o) == input end },
        Loca = { GetTranslatedString = function() return "" end }, Utils = { Print = function() end, PrintError = function(line) error(line) end,
            MonotonicTime = function() return clock end }, OnNextTick = function(fn) nextTicks[#nextTicks + 1] = fn end }
    _G.Nav = { say = function(line) said[#said + 1] = line end, nameOf = function() return "Zurk" end, positionOf = function() end }
    local h = module("a11y-combat-host").new()
    local function press(id)
        done, ran, said = {}, 0, {}
        local ok; game.update(function() ok = h.examinePortrait(id) end)
        for _ = 1, 80 do
            clock = clock + 16
            local due = nextTicks; nextTicks = {}
            game.update(function() for _, fn in ipairs(due) do fn() end end)
        end
        return ok
    end
    check(press("zurk") and ran == 1 and table.concat(done, ",") == "show zurk,hide zurk" and #said == 0,
        "shown as the target, examined once, let go: " .. ran .. " " .. table.concat(done, ",") .. " " .. tostring(said[1]))
    input.props.IsEnabled = false
    check(press("zurk") and ran == 0 and done[2] == "hide zurk" and said[1] == "Inspection unavailable", "what the game does not let is not run, and is said")
    input.props.IsEnabled, answers = true, false
    check(press("zurk") and ran == 0 and #said == 1, "nor is anyone else examined when it never becomes the target")
    check(not press("birka") and #done == 0, "one without a portrait is not examined this way")
    _G.Ext, _G.Nav = saved.Ext, saved.Nav
end
-- The combat log is followed by its entries, not their places: the game inserts a late damage
-- line and the death above a remark it already showed (live 2026-12-04).
do
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local function entry(line) return vm({ CtxTransText = vm({ Text = line }), Entries = {} }) end
    local groups = { entry("Andorn used Main Hand Attack."), entry("Astarion was hit, 5 bludgeoning."),
        entry("Astarion: Ugh.") }
    local minimap = { Type = "ls::UIWidget", GetProperty = function(_, key)
        return ({ Name = "Minimap", DataContext = vm({ Data = vm({ CombatLog = vm({ EntryGroups = groups }) }) }) })[key] end }
    local root = { Type = "Canvas", VisualChildrenCount = 1, VisualChild = function() return minimap end }
    local saved = { Ext = _G.Ext }
    local loca = { hef4a8757g53eag4970gbb6cga7b2da0c21fe = "[1] was spotted by [2] in a clearly lit area.",
        h9b3fc3a8gde15g4893gadd4gbd074ae2bd0f = "[1] was spotted by [2] in a lightly obscured area due to [3]." }
    _G.Ext = { UI = { GetRoot = function() return root end }, Utils = { MonotonicTime = function() return 1000 end },
        IO = { SaveFile = function() end }, Loca = { GetTranslatedString = function(h) return loca[h] or "" end } }
    local h = module("a11y-combat-host").new()
    local seen = h.logSince(nil)
    check(seen == 3, "the log's baseline is its length")
    table.insert(groups, 3, entry("Astarion was hit, 6 piercing."))
    table.insert(groups, 4, entry("Astarion downed by Andorn."))
    local count, fresh = h.logSince(seen)
    check(count == 5 and #fresh == 2 and fresh[1] == "Astarion was hit, 6 piercing." and fresh[2] == "Astarion downed by Andorn.",
        "lines inserted above one already said are read, in order, and the old last line is not said again: "
        .. table.concat(fresh, " / "))
    groups[#groups + 1] = entry("Lae'zel used Charge.")
    count, fresh = h.logSince(count)
    check(count == 6 and #fresh == 1 and fresh[1] == "Lae'zel used Charge.", "a line added at the end is read once")
    for i = 1, 20 do groups[#groups + 1] = entry("Line " .. i) end
    count, fresh = h.logSince(count)
    check(count == 26 and #fresh == 20 and fresh[20] == "Line 20", "twenty lines at once are all read: " .. #fresh)
    -- A load refills the log with new objects only: taken as read, nothing said.
    for i = 1, #groups do groups[i] = entry("Old " .. i) end
    count, fresh = h.logSince(count)
    check(count == 26 and #fresh == 0, "the log refilled after a load is not read out: " .. #fresh)
    groups[#groups + 1] = entry("Mari used Ranged Attack.")
    count, fresh = h.logSince(count)
    check(#fresh == 1 and fresh[1] == "Mari used Ranged Attack.", "a line after the refill is read")
    -- A full log the game trims from the front by more than it adds between two polls: fewer
    -- entries than seen is no refill, and the new line is read.
    for _ = 1, 3 do table.remove(groups, 1) end
    groups[#groups + 1] = entry("Haseid downed by Lae'zel.")
    count, fresh = h.logSince(count)
    check(count == 25 and #fresh == 1 and fresh[1] == "Haseid downed by Lae'zel.",
        "a line that comes as the game trims more than it adds is read: " .. table.concat(fresh, " / "))
    -- A load that shows the log empty before refilling it: the refill is not read out either.
    local kept = groups
    groups = {}
    count, fresh = h.logSince(count)
    groups = kept
    for i = 1, #groups do groups[i] = entry("Loaded " .. i) end
    count, fresh = h.logSince(count)
    check(#fresh == 0, "a refill after the log stood empty is not read out: " .. #fresh)
    -- The game builds a spotted line from the entry itself; its group has no text (live 2026-12-06).
    local function spotted(props)
        props.SpottedParam, props.SpotterParam = vm({ Text = "Astarion" }), vm({ Text = "Dead Warrior" })
        local e = vm(props); e.Type = "ls.VMStealthSpottedEntry"
        return vm({ CtxTransText = vm({ Text = "" }), Entries = { e } })
    end
    groups[#groups + 1] = spotted({})
    groups[#groups + 1] = spotted({ StatusParam = vm({ Text = "Darkness" }) })
    count, fresh = h.logSince(count)
    check(#fresh == 2 and fresh[1] == "Astarion was spotted by Dead Warrior in a clearly lit area."
        and fresh[2] == "Astarion was spotted by Dead Warrior in a lightly obscured area due to Darkness.",
        "a spotted entry is read from its own template: " .. table.concat(fresh, " / "))
    -- An empty first parameter leaves no separator at the start (". Kampfrunde 2", live 2026-12-06).
    groups[#groups + 1] = vm({ CtxTransText = vm({ Text = "[1]. Round [2]", Params = { vm({ Text = "" }), vm({ Text = "2" }) } }), Entries = {} })
    count, fresh = h.logSince(count)
    check(#fresh == 1 and fresh[1] == "Round 2", "a round line starts with its words: " .. tostring(fresh[1]))
    -- A log as it was is not read again; a line slipped in under the same count, first and last
    -- entry is still found by the read every five seconds, and logged (2026-12-07).
    local reads, clock = 0, 1000
    local entryGroups = groups
    _G.Ext.Utils.MonotonicTime = function() return clock end
    local warned = {}
    _G.Ext.Utils.PrintWarning = function(text) warned[#warned + 1] = text end
    local plain = setmetatable({}, { __index = function(_, i) reads = reads + 1; return entryGroups[i] end,
        __len = function() return #entryGroups end })
    groups = plain
    count, fresh = h.logSince(count)
    local before = reads
    count, fresh = h.logSince(count)
    check(#fresh == 0 and reads - before <= 2, "an unchanged log is not copied: " .. (reads - before) .. " reads")
    entryGroups[#entryGroups - 1] = entry("Slipped in.")
    count, fresh = h.logSince(count)
    check(#fresh == 0, "a line under an unchanged count, first and last waits for the check")
    clock = clock + 6000
    count, fresh = h.logSince(count)
    check(#fresh == 1 and fresh[1] == "Slipped in." and #warned == 1, "the check reads it and logs the miss: " .. #fresh .. ", " .. #warned)
    _G.Ext = saved.Ext
end
-- A lower count from the host is the game trimming a full log: the new baseline, and the line
-- the host found new is still said.
do
    local t
    t = fixture({ logSince = function() return t.count, t.fresh or {}, {} end })
    t.state.inCombat = true
    t.count = 30; t.tick(0.3)
    local function said(line) local n = 0; for _, q in ipairs(t.queued) do if q == line then n = n + 1 end end; return n end
    t.count, t.fresh = 28, { "Haseid downed by Lae'zel." }; t.tick(0.3)
    check(said("Haseid downed by Lae'zel.") == 1 and t.combat.status().logSeen == 28,
        "a line under a lower count is said, and the count is the new baseline: " .. t.last())
    t.fresh = {}; t.tick(0.3)
    check(said("Haseid downed by Lae'zel.") == 1 and t.combat.status().logSeen == 28, "and said once")
end
-- End turn requested and taken back, as the button shows it; the turn ending is not a cancel.
do
    local g = fixture()
    g.state.inCombat = true; g.state.acting = { "Tav" }; g.state.myTurn = true; g.state.endTurnRequested = false
    g.tick(); g.tick()
    local n = #g.queued
    g.state.endTurnRequested = true; g.tick()
    check(g.queued[n + 1] == "End turn requested", "an end-turn request is announced: " .. tostring(g.queued[n + 1]))
    g.state.endTurnRequested = false; g.tick()
    check(g.queued[n + 2] == "End turn cancelled", "taking it back is announced: " .. tostring(g.queued[n + 2]))
    g.state.endTurnRequested = true; g.tick()
    g.state.endTurnRequested = false; g.state.myTurn = false; g.state.acting = { "Imp" }; g.state.actingEnemy = true; g.tick()
    check(g.queued[#g.queued] == "Imp's turn, enemy", "the turn passing is not called a cancel: " .. tostring(g.queued[#g.queued]))
end
-- In a shared turn the button is the selected character's: picking another whose request differs
-- is no cancel.
do
    local g = fixture()
    g.state.inCombat = true; g.state.acting = { "Tav", "Lae'zel" }; g.state.myTurn = true
    g.state.actor = { name = "Lae'zel", health = { hp = 10, max = 10 } }; g.state.endTurnRequested = false
    g.tick(); g.tick()
    g.state.endTurnRequested = true; g.tick()
    local n = #g.queued
    g.state.actor = { name = "Tav", health = { hp = 10, max = 10 } }; g.state.endTurnRequested = false; g.tick()
    local said = table.concat(g.queued, " | ", n + 1)
    check(not said:find("cancelled", 1, true), "switching characters is not called a cancel: " .. said)
end
-- Who may level up: the party's own view (PartyView.Characters), so a companion waiting in camp
-- is not named however near; without the view, the members within 40 m.
do
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    local function member(id, x, level, available)
        return { Uuid = { EntityUuid = id }, PartyMember = {}, Position = { x, 0, 0 }, Health = { Hp = 10, MaxHp = 10 },
            EocLevel = level and { Level = level } or nil, AvailableLevel = available and { Level = available } or nil }
    end
    local tav, gale, karlach, far = member("tav", 0, 2, 3), member("gale", 5, 2, 2), member("karlach", 8, 2, 3), member("wyll", 60, 2, 3)
    local loose = member("loose", 3)
    local view = { Characters = { tav, gale } }
    tav.PartyMember.Party = { PartyView = view }
    local all = { tav, gale, karlach, far, loose }
    _G.Ext = { Entity = { GetAllEntitiesWithComponent = function() return all end },
        Utils = { MonotonicTime = function() return 0 end }, Loca = { GetTranslatedString = function() return "" end } }
    _G.Nav = { me = function() return tav end, nameOf = function(e) return e.Uuid.EntityUuid end,
        positionOf = function(e) return e.Position end }
    local h = module("a11y-combat-host").new()
    local function names(list)
        local out = {}
        for _, m in ipairs(list or {}) do out[#out + 1] = m.id .. (m.ready and "+" or "") end
        return table.concat(out, " ")
    end
    check(names(h.levels()) == "tav+ gale", "the party's view is who may level up, not a camp companion near by: " .. names(h.levels()))
    check(names(h.party()) == "tav gale", "and whose harm out of a fight is said: " .. names(h.party()))
    tav.PartyMember.Party = nil
    check(names(h.levels()) == "tav+ gale karlach+", "without the view, the members within 40 m with a level: " .. names(h.levels()))
    check(names(h.party()) == "tav gale karlach loose", "and within 40 m for harm: " .. names(h.party()))
    _G.Nav.me = function() return nil end
    check(h.levels() == nil and h.party() == nil, "no selected character, no list")
    _G.Ext, _G.Nav = saved.Ext, saved.Nav
end

for _, name in ipairs({ "a11y-combat-host", "a11y-graph-combat" }) do
    check(loadfile(root .. "/lua/" .. name .. ".lua") ~= nil, "parse " .. name)
end
-- Harm out of a fight (live 2026-12-01, a fire trap): the party's health drops are gathered
-- for a moment and said at once, interrupting, with the shooter's place; a walk stops; the
-- check and the remark after it are said; a status is said once.
do
    local g = fixture()
    g.party = { { id = "tav", name = "Tav", health = { hp = 12, max = 12 } }, { id = "gale", name = "Gale", health = { hp = 10, max = 10 } } }
    g.lines = { "old" }; g.kinds = { "" }
    g.tick()
    check(#g.spoken == 0, "nothing is said before anything happens: " .. tostring(g.spoken[1]))
    g.lines[2] = "Tav succeeds a check (Perception)"; g.kinds[2] = "ls.VMRollFinishedEntry"
    g.tick()
    g.lines[3] = "Tav: Glowing eyes bode no good."; g.kinds[3] = "ls.VMAutomaticDialogEntry"
    g.lines[4] = "Shadowheart: idle chatter"; g.kinds[4] = "ls.VMAutomaticDialogEntry"
    g.tick()
    check(g.spoken[1] == "Tav succeeds a check (Perception)" and g.spoken[2] == "Tav: Glowing eyes bode no good.",
        "a check and the remark after it are said: " .. tostring(g.spoken[1]) .. " / " .. tostring(g.spoken[2]))
    g.walking = true
    g.clock = g.clock + 5
    g.lines[5] = "Statue shoots Tav for 7 fire damage"; g.kinds[5] = "ls.VMHitDamagedEntry"
    g.lines[6] = "Tav gets status Burning"; g.kinds[6] = "ls.VMStatusAddedEntry"
    g.party[1].health = { hp = 5, max = 12 }; g.party[2].health = { hp = 7, max = 10 }
    local before = #g.spoken
    g.tick()
    check(#g.spoken == before, "a volley is gathered before it is said")
    g.tick(); g.tick()
    local said = g.spoken[before + 1] or ""
    check(said == "Walk stopped. Tav: minus 7, 5 of 12 health; Gale: minus 3, 7 of 10 health. Source: Statue, northwest, 6.0 m",
        "the volley names who lost what, the walk stop and the source: " .. said)
    check(g.spoken[before + 2] == "Tav gets status Burning", "the status follows: " .. tostring(g.spoken[before + 2]))
    g.walking = false
    g.lines[7] = "Tav gets status Burning"; g.kinds[7] = "ls.VMStatusAddedEntry"
    g.party[1].health = { hp = 2, max = 12 }
    before = #g.spoken
    g.tick(); g.tick(); g.tick()
    check(g.spoken[before + 1] == "Tav: minus 3, 2 of 12 health" and #g.spoken == before + 1,
        "the same status and the same source are not repeated at once: " .. tostring(g.spoken[before + 1]) .. " (" .. (#g.spoken - before) .. ")")
    g.lines[8] = "Tav was spotted by Goblin in a clearly lit area."; g.kinds[8] = "ls.VMStealthSpottedEntry"
    g.tick()
    check(g.spoken[#g.spoken] == "Tav was spotted by Goblin in a clearly lit area.", "being spotted while sneaking is said: " .. tostring(g.spoken[#g.spoken]))
    -- A heal on the party, with its amount, in the game's words (2026-12-09: unsaid out of a fight).
    g.lines[9] = "Gale healed Tav by 12 hit points."; g.kinds[9] = "ls.VMHealedEntry"
    g.lines[10] = "Goblin healed Goblin by 3 hit points."; g.kinds[10] = "ls.VMHealedEntry"
    g.party[1].health = { hp = 12, max = 12 }
    before = #g.spoken
    g.tick(); g.tick(); g.tick()
    check(g.spoken[before + 1] == "Gale healed Tav by 12 hit points." and #g.spoken == before + 1,
        "a heal on the party is said, one elsewhere is not: " .. tostring(g.spoken[before + 1]) .. " (" .. (#g.spoken - before) .. ")")
    -- The outcome of the party's own action is said out of a fight (2026-12-11: a web shot,
    -- its damage unsaid); another's action and its outcome are not.
    g.lines[11] = "Tav used Ranged Attack on Web."; g.kinds[11] = "ls.VMSpellEntry"
    g.lines[12] = "Web was hit and takes 3 piercing damage."; g.kinds[12] = "ls.VMHitDamagedEntry"
    g.lines[13] = "Goblin used Ranged Attack on Rat."; g.kinds[13] = "ls.VMSpellEntry"
    g.lines[14] = "Rat was hit and takes 2 piercing damage."; g.kinds[14] = "ls.VMHitDamagedEntry"
    before = #g.spoken
    g.tick(); g.tick(); g.tick()
    check(g.spoken[before + 1] == "Web was hit and takes 3 piercing damage." and #g.spoken == before + 1,
        "the damage the party deals is said, another's is not: " .. tostring(g.spoken[before + 1]) .. " (" .. (#g.spoken - before) .. ")")
    g.state.inCombat = true; g.party[1].health = { hp = 1, max = 12 }
    before = #g.spoken
    g.tick(); g.tick(); g.tick()
    for i = before + 1, #g.spoken do check(not g.spoken[i]:find("minus"), "in a fight the log speaks, not the health watch: " .. g.spoken[i]) end
end

-- The steered character (2026-12-05): its name is said when it changes (F1-F4, [ and ], a
-- portrait click), not when the game loads, and in a fight not again when the turn
-- announcement names it, whether the game selects the character before or after the turn.
do
    local g = fixture()
    local function said(name) local n = 0; for _, t in ipairs(g.spoken) do if t == name then n = n + 1 end end; return n end
    g.state.actor = { id = "tav", name = "Tav" }
    g.tick()
    check(#g.spoken == 0, "the character seen first is not announced: " .. tostring(g.spoken[1]))
    g.state.actor = { id = "gale", name = "Gale" }; g.tick()
    check(g.last() == "Gale" and #g.spoken == 1, "a switch out of a fight says who is steered now: " .. g.last())
    g.tick()
    check(#g.spoken == 1, "the same character is not said again")
    g.state.inCombat = true; g.state.acting = { "Tav" }; g.state.myTurn = true
    g.state.actor = { id = "tav", name = "Tav" }
    for _ = 1, 4 do g.tick() end
    check(said("Tav") == 0 and g.last():find("^Your turn, Tav"), "a turn that selects the character names it once: " .. g.last())
    g.state.actor = { id = "sh", name = "Shadowheart" }; g.tick()
    g.state.acting = { "Shadowheart" }
    for _ = 1, 4 do g.tick() end
    check(said("Shadowheart") == 0 and g.last():find("^Your turn, Shadowheart"),
        "a selection a moment before its turn is announced is not said twice: " .. g.last())
    g.state.acting = { "Shadowheart", "Gale" }
    for _ = 1, 4 do g.tick() end
    local before = #g.spoken
    g.state.actor = { id = "gale", name = "Gale" }; g.tick()
    check(#g.spoken == before, "in a fight the name waits a moment for a turn announcement")
    g.tick(); g.tick()
    check(g.last() == "Gale" and #g.spoken == before + 1, "a switch within a shared turn says who is steered: " .. g.last())
end

-- Experience from the log, out of a fight and in one (2026-12-13: Trials of Tav's reward after a
-- fight went unsaid), the same amount to several party members said once; a level waiting to be
-- taken is said once per character, again only after it was taken.
do
    local levels = { { id = "tav", name = "Tav", ready = false }, { id = "gale", name = "Gale", ready = false } }
    local g = fixture({ levels = function() return levels end })
    g.party = { { id = "tav", name = "Tav", health = { hp = 12, max = 12 } } }
    g.lines = { "old" }; g.kinds = { "" }
    g.tick()
    check(#g.spoken == 0, "nothing is said at the start: " .. tostring(g.spoken[1]))
    g.lines[2] = "Tav gains 110 experience."; g.kinds[2] = "ls.VMXpGainedEntry"
    g.tick()
    check(g.last() == "Tav gains 110 experience.", "experience out of a fight is said: " .. g.last())
    g.state.inCombat = true; g.tick()
    local before = #g.spoken
    g.lines[3] = "Rat dies."; g.kinds[3] = "ls.VMEntityDiedEntry"
    g.lines[4] = "Tav gains 36 experience."; g.kinds[4] = "ls.VMXpGainedEntry"
    g.lines[5] = "Gale gains 36 experience."; g.kinds[5] = "ls.VMXpGainedEntry"
    g.lines[6] = "Gale gains 5 experience."; g.kinds[6] = "ls.VMXpGainedEntry"
    g.tick()
    check(g.spoken[before + 1] == "Rat dies." and g.spoken[before + 2] == "Experience: 36 each for 2 party members"
        and g.spoken[before + 3] == "Gale gains 5 experience." and #g.spoken == before + 3,
        "a shared amount is said once, another as the game says it: " .. table.concat(g.spoken, " | ", before + 1))
    -- Two kills in one poll: a member has two lines of the same amount, so no count is made up.
    before = #g.spoken
    for i, who in ipairs({ "Tav", "Gale", "Tav", "Gale" }) do
        g.lines[6 + i] = who .. " gains 36 experience."; g.kinds[6 + i] = "ls.VMXpGainedEntry"
    end
    g.tick()
    check(#g.spoken == before + 4 and g.spoken[before + 1] == "Tav gains 36 experience.",
        "lines naming a member twice are said as the game says them: " .. table.concat(g.spoken, " | ", before + 1))
    levels[2].ready = true
    g.tick(5)
    check(g.last() == "Gale can level up", "a level ready is said: " .. g.last())
    before = #g.spoken
    g.tick(5); g.tick(5)
    check(#g.spoken == before, "a level ready is said once")
    levels[2].ready = false; g.tick(5)
    levels[2].ready = true; g.tick(5)
    check(g.last() == "Gale can level up" and #g.spoken == before + 1, "the next level is said again: " .. g.last())
end

-- What is said of a click waits for the game's word on it (the host's awaitTaken: ok, no reason, sure).
-- The case refused is the Fire Bolt of 2026-12-28, 531108.838: "Fire Bolt on Eagle Eye Neem" was said at
-- the key press, its refusal a second later.
do
    local tg
    local m = fixture({ targeting = function() return tg end })
    m.clicks = {}
    m.tick()
    m.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }
    m.tick()
    local neem = { id = "neem", entity = "NEEM", name = "Neem", kind = "enemies", position = { 1, 0, 1 } }
    m.combat.review(neem); m.tick(); m.tick()
    m.preview = { canExecute = true, info = {}, hit = 70 }
    local function press() m.clicks = {}; m.combat.action("interactReview", { item = neem }); return m.clicks[1] end
    local said = #m.spoken
    local click = press()
    check(click and #m.spoken == said, "nothing is said before the game has answered: " .. m.last())
    click(true, nil, true)
    check(#m.spoken == said + 1 and m.last() == "Fire Bolt on Neem", "taken, the use is said: " .. m.last())
    click = press(); said = #m.spoken
    m.preview = { canExecute = false, info = { "Target is too far!" } }
    click(false, nil, true)
    check(#m.spoken == said + 1 and m.last() == "Target is too far!", "not taken, the game's reason alone: " .. m.last())
    for _ = 1, 10 do m.tick() end
    check(#m.spoken == said + 1, "and nothing after it: " .. m.last())
    m.preview = { canExecute = true, info = {}, hit = 70 }
    click = press(); click(false, nil, true)
    check(m.last() == "The game refused the action", "with no reason of the game's, that it refused: " .. m.last())
    click(true, nil, true)
    check(m.last() == "Fire Bolt on Neem", "a yes that comes late is said after all: " .. m.last())
    click = press(); click(false, "The game's pointer lies on its interface")
    check(m.last() == "The game's pointer lies on its interface", "a click never made says why, as before: " .. m.last())
    -- One target of several, seen in the game's list: said from there, and never called refused later.
    m.armed = { key = "Projectile_MagicMissile/1", name = "Magic Missile", spell = "Projectile_MagicMissile" }
    tg = { max = 3, chosen = 0, names = {} }
    m.tick(); m.combat.review(neem); m.tick(); m.tick()
    click = press(); said = #m.spoken
    tg = { max = 3, chosen = 1, names = { "Neem" } }
    m.tick(); click(true, nil, true)
    for _ = 1, 12 do m.tick() end
    check(#m.spoken == said + 1 and m.last() == "Neem, target 1 of 3", "a pick is said once: " .. m.last())
    -- The default attack the same way.
    local a = fixture(); a.clicks = {}; a.position = { 0, 0, 0 }
    a.state.inCombat, a.state.acting, a.state.myTurn = true, { "Tav" }, true; a.tick()
    a.preview = { canExecute = true, hit = 70, info = {} }
    local function attack() a.clicks = {}; a.combat.action("interactReview", { item = neem }); for _ = 1, 4 do a.tick(0.25) end; return a.clicks[1] end
    click, said = attack(), #a.spoken
    check(click and a.last() ~= "Attacking Neem", "a plain attack waits for the game's word too: " .. a.last())
    click(true, nil, true)
    check(#a.spoken == said + 1 and a.last() == "Attacking Neem", "and is said then: " .. a.last())
    click = attack(); a.preview = { canExecute = false, info = { "Target is out of sight!" } }; click(false, nil, true)
    check(a.last() == "Target is out of sight!", "or its refusal: " .. a.last())
end

-- Several targets (Magic Missile's three darts) and a pool of hit points (Sleep's 24), from the
-- game's own list of the targets taken (host.targeting; seen live 2026-12-15). Each one taken is
-- said with its place in the count, the click that takes the last is the cast, and Shift+Enter
-- casts with fewer.
do
    local tg, forced = nil, 0
    local m = fixture({ targeting = function() return tg end, forceCast = function() forced = forced + 1; return true end })
    m.tick()
    tg = { max = 3, chosen = 0, names = {} }
    m.armed = { key = "Projectile_MagicMissile/1", name = "Magic Missile", spell = "Projectile_MagicMissile" }
    m.tick()
    check(m.last() == "Aiming Magic Missile, targets: 3", "readying says how many targets: " .. m.last())
    local barton = { id = "barton", entity = "BARTON", name = "Barton", kind = "enemies", position = { 1, 0, 1 } }
    local haseid = { id = "haseid", entity = "HASEID", name = "Haseid", kind = "enemies", position = { 2, 0, 1 } }
    m.combat.review(barton); m.tick(); m.tick()
    check(m.combat.action("castNow") and m.last() == "No targets chosen yet" and forced == 0,
        "Shift+Enter with no target taken casts nothing: " .. m.last())
    local said = #m.spoken
    check(m.combat.action("interactReview", { item = barton }) and m.used[#m.used] == "BARTON" and #m.spoken == said,
        "a click that takes one target of several is not called a cast")
    tg = { max = 3, chosen = 1, names = { "Barton" }, canForce = true }
    m.tick()
    check(m.last() == "Barton, target 1 of 3", "the target the game took is said with the count: " .. m.last())
    check(m.combat.action("aimDetails") and m.last():find("targets chosen: 1 of 3", 1, true), "O says the count: " .. m.last())
    -- A click the game's list does not grow after was refused.
    m.combat.review(haseid); m.tick(); m.tick()
    m.combat.action("interactReview", { item = haseid })
    said = #m.spoken
    for _ = 1, 10 do m.tick() end
    check(m.last() == "The game refused the action" and #m.spoken == said + 1, "a target not taken is said once: " .. m.last())
    m.combat.action("interactReview", { item = haseid })
    tg = { max = 3, chosen = 2, names = { "Barton", "Haseid" }, canForce = true }
    m.tick()
    check(m.last() == "Haseid, target 2 of 3", "the second: " .. m.last())
    for _ = 1, 10 do m.tick() end
    check(m.last() == "Haseid, target 2 of 3", "a target taken is not called refused later: " .. m.last())
    -- The last one is the cast.
    m.combat.action("interactReview", { item = haseid })
    check(m.last() == "Magic Missile on Haseid", "the click that takes the last target is the cast: " .. m.last())
    tg = { max = 3, chosen = 3, names = { "Barton", "Haseid", "Haseid" }, canForce = true }
    m.tick()
    check(m.last() == "Magic Missile on Haseid", "the target that fills the count is not said again: " .. m.last())
    -- Enter on the creature under the cursor takes a target the same way.
    tg = { max = 3, chosen = 0, names = {} }
    m.tick()
    said = #m.spoken
    m.combat.action("interactCursor", { cursor = { 1, 0, 1 }, under = barton })
    check(#m.spoken == said, "Enter that takes one target of several is not called a cast")
    tg = { max = 3, chosen = 1, names = { "Barton" }, canForce = true }
    m.tick()
    check(m.last() == "Barton, target 1 of 3", "and the game's list says it: " .. m.last())
    check(m.combat.action("castNow") and forced == 1 and m.last() == "Casting Magic Missile, targets: 1",
        "Shift+Enter casts with the targets taken: " .. m.last())
    -- Sleep: the pool, and what is left of it after each target.
    m.armed = nil; tg = nil; m.clock = m.clock + 2; m.tick()
    tg = { max = 6, pool = 24, left = 24, chosen = 0, names = {} }
    m.armed = { key = "Target_Sleep/1", name = "Sleep", spell = "Target_Sleep" }
    m.tick()
    check(m.last() == "Aiming Sleep, targets: up to 6, hit points: 24", "readying a pool spell says the pool: " .. m.last())
    m.combat.review(barton); m.tick(); m.tick()
    m.combat.action("interactReview", { item = barton })
    tg = { max = 6, pool = 24, left = 22, chosen = 1, names = { "Barton" }, canForce = true }
    m.tick()
    check(m.last() == "Barton, target 1 of 6, hit points left: 22", "a pool target says what is left: " .. m.last())
    check(m.combat.action("aimDetails") and m.last():find("targets chosen: 1 of 6, hit points left: 22", 1, true),
        "O says the pool left: " .. m.last())
    -- A target the game names nothing for is said by the count alone.
    m.combat.action("interactReview", { item = barton })
    tg = { max = 6, pool = 24, left = 20, chosen = 2, names = { "Barton", "" }, canForce = true }
    m.tick()
    check(m.last() == "targets chosen: 2 of 6, hit points left: 20", "a target without a name is said by its count: " .. m.last())
    -- The game casting by itself before the count is reached empties its list: no refusal.
    m.combat.action("interactReview", { item = barton })
    tg = { max = 6, pool = 24, left = 24, chosen = 0, names = {} }
    said = #m.spoken
    for _ = 1, 10 do m.tick() end
    check(#m.spoken == said, "a list emptied after a click is not called a refusal: " .. m.last())
    -- An action with one target says nothing new.
    m.armed = nil; tg = nil; m.clock = m.clock + 2; m.tick()
    tg = { max = 1, chosen = 0, names = {} }
    m.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }
    m.tick()
    check(m.last() == "Aiming Fire Bolt", "one target is aimed as before: " .. m.last())
    check(m.combat.action("castNow") and forced == 1 and m.last() == "Fire Bolt takes only one target",
        "Shift+Enter with a one-target action casts nothing and says why: " .. m.last())
    -- A choice from the bar the game has not readied has no count to read: that is said.
    m.armed = nil; tg = nil; m.clock = m.clock + 2; m.tick()
    m.combat.chose("Projectile_MagicMissile", "Magic Missile"); m.tick()
    check(m.combat.action("castNow") and forced == 1 and m.last() == "The game has not readied Magic Missile",
        "Shift+Enter on a choice the game has not readied says so: " .. m.last())
end

-- An item thrown from its own slot is at the cast's second step from the start, but takes a
-- creature as well as a place: it is aimed at creatures like any action, with no prompt for a
-- destination (Caustic Bulb, 2026-12-17).
do
    local tg = { max = 1, chosen = 1, names = { "Caustic Bulb" }, step = 2, throw = true }
    local b = fixture({ targeting = function() return tg end })
    b.tick()
    b.armed = { key = "Caustic Bulb/", name = "Caustic Bulb", spell = "Throw_Throw" }
    b.tick(); b.tick()
    check(b.last() == "Aiming Caustic Bulb", "a thrown item is not asked for a destination: " .. b.last())
    local bird = { id = "bird", entity = "BIRD", name = "Exhausted Bird", kind = "neutrals", position = { 2, 0, 2 } }
    b.preview = { canExecute = true, hit = 65, info = {} }
    b.combat.review(bird); b.tick(); b.tick()
    check(b.aimed[#b.aimed] == "BIRD" and b.last():find("65%% to hit"), "a creature is aimed at with a thrown item readied: " .. b.last())
    check(b.combat.action("interactReview", { item = bird }) and b.used[#b.used] == "BIRD" and b.last() == "Caustic Bulb on Exhausted Bird",
        "and I throws it at the creature: " .. b.last())
    -- At a place the game refuses, Enter says why and throws nothing; at one it takes, it throws.
    local used = #b.used
    b.preview = { canExecute = false, info = { "Too heavy to Throw." } }
    b.combat.action("interactCursor", { cursor = { 9, 0, 9 } })
    check(#b.used == used and b.last() == "Too heavy to Throw.", "a thrown item is not thrown at a place the game refuses: " .. b.last())
    -- A refusal the game's click walks past (too far, out of a fight) is no ground to hold it.
    b.preview = { canExecute = false, info = { "Target is too far!" } }
    b.combat.action("interactCursor", { cursor = { 9, 0, 9 } })
    check(#b.used == used + 1 and b.last() == "Caustic Bulb at the cursor", "one the click walks past is thrown: " .. b.last())
    b.preview = { canExecute = true, info = {} }
    b.combat.action("interactCursor", { cursor = { 3, 0, 3 } })
    check(#b.used == used + 2 and b.last() == "Caustic Bulb at the cursor", "and it is thrown at a place the game takes: " .. b.last())
end

-- Enter on what the cursor stands on is held to what I is (review of #49, 2026-12-16): the
-- target is aimed at first, and the click waits for the game's preview on it.
do
    -- A choice from the bar the game has not readied is not clicked: the click would be the
    -- ordinary interaction (Main Hand Attack opened a chest as "Main Hand Attack on Chest").
    local k = fixture()
    k.tick(1)
    k.combat.chose("Target_MainHandAttack", "Main Hand Attack"); k.tick(0.25)
    local chest = { id = "chest", entity = "CHEST", name = "Chest", kind = "containers", targetable = true, position = { 2, 0, 2 } }
    k.taskMatch = false
    check(k.combat.action("interactCursor", { cursor = { 2, 0, 2 }, under = chest }) and #k.used == 0
        and k.aimed[#k.aimed] == "CHEST", "Enter on an object aims at it first")
    for _ = 1, 6 do k.tick(0.25) end
    check(#k.used == 0 and k.last() == "The game has not readied Main Hand Attack",
        "Enter with a choice the game has not readied clicks nothing: " .. k.last())
    -- The game's refusal is said, and nothing is clicked.
    local e = fixture()
    e.tick()
    e.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; e.tick()
    local barrel = { id = "barrel", entity = "BARREL", name = "Oil Barrel", kind = "items", targetable = true, position = { 4, 0, 4 } }
    e.preview = { canExecute = false, info = { "Target is blocked!" } }
    e.combat.action("interactCursor", { cursor = { 4, 0, 4 }, under = barrel })
    for _ = 1, 3 do e.tick() end
    check(#e.used == 0 and e.last() == "Target is blocked!", "Enter on a target the game refuses says why: " .. e.last())
    -- One the game takes is clicked once its preview has come, and said as used.
    e.preview = { canExecute = true, hit = 90, info = {} }
    local crate = { id = "crate", entity = "CRATE", name = "Crate", kind = "items", targetable = true, position = { 5, 0, 4 } }
    local said = #e.spoken
    e.combat.action("interactCursor", { cursor = { 5, 0, 4 }, under = crate })
    check(#e.used == 0, "the click waits for the game's preview on the target")
    for _ = 1, 3 do e.tick() end
    check(#e.used == 1 and e.used[1] == "CRATE" and e.last() == "Fire Bolt on Crate" and #e.spoken == said + 1,
        "then the action is used on it, said once: " .. e.last())
    -- A second Enter, or an I, before the preview has come uses it once, not again when it comes.
    local vase = { id = "vase", entity = "VASE", name = "Vase", kind = "items", targetable = true, position = { 6, 0, 4 } }
    e.combat.action("interactCursor", { cursor = { 6, 0, 4 }, under = vase })
    e.combat.action("interactCursor", { cursor = { 6, 0, 4 }, under = vase })
    for _ = 1, 4 do e.tick() end
    check(#e.used == 2 and e.used[2] == "VASE", "Enter pressed twice on a target clicks it once: " .. #e.used)
    e.combat.action("interactCursor", { cursor = { 5, 0, 4 }, under = crate })
    e.combat.action("interactReview", { item = crate })
    for _ = 1, 4 do e.tick() end
    check(#e.used == 3 and e.used[3] == "CRATE", "Enter and then I on it clicks it once: " .. #e.used)
    -- A preview that never comes for the target is said, and nothing is clicked.
    e.taskMatch = false
    e.combat.action("interactCursor", { cursor = { 6, 0, 4 }, under = vase })
    for _ = 1, 8 do e.tick() end
    check(#e.used == 3 and e.last() == "No preview for this target", "Enter with no preview for the target clicks nothing: " .. e.last())
end

-- The game's answer can change after it was said (Magic Missile 19.3 m off: "100% to hit", then
-- "Cannot Find Path" once the game had looked for a way into range, 2026-12-15). The new answer
-- is said once it has held; one that flickers is not.
do
    local v = fixture()
    v.tick()
    v.armed = { key = "Projectile_MagicMissile/1", name = "Magic Missile", spell = "Projectile_MagicMissile" }
    v.tick()
    v.preview = { canExecute = true, hit = 100, info = {} }
    local far = { id = "far", entity = "FAR", name = "Haseid", kind = "enemies", position = { 0, 0, 19 } }
    v.combat.review(far); v.tick(); v.tick()
    check(v.last() == "100% to hit", "the first answer: " .. v.last())
    local said = #v.spoken
    v.preview = { canExecute = false, hit = 100, info = { "Cannot Find Path" } }
    v.tick()
    check(#v.spoken == said, "a changed answer waits until it has held")
    for _ = 1, 4 do v.tick() end
    check(v.last() == "Cannot Find Path" and #v.spoken == said + 1, "the game's later refusal is said once: " .. v.last())
    for _ = 1, 8 do v.tick() end
    check(#v.spoken == said + 1, "and not again")
    v.preview = { canExecute = true, hit = 100, info = {} }
    for _ = 1, 5 do v.tick() end
    check(v.last() == "100% to hit" and #v.spoken == said + 2, "an answer turned good again is said too: " .. v.last())
    -- Flickering every poll never holds.
    for i = 1, 12 do
        v.preview = i % 2 == 0 and { canExecute = true, hit = 100, info = {} } or { canExecute = false, hit = 100, info = { "Cannot Find Path" } }
        v.tick()
    end
    v.preview = { canExecute = true, hit = 100, info = {} }
    for _ = 1, 5 do v.tick() end
    check(#v.spoken == said + 2, "a flickering answer is not said")
end

-- The game keeps showing a cancelled action as readied for a moment; it is not said as aimed
-- anew ("Action cancelled", then "Aiming Healing Word" 17 ms later, 2026-12-15).
do
    local held
    local k = fixture({ cancel = function() held = true; return true end })
    k.tick()
    k.armed = { key = "Target_HealingWord/1", name = "Healing Word", spell = "Target_HealingWord" }
    k.tick()
    check(k.last() == "Aiming Healing Word", "readied: " .. k.last())
    check(k.combat.action("menuReview", {}) and held and k.last() == "Action cancelled", "right click cancels targeting: " .. k.last())
    local said = #k.spoken
    k.tick(0.05); k.tick(0.25)
    check(#k.spoken == said, "the slot the game has not dropped yet is not aimed again: " .. k.last())
    k.armed = nil; k.tick()
    k.armed = { key = "Target_HealingWord/1", name = "Healing Word", spell = "Target_HealingWord" }
    k.clock = k.clock + 2; k.tick()
    check(k.last() == "Aiming Healing Word" and #k.spoken == said + 1, "readied again later, it is said: " .. k.last())
end

-- A cast under way has happened, whatever the log shows yet: Magic Missile's line came 2.8 s
-- after its last click, and "Nothing happened" was said in between (2026-12-15).
do
    local traced, spot, casting = {}, { 0, 0, 30 }, true
    local a = fixture({ trace = function(line) traced[#traced + 1] = line end, firingSpot = function() return spot end,
        casting = function() return casting end })
    a.tick(1)
    a.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; a.tick()
    local imp = { id = "imp", entity = "IMP", name = "Imp", kind = "enemies", position = { 0, 0, 38 } }
    a.combat.review(imp); a.tick(0.2); a.tick(0.02)
    a.preview = { canExecute = true, hit = 100, info = {} }
    a.position = { 0, 0, 0 }; a.lines = { "earlier" }
    a.combat.action("interactReview", { item = imp })
    a.tick(1.1)
    check(a.last() == "Fire Bolt on Imp", "a cast under way is not called nothing: " .. a.last())
end
-- A choice from the bar is said before the game shows it readied, so without its count; the
-- count follows once the game's own slot gives it ("Aiming Magic Missile", 2026-12-15).
do
    local tg
    local k = fixture({ targeting = function() return tg end })
    k.tick(1)
    k.combat.chose("Projectile_MagicMissile", "Magic Missile", 1); k.tick(0.25)
    check(k.last() == "Aiming Magic Missile", "the choice is said at once: " .. k.last())
    tg = { max = 3, chosen = 0, names = {} }
    k.armed = { key = "Projectile_MagicMissile/1", name = "Magic Missile", spell = "Projectile_MagicMissile" }
    k.tick(0.25)
    check(k.last() == "Aiming Magic Missile, targets: 3", "the count follows with the game's own slot: " .. k.last())
    local said = #k.spoken
    k.tick(0.25); k.tick(0.25)
    check(#k.spoken == said, "once")
end

-- A spell with a second step (Revivify's scroll, live 2026-12-15): the game's prompts are said
-- once each and kept out of the answers; once the body is taken the action is aimed at the
-- ground, the cursor's rest says the game's answer for the place, and a refused place is not
-- clicked.
do
    local tg
    local r = fixture({ targeting = function() return tg end, aimArea = function() return true end,
        pointPreviewMatches = function() return true end })
    r.tick(1)
    tg = { max = 1, chosen = 0, names = {}, step = 1 }
    r.preview = { canExecute = false, info = { "Invalid Target!", "Choose target to resurrect." } }
    r.armed = { key = "Scroll of Revivify/", name = "Scroll of Revivify", spell = "Teleportation_Revivify_Scroll" }
    r.tick()
    check(r.spoken[#r.spoken - 1] == "Aiming Scroll of Revivify" and r.last() == "Choose target to resurrect.",
        "the game's first prompt follows the aim: " .. r.last())
    local foe = { id = "foe", entity = "FOE", name = "Haseid", kind = "enemies", position = { 1, 0, 1 } }
    r.preview = { canExecute = false, info = { "Target must be Dead.", "Choose target to resurrect." } }
    r.combat.review(foe); r.tick(); r.tick()
    check(r.last() == "Target must be Dead.", "the prompt is left out of an answer: " .. r.last())
    local body = { id = "body", entity = "BODY", name = "Shaladoor", kind = "corpses", position = { 2, 0, 2 } }
    r.preview = { canExecute = true, info = { "Choose target to resurrect." } }
    r.combat.review(body); r.tick(); r.tick()
    check(not r.combat.aimsAtGround(), "the first step takes a creature")
    r.combat.action("interactReview", { item = body })
    check(r.used[#r.used] == "BODY", "I takes the body")
    tg = { max = 1, chosen = 1, names = { "Shaladoor" }, step = 2 }
    r.preview = { canExecute = false, info = { "Target is blocked!", "Choose destination." } }
    r.tick()
    check(r.last() == "Choose destination." and r.combat.aimsAtGround() and r.combat.status().aim == nil,
        "the second step is said with the game's prompt, and aims at the ground: " .. r.last())
    local used = #r.used
    r.combat.restAt({ 2, 0, 2 }); for _ = 1, 5 do r.tick(0.05) end
    check(r.last() == "Target is blocked!", "a place the game refuses says its reason alone: " .. r.last())
    check(r.combat.action("interactCursor", { cursor = { 2, 0, 2 } }) and #r.used == used and r.last() == "Target is blocked!",
        "and Enter there clicks nothing: " .. r.last())
    check(r.combat.action("interactReview", { item = body }) and #r.used == used and r.last() == "Choose destination.",
        "I in the second step says what the game asks for: " .. r.last())
    r.preview = { canExecute = true, info = { "Choose destination." } }
    r.combat.restAt({ 3, 0, 2 }); for _ = 1, 5 do r.tick(0.05) end
    check(r.last() == "can be used here", "a free place: " .. r.last())
    check(r.combat.action("interactCursor", { cursor = { 3, 0, 2 } }) and #r.used == used + 1
        and r.last() == "Scroll of Revivify at the cursor", "Enter uses it there: " .. r.last())
    r.armed = nil; tg = nil; r.clock = r.clock + 2; r.tick()
    check(not r.combat.aimsAtGround(), "the step ends with the action")
end

-- "Movement keys ask for confirmation in battle" (the player's rule, 2026-12-23): every Enter and
-- Delete that does something in a fight says it first and the same press again does it, beside
-- the target as well; another spot, turn, movement or readied action asks afresh.
do
    local function fight(on)
        local j = fixture()
        j.position = { 0, 0, 0 }
        j.combat.asks = function() return on end
        j.tick(1); j.state.inCombat = true; j.state.acting = { "Tav" }; j.state.myTurn = true; j.tick()
        return j
    end
    local goblin = { id = "g", entity = "g", name = "Goblin", kind = "enemies", position = { 1, 0, 0 } }
    local function enter(j) j.combat.action("interactReview", { item = goblin, from = { 0, 0, 0 } }); j.tick(); j.tick() end
    local j = fight(true)
    enter(j)
    check(#j.used == 0 and j.last():find("^Attack on Goblin, 85%% to hit") and j.last():find("press again to confirm$"),
        "an attack beside the target asks first: " .. j.last())
    enter(j)
    check(#j.used == 1 and j.last() == "Attacking Goblin", "the second press attacks: " .. j.last())
    enter(j); check(#j.used == 1, "the next attack asks again")
    j.position = { 2, 0, 0 }; enter(j)
    check(#j.used == 1, "moved since, it asks afresh")
    j.combat.action("move", { item = goblin }); enter(j)
    check(#j.used == 1, "another command between lets the question go")
    j = fight(false)
    enter(j); check(#j.used == 1, "with the setting off one press attacks: " .. j.last())
    j.preview.aoo = true; enter(j)
    check(#j.used == 1 and j.last():find("provokes attacks of opportunity", 1, true), "but the game's warning is said first: " .. j.last())
    enter(j); check(#j.used == 2, "and the second press attacks")
    -- A readied action on its target, and at the cursor.
    j = fight(true)
    j.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; j.tick()
    j.combat.review(goblin); j.tick(); j.tick()
    enter(j)
    check(#j.used == 0 and j.last():find("^Fire Bolt on Goblin, 85%% to hit.*press again to confirm$"), "a readied action asks: " .. j.last())
    enter(j); check(#j.used == 1, "and is used by the second press: " .. j.last())
    j.combat.action("interactCursor", { cursor = { 3, 0, 0 } })
    check(#j.used == 1 and j.last() == "Fire Bolt at the cursor, press again to confirm", "at the cursor too: " .. j.last())
    j.combat.action("interactCursor", { cursor = { 4, 0, 0 } }); check(#j.used == 1, "another spot asks afresh")
    j.combat.action("interactCursor", { cursor = { 4, 0, 0 } }); check(#j.used == 2, "the same spot again uses it")
    -- A point the game refuses says its reason at the first press, with nothing to confirm; one it
    -- allows is asked for once its preview has settled, and the second press uses it.
    do
        local spot = { 0, 0, 0 }
        j = fixture({ groundOnly = function() return true end, aimArea = function() return true end,
            pointPreviewMatches = function(point)
                return math.abs(spot[1] - point[1]) <= 1, "elsewhere", { spot[1], spot[2], spot[3] }
            end })
        j.position = { 0, 0, 0 }; j.combat.asks = function() return true end
        j.tick(1); j.state.inCombat = true; j.state.acting = { "Tav" }; j.state.myTurn = true; j.tick()
        j.armed = { key = "Projectile_Jump/0", name = "Jump", spell = "Projectile_Jump" }; j.tick()
        local function press(x) j.combat.action("interactCursor", { cursor = { x, 0, 0 } }); spot = { x, 0, 0 }; for _ = 1, 4 do j.tick(0.05) end end
        j.preview = { canExecute = false, info = { "Not enough space" } }
        press(4); check(#j.used == 0 and j.last() == "Not enough space", "a refused point says why at once: " .. j.last())
        j.preview = { canExecute = true, info = {} }
        press(8); check(#j.used == 0 and j.last() == "Jump at the cursor, press again to confirm", "an allowed one asks: " .. j.last())
        press(8); check(#j.used == 1, "and the second press jumps: " .. j.last())
    end
    -- Delete's plan is for where the character stood (review of #17, 2026-12-22).
    j = fight(true)
    local ctx = { cursor = { 5, 0, 0 }, from = { 0, 0, 0 }, route = function() return { reached = true, cost = 5 } end }
    check(j.combat.action("move", ctx) == true, "the first Delete plans")
    j.position = { 3, 0, 0 }
    check(j.combat.action("move", ctx) == true and j.last():find("^Reachable, costs"), "after a move it says the cost again")
    check(j.combat.action("move", ctx) == false, "and then walks")
end
-- Too far for this turn: the game's warning for this turn's part of the way is said as well
-- (2026-12-23), and the preview is let go once it has answered.
do
    local j = fixture()
    j.position = { 0, 0, 0 }
    j.tick(1); j.state.inCombat = true; j.state.acting = { "Tav" }; j.state.myTurn = true; j.tick()
    j.preview = { task = true, aoo = true, info = {} }
    j.combat.action("move", { cursor = { 20, 0, 0 }, from = { 0, 0, 0 },
        route = function() return { reached = true, cost = 20, nodes = { { 20, 0, 0 } } } end,
        ground = function(p) return p, p[1] end })
    check(j.last():find("^Too far"), "the plan first: " .. j.last())
    for _ = 1, 4 do j.tick() end
    check(j.last() == "provokes attacks of opportunity", "then the game's warning: " .. j.last())
    check(j.walks[#j.walks] == false, "and the preview is let go")
end
-- The world and the fight's layer together: in a fight Enter on a way out asks first; a spell used
-- on the way to a chest lets the chest go (review of #17, 2026-12-22); with the confirmation off
-- one Delete walks only while what was said still holds.
do
    local function both(config, items)
        local j = fixture({ groundOnly = function() return false end })
        local w = { acted = {}, said = j.spoken, queue = {} }
        w.actor = { id = "me", context = "A/p", position = { 0, 0, 0 }, entity = "p", name = "P", combat = false, movement = 9 }
        local now = 0
        local context
        local host = { time = function() return now end, context = function() return w.actor end,
            translate = function(_, fb) return fb end, format = function(_, fb, ...) return string.format(fb, ...) end,
            speak = function(s) j.spoken[#j.spoken + 1] = s end, loadConfig = function() return config end, saveConfig = function() end,
            publish = function(c) context = c end, release = function() w.queue = {} end,
            poll = function() local e = table.remove(w.queue, 1); if e then return table.unpack(e) end end,
            held = function() return {} end, scan = function() return items end, surface = function(p) return p end,
            heights = function() return {} end, trace = function(_, b) return b end,
            path = function(_, to) local d = math.sqrt((to[1] - w.actor.position[1]) ^ 2 + (to[3] - w.actor.position[3]) ^ 2); return { reached = true, cost = d, nodes = { to }, destination = to } end,
            resolve = function(id) for _, i in ipairs(items) do if i.id == id then return { id = id, name = i.name, position = i.position, entity = i.entity, marker = i.marker, visible = not i.remembered } end end end,
            act = function(_, p, target, move) w.acted[#w.acted + 1] = { position = p, target = target, move = move }; return true end,
            inspect = function() return true end, place = function() return "Place" end, description = function() return "" end,
            cue = function() return true end, loop = function() return true end, audioActive = function() end,
            stopAudio = function() end, tone = function() end }
        w.nav = Core.new(host, Keys, Audio, j.combat); w.j = j
        function w.tick(dt) now = now + (dt or 0.1); j.position = w.actor.position; j.clock = now; j.combat.tick(); w.nav.tick() end
        function w.key(key, mods) w.tick(0.01); w.queue[#w.queue + 1] = { context, Keys.chord(key, mods), false }; w.tick() end
        function w.fight(on)
            w.actor.combat = on; j.state.inCombat = on; j.state.acting = on and { "Tav" } or {}; j.state.myTurn = on; w.tick(1); w.tick(1)
        end
        w.tick(); w.tick()
        return w
    end
    local exit = { id = "exit", name = "Cave exit", kind = "exits", marker = true, position = { 5, 0, 0 }, visible = true }
    local w = both({}, { exit })
    w.fight(true); w.nav.selected = "exit"; w.nav.touched = "scanner"
    w.j.preview = { task = true, aoo = true, info = {} }
    w.key("RETURN")
    check(#w.acted == 0 and w.j.last():find("^Cave exit, Path length, 5.0") and not w.j.last():find("press again", 1, true),
        "Enter on a way out asks in a fight: " .. w.j.last())
    for _ = 1, 4 do w.tick() end
    check(w.j.last() == "provokes attacks of opportunity, press again to confirm", "the warning, then what to press: " .. w.j.last())
    w.key("RETURN"); check(#w.acted == 1, "the second press goes: " .. w.j.last())
    w = both({ confirmBattle = false }, { exit })
    w.fight(true); w.nav.selected = "exit"; w.nav.touched = "scanner"
    w.key("RETURN"); check(#w.acted == 1, "off, the first press goes")
    -- Off, Delete on a spot said before the character moved says the new cost first.
    w = both({ confirmBattle = false }, {})
    w.fight(true)
    local function rest() w.nav.cursor = { 0, 0, 4 }; w.nav.touched = "spot"
        w.nav.previewedAt = { point = { 0, 0, 4 }, from = { 0, 0, 0 }, actor = "me", movement = 9, turn = w.j.combat.turnKey } end
    w.tick(0.01); rest(); w.key("DELETE"); check(#w.acted == 1, "what was said still holds: one press walks: " .. w.j.last())
    w.actor.position = { 3, 0, 0 }; w.tick(0.01); rest(); w.key("DELETE")
    check(#w.acted == 1 and w.j.last():find("^Reachable, costs"), "moved since, the cost is said first: " .. w.j.last())
    -- The cursor resting on a spot too far for this turn: the cost, then the game's warning for
    -- the part of the way this turn covers.
    w = both({ step = 5 }, {})
    w.fight(true); w.j.preview = { task = true, aoo = true, info = {} }
    for _ = 1, 3 do w.key("D", 1) end
    for _ = 1, 12 do w.tick(0.2) end
    local cost, warned
    for i, s in ipairs(w.j.spoken) do
        if s:find("Path length, 15.0", 1, true) then cost = i elseif s == "provokes attacks of opportunity" then warned = i end
    end
    check(cost and warned and warned > cost, "too far, the resting cursor warns too: " .. table.concat(w.j.spoken, " / "))
    -- A surface (a web) under the cursor is the ground it lies on: asked with its cost, then the
    -- game's click there; picked in the scanner it is gone to (heard 2026-12-23: the second press
    -- said "Target no longer available").
    local web = { id = "surface/Web", name = "Web", kind = "hazards", surfaceType = "Web", position = { 0, 0, 3 }, visible = true, radius = 2 }
    for _, fight in ipairs({ true, false }) do
        w = both({}, { web }); w.fight(fight)
        w.nav.cursor = { 0, 0, 3 }; w.nav.touched = "spot"; w.key("RETURN")
        if fight then
            check(#w.acted == 0 and w.j.last():find("Cursor, Path length, 3.0", 1, true), "Enter on a web asks as for the ground: " .. w.j.last())
            w.tick(); w.nav.touched = "spot"; w.key("RETURN")
        end
        check(#w.acted == 1 and w.acted[1].target == nil and w.acted[1].position[3] == 3, "and goes there: " .. w.j.last())
        w = both({}, { web }); w.fight(fight)
        w.nav.selected = "surface/Web"; w.nav.touched = "scanner"; w.key("RETURN")
        if fight then w.tick(); w.key("RETURN") end
        check(#w.acted == 1 and w.acted[1].position[3] == 3, "a web picked in the scanner is gone to: " .. w.j.last())
    end
    -- A chest standing in the web is the chest, though the web's spot is nearer.
    local boxed = { id = "boxed", entity = "boxed", name = "Chest", kind = "containers", position = { 0, 0, 3.6 }, visible = true }
    for _, list in ipairs({ { web, boxed }, { boxed, web } }) do
        w = both({}, list); w.fight(true)
        w.nav.cursor = { 0, 0, 3 }; w.nav.touched = "spot"; w.key("RETURN")
        check(w.j.last():find("^Chest, Path length"), "Enter in a web means the chest standing in it: " .. w.j.last())
        w.tick(); w.nav.touched = "spot"; w.key("RETURN")
        check(#w.acted == 1 and w.acted[1].target == "boxed", "and uses it: " .. w.j.last())
    end
    -- The chest on arrival, and a spell on the way.
    for _, cast in ipairs({ true, false }) do
        local chest = { id = "chest", entity = "chest", name = "Chest", kind = "containers", position = { 0, 0, 30 }, visible = true, remembered = true }
        w = both({}, { chest })
        w.nav.selected = "chest"; w.nav.touched = "scanner"; w.key("RETURN")
        check(w.nav.useOnArrival ~= nil and w.nav.walkWatch ~= nil, "the walk to the chest keeps its use")
        w.j.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; w.tick(1)
        check(w.nav.useOnArrival ~= nil, "readying a spell keeps the walk")
        if cast then w.nav.touched = "spot"; w.key("RETURN"); check(#w.j.used == 1, "the spell is used: " .. w.j.last()) end
        check((w.nav.useOnArrival == nil) == cast and (w.nav.walkWatch == nil) == cast, "only a spell used lets the chest go")
    end
end
-- A shared turn as the portraits show it (2026-12-18): the selected one, who acts now, and the
-- hourglass on one that has ended while its ending can still be taken back. R names the others
-- who can act with what each has left, after the selected character.
do
    local function vm(props) return { GetProperty = function(_, key) return props[key] end } end
    local function widget(name, context, data)
        return { Type = "ls::UIWidget", GetProperty = function(_, key)
            return ({ Name = name, ContextName = context, DataContext = data })[key] end }
    end
    local fight = { CombatState = { Participants = {} } }
    local entities = {}
    local function fighter(id)
        local e = { Uuid = { EntityUuid = id }, TurnBased = { CombatTeam = "1", IsActiveCombatTurn = id ~= "imp" }, PartyMember = id ~= "imp" and {} or nil,
            Health = { Hp = 10, MaxHp = 10 }, CombatParticipant = { CombatHandle = fight, Flags = "CanFight", InitiativeRoll = 10 } }
        entities[id] = e; fight.CombatState.Participants[#fight.CombatState.Participants + 1] = e
        return e
    end
    fighter("tav"); fighter("gale"); fighter("wyll"); fighter("karlach"); fighter("imp")
    local function inTurn(id, current, ended, canAct)
        return vm({ EntityUUID = id, Name = id, IsCurrentTurn = current, CanAct = canAct, PlayerCharacterProperties = vm({ EndTurnRequested = ended }) })
    end
    local uiData = { CurrentPartyCharactersInTurn = { inTurn("tav", true, false, true), inTurn("gale", false, true, true), inTurn("wyll", false, true, false),
        inTurn("karlach", false, true, nil) } }
    local function pick(id, current, ended)
        return vm({ EntityUUID = id, Name = id, IsCurrentTurn = current, StatusEffects = {},
            PlayerCharacterProperties = vm({ EndTurnRequested = ended }) })
    end
    local playerProps = { SelectedCharacter = pick("tav", true, false), UIData = vm(uiData) }
    local player = vm(playerProps)
    local children = { widget("HotBar", "HotBar", vm({ CurrentPlayer = player })) }
    local root = { Type = "Canvas", VisualChildrenCount = #children, VisualChild = function(_, i) return children[i] end }
    local saved = { Ext = _G.Ext, Nav = _G.Nav }
    _G.Ext = { UI = { GetRoot = function() return root end }, Entity = { Get = function(uuid) return entities[uuid] end },
        StaticData = { GetAll = function() return {} end } }
    _G.Nav = { nameOf = function(e) return e.Uuid.EntityUuid end }
    local h = module("a11y-combat-host").new()
    local state, order, shared = h.state(), h.order(), h.turnShared()
    -- The selected one under its hourglass: the state says so.
    playerProps.SelectedCharacter = pick("gale", false, true)
    local galeState = h.state()
    playerProps.SelectedCharacter = pick("tav", true, false)
    -- Multiplayer: Gale is another player's (OwnerUserID against CurrentPlayer.UserId); this
    -- player cannot take back the ending of her turn (review of the multiplayer branch, 2026-12-20).
    local galeOwned = vm({ EntityUUID = "gale", Name = "gale", IsCurrentTurn = false, CanAct = true,
        PlayerCharacterProperties = vm({ EndTurnRequested = true, OwnerUserID = 131072 }) })
    local tavOwned = vm({ EntityUUID = "tav", Name = "tav", IsCurrentTurn = true, CanAct = true,
        PlayerCharacterProperties = vm({ EndTurnRequested = false, OwnerUserID = 65536 }) })
    local soloTurn = uiData.CurrentPartyCharactersInTurn
    uiData.CurrentPartyCharactersInTurn = { tavOwned, galeOwned }
    playerProps.UserId = 65536
    local coopOrder, coopShared = {}, h.turnShared()
    for _, who in ipairs(h.order()) do coopOrder[who.name] = who end
    playerProps.SelectedCharacter = pick("gale", false, true)
    local coopGale = h.state()
    playerProps.SelectedCharacter = pick("tav", true, false)
    local coopState = h.state()
    uiData.CurrentPartyCharactersInTurn = soloTurn; playerProps.UserId = nil
    _G.Ext, _G.Nav = saved.Ext, saved.Nav
    check(coopOrder.gale.ended and not coopOrder.gale.undo and not coopShared[2].undo and coopGale.actor.ended and not coopGale.actor.undo,
        "another player's character's ended turn is not one this player can take back")
    check(coopState.myTurn and not coopState.othersTurn, "a turn with one of this player's characters is still this player's")
    check(#shared == 4 and shared[2].resources and table.concat(state.acting, ",") == "tav" and not state.actor.ended,
        "the turn's party list is kept whole with what each has left for R, and only those still acting are named in the turn")
    check(galeState.actor.ended and galeState.actor.undo, "a selected one that has ended carries the hourglass and its take-back")
    local by = {}
    for _, who in ipairs(order) do by[who.name] = who end
    check(by.tav.selected and by.tav.current and not by.tav.ended, "the selected one is marked, and acts now")
    check(not by.gale.selected and not by.gale.current and by.gale.ended and by.gale.undo,
        "one that has ended is not acting now, though its turn flag stays set, and its ending can be taken back")
    check(by.wyll.ended and not by.wyll.undo, "one that cannot act has no ending to take back")
    check(by.karlach.ended and not by.karlach.undo, "an unread CanAct offers nothing to take back")
    check(not by.imp.current and not by.imp.ended and not by.imp.selected, "an enemy carries none of it")

    local g, shared
    g = fixture({ turnShared = function() return shared end })
    g.state.inCombat = true; g.state.acting = { "Tav", "Lae'zel" }; g.state.myTurn = true
    g.state.actor = { id = "tav", name = "Tav", health = { hp = 20, max = 30 } }
    shared = {
        { id = "tav", name = "Tav", current = true, resources = g.state.resources },
        { id = "lz", name = "Lae'zel", current = true, resources = { bonus = 1, movement = 4 } },
        { id = "gale", name = "Gale", ended = true, undo = true, resources = {} } }
    g.order = { { name = "Tav", selected = true, current = true }, { name = "Gale", ended = true, undo = true }, { name = "Imp", enemy = true } }
    g.tick(); g.tick()
    g.combat.action("combatStatus")
    check(g.last() == "Tav, 20 of 30 health, action, bonus action, reaction, 9 m movement. Lae'zel: bonus action, 4 m movement. Gale: turn ended, can be taken back",
        "R says the selected character first, then the others in the turn: " .. g.last())
    -- One down in the turn only rolls its death saves.
    shared[2].health = { hp = 0, max = 20 }
    g.combat.action("combatStatus")
    check(g.last():find("Lae'zel: down", 1, true) and not g.last():find("Lae'zel: bonus", 1, true),
        "R says a downed member as down, not with its resources: " .. g.last())
    shared[2].health = nil
    g.combat.action("combatOrder")
    check(g.last() == "Tav, selected, acting now; Gale turn ended, can be taken back; Imp enemy", "the order names the marks: " .. g.last())
    g.state.actor = { id = "gale", name = "Gale", ended = true, undo = true }; g.tick(1); g.tick(1)
    check(g.last() == "Gale, turn ended, can be taken back", "one picked under its hourglass is said so: " .. g.last())
end

-- What the review of 2026-12-28 found.
do
    local goblin = { id = "gob", entity = "GOB", name = "Goblin", kind = "enemies", position = { 1, 0, 1 } }
    local function fight(extra)
        local b = fixture(extra); b.combat.asks = function() return b.asks ~= false end
        b.position = { 0, 0, 0 }; b.state.actor.id = "tav"
        b.state.inCombat, b.state.acting, b.state.myTurn = true, { "Tav" }, true; b.tick(); b.tick()
        return b
    end
    -- Cleave rolls an attack as Ice Knife does (Zone_Cleave, SpellRoll "Attack(...)"), but is a zone:
    -- with the cursor on a creature it is used at the place, not reviewed again at every Enter.
    local b = fight({ areaKind = function() return "zone" end, strikesTarget = function() return true end,
        caught = function() return { { name = "Goblin", side = "enemies" } } end,
        pointPreviewMatches = function(p) return true, nil, p end })
    b.preview = { canExecute = true, info = {} }
    b.armed = { key = "Zone_Cleave/0", name = "Cleave", spell = "Zone_Cleave" }; b.tick()
    for _ = 1, 2 do b.combat.action("interactCursor", { cursor = { 1, 0, 1 }, under = goblin }); for _ = 1, 9 do b.tick(0.1) end end
    check(#b.used == 1 and b.used[1][1] == 1, "Cleave is used at the cursor, on a creature too: " .. b.last())
    -- A click the game did not take leaves the choice from the bar, which the game still holds.
    b = fight({ holds = function() return true end }); b.clicks = {}
    b.combat.chose("Projectile_MainHandAttack", "Ranged Attack"); b.tick(); b.tick()
    b.combat.review(goblin); for _ = 1, 4 do b.tick(0.1) end
    b.combat.action("interactReview", { item = goblin }); b.combat.action("interactReview", { item = goblin })
    b.clicks[1](false, nil, true); b.tick(); b.tick()
    check(b.combat.status().armed == "Ranged Attack", "a refused click keeps the bow: " .. tostring(b.combat.status().armed))
    b.combat.action("interactReview", { item = goblin }); b.combat.action("interactReview", { item = goblin })
    b.clicks[2](true, nil, true)
    check(b.combat.status().chosen == nil, "a taken one ends the choice")
    -- A shared turn: another's end of turn changes who acts, not whose turn it is; the enemies' turn does.
    b = fight({ holds = function() return true end })
    b.state.acting = { "Tav", "Karlach" }; b.tick(); b.tick()
    b.combat.chose("Projectile_MainHandAttack", "Ranged Attack"); b.tick(); b.tick()
    b.state.acting = { "Tav" }; b.tick(); b.tick()
    check(b.combat.status().armed == "Ranged Attack", "Karlach's end of turn leaves Tav's choice")
    b.state.acting, b.state.myTurn = { "Goblin" }, false; b.tick(); b.tick()
    check(b.combat.status().armed == nil, "the turn's end lets it go")
    -- "From there" was heard for a spot since reached: with the setting off, one press uses it.
    b = fight(); b.asks = false
    b.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; b.tick()
    b.fromThere = { canExecute = true, info = {}, hit = 70 }
    b.combat.planSpot({ 5, 0, 5 }); b.combat.review(goblin); b.tick(0.1); b.tick(0.1)
    b.position = { 5, 0, 5 }; for _ = 1, 5 do b.tick() end
    b.combat.action("interactReview", { item = goblin })
    check(#b.used == 1, "no question for a spot that is no plan any more: " .. b.last())
    -- Enter while the game still works out the aimed one's preview waits for it: a refusal shown
    -- until then is the last target's, or a way round not searched yet (Magic Missile).
    b = fight()
    b.armed = { key = "Projectile_MagicMissile/1", name = "Magic Missile", spell = "Projectile_MagicMissile" }; b.tick()
    b.taskMatch, b.preview = false, { canExecute = false, info = { "Path is interrupted!" } }
    b.combat.review(goblin); b.tick(0.05); local said = #b.spoken
    b.combat.action("interactReview", { item = goblin }); b.tick(0.05)
    check(#b.spoken == said, "no answer before the game's: " .. b.last())
    b.taskMatch, b.preview = nil, { canExecute = true, hit = 100, info = {} }; b.tick(0.1); b.tick(0.1)
    check(b.last():find("^Magic Missile on Goblin") and b.last():find("press again", 1, true) and #b.used == 0, "then the question: " .. b.last())
    b.combat.action("interactReview", { item = goblin }); check(#b.used == 1, "and the next press uses it")
    -- With the setting off, a press before the opportunity attack warning asks with it; after it, not.
    for _, late in ipairs({ false, true }) do
        b = fight(); b.asks = false
        b.armed = { key = "Projectile_FireBolt/0", name = "Fire Bolt", spell = "Projectile_FireBolt" }; b.tick()
        b.preview = { canExecute = true, hit = 70, info = {}, aoo = true }
        b.firing = { point = { 5, 0, 0 }, walk = 5, distance = 5, rise = 0 }
        b.combat.review(goblin); b.tick(0.05); b.tick(0.05)
        if late then for _ = 1, 20 do b.tick(0.1) end end
        b.combat.action("interactReview", { item = goblin })
        if late then check(#b.used == 1, "warned of, one press: " .. b.last())
        else
            check(#b.used == 0 and b.last():find("provokes", 1, true), "a walk that provokes is not begun unwarned: " .. b.last())
            b.combat.action("interactReview", { item = goblin }); check(#b.used == 1, "the second press begins it")
        end
    end
    -- A cone at the cursor is asked about once the character has turned: until then the game shows
    -- the last direction's outline, with Gale in it.
    do
        local caught, answer = { { name = "Gale", side = "allies" } }, nil
        b = fight({ areaKind = function() return "zone" end, caught = function() return caught end, aimArea = function() return true end,
            pointPreviewMatches = function(p) return true, nil, p end,
            watchArea = function(want, done) if want then answer = done end; return true end })
        b.preview = { canExecute = true, info = {} }
        b.armed = { key = "Zone_BurningHands/1", name = "Burning Hands", spell = "Zone_BurningHands" }; b.tick()
        b.combat.restAt({ 0, 0, 4 }); said = #b.spoken
        b.combat.action("interactCursor", { cursor = { 0, 0, 4 } }); for _ = 1, 3 do b.tick(0.1) end
        check(#b.spoken == said, "nothing asked while it turns: " .. b.last())
        caught = {}; answer(caught, 0, {}); b.tick(0.1)
        check(b.last():find("press again", 1, true) and not b.last():find("Gale", 1, true) and #b.used == 0, "asked for the new direction: " .. b.last())
        b.combat.action("interactCursor", { cursor = { 0, 0, 4 } }); for _ = 1, 9 do b.tick(0.1) end
        check(#b.used == 1, "the second press casts, with no wait: " .. b.last())
    end
    -- The harm of the blow that ends the fight is the log's, once; harm a while later is said as ever.
    b = fight(); b.lines[1], b.kinds[1] = "Tav takes 8 damage", ""
    b.party = { { id = "tav", name = "Tav", health = { hp = 20, max = 30 } } }; b.tick(); b.tick()
    b.state.inCombat = false; b.party[1].health.hp = 12; for _ = 1, 8 do b.tick() end
    for _, line in ipairs(b.spoken) do check(not line:find("minus 8", 1, true), "not said again after the fight: " .. line) end
    b.party[1].health.hp = 9; for _ = 1, 4 do b.tick() end
    check(b.last():find("minus 3", 1, true), "harm out of a fight still is: " .. b.last())
    -- A far spot asked about is no goal; one walked toward is.
    for _, walks in ipairs({ false, true }) do
        b = fight()
        local ctx = { cursor = { 40, 0, 0 }, name = "Harpy", walkTo = function(_, done) done(true); return true end }
        ctx.route = function() return { reached = true, cost = 40, nodes = { { 40, 0, 0 } }, destination = { 40, 0, 0 } } end; ctx.routeTo = ctx.route
        b.combat.action("move", ctx); if walks then b.combat.action("move", ctx) end
        b.state.acting, b.state.myTurn = { "Goblin" }, false; b.tick(); b.state.acting, b.state.myTurn = { "Tav" }, true; b.tick()
        check((b.last():find("to Harpy", 1, true) ~= nil) == walks, (walks and "walked toward, kept: " or "only asked, not kept: ") .. b.last())
    end
end

print("Combat: " .. checks .. " announcement, aiming, movement, answer and binding checks passed")
