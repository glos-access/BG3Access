-- Why the game will not do something: the one place, for the fight, the action bar and walking.
--
-- The game's own words come first and stay with whoever read them (the preview's Info lines). Often
-- it has none: a sighted player sees the used-up action on the bar. Then what the action costs, from
-- the game's stats (UseCosts), is held against what the character has (ActionResources), and what
-- lacks is named as the game names it. Asked only once the game has said no, so it explains a
-- refusal and never makes one. What speaks against a way is worded here too.
--
-- The hotbar's own cost list is not enough: for a jump of 3 m with 2.4 m left it read 9 of 3
-- (CostSummary, 2026-12-23), and the jump was "unavailable" with no reason.
local M={}
local function soft(fn) local ok,value=pcall(fn); if ok then return value end end
-- What the game's default attack is, for a refusal on an enemy with nothing readied.
M.ATTACK="Target_MainHandAttack"
local defs
local function definitions()
    if defs then return defs end
    local found={}
    for _,id in ipairs(soft(function() return Ext.StaticData.GetAll("ActionResource") end) or {}) do
        local def=soft(function() return Ext.StaticData.Get(id,"ActionResource") end)
        if def then found[tostring(id)]=def.Name; found[def.Name]=soft(function() return Ext.Loca.GetTranslatedString(def.DisplayName.Handle.Handle) end) end
    end
    if next(found) then defs=found end
    return found
end
-- The names of what the character lacks for this action, in the order of its costs. A cost by level
-- or by a formula (SpellSlotsGroup:1:1:2, Movement:Distance*0.5) is left out: it is no plain amount.
function M.lacks(entity,action)
    local costs=soft(function() return Ext.Stats.Get(action).UseCosts end)
    if type(costs)~="string" or not entity then return {} end
    local names,have,out=definitions(),{},{}
    if not soft(function()
        for id,entries in pairs(entity.ActionResources.Resources) do
            local name=names[tostring(id)]
            if name and entries[1] then have[name]=entries[1].Amount end
        end
        return true
    end) then return {} end
    for cost in costs:gmatch("[^;]+") do
        local name,amount=cost:match("^%s*([%w_]+):([%d%.]+)%s*$")
        if name and have[name] and have[name]<tonumber(amount)-0.001 then out[#out+1]=names[name] or name end
    end
    return out
end
-- "needs action, movement", or nil when nothing lacks.
function M.needs(entity,action,format)
    local lacks=M.lacks(entity,action)
    return #lacks>0 and format("CombatNeeds","needs %s",table.concat(lacks,", ")) or nil
end
-- A walk the game did not take in a fight with no movement left; nil when that is not why.
function M.walk(left,format)
    if type(left)~="number" or left>=0.1 then return nil end
    return format("CombatNeeds","needs %s",definitions().Movement or "movement")
end
-- What speaks against a way: the hazard it begins in and the one it ends in or crosses (the world's
-- hazardOnRoute), and who attacks the walker as it leaves (opportunityAttacks), for the world's
-- routes and the fight's plans alike. Nil for a clean way. An attacker without a name here is one the
-- game does not show; the attack is said all the same, as its own warning is.
function M.way(hazard,attacks,format,measure)
    local provokes
    if attacks and #attacks>0 then
        local names={}; for _,who in ipairs(attacks) do if who.name then names[#names+1]=who.name end end
        provokes=names[1] and format("CombatProvokesFrom","provokes attacks of opportunity from %s",table.concat(names,", "))
            or format("CombatProvokes","provokes attacks of opportunity")
    end
    if not hazard then return provokes end
    local begins=hazard.begins and format("HazardAtRouteStart","begins in %s",hazard.begins)
    local met=hazard.ends and format("HazardAtRouteEnd","ends in %s",hazard.name)
        or hazard.name and format("HazardOnRoute","on the way: %s, in %s",hazard.name,measure(hazard.at))
    local words={}
    for _,part in ipairs({begins or false,met or false,provokes or false}) do if part then words[#words+1]=part end end
    return words[1] and table.concat(words,", ") or nil
end
-- Why the party cannot travel now, in the game's sentence, from CurrentPlayer.TravelError: the
-- texts the map page itself has for it (JournalTemplates.xaml, WaypointErrorMessage). Nil for a
-- value the page has none for, which is logged. Until 2026-12-28 the value was read out: "Combat".
local TRAVEL={Combat="h5c1ae8e5g296cg4507g88ebg820ccb9b0192",Location="h022192abg6d4cg4233g9f2bg69b1b573de56",
    Condition="h30a401abg4918g4287g9ac1gece42bb26e80",Unavailable="h87399802g7181g4c5eg950ag564f7fa59919",
    FTB="ha227a142g2946g47f2g9b98g3903acaafcb2",Summon="h4997abfegeda7g4991gbbe3g54e385aa2606",
    MovingPlatform="heabb4ddeg949eg4493ga972g17d1523935d5"}
local unknown={}
function M.travel(value)
    value=tostring(value)
    local handle=TRAVEL[value]
    local text=handle and soft(function() return Ext.Loca.GetTranslatedString(handle) end)
    if type(text)=="string" and text~="" and text~=handle then return (text:gsub("%s+$","")) end
    if not unknown[value] then unknown[value]=true; _P("[reasons] no sentence for the travel error "..value) end
end
return M
