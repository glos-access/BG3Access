-- Why the game will not do something (a11y-reasons): what an action costs against what is left.
local root = arg[1]
local function check(ok, text) if not ok then error(text, 2) end count = (count or 0) + 1 end
local Reasons = assert(loadfile(root .. "/lua/a11y-reasons.lua"))()
local function format(_, english, ...) local v = { ... }; return (english:gsub("%%s", function() return table.remove(v, 1) end)) end
local names = { a = { "ActionPoint", "Aktion" }, b = { "BonusActionPoint", "Bonusaktion" }, m = { "Movement", "Bewegungsrate" }, s = { "SpellSlot", "Zauberplatz" } }
local costs = { Target_MainHandAttack = "ActionPoint:1", Projectile_Jump = "BonusActionPoint:1;Movement:3",
    Shout_ArmsOfHadar_2 = "ActionPoint:1;SpellSlotsGroup:1:1:2", Charge = "ActionPoint:1;Movement:Distance*0.5", Free = "" }
local loaded = false
Ext = { StaticData = { GetAll = function() return loaded and { "a", "b", "m", "s" } or {} end,
        Get = function(id) return { Name = names[id][1], DisplayName = { Handle = { Handle = id } } } end },
    Loca = { GetTranslatedString = function(id) return names[id][2] end },
    Stats = { Get = function(id) return costs[id] and { UseCosts = costs[id] } or nil end } }
local function who(action, bonus, movement)
    return { ActionResources = { Resources = { a = { { Amount = action } }, b = { { Amount = bonus } }, m = { { Amount = movement } } } } }
end
check(Reasons.needs(who(0, 0, 4.3), Reasons.ATTACK, format) == nil, "nothing is said before the game's resources are loaded")
loaded = true
-- lenar on the ledge (live 2026-12-23): the spider in reach, the action used up.
check(Reasons.needs(who(0, 0, 4.3), Reasons.ATTACK, format) == "needs Aktion", "an attack without an action left names the action")
check(Reasons.needs(who(1, 1, 2.39), "Projectile_Jump", format) == "needs Bewegungsrate", "a jump lacking only movement says so")
check(Reasons.needs(who(1, 0, 2.39), "Projectile_Jump", format) == "needs Bonusaktion, Bewegungsrate", "everything that lacks is named, in the order of the costs")
check(Reasons.needs(who(1, 1, 3), "Projectile_Jump", format) == nil, "just enough is enough")
check(Reasons.needs(who(1, 1, 0), "Shout_ArmsOfHadar_2", format) == nil, "a cost by level is no plain amount and is left out")
check(Reasons.needs(who(1, 1, 0), "Charge", format) == nil, "nor is one by a formula")
check(Reasons.needs(who(1, 1, 0), "Unknown", format) == nil and Reasons.needs(nil, "Projectile_Jump", format) == nil
    and Reasons.needs({}, "Projectile_Jump", format) == nil, "an unknown action or a character without resources says nothing")
check(Reasons.walk(0, format) == "needs Bewegungsrate" and Reasons.walk(4, format) == nil and Reasons.walk(nil, format) == nil,
    "a refused walk names the movement only when none is left")
-- What speaks against a way, for the world and the fight: where it begins, then the end before the crossing.
local function metres(v) return v .. " m" end
local function way(hazard, attacks) return Reasons.way(hazard, attacks, format, metres) end
check(way(nil) == nil and way({}) == nil, "a clean way has nothing")
check(way({ begins = "Fire" }) == "begins in Fire", "the one it begins in alone")
check(way({ begins = "Fire", name = "Grease", at = 3 }) == "begins in Fire, on the way: Grease, in 3 m", "and the one it crosses")
check(way({ name = "Acid", at = 9, ends = true }) == "ends in Acid", "the one it ends in")
check(way(nil, {}) == nil and way(nil, { { name = "Imp" }, {}, { name = "Goblin" } }) == "provokes attacks of opportunity from Imp, Goblin", "and who attacks on it")
check(way({ name = "Acid", at = 9, ends = true }, { {} }) == "ends in Acid, provokes attacks of opportunity", "after the hazard, one the game hides without a name")
print(string.format("Reasons: %d checks passed", count))
