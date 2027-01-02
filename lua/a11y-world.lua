-- Altered Lua port of Wrath Access's exploration cursor, scanner and overlays.
-- Original design/code: Bradley Renshaw (2026), zlib; license in assets/world-navigation/.
-- Game queries/actions are injected: this module owns no engine pointers.
local M={}
local defaults={speed=4.572,step=1.524,range=40,sonarRange=12,wallRange=4.572,
    volume=0.6,walls="continuous",sonar="continuous",slope=true,wallSlide=false,
    primary="continuous",units="metres",padChords=true,padLayout="dpad",hideLooted=true,hideFurnishings=true,hideTargetless=false,questHelp="hints",placeNames=false,
    rememberSeen=true,marks=true,usePassages=true,autoJump=true,confirmBattle=true,bindings={},radarSounds={},northUp=true,cameraFollows=true,sayLit=false,sayCreatureRace=false,hazardCues=true,footsteps=false,footstepVolume="medium",keyboardLayout="layoutAuto"}
-- The quest helper, from what a sighted player sees to being led: see h.questHelp in
-- a11y-world-host. "hints" is where the old "Story item hints" (on) stood. The ids are kept
-- for saved configs; the player hears "guide" as "help" and "lead" as "guide" (Russian
-- "помощь" and "проводник", the player's name for it, 2026-11-28).
local QUEST_HELP={"off","hints","guide","lead"}
-- The audio glossary (mod settings): how long after Enter its sound starts, and how long the
-- sound player is kept on for it (the longest clip, a wall tone, is 3 s).
local SAMPLE_WAIT,SAMPLE_HOLD=0.5,3.5
-- How long the pad's cursor must stand still to count as settled (its readings are 0.2 s apart).
local PAD_SETTLE=0.45
-- The HUD away for longer than this many seconds is no save of the game's alone (tickBody).
local SAVE_GAP=5
-- A step of more than this many metres between two ticks is no walk (a11y-world-host, h.noteJump).
local CARRIED=15
-- How far short of a scanner item the pad's cursor stands in a fight (B + L3), so the game's A
-- walks there instead of acting on the item.
local PAD_SHORT=1
local categories={
    {id="all",label="Everything",subs={"all"}},
    -- The game's own quest markers (what its map draws), at any distance.
    {id="quests",label="Quest targets",subs={"all"}},
    -- The player's own marks (Ctrl+Shift+B), kept per level.
    {id="marks",label="Marks",subs={"all"}},
    {id="characters",label="Characters",subs={"all","enemies","allies","neutrals"}},
    -- Bodies are searched as containers are, so they are listed with them, not with the living
    -- (the player's choice, 2026-12-07).
    {id="objects",label="Interactables",subs={"all","containers","corpses","objects","furniture","searched"}},
    -- Doors and ways out live only here and on V: the exits of the cursor's room.
    {id="exits",label="Exits",subs={"all"}},
    {id="items",label="Items",subs={"all","items","tableware"}},
    {id="hazards",label="Hazards",subs={"all","hazards","traps"}},
    {id="markers",label="Points of interest",subs={"all","markers"}},
    {id="places",label="Places",subs={"all"}},
    -- "places": the level's named places not yet explored (a11y-world-host h.unexploredPlaces).
    {id="unexplored",label="Unexplored",subs={"all","unexplored","places"}},
}
local characterKinds={enemies=true,allies=true,neutrals=true}
local objectKinds={containers=true,corpses=true,objects=true}
local function copy(p) return {p[1],p[2],p[3]} end
-- The footstep volume setting's values and the levels of the footstep bank's events
-- (a11y-world-host h.footstep).
local FOOTSTEP_LEVELS={veryQuiet="VeryQuiet",quiet="Quiet",medium="Medium"}
local function distance(a,b) return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2+(a[3]-b[3])^2) end
-- Across the ground only: the journal's map is flat (map mode).
local function flat(a,b) return math.sqrt((a[1]-b[1])^2+(a[3]-b[3])^2) end
local function same(a,b) return a and b and distance(a,b)<0.001 end
local function matches(kind,cat)
    return cat=="all" or cat==kind or cat=="characters" and characterKinds[kind]
        or cat=="objects" and objectKinds[kind] or cat=="hazards" and (kind=="hazards" or kind=="traps")
        or cat=="markers" and kind=="markers"
end
-- "exits" are the ways out of the cursor's room (doors, ladders, gaps), as V in WrathAccess.
-- Furniture and tableware the setting sets aside (item.aside) are in no list but their own
-- subcategory, which rebuild fills from item.clutter. Searched empty containers and bodies the
-- setting hides (n.looted) have theirs too, "searched", under Interactables.
local clutterKinds={furniture=true,tableware=true}
local function itemMatches(item,cat)
    if item.aside then return false end
    if item.nearbyPlace then return cat=="places" end
    if cat=="places" then return false end
    if cat=="exits" then return item.roomExit==true end
    -- A quest is one row in Quest targets and nowhere else (its targets live inside it).
    if item.questRow or cat=="quests" then return cat=="quests" and item.questRow==true end
    -- An unexplored place is far off by nature: in the Unexplored category only.
    if item.placeRow then return cat=="unexplored" end
    return matches(item.kind,cat) or cat=="markers" and item.poi==true
end
-- combat (optional, a11y-combat.lua): sees each announced creature (aiming) and gets the
-- first refusal of every action (combat keys; I, Enter and Backspace while aiming).
-- field (optional, a11y-world-field.lua): who is around, as groups (U and Shift+U).
function M.new(host,keys,audio,combat,field,minigames)
    local n={enabled=true,items={},view={},selected=nil,category=1,subcategory=1,held={},
        facing=0,overlay="continuous",lastScan=-math.huge,lastTime=nil,stepAt=0,serial=0,menu=nil,questTarget={}}
    n.config={}
    local saved=host.loadConfig() or {}
    for key,value in pairs(defaults) do n.config[key]=value end
    for key,value in pairs(saved) do
        if type(value)==type(defaults[key]) then n.config[key]=value end
    end
    for key,bounds in pairs({speed={0.5,15},step={0.15,5},range={5,100},sonarRange={2,50},wallRange={1,12},volume={0,1}}) do
        local value=n.config[key]
        n.config[key]=type(value)=="number" and value==value and math.max(bounds[1],math.min(bounds[2],value)) or defaults[key]
    end
    for _,key in ipairs({"walls","sonar"}) do
        if n.config[key]~="off" and n.config[key]~="moving" and n.config[key]~="continuous"
            and not (key=="walls" and n.config[key]=="changes") then n.config[key]="continuous" end
    end
    if n.config.primary~="continuous" and n.config.primary~="steps" then n.config.primary="continuous" end
    -- Saved before the helper existed: "Story item hints" off becomes helper off.
    if saved.questHelp==nil and saved.storyHints==false then n.config.questHelp="off" end
    local knownHelp=false
    for _,v in ipairs(QUEST_HELP) do if v==n.config.questHelp then knownHelp=true end end
    if not knownHelp then n.config.questHelp=defaults.questHelp end
    if n.config.units~="metres" and n.config.units~="feet" then n.config.units="metres" end
    if n.config.padLayout~="dpad" and n.config.padLayout~="chords" then n.config.padLayout="dpad" end
    if not FOOTSTEP_LEVELS[n.config.footstepVolume] then n.config.footstepVolume=defaults.footstepVolume end
    local layouts={layoutAuto="auto",qwerty="qwerty",azerty="azerty",qwertz="qwertz"}
    if not layouts[n.config.keyboardLayout] then n.config.keyboardLayout=defaults.keyboardLayout end
    -- The layout key names are said in (a11y-lang), here and in the graph's screens alike.
    function n.applyLayout() if _G.Lang then _G.Lang.layout=layouts[n.config.keyboardLayout] end end
    n.applyLayout()
    n.overlay=n.config.primary
    -- The off switch is the extender's, for the graph's pad chords too: apply the saved setting
    -- when the layer starts, not only once the world first has a character.
    if host.padEnabled then n.padEnabled=n.config.padChords; host.padEnabled(n.padEnabled) end
    n.config.bindings,n.keysGivenUp=keys.restore(n.config.bindings)
    n.bindings,n.keymap=assert(keys.build(n.config.bindings))
    n.padMenu={}
    for button,key in pairs(keys.padMenu or {}) do n.padMenu[keys.padChord(button)]=keys.chord(key) end
    n.audio=audio.new(host)
    n.minigames=minigames and minigames.new(host)
    -- Where a slow frame goes. The d-pad lagged on 2026-12-06: the world tick ran 50 ms or more
    -- some 39 times a minute, a category switch 51 to 78 ms, and the log could not say which part
    -- of the tick took it. Each part of a tick is timed; a tick over SLOW_MS is logged whole,
    -- with every part, every command it ran, every scan and every diagnostic record. Nothing is
    -- built for a fast tick but the laps.
    local SLOW_MS=20
    local watch
    local function clock() return host.clock and host.clock() or host.time()*1000 end
    local function lap(name)
        if not watch then return end
        local now=clock()
        watch.parts[#watch.parts+1]={name,now-watch.last}; watch.last=now
    end
    local function tally(field,ms,label)
        if not watch then return end
        local t=watch[field] or {ms=0,count=0,labels={}}; watch[field]=t
        t.ms=t.ms+ms; t.count=t.count+1; if label then t.labels[#t.labels+1]=label end
    end
    local function report()
        local w=watch; watch=nil
        if not w or not host.timing then return end
        local total=clock()-w.start
        if total<SLOW_MS then return end
        local out={}
        for _,part in ipairs(w.parts) do
            if part[2]>=0.5 then out[#out+1]=string.format("%s %.1f",part[1],part[2]) end
        end
        if w.contextParts then out[#out+1]="context parts ["..w.contextParts.."]" end
        for _,field in ipairs({"commands","scans","rebuilds","diagnostics"}) do
            local t=w[field]
            if t then
                out[#out+1]=string.format("%s %.1f x%d%s",field,t.ms,t.count,#t.labels>0 and " ("..table.concat(t.labels,", ")..")" or "")
            end
        end
        host.timing(string.format("tick %.1f ms at %.2f s, items %d: %s",total,host.time(),#n.items,table.concat(out,"; ")))
    end
    local function diagnose(kind,data)
        if not host.diagnostic then return end
        local started=clock()
        host.diagnostic(kind,{detail=data,state=n.status(),
            actor=n.actor and {id=n.actor.id,name=n.actor.name,position=copy(n.actor.position),combat=n.actor.combat},
            game=host.status and host.status(),surface=host.lastSurface,path=host.lastPath})
        tally("diagnostics",clock()-started,kind)
    end
    local function T(key, fallback) return host.translate(key, fallback) end
    local function E(value) return T("World" .. value, value) end
    local function F(key, fallback, ...) return host.format(key, fallback, ...) end
    local function speak(text,interrupt) if text and text~="" then host.speak(text,interrupt~=false) end end
    -- Keys named in messages are passed as arguments, so they are said as printed on the player's
    -- keyboard (a11y-lang keyboard layouts) and, for the mod's own keys, as bound now.
    -- One of the game's letter keys, which it takes by its QWERTY place as the mod does.
    local function gameKey(letter) return _G.Lang and _G.Lang.keyName and _G.Lang.keyName(letter) or letter end
    -- One decimal place with the language's own sign (a11y-lang).
    local function tenths(value) return _G.Lang and _G.Lang.tenths and _G.Lang.tenths(value) or string.format("%.1f",value) end
    local function length(value)
        return tenths(n.config.units=="feet" and value/0.3048 or value).." "..E(n.config.units)
    end
    -- What is left of the movement once the way is walked; what there is now only where the way is
    -- longer: "Remaining movement 9" after a way of 5 was heard as what stays (2026-12-23).
    local function movementPart(route)
        local left=n.actor.movement
        if not left then return "" end
        if route.cost<=left+0.05 then return ", "..F("CombatMoveAfter","%s left after",length(math.max(0,left-route.cost))) end
        return ", "..T("RemainingMovement", "Remaining movement")..", "..length(left)
    end
    -- A walk nobody took, with the reason when the fight's movement is used up (a11y-reasons).
    local function walkRefused()
        local a=n.actor
        return a and a.combat and _G.Reasons and _G.Reasons.walk(a.movement,F) or T("MovementUnavailable", "Movement unavailable")
    end
    -- The hazard a route meets (host.hazardOnRoute), said after the route: the one it ends in,
    -- else the first it crosses and how far on; "" for a clean route.
    local function hazardPart(hazard)
        if not hazard then return "" end
        if hazard.ends then return ", "..F("HazardAtRouteEnd", "ends in %s",hazard.name) end
        return ", "..F("HazardOnRoute", "on the way: %s, in %s",hazard.name,length(hazard.at))
    end
    -- Hidden, where the cursor rests: the light there when it differs from the last spot said
    -- (the game's own words, the sun on a sighted player's cursor), then who would notice the
    -- character there. The rule is the game's, in its own Hide and obscurity tooltips and its
    -- sight setup (docs/world-navigation.md, "Hidden"): in a clear area a creature that sees the
    -- spot sees the character; lightly obscured, it rolls against Stealth, unless the spot is
    -- within its darkvision (at least 2 m for every creature), where it sees it; heavily
    -- obscured, only within its darkvision, and then with a Stealth roll. Nothing about a spot
    -- no one sees. No odds: what the roll is made against is not known yet.
    local LIGHT={"ha1abb758gd2ebg44c4gbe30g9861a7cd29bc","h93ccabd3gd59cg472fg89f6g00be555f328e","h743922a5g69b3g43bdga085gde1265c94ede"}
    local LIGHT_FALLBACK={"Clear Area","Lightly Obscured","Heavily Obscured"}
    local DETECTION_FLOOR=2
    local function noticed(watcher,light)
        if not watcher.inSight or not light then return nil end
        local close=watcher.distance<=math.max(watcher.darkvision or 0,DETECTION_FLOOR)
        if light==1 then return "seen" end
        if light==2 then return close and "seen" or "check" end
        if light==3 and close then return "check" end
    end
    local function stealthText(stealth)
        local parts={}
        if stealth.light and LIGHT[stealth.light] and stealth.light~=n.stealthLight then
            parts[#parts+1]=T(LIGHT[stealth.light],LIGHT_FALLBACK[stealth.light])
        end
        n.stealthLight=stealth.light
        local seen,check={},{}
        for _,w in ipairs(stealth.watchers or {}) do
            local outcome=noticed(w,stealth.light)
            if outcome=="seen" then seen[#seen+1]=w.name elseif outcome=="check" then check[#check+1]=w.name end
        end
        if #seen>0 then parts[#parts+1]=F("StealthSeenBy","seen by %s",table.concat(seen,", ")) end
        if #check>0 then parts[#parts+1]=F("StealthCheckBy","Stealth check, %s",table.concat(check,", ")) end
        return #parts>0 and table.concat(parts,", ") or nil
    end
    -- In a fight with a planned spot (a11y-combat's planSpot), places are said from there, as
    -- the preview is: the game swings its selector back to the character while aiming, and the
    -- distances were from where the character stood (heard 2026-12-05).
    local COMPASS={"north","northeast","east","southeast","south","southwest","west","northwest"}
    local function compass(yaw) return E(COMPASS[math.floor((yaw+22.5)/45)%8+1]) end
    local function spatialFrom()
        -- On the map everything is said from the map cursor, a fight's planned spot or not.
        local spot=not n.map and n.actor and n.actor.combat and combat and combat.spot and combat.spot.point
        if spot then return spot,true end
        return n.cursor,false
    end
    local function spatial(point,reference)
        reference=reference or spatialFrom()
        local dx,dz=point[1]-reference[1],point[3]-reference[3]
        local yaw=(math.atan(dx,dz)*180/math.pi)%360
        local horizontal=math.sqrt(dx*dx+dz*dz)
        -- Under a foot is here: a companion standing in the character was "east, 0.2 metres" (2026-12-25).
        local here=horizontal<0.3
        local bearing=here and T("Here", "here") or compass(yaw)
        local dy=point[2]-reference[2]
        -- The map is flat: no above or below on it.
        local vertical=not n.map and math.abs(dy)>0.8 and (", "..(dy>0 and T("Above", "above") or T("Below", "below")).." "..length(math.abs(dy))) or ""
        -- "Here" is the whole answer; "here, 0.0 metres" was said for the character's own place.
        return bearing..(here and "" or ", "..length(horizontal))..vertical
    end
    local function selected()
        for _,item in ipairs(n.items) do if item.id==n.selected then return item end end
        for _,item in ipairs(n.looted or {}) do if item.id==n.selected then return item end end
    end
    -- What Enter and Delete act on: what the player touched last, the scanner's object
    -- ("scanner": Page Up and Down, the quick lists, period and comma while aiming) or the
    -- spot ("spot": W, A, S, D and their steps, the surface keys; on the pad the left stick,
    -- the game's own target, its A). Only the player's own moves count: the camera the game
    -- moves changes nothing.
    local function touch(kind)
        if n.touched==kind then return end
        n.touched=kind
        diagnose("touched",{touched=kind})
    end
    local function rebuild()
        local started=clock()
        n.view={}; local cat=categories[n.category]; local sub=cat.subs[n.subcategory]
        -- The sonar plays the party only where the player is looking for it (a11y-world-audio).
        n.partyAudible=cat.id=="characters" and (sub=="all" or sub=="allies")
        for _,item in ipairs(n.items) do
            -- A subcategory is one kind; "objects" and "hazards" are also category names that
            -- would take in every interactable or trap.
            -- Furniture and tableware: their own subcategory lists them, set aside or not.
            if clutterKinds[sub] then
                if item.clutter==sub then n.view[#n.view+1]=item end
            elseif sub=="searched" then -- n.looted fills it, below
            else
                local inSub=sub=="all" or item.kind==sub or sub=="markers" and item.poi==true
                if itemMatches(item,cat.id) and inSub then n.view[#n.view+1]=item end
            end
        end
        -- Searched and empty: out of every other list, here alone, so a body or chest already
        -- emptied can still be found (2026-12-07: a looted drow, heard only when the cursor
        -- passed over it). With the setting off there are none, and switch passes it over.
        if sub=="searched" then
            for _,item in ipairs(n.looted or {}) do
                if matches(item.kind,cat.id) then n.view[#n.view+1]=item end
            end
        end
        -- Followed quests first, then the journal's own order (main story, then its section's
        -- priority), then nearest. Other story items come last.
        if cat.id=="quests" then
            table.sort(n.view,function(a,b)
                if (a.followed==true)~=(b.followed==true) then return a.followed==true end
                if (a.main==true)~=(b.main==true) then return a.main==true end
                if (a.rank or 0)~=(b.rank or 0) then return (a.rank or 0)>(b.rank or 0) end
                return a.distance<b.distance
            end)
        end
        tally("rebuilds",clock()-started)
    end
    local function refresh(now,force)
        if not force and now-n.lastScan<0.4 then return end
        n.lastScan=now
        local started=clock()
        -- On the journal's map (map mode) the list is what the map draws, nothing else.
        local found
        if n.map then found=host.mapScan and host.mapScan(n.cursor,n.actor,n.config)
        else found=host.scan(n.cursor,n.config.range,n.actor,n.config,n.scanReach()) end
        tally("scans",clock()-started,(force and "forced " or "")..(found and #found or 0)
            ..(host.scanParts and " ["..host.scanParts.."]" or ""))
        n.scanAvailable=found~=nil; n.items=found or {}
        local unique,seen,out,hidden={},{},{},{}
        for _,item in ipairs(n.items) do
            -- A container or body the game marks "Empty" (opened, nothing left) is done with;
            -- the player asked not to step through them again (setting, on by default).
            local looted=n.config.hideLooted and (item.contents=="empty" or item.contents=="none")
                and (item.kind=="containers" or item.kind=="corpses")
            -- A quest the game marks nothing for on this level or another: in a fight, or offered
            -- only the nearest unexplored place, the same for every such quest. A player who wants
            -- Quest targets to list only quests to walk to hides them (setting, off by default).
            local targetless=n.config.hideTargetless and item.questRow and not item.storyRow
                and (item.noTarget~=nil or #(item.targets or {})==0)
            -- Furniture and tableware (the host's clutter mark) are set aside from every list,
            -- Everything too, and kept in their own subcategory: in the chapel of the Overgrown
            -- Ruins they were most of what was listed (2026-12-04). They stay in the scanner, so the
            -- cursor still names them and an action still reaches one. A story mark or the game's
            -- map marker keeps one in the lists.
            item.aside=n.config.hideFurnishings and item.clutter~=nil and not item.story
                and not item.storyInside and not item.poi or nil
            if item.visible==true and item.id and item.position and not seen[item.id] and not targetless then
                seen[item.id]=true; unique[item.id]=true; item.distance=(n.map and flat or distance)(n.cursor,item.position)
                if looted then hidden[#hidden+1]=item else out[#out+1]=item end
            end
        end
        -- Kept aside, not stepped through: the game's own target can still land on one.
        n.items,n.looted=out,hidden
        local function nearest(a,b) return a.distance==b.distance and tostring(a.id)<tostring(b.id) or a.distance<b.distance end
        table.sort(n.items,nearest); table.sort(n.looted,nearest)
        if n.selected and not unique[n.selected] then n.selected=nil end
        rebuild()
        -- A trap the party has just found (the game shows one once a check spots it), said once
        -- with its place; a walk the mod started stops (n.danger), as a sighted player stops at
        -- the red outline.
        n.trapsSaid=n.trapsSaid or {}
        for _,item in ipairs(n.items) do
            if item.kind=="traps" and not item.remembered and not n.trapsSaid[item.id] and n.actor and n.danger
                and distance(item.position,n.actor.position)<=20 then
                n.trapsSaid[item.id]=true
                local stopped=n.danger(now)
                speak((stopped and (T("HarmWalkStopped", "Walk stopped")..". ") or "")
                    ..F("TrapFound", "Trap: %s, %s",item.name,spatial(item.position,n.actor.position)),false)
            end
        end
    end
    -- prefix (a category name) is said in the same utterance, so the first object does not
    -- interrupt it.
    local function lead(prefix,text) return prefix and (prefix..", "..text) or text end
    -- A route of no length (host.path's `here`): at the target, or, where the game has no way to
    -- the target itself (approach), at the reachable ground nearest it.
    local function hereText(route,goal)
        if route.approach then
            return F("NearestReachable", "nearest reachable point, %s from it", length(distance(n.actor.position,goal)))
        end
        return T("AlreadyThere","already there")
    end
    -- The target a quest row stands for: the one picked with Shift+Page Up/Down, else its first.
    -- The game's route to a target, or to the walkable ground nearest it (host.reach).
    local function reach(...) return (host.reach or host.path)(...) end
    local function activeTarget(item)
        if not item or not item.questRow then return item end
        local list=item.targets or {}
        if #list==0 then return nil end
        local want=n.questTarget[item.id]
        for i,t in ipairs(list) do if t.id==want then return t,i end end
        return list[1],1
    end
    -- A door the character cannot open on the only way (host.doorOnWay): named and said locked
    -- once seen, else "a shut door", with how far along the way it stands.
    local function doorText(door)
        if door.name and door.locked then return F("RouteDoorLocked","route through a locked door, %s, %s to it",door.name,length(door.along)) end
        if door.name then return F("RouteDoorNamed","route through a shut door, %s, %s to it",door.name,length(door.along)) end
        return F("RouteDoor","route through a shut door, %s to it",length(door.along))
    end
    -- A route through a passage (a hatch, a stone door: the game walks it on a move order):
    -- named by what the party has seen there, else "a passage". And a fall on the way that hurts:
    -- the game takes one only where there is no other way.
    local function dropPart(route)
        return route and route.drop and ", "..F("RouteFall","on the way: a fall of %s",length(route.drop.height)) or ""
    end
    local function passagePart(route)
        local first=route and route.passages and route.passages[1]
        if not first then return dropPart(route) end
        local name=host.passageName and host.passageName(first.id)
        return ", "..(name and F("RouteThroughPassageNamed","through %s",name) or T("RouteThroughPassage","through a passage"))..dropPart(route)
    end
    local function routeText(t)
        -- The map cursor names places far off; asking the game for a route to each on every
        -- press would cost ticks for what the map does not show either.
        if not n.actor or n.map then return "" end
        -- Said, not walked: a kept answer serves (host.keptRoute).
        local route=host.keptRoute and host.keptRoute("reach",n.actor.position,t.position,n.actor.entity,nil,t.near)
            or reach(n.actor.position,t.position,n.actor.entity,nil,t.near)
        -- As near as the game would bring the party already: no way left to name.
        if route and route.here then return ", "..hereText(route,t.position) end
        if route and route.reached then
            local text=", "..F("RouteLength","route %s",length(route.cost))
            if (route.ladders or 0)>0 then text=text..", "..host.plural(route.ladders,"Ladder","ladder") end
            return text..passagePart(route)
        end
        local door=host.doorOnWay and host.doorOnWay(n.actor.position,t.position,n.actor.entity,nil,t.near)
        if door then return ", "..doorText(door) end
        return ", "..T("NoRoute","no route")
    end
    -- One target of a quest: its name, what the story wants done with it, the game's route
    -- and where it is. A story item in a chest or on a body arrives as that chest or body to
    -- search (a11y-world-host), so what lies inside is never said.
    local function targetText(t)
        -- A target on another level (goal 4): where it is, then the way: a found shrine to
        -- travel to (no route here), or the way out toward it.
        if t.otherLevel then
            local where=t.area and F("QuestOtherAreaNamed", "target in %s", t.area) or T("QuestOtherArea", "target in another area")
            if t.travel then return where..", "..t.name end
            return where..", "..t.name..routeText(t)..", "..spatial(t.position)
        end
        local text=t.name
        if t.storyTarget then text=text..", "..T("h489da407g8c63g442bgb59dg4f13763ceedd", "story item") end
        if t.act then text=text..", "..T("QuestAct"..t.act, t.act) end
        return text..routeText(t)..", "..spatial(t.position)
    end
    -- What a quest with no target here says (goal 5): the fight first, then the map.
    local function noTargetText(item)
        if item and item.noTarget=="combat" then return T("QuestFightFirst", "Fight; when it is quiet, a target will appear") end
        if item and item.noTarget=="explored" then
            return T("QuestAllExplored", "No target on the map, and this level is explored: look in the journal")
        end
        return T("NoQuestTarget", "no target on this level")
    end
    local function describeQuest(item,index,count,prefix)
        local text=item.name
        if item.followed then text=T("QuestFollowedMark", "followed")..", "..text end
        if item.objective then text=text..", "..item.objective end
        local t,i=activeTarget(item)
        if t then
            text=text..". "..(t.explore and (T("QuestNoMapTarget", "No target on the map")..", ") or "")..targetText(t)
            if #item.targets>1 then text=text..", "..F("TargetOf", "target %s of %s", i, #item.targets) end
        else text=text..". "..noTargetText(item) end
        if index then text=text..", "..F("PositionOf", "%s of %s", index, count) end
        speak(lead(prefix,text))
        if t and not n.map then n.audio.review(t,n) end
    end
    -- One thing of a kind; the lists are named in the plural (E).
    local ONE={enemies="enemy",allies="ally",neutrals="neutral",corpses="corpse",containers="container",doors="door",
        exits="exit",objects="object",items="item",hazards="hazard",traps="trap",markers="marker",marks="mark"}
    -- listed: the kind the list being stepped through is made of (a subcategory, or comma's
    -- allies); its name is not said again on every entry. Nor is "allies" on a party member.
    local function describe(item,index,count,prefix,listed,noCue)
        if not item then speak(lead(prefix,T("NothingSelected", "Nothing selected"))); return end
        if item.questRow then return describeQuest(item,index,count,prefix) end
        if host.recheck and not n.map then host.recheck(item) end
        local text=item.name
        if n.config.sayCreatureRace and item.visible and item.entity and characterKinds[item.kind] and host.creatureRace then
            local race=host.creatureRace(item.entity)
            if race and race~="" and race:lower()~=text:lower() then
                text=F("ScannerNameWithRace","%s, %s",text,race)
            end
        end
        -- A map marker says the map's own word for it (waypoint, trader, secret) instead of the list.
        if item.typeWord then
            if item.typeWord~=item.name then text=text..", "..item.typeWord end
        -- The kind in the singular: this is one thing. Not after a name that says it already: an
        -- unexplored area ("unexplored" stood in its line up to four times), an exit to a room.
        elseif not item.party and not item.placeRow and not item.nearbyPlace and item.kind~=listed and item.kind~="unexplored"
            and not item.roomExit then
            local kind=ONE[item.kind] and T("One"..item.kind,ONE[item.kind]) or E(item.kind)
            if kind~=item.name then text=text..", "..kind end
        end
        if item.talk then text=text..", "..item.talk end
        -- Seen before and out of sight now: its place is where it was last seen.
        if item.remembered then text=text..", "..T("SeenEarlier", "seen earlier") end
        -- State as a sighted player sees it (open, closed or locked, empty), before the position
        -- so it is heard with the name it belongs to. One word: a locked door is closed, and an
        -- open one is open whatever its lock says. "Open" is our own word: the game's handle for
        -- it is the button, which German reads as "Öffnen", an order to open a door already
        -- open (heard 2026-12-08).
        if item.open then text=text..", "..T("OpenState", "open")
        elseif item.locked then text=text..", "..T("h4dd067fegad9dg4b14gbb92g7e0633b95bbe", "locked")
        elseif item.closed then text=text..", "..T("h45dd6ce3g3693g410dga878g190758499fbb", "closed") end
        -- Taking it is stealing: the game turns the name red, and its pad list says "Steal" in
        -- this word of its own. Forbidden: it cannot be taken, but opening or using it is a crime
        -- all the same (an owned chest), which the game shows only in the context menu, and a
        -- keyboard player uses the default action without it (2026-12-20). Both are the game's
        -- own checks (a11y-world-host, h.illegal).
        if item.steal then text=text..", "..T("h884b6c13g5338g497dga91bg582640938cf9", "steal")
        elseif item.forbidden then text=text..", "..T("ForbiddenUse", "forbidden") end
        -- What else a sighted player sees on it (docs/world-navigation.md, object state): where a
        -- lever, button or plate stands, a flame (only with sayLit: every torch would have it),
        -- a visible effect in the game's name or ours, and the facing of what the story turned.
        if item.switch then
            text=text..", "..(item.switch=="on" and T("On", "on") or item.switch=="off" and T("Off", "off")
                or T("SwitchMoving", "moving"))
        end
        -- A lift's lever says its own place, then where its platform is, as a sighted player
        -- sees both.
        if item.liftEnd then
            local ends={low={"LiftLowerEnd","lower end"},high={"LiftUpperEnd","upper end"},on={"LiftOnPlatform","on the platform"}}
            local w=ends[item.liftEnd]
            if w then text=text..", "..T(w[1],w[2]) end
        end
        if item.lift then
            local words={here={"LiftHere","platform here"},above={"LiftAbove","platform above"},
                below={"LiftBelow","platform below"},across={"LiftAcross","platform across"},
                moving={"LiftMoving","platform moving"}}
            local w=words[item.lift]
            if w then text=text..", "..T(w[1],w[2]) end
        end
        if item.lit and n.config.sayLit then text=text..", "..T("LitState", "lit") end
        if item.effects then text=text..", "..table.concat(item.effects,", ") end
        if item.glow then text=text..", "..T("Glowing", "glowing")
        elseif item.effect then text=text..", "..T("VisibleEffect", "with a visible effect") end
        if item.facing then text=text..", "..F("FacingTo", "facing %s", E(item.facing)) end
        if item.leads then text=text..", "..item.leads end
        if item.contents=="empty" then text=text..", "..T("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty")
        elseif item.contents=="unsearched" then text=text..", "..T("NotSearched", "not searched")
        elseif item.contents=="none" then text=text..", "..T("NothingToSearch", "nothing to search") end
        -- The game's story-item flag, on an item in sight. A body or chest holding one is not
        -- marked: its contents are hidden until searched (no-spoilers rule, 2026-11-30).
        if n.config.questHelp~="off" and item.story then
            text=text..", "..T("h489da407g8c63g442bgb59dg4f13763ceedd", "story item")
        end
        text=text..", "..(item.inside and T("Here","here") or spatial(item.position))
        if item.breakable then text=text..", "..T("Breakable", "can be broken") end
        -- A downed creature has no health said (record leaves it out): its state is the game's own
        -- status in the effects below ("Sterbend"), not a word of ours from its 0, which said it
        -- twice beside the status (heard 2026-12-10: "Sterbend, Bedroht, Sterbend").
        if item.health then text=text..", "..T("Health", "health").." "..item.health end
        -- A creature's effects after its health, as the target panel shows them under its bar.
        if item.statuses then text=text..", "..table.concat(item.statuses,", ") end
        if item.concentration then text=text..", "..T("CombatConcentration", "concentration")..", "..item.concentration end
        if index then text=text..", "..F("PositionOf", "%s of %s", index, count) end
        speak(lead(prefix,text))
        if n.map then return end
        if not noCue then n.audio.review(item,n) end
        if combat then combat.review(item) end
    end
    local function browse(dir,group,prefix,scanned)
        if not scanned then refresh(host.time(),true) end
        if not n.scanAvailable then speak(lead(prefix,T("WorldVisibilityUnavailable", "World visibility unavailable"))); return end
        local list=n.view
        -- A group key reviews what is near; the unexplored places stay in their subcategory.
        if group then list={}; for _,item in ipairs(n.items) do if itemMatches(item,group) and not item.placeRow then list[#list+1]=item end end end
        if #list==0 then
            if group=="exits" and n.map then speak(lead(prefix,T("NoObjectsInThisCategory", "No objects in this category")))
            elseif group=="exits" then
                speak(lead(prefix,host.roomAt and host.roomAt(n.cursor) and T("NoExitsFromThisRoom", "No exits from this room")
                    or T("NoRoomMapYet", "No room map yet")))
            else speak(lead(prefix,T("NoObjectsInThisCategory", "No objects in this category"))) end
            return
        end
        -- A tour keeps the order the list had when browsing began, so walking or moving the
        -- cursor between presses neither skips nor repeats an object (2026-11-30): what left
        -- the list drops out of the tour, what came in joins at its end. A new category, a
        -- recentre, or a press with nothing selected starts the tour again, nearest first.
        local tourKey=group or (n.category..":"..n.subcategory)
        local present={}
        for _,item in ipairs(list) do present[item.id]=item end
        -- After a recentre the tour begins anew though something is selected: what I, Delete and X
        -- mean stays, and the list starts with the nearest (the player's log, 2026-12-28).
        local anchor=not n.tourAnew and (n.selected or n.tourAnchor) or nil
        n.tourAnew=nil
        if n.tourKey~=tourKey or not n.tour or not anchor then
            n.tour={}; for _,item in ipairs(list) do n.tour[#n.tour+1]=item.id end
            n.tourKey=tourKey
        else
            local kept,inTour={},{}
            for _,id in ipairs(n.tour) do
                if present[id] or id==anchor then kept[#kept+1]=id; inTour[id]=true end
            end
            for _,item in ipairs(list) do if not inTour[item.id] then kept[#kept+1]=item.id end end
            n.tour=kept
        end
        local index,at
        for i,id in ipairs(n.tour) do if id==anchor then at=i; break end end
        if at then
            -- Step from the anchor in the tour to the next object still in the list.
            for k=1,#n.tour do
                local id=n.tour[(at-1+dir*k)%#n.tour+1]
                if present[id] then index=id; break end
            end
        end
        if not index then
            for k=1,#n.tour do
                local id=n.tour[dir>0 and k or #n.tour-k+1]
                if present[id] then index=id; break end
            end
        end
        -- The anchor itself is dropped from the tour once it has left the list.
        local tour={}
        for _,id in ipairs(n.tour) do if present[id] then tour[#tour+1]=id end end
        n.tour=tour
        local position=1
        for i,id in ipairs(tour) do if id==index then position=i; break end end
        n.selected=index; n.tourAnchor=index; touch("scanner")
        describe(present[index],position,#tour,prefix,group or categories[n.category].subs[n.subcategory])
    end
    -- A creature the game itself has targeted (the pad's d-pad cycle), said with the line and
    -- preview the keyboard's period and comma give it, without their place in a list: the game
    -- picked it, nobody stepped through a category, and walking with the left stick the place
    -- was heard over and over as the party came by ("Wyll, 3 of 4", 2026-12-07). One the
    -- scanner does not hold (another of the party sees it) is said the same way from the
    -- creature itself. False when even that fails, so the caller can say it another way.
    -- noCue: no earcon for the way there (the left stick walking, n.padWalking).
    function n.describeEntity(entity,noCue)
        if entity==nil or not n.actor then return false end
        refresh(host.time(),true)
        local key=tostring(entity); local found
        for _,item in ipairs(n.items) do if item.entity~=nil and tostring(item.entity)==key then found=item; break end end
        if not found then
            -- A searched, empty one is out of the list but not out of reach: the pad's target
            -- passing over it says it is empty.
            for _,item in ipairs(n.looted or {}) do
                if item.entity~=nil and tostring(item.entity)==key then touch("spot"); describe(item,nil,nil,nil,nil,noCue); return true end
            end
            local item=host.targetItem and host.targetItem(entity)
            if not item then return false end
            diagnose("target-outside-scanner",{id=item.id,name=item.name,kind=item.kind})
            touch("spot"); describe(item,nil,nil,nil,nil,noCue); return true
        end
        n.selected=found.id; touch("spot"); describe(found,nil,nil,nil,nil,noCue)
        return true
    end
    -- Steps a category or subcategory, passing over the ones with nothing in range. When all
    -- are empty it stays where it was and says so.
    local function switch(field,count,dir)
        refresh(host.time(),true)
        local start=n[field]
        for _=1,count do
            n[field]=(n[field]-1+dir)%count+1
            if field=="category" then n.subcategory=1 end
            rebuild()
            if #n.view>0 or not n.scanAvailable then return true end
        end
        n[field]=start
        if field=="category" then n.subcategory=1 end
        rebuild()
        return false
    end
    -- A searched, empty one counts here too: the setting keeps it out of the lists, not out of
    -- the world, so the cursor on it still says it is empty.
    local MAP_UNDER=3
    local function cursorItem()
        local best,gap
        -- On the map: flat, and a marker's few metres across, as its icon is (map mode).
        if n.map then
            for _,item in ipairs(n.items) do
                local d=flat(n.cursor,item.position)
                if not item.nearbyPlace and d<=math.max(MAP_UNDER,math.min(10,item.radius or 0)) and (not gap or d<gap) then best,gap=item,d end
            end
            return best
        end
        for _,list in ipairs({n.items,n.looted or {}}) do
            for _,item in ipairs(list) do
                local d=distance(n.cursor,item.position)
                local reach=math.min(2.5,item.radius or 0.7)
                if not item.nearbyPlace and math.abs(n.cursor[2]-item.position[2])<0.8 and d<=reach then
                    -- A surface lies everywhere under what stands in it: a chest in a web is the
                    -- chest, however near the web's own spot is (2026-12-23).
                    local over=best~=nil and best.surfaceType~=nil and item.surfaceType==nil
                    local under=best~=nil and best.surfaceType==nil and item.surfaceType~=nil
                    if not under and (over or not gap or d<gap) then best,gap=item,d end
                end
            end
        end
        return best
    end
    local function save() n.applyLayout(); host.saveConfig(n.config) end
    local function release()
        host.release(); if host.padRelease then host.padRelease() end
        n.held={}; n.wasMoving=false; n.stepAt=0; n.serial=n.serial+1
    end
    -- A flick-stepped cell aims the game's hover each frame while it holds (a11y-combat-host
    -- aimPoint); whatever ends it gives the hover back to the game.
    local function dropPadAim()
        if n.padOwn and n.padOwn.aim and host.aimPoint then host.aimPoint(nil) end
        n.padOwn=nil
    end
    -- Leaving the pad, everything it was following goes with it, so nothing carries over to its
    -- next use: a stick still counted as steering, a readied action or a press not yet weighed.
    local function forgetPad()
        dropPadAim()
        n.padTargetKey=nil; n.padFrom=nil; n.padWalkedAt=nil; n.padWalking=nil
        n.padSteering=nil; n.padMovedAt=nil; n.padReadied=nil; n.padPressSeen=nil
        n.padAimSteering=nil; n.padAimLogged=nil
    end
    local function recenter()
        n.cursor=copy(n.actor.position); n.gridOrigin=copy(n.cursor); n.lastScan=-math.huge; n.audio.lastHeight=nil
        n.tourAnew=true
        n.tour=nil; n.tourAnchor=nil
        local room=host.roomAt and host.roomAt(n.cursor); n.roomId=room and room.id
    end
    local function surface(point,maxDelta)
        local p=host.surface(point)
        if not p or math.abs(p[2]-point[2])>(maxDelta or 0.6) then return nil end
        return p
    end
    -- Known walkable ground at or around a point (a door's own tile is a blocker), nearest first.
    -- maxDelta: how far up or down from the point's own height; the map cursor's height is the
    -- character's, so the map takes the floor the game's sampler finds there (math.huge).
    local function groundNear(point,maxDelta)
        maxDelta=maxDelta or 1.5
        local p=surface(point,maxDelta); if p then return p end
        for _,r in ipairs({0.5,1,1.5,2}) do
            for i=0,7 do
                local a=i*math.pi/4
                p=surface({point[1]+math.sin(a)*r,point[2],point[3]+math.cos(a)*r},maxDelta)
                if p then return p end
            end
        end
    end
    -- The camera's reach: the game keeps its camera within MaxDistFromChar of the character,
    -- 50 m in all four camera profiles (camera probe, 2026-12-19). A sighted player sees
    -- farther only on the map, which is another screen.
    local CAMERA_REACH=50
    -- With "Camera follows the cursor" on the keyboard, the cursor is where the camera looks,
    -- as on the pad, and stays within the camera's reach of the character (leash).
    -- Not with navigation focus off (Ctrl+Shift+A): the game's own keys move its camera then.
    local function follows() return n.enabled and n.config.cameraFollows==true and n.actor~=nil and n.actor.keyboard~=false
        and not n.map end
    -- When the layer stops holding the camera (the setting off, navigation focus off, the pad
    -- taken, the layer stopped), the camera is given back once, onto the character, for the
    -- game to follow it again; nothing in the game brings back a camera left in the player's
    -- hold (camera probe, 2026-12-19). Inside the world tick, where the camera's writes take.
    local function giveCamera()
        if n.camWritten and n.actor and host.cameraTo then host.cameraTo(n.actor.position,true) end
        n.camWritten=nil
        if host.holdEdgePan then host.holdEdgePan(false) end
    end
    -- What the scanner keeps (host.scan's reach): with the cursor as the camera, what is seen and
    -- remembered within the camera's reach of the character, not the scanner range around the
    -- cursor (the player's rule, 2026-12-19: that range was an estimate of this leash).
    function n.scanReach() return follows() and CAMERA_REACH or nil end
    local function leash(point)
        if not follows() then return point,false end
        local a=n.actor.position
        local dx,dz=point[1]-a[1],point[3]-a[3]
        local d=math.sqrt(dx*dx+dz*dz)
        if d<=CAMERA_REACH then return point,false end
        local p={a[1]+dx*CAMERA_REACH/d,point[2],a[3]+dz*CAMERA_REACH/d}
        return surface(p,10) or p,true
    end
    -- Said once when the cursor meets the edge of the reach, again after it has left it.
    local function reachEdge(held)
        if held and not n.atReach then speak(T("CameraReachEdge", "Edge of the camera's reach"),false) end
        n.atReach=held
    end
    -- The live test's journal (a11y-playtest): each walk, and how it ended.
    local function journal(kind,detail) if host.playtest then host.playtest(kind,detail) end end
    -- The watch over a way under way ends unsaid: the player did something else with the
    -- character, or its turn is over. Until 2026-12-28 only another walk ended it, and "Arrived; the
    -- target is near" came while the character was already on its way to a barrel.
    local function endWatch(result)
        local w=n.walkWatch
        if w then journal("arrive",{target=w.target,quest=w.quest,result=result,legs=w.legs}) end
        n.walkWatch,n.passageWatch,n.passageRetry,n.jumpWatch=nil,nil,nil,nil
    end
    -- When the game finds no route to a far point (live 2026-11-30: a quest lead 160 m off and
    -- 25 m up gave ErrorCause 1 and not one node), go part of the way, as a sighted player
    -- would: to the farthest of 40, 30, 20 or 12 m along the line toward it that the game can
    -- route to. Pressing again goes on from there.
    local HOPS={40,30,20,12}
    -- Passages one walk uses (GO Mods allow four); within PASSAGE_AT m of one it is used where
    -- the character stands; a step of more than PASSAGE_JUMP m between two ticks is the passage
    -- having moved it; PASSAGE_WAIT s without one is a passage that did not; the walk goes on
    -- PASSAGE_SETTLE s after the jump, once the far side has been scanned.
    local MAX_PASSAGES,PASSAGE_AT,PASSAGE_JUMP,PASSAGE_WAIT,PASSAGE_SETTLE=4,2.5,8,15,1.5
    -- A walk to a passage that stopped within this many metres of it has got there.
    local PASSAGE_NEAR=6
    -- A passage not yet in the world when the walk reaches it is looked for every PASSAGE_LOOK s,
    -- PASSAGE_FIND s at most.
    local PASSAGE_LOOK,PASSAGE_FIND=0.4,5
    -- The walk's own jumps (autoJump): the game's Jump, at most MAX_JUMPS in one walk; landed
    -- within JUMP_LANDED m of the landing, standing JUMP_STILL s; JUMP_WAIT s without that is a
    -- jump that was not made; the walk goes on JUMP_SETTLE s after, once a scan has run there.
    local JUMP_SPELL="Projectile_Jump"
    local MAX_JUMPS,JUMP_LANDED,JUMP_STILL,JUMP_WAIT,JUMP_SETTLE=4,3,0.5,12,1
    -- A walk in hops goes on hop after hop while each gets it HOP_GAIN m closer, HOP_CHAIN at most.
    local HOP_GAIN,HOP_CHAIN=5,20
    -- Straight toward the goal first, then fanned out HOP_FAN degrees to each side: live
    -- 2026-12-14 north of the windmill the straight line ran into the ravine floor, 11 m down,
    -- and the hop 20 degrees off it reached the very edge of the gap the walk then jumps. A hop
    -- off the line counts only when it ends nearer the goal; HOP_BUDGET s of searches at most.
    local HOP_FAN,HOP_BUDGET={0,-20,20,-40,40},0.6
    local function hopToward(goal)
        local from=n.actor.position
        local dx,dy,dz=goal[1]-from[1],goal[2]-from[2],goal[3]-from[3]
        local flat=math.sqrt(dx*dx+dz*dz)
        if flat<15 then return nil end
        local searchTime=host.searchTime or host.time
        local base,began=math.atan(dx,dz),searchTime()
        for _,deg in ipairs(HOP_FAN) do
            local a=base+math.rad(deg)
            for _,step in ipairs(HOPS) do
                if deg~=0 and searchTime()-began>HOP_BUDGET then return nil end
                if step<flat-5 then
                    local g=host.surface({from[1]+math.sin(a)*step,from[2]+dy*step/flat,from[3]+math.cos(a)*step})
                    local r=g and host.path(from,g,n.actor.entity,nil,3)
                    if r and r.reached and r.destination then
                        local left=distance(r.destination,goal)
                        if deg==0 or left<flat-HOP_GAIN then return r,left end
                    end
                end
            end
        end
    end
    -- The game's own move order (the click a sighted player gives), to the end of the route or,
    -- when the game refuses a point that far (live 2026-11-30: 236 m into unexplored ground,
    -- "no executable action for target"), to the farthest point of the same route within 120,
    -- 80, 50, 30, 18 or 10 m of walking that it accepts, as a player clicks ahead. A refused
    -- order changes nothing in the game, so the next one is simply tried. Never a placement:
    -- only the game's controller order, only to points of the game's own route.
    -- When the controller refuses even that, the server walks a leg of at most 40 m of the same
    -- route (host.walkMove), routing to it again itself; see a11y-world-server, M.walkMove.
    local LEGS={120,80,50,30,18,10}
    -- A walk whose character has gone DETOUR_FACTOR times its route's length and DETOUR_SLACK m
    -- more without getting there is off on a way of the game's own: live 2026-12-14 the move
    -- order to the edge of a gap, a 24 m route, went round the village for 90 s, and the same
    -- order from 12 m on took 6 s. Then the mod's own route from where it stands is walked in
    -- legs of SHORT_LEG m to its points, each leg asked afresh.
    local DETOUR_FACTOR,DETOUR_SLACK,SHORT_LEG=2,20,15
    local DANGER_CALM=10
    local SERVER_LEG=40
    local function farthest(nodes,from,limit)
        local walked,last,pick=0,from,nil
        for _,p in ipairs(nodes) do
            walked=walked+distance(last,p); last=p
            if walked>limit then break end
            pick=p
        end
        return pick
    end
    -- What the server was asked (host.walkMove, host.walkStop) and has not answered yet. Its answer
    -- comes with a network event, in which the game takes no order, so it is acted on in the next
    -- tick. One question at a time: a newer one drops the older, whose answer then touches nothing.
    local ANSWER_WAIT=1
    local function ask(send,answer)
        local asked={at=host.time(),answer=answer}
        n.asking=asked
        if send(function(ok,leg) asked.heard,asked.ok,asked.leg=true,ok==true,leg end) then return true end
        n.asking=nil
        return false
    end
    local function hearAnswer(now)
        local a=n.asking
        if not a or not a.heard and now-a.at<=ANSWER_WAIT then return end
        n.asking=nil
        if not a.heard then diagnose("server-silent",{waited=now-a.at}) end
        a.answer(a.ok==true,a.leg,a.heard)
    end
    -- answer(ok,stop,reason,leg,number): at once for the game's own order, with the server's word for
    -- a leg it walks (number: which one, for host.legEnded). Until 2026-12-28 the sent message counted
    -- as taken: "Moving" and then "Movement unavailable", four times on 2026-12-27, and the shorter
    -- legs were never tried after the server's refusal.
    local function order(route,ground,answer)
        n.asking=nil
        local ok,reason=host.act(n.actor,ground,nil,true)
        -- Which way the last order went, for the camera log (host.cameraWatch): the game's move
        -- order, a server leg, or a shorter leg of the game's route.
        n.lastOrder=ok and "controller" or nil
        if ok then answer(true,ground); return end
        local nodes=route and route.nodes
        if not nodes or #nodes<2 then answer(false,nil,reason); return end
        local from=n.actor.position
        local function shorter()
            for _,limit in ipairs(LEGS) do
                if limit<(route.cost or math.huge) then
                    local pick=farthest(nodes,from,limit)
                    if pick and distance(pick,from)>2 and host.act(n.actor,pick,nil,true) then n.lastOrder="leg"..limit; answer(true,copy(pick),nil,limit); return end
                end
            end
            answer(false,nil,reason)
        end
        if host.walkMove and not n.actor.combat then
            local pick=(route.cost or math.huge)<=SERVER_LEG and ground or farthest(nodes,from,SERVER_LEG)
            if pick and distance(pick,from)>1 and ask(function(heard) return host.walkMove(n.actor,pick,heard) end,
                function(taken,number,heard)
                    if taken then n.lastOrder="server"; answer(true,copy(pick),nil,"server",number)
                    -- No word from the server, or a fight begun since: no other order after it.
                    elseif not heard or n.actor.combat then answer(false,nil,reason)
                    else shorter() end
                end) then return end
        end
        shorter()
    end
    -- The object a quest target stands for, in sight now (host.questThing): Enter acts on it.
    local function questThing(item)
        return item and item.questMarker and host.questThing and host.questThing(item,n.actor) or nil
    end
    -- What the keys that ask about the selected row mean: the object of a quest target in sight.
    local function standsFor(item) return questThing(activeTarget(item)) or item end
    -- guide: Delete (the quest guide) goes toward a target out of sight too, to where it
    -- stands, never through its entity.
    -- Beside an object: nearer than a walk counts as arrived (watchWalk), with an approach (the
    -- game's ends within APPROACH m of the object) that would not bring the character
    -- BESIDE_GAIN nearer.
    local BESIDE,BESIDE_GAIN,APPROACH=2,0.5,4
    -- Defined after walk (it is used from walk's passage branch and walks on itself).
    -- A jump's landing goes under the world cursor, the spot Enter acts on. A walk begun on the
    -- journal's map finds the map's cursor in its place: the world's waits for the map to close
    -- (leaveMap), and the landing is put there, or it would be gone with Escape (review of #21,
    -- 2026-12-22).
    function n.landing(point)
        if n.map then
            local w=n.map.saved
            w.cursor,w.gridOrigin,w.touched=copy(point),copy(point),"spot"
        else
            n.cursor=copy(point); n.audio.lastHeight=nil; n.lastScan=-math.huge; touch("spot")
        end
    end
    -- The player's own jump: the cursor stands on the landing and stays there. While the walk to
    -- the edge ran, it had followed the character, and Enter would have aimed the jump at the
    -- character's own feet (review of #19, 2026-12-22).
    local function ontoLanding(landing) n.landing(landing); n.followWalk=nil end
    local usePassage
    -- Enter's use at the end of the mod's walk (useTarget, below), called from watchWalk.
    local useOnArrival
    -- A walk nobody takes: said, and the use that waited for its end goes with it.
    local function refused(reason) n.useOnArrival=nil; speak(reason or walkRefused()) end
    local function walkNow(target,guide,search)
        -- How many passages, jumps and hops the walk has behind it, set by the watchers for this
        -- walk alone: taken now, as its searches may go on in later frames (walk, below).
        local passageChain=n.passageChain; n.passageChain=nil
        local chain=n.hopChain; n.hopChain=nil
        local jumpChain=n.jumpChain or (chain and chain.jumps); n.jumpChain=nil
        local jumps=jumpChain and jumpChain.count or 0
        local item=target or cursorItem()
        -- What Enter does at the walk's end (walk, below), taken the same way.
        local purpose=n.walkFor or {}; n.walkFor=nil
        local use=purpose.use
        local what={target=item and item.name or "cursor",objectKind=item and item.kind or nil,quest=item and item.quest or nil,
            guide=guide or nil}
        -- A way off this island (host.portalExits) is gone to at the ground it is used from,
        -- never at its object, which can stand off the walkable ground.
        local portal=item and item.portal and item.passageFrom
        local fresh=not portal and item and item.entity and host.resolve(item.id,n.actor)
        if fresh and (fresh.visible~=true or not fresh.entity) then
            fresh=guide and fresh.position and {position=copy(fresh.position)} or nil
        end
        -- A walk going on by itself (a hop's end, the far side of a passage, a jump's landing)
        -- keeps its goal, also toward someone out of sight by then: the cursor is no goal, it
        -- has come along with the character (review of #19, 2026-12-22).
        local continued=chain~=nil or passageChain~=nil or jumpChain~=nil
        local place=item and item.nearbyPlace
        if (guide or continued) and not place and not fresh and item and not item.marker and item.position then fresh={position=copy(item.position)} end
        -- An unexplored opening or a room exit is walked to on the game's own path; the
        -- host checks it is still walkable navigation ground.
        local opening=not fresh and item and item.marker and host.resolve(item.id,n.actor)
        local ground,route
        if place then
            ground,route=host.placeApproach(place,n.actor)
            if not ground then speak(T("GuideNoRoute","No route toward the target")); return end
            if not route and same(ground,n.actor.position) then speak(T("Here","here")); return end
        elseif not fresh then
            ground=opening and copy(portal and opening.passageFrom or opening.position) or surface(n.cursor,0.4)
        end
        if not fresh and not ground then
            what.route="blocked"; journal("walk",what)
            speak(T("UnexploredOrBlocked", "Unexplored or blocked")); return
        end
        -- Enter on it (interact, no guide): the passage is used at the walk's end, with no walk
        -- on from the far side. Delete (guide) only walks there.
        local exitPassage=not guide and opening and portal and item.passage and {id=item.passage,name=host.passageName and host.passageName(item.passage),
            position=copy(ground),count=1,final=true}
        if exitPassage and distance(n.actor.position,ground)<=PASSAGE_AT then
            what.route="passage"; what.passage=item.passage; journal("walk",what); usePassage(exitPassage); release(); return
        end
        -- Delete on a marker (unexplored space, an exit, a place) goes onto its very ground, as
        -- Home and Delete do: within the marker's nearness it stopped a few metres aside (the
        -- player's wish, 2026-12-12). I keeps that nearness, and a person stays approached.
        local exact=guide and opening and not item.questMarker
        if exact then ground=groundNear(ground) or ground end
        -- What the walk goes toward, kept for End (howFar): the target itself, also
        -- while walking to a door or an edge on the way.
        local aim=copy(fresh and fresh.position or ground)
        local near
        if not exact then near=opening and opening.near or guide and fresh and not fresh.entity and (item.near or 3) or nil end
        if not place then
            route=reach(n.actor.position,fresh and fresh.position or ground,n.actor.entity,fresh and fresh.entity,near)
        end
        local hopLeft
        -- Out of a fight the keyboard's cursor, and with it the camera, follows the walking
        -- character as the pad's camera does, until the player moves the cursor. A walk going
        -- on by itself (continued) keeps what the player left: a cursor moved away during the
        -- walk is not taken back.
        local function followed() if not continued and not n.actor.combat then n.followWalk=true end end
        n.passageRetry=nil; n.jumpWatch=nil
        -- A command can arrive during the route check, before we know a jump is needed.
        -- Once the ordinary route fails, do not start a long search for a cancelled walk.
        if (not route or not route.reached) and not n.actor.combat and host.jumpToward then
            if search.interrupted then n.useOnArrival=nil; speak(T("WalkStopped","Stopped"),false); return end
            search.jumping=true
        end
        -- A goal on another island of the level (an interior, a cave below) that the game finds
        -- no route to: the first passage of the way there (host.passageOnWay, the game's
        -- navigation portals). The walk goes to its near end; there, with "Go through passages
        -- on the way" on, it uses the passage and goes on toward the same target from the far
        -- side (usePassage, watchPassage), at most MAX_PASSAGES in one walk; off, it stops and
        -- says how to go through. A passage the game does route through needs none of this: the
        -- move order walks through it (host.path).
        if (not route or not route.reached) and not place and host.passageOnWay and not n.actor.combat
            and (passageChain or 0)<MAX_PASSAGES then
            local goal=fresh and fresh.position or ground
            local pass=goal and host.passageOnWay(n.actor.position,goal,n.actor.entity)
            if pass and pass.disabled then
                -- The way on is a passage the game does not let be used plainly: said, and no
                -- walk to it (a hop toward the goal would only circle the wall).
                what.route="passageDisabled"; what.passage=pass.id; journal("walk",what)
                -- The game's own condition, when it is a size: who fits (another party member may).
                local fits=pass.fits=="small" and T("PassageFitsSmall",", only a small character fits through")
                    or pass.fits=="tiny" and T("PassageFitsTiny",", only a tiny creature fits through") or ""
                speak((pass.name and F("PassageClosedNamed","No route; the way on is through %s, which cannot be used plainly",pass.name)
                    or T("PassageClosed","No route; the way on is through a passage that cannot be used plainly"))..fits)
                release(); return
            end
            if pass then
                local onward={id=pass.id,name=pass.name,position=copy(pass.position),count=(passageChain or 0)+1,
                    item=item or {name=what.target,position=copy(goal)},guide=guide or item==nil}
                what.route="passage"; what.passage=pass.id; what.passages=onward.count
                if distance(n.actor.position,pass.position)<=PASSAGE_AT then journal("walk",what); usePassage(onward); release(); return end
                local thing=pass.id and host.resolve(pass.id,n.actor)
                local entity=thing and thing.entity
                local toPass=entity and reach(n.actor.position,pass.position,n.actor.entity,entity)
                if not (toPass and toPass.reached) then toPass=reach(n.actor.position,pass.position,n.actor.entity,nil,1.5) end
                if toPass and toPass.reached and toPass.destination then
                    order(toPass,toPass.destination,function(ok,stop,reason,leg,number)
                        what.metres=toPass.cost and math.floor(toPass.cost+0.5) or nil; what.leg=leg
                        if not ok then what.route="refused" end
                        journal("walk",what)
                        if ok then
                            if n.walkWatch then journal("arrive",{target=n.walkWatch.target,quest=n.walkWatch.quest,result="replaced"}) end
                            followed()
                            n.walkWatch={target=what.target,quest=what.quest,goal=aim,goalNear=near,named=item~=nil,position=copy(stop),started=host.time(),expect=toPass.cost,
                                still=host.time(),last=copy(n.actor.position),final=leg and copy(toPass.destination) or nil,legs=leg and 1 or nil,
                                server=number,passage=onward}
                            local metres=length(toPass.cost or 0)
                            speak(pass.name and F("MovingToPassageNamed","Moving to %s on the way, %s",pass.name,metres)
                                or F("MovingToPassage","Moving to the passage on the way, %s",metres))
                        else refused(reason) end
                    end)
                    release(); return
                end
            end
        end
        -- No way but through a door the character cannot open: go to that door, as a sighted
        -- player walks up to the gate in the way; the arrival prompt uses the current bindings.
        if (not route or not route.reached) and host.doorOnWay and not n.actor.combat then
            local door=host.doorOnWay(n.actor.position,fresh and fresh.position or ground,n.actor.entity,fresh and fresh.entity,near)
            -- Nearby places must not point out a hidden entrance.
            if place and door and not door.seen then door=nil end
            local toDoor=door and reach(n.actor.position,door.position,n.actor.entity,door.entity)
            -- A door the game will not approach as an object is gone up to as ground.
            if door and not (toDoor and toDoor.reached) then toDoor=reach(n.actor.position,door.position,n.actor.entity,nil,1.5) end
            if toDoor and toDoor.reached and toDoor.destination then
                order(toDoor,toDoor.destination,function(ok,stop,reason,leg,number)
                    what.route=ok and "door" or "refused"; what.door=door.id; what.metres=toDoor.cost and math.floor(toDoor.cost+0.5) or nil
                    what.leg=leg; journal("walk",what)
                    if ok then
                        if n.walkWatch then journal("arrive",{target=n.walkWatch.target,quest=n.walkWatch.quest,result="replaced"}) end
                        followed()
                        n.walkWatch={target=what.target,quest=what.quest,goal=aim,goalNear=near,named=item~=nil,position=copy(stop),started=host.time(),expect=toDoor.cost,
                            still=host.time(),last=copy(n.actor.position),final=leg and copy(toDoor.destination) or nil,legs=leg and 1 or nil,
                            server=number,door=true}
                        speak(F("MovingToDoor","Moving to the shut door on the way, %s",length(toDoor.cost or door.along)))
                    else refused(reason) end
                end)
                release(); return
            end
        end
        if place and not route then
            speak(T("GuideNoRoute","No route toward the target")); return
        end
        -- No way but a jump across a gap (host.jumpToward, GO Mods' idea): walk to the edge, and
        -- there the landing goes under the cursor. With "Jump across gaps on the way" on, the walk
        -- jumps itself with the game's own Jump, readied from its bar and used at the landing
        -- only when the game's preview there says it can be (combat.useAtPoint), then goes on
        -- toward the same target from the landing (watchJump), at most MAX_JUMPS in one walk.
        -- Off, or when the game will not: the jump is the player's (the game's Ctrl+Z, Enter).
        local jumpLimited
        -- Recheck the walk from the actual landing. A distant quest may have a nearer
        -- point beyond the crossing. Treat it as a hop, keeping the original goal.
        if (not route or not route.reached) and jumpChain and jumpChain.via and not n.actor.combat then
            local onward=host.path(n.actor.position,jumpChain.via,n.actor.entity,nil,3)
            if onward and onward.reached and onward.destination and distance(onward.destination,aim)<distance(n.actor.position,aim)-HOP_GAIN then
                route,ground=onward,onward.destination
                hopLeft=distance(ground,aim)
            end
        end
        if (not route or not route.reached) and host.jumpToward and not n.actor.combat and jumps<MAX_JUMPS then
            local goal=fresh and fresh.position or ground
            local jump
            if goal and jumpChain and jumpChain.next and host.resumeJump then
                local via=jumpChain.via
                jump=host.resumeJump(n.actor.position,n.actor.entity,jumpChain.next,via or goal,via and 3 or near)
                if jump then jump.via=via end
            end
            if goal and not jump then
                jump,jumpLimited=host.jumpToward(n.actor.position,goal,n.actor.entity,near,MAX_JUMPS-jumps,
                    jumpChain and jumpChain.via,jumpChain and jumpChain.previous)
            end
            if jump then
                what.route="jump"; what.gap=jump.gap; what.jumps=jumps+1
                local onward={item=item or {name=what.target,position=copy(goal)},guide=guide or item==nil,count=jumps+1}
                local function atEdge()
                    -- The landing is the spot Enter acts on ("Enter jumps"), whatever began the walk.
                    n.landing(jump.landing)
                    local ahead=length(distance(n.actor.position,jump.landing))
                    local function yours(why)
                        n.jumpWatch=nil; n.useOnArrival=nil; ontoLanding(jump.landing)
                        local hint=F("JumpAtEdge","At the edge; the landing is under the cursor, %s ahead. Ctrl+%s readies the jump, Enter jumps",ahead,gameKey("Z"))
                        why=type(why)=="string" and why:gsub("[%s%.!]+$","") or ""
                        speak(why~="" and F("JumpRefused","The jump is not made: %s. %s",why,hint) or hint)
                    end
                    if not (n.config.autoJump and combat and combat.useAtPoint) or n.actor.combat then yours(); return end
                    local started,why=combat.useAtPoint(JUMP_SPELL,copy(jump.landing),function(ok,reason)
                        if not ok then journal("arrive",{target=onward.item.name,result="jumpRefused",why=reason}); yours(reason); return end
                        if n.jumpWatch then n.jumpWatch.clicked=host.time() end
                    end)
                    if not started then journal("arrive",{target=onward.item.name,result="jumpNotReadied",why=why}); yours(); return end
                    n.jumpWatch={landing=copy(jump.landing),from=copy(n.actor.position),at=host.time(),item=onward.item,
                        guide=onward.guide,count=onward.count,via=jump.via,previous=copy(jump.takeoff),next=jump.next}
                    journal("jump",{target=onward.item.name,gap=jump.gap,count=onward.count})
                    speak(F("JumpingAcross","Jumping across, %s",ahead))
                end
                if distance(n.actor.position,jump.takeoff)<=0.5 then journal("walk",what); atEdge(); release(); return end
                local walkRoute=jump.walk
                order(walkRoute,walkRoute.destination or jump.takeoff,function(ok,stop,reason,leg,number)
                    what.metres=walkRoute.cost and math.floor(walkRoute.cost+0.5) or nil; what.leg=leg
                    if not ok then what.route="refused" end
                    journal("walk",what)
                    if ok then
                        if n.walkWatch then journal("arrive",{target=n.walkWatch.target,quest=n.walkWatch.quest,result="replaced"}) end
                        followed()
                        n.walkWatch={target=what.target,quest=what.quest,goal=aim,goalNear=near,named=item~=nil,position=copy(stop),started=host.time(),expect=walkRoute.cost,
                            still=host.time(),last=copy(n.actor.position),final=leg and copy(walkRoute.destination or jump.takeoff) or nil,
                            legs=leg and 1 or nil,server=number,jump=atEdge,takeoff=copy(jump.takeoff)}
                        speak(F("JumpOnWay","The way needs a jump of %s; walking to the edge, %s",length(jump.gap),length(walkRoute.cost or 0)))
                    else refused(reason) end
                end)
                release(); return
            end
        end
        -- There already (host.path's `here`), or as near an object as its approach would bring the
        -- character: another walk would only go round it to the other side (live 2026-12-25, the
        -- transponder, until the turn's movement was gone). An order given before still ends here.
        local spot=fresh and fresh.position or ground
        local stay=route and route.reached and route.here
        if route and route.reached and not stay and fresh and fresh.entity and route.destination then
            local off,ends=distance(n.actor.position,spot),distance(route.destination,spot)
            stay=off<BESIDE and ends<=APPROACH and ends>off-BESIDE_GAIN
        end
        if stay then
            what.route="here"; journal("walk",what)
            if n.walkWatch then journal("arrive",{target=n.walkWatch.target,quest=n.walkWatch.quest,result="replaced"}); n.walkWatch=nil end
            if item and item.placeRow and not item.entrance and host.placeVisited then host.placeVisited(item.id); n.lastScan=-math.huge end
            if use then n.useOnArrival=use; purpose.used=true; release(); useOnArrival(); return
            elseif exitPassage then usePassage(exitPassage)
            elseif item and item.entrance and item.passage and not n.actor.combat and (passageChain or 0)<MAX_PASSAGES then
                usePassage({id=item.passage,name=host.passageName and host.passageName(item.passage),
                    position=copy(item.position),count=(passageChain or 0)+1,item=item,guide=guide})
            elseif questThing(item) then speak(T("ArrivedActsOnIt","Arrived; the target is near, Enter acts on it"))
            elseif item and item.id~=n.actor.id then
                speak(item.name..", "..hereText(route,spot)..", "..spatial(spot,n.actor.position))
            else speak(T("AlreadyThere","already there")) end
            release(); return
        end
        if not route or not route.reached then
            local goal=fresh and fresh.position or ground
            local hop,left=hopToward(goal)
            -- A hop that gets no closer ends the walk: round and round a wall is no way.
            if hop and chain and left>chain.left-HOP_GAIN then hop=nil end
            if not hop then
                n.useOnArrival=nil
                if jumpLimited or jumps>=MAX_JUMPS then
                    what.route="jumpLimit"; journal("walk",what)
                    speak(T("JumpSearchLimit","Jump search limit reached")); return
                end
                what.route="noRoute"; what.hops=chain and chain.count or nil; journal("walk",what)
                speak((guide or target~=nil) and T("GuideNoRoute", "No route toward the target") or T("NoPathToCursor", "No path to cursor")); return
            end
            route,hopLeft=hop,left
            ground=hop.destination
        end
        -- The end of the game's own route, for the cursor's spot too: the cursor's point can lie
        -- above the walkable ground (live 2026-12-19: 0.5 m over a plank, the game took the order
        -- and the character never moved, twice; every walk to a point of the route went).
        if not hopLeft and (fresh or near or route.reached and route.destination) then ground=route.destination or ground end
        if not ground then what.route="noRoute"; journal("walk",what); speak(T("NoPathToCursor", "No path to cursor")); return end
        -- In a fight the move is the game's own click on the ground (host.combatMove): the
        -- controller order is refused there. The ground is the end of the game's own route.
        local function begun(ok,stop,reason,leg,number)
            what.route=ok and (hopLeft and "hop" or "reached") or "refused"; what.metres=route.cost and math.floor(route.cost+0.5) or nil
            what.left=hopLeft and math.floor(hopLeft+0.5) or nil; what.leg=leg
            -- A hazard the game's route crosses (fire, acid, a poison cloud on explored ground) is
            -- said with the start, as a sighted player sees the path run through it.
            local hazard=ok and host.hazardOnRoute and host.hazardOnRoute(route.nodes,n.actor.position)
            local onWay=hazardPart(hazard)..(ok and passagePart(route) or "")
            if hazard then what.hazard=hazard.name; what.hazardEnds=hazard.ends end
            journal("walk",what)
            -- Watched in tick until the party gets there, stops short, or a minute and a half passes.
            -- A walk in legs goes on from each leg's end to the end of the route (watchWalk).
            if ok then
                if n.walkWatch then journal("arrive",{target=n.walkWatch.target,quest=n.walkWatch.quest,result="replaced"}) end
                followed()
                n.walkWatch={target=what.target,quest=what.quest,goal=aim,goalNear=near,named=item~=nil,position=copy(stop),started=host.time(),expect=route.cost,
                    still=host.time(),last=copy(n.actor.position),final=leg and copy(ground) or nil,legs=leg and 1 or nil,server=number,guide=guide,
                    -- A place, a way or a quest's target is used by getting there: said for Enter too.
                    marker=item and item.marker or nil,item=item,
                    -- Ordered once more, should the character stand still on the way (watchWalk).
                    again={count=0},
                    underFire=n.lastDanger~=nil and host.time()-n.lastDanger<DANGER_CALM or nil}
                -- Part of the way: at its end the walk is asked again from there, toward the same
                -- target (live 2026-12-12: one hop of 30 m, then silence with 267 m to go).
                -- Getting to a place's point counts it as stood in (host.placeVisited).
                if item and item.placeRow and not item.entrance and not hopLeft then n.walkWatch.place=item.id end
                -- An unexplored place's entrance row (another island): the passage there is used on
                -- arrival as any other on the way, and the walk goes on to the place.
                if item and item.entrance and item.passage and not hopLeft and (passageChain or 0)<MAX_PASSAGES then
                    n.walkWatch.passage={id=item.passage,name=host.passageName and host.passageName(item.passage),
                        position=copy(item.position),count=(passageChain or 0)+1,item=item,guide=guide}
                elseif exitPassage and not hopLeft then n.walkWatch.passage=exitPassage end
                if hopLeft and (chain and chain.count or 0)<HOP_CHAIN then
                    -- The walk's own goal (aim), not the hop's end: a walk to the cursor took the hop's
                    -- end for its goal, "arrived" there and stood (live 2026-12-14, 88 m short).
                    n.walkWatch.hop={item=item or {name=what.target,position=copy(aim)},
                        guide=guide or item==nil,left=hopLeft,count=(chain and chain.count or 0)+1,
                        jumps=jumpChain and {count=jumps,previous=jumpChain.previous}}
                end
            end
            if ok and hopLeft then speak(F("MovingToward", "Moving toward it; %s left after this", length(hopLeft))..onWay)
            elseif ok and route.approach and distance(ground,aim)>1 then
                speak(F("MovingNearTarget", "Moving to the nearest reachable spot, %s from the target",
                    length(distance(ground,aim)))..onWay)
            elseif ok then speak(T("Moving", "Moving")..onWay)
            else refused(reason) end
        end
        if n.actor.combat and host.combatMove then begun(host.combatMove(n.actor,ground),ground)
        else order(route,ground,begun) end
        release()
    end
    -- The walk's searches run over several frames when there are many (host.inSteps). Meanwhile
    -- everything else goes on, but the walk's own order of things stays as if it had been done at once:
    -- a key can interrupt the search for a jump (finishSearch), an earlier walk is not
    -- followed further (tick), and another character, another level, a fight beginning or a page
    -- opening ends the search with no walk.
    local function walk(target,guide,use)
        -- Keep the interaction with this search until it finishes. If the search is
        -- cancelled or finds no route, an older walk must never inherit the use.
        if n.hopChain or n.passageChain or n.jumpChain then use=n.useOnArrival end
        local purpose={use=use}; n.walkFor=purpose
        n.useOnArrival=nil
        local search={combat=n.actor.combat,actor=n.actor.id}
        local function run()
            if not use then return walkNow(target,guide,search) end
            local previousWalk,jump,passage,retry=n.walkWatch,n.jumpWatch,n.passageWatch,n.passageRetry
            n.asking=nil
            walkNow(target,guide,search)
            -- A server order can still be waiting for its answer. A refusal clears
            -- the use just as it does for an order given in the key's own frame.
            if purpose.used then return end -- there already: used at once
            if n.asking or (n.walkWatch and n.walkWatch~=previousWalk) or (n.jumpWatch and n.jumpWatch~=jump)
                or (n.passageWatch and n.passageWatch~=passage) or (n.passageRetry and n.passageRetry~=retry) then
                n.useOnArrival=use
            end
        end
        if not host.inSteps then return run() end
        search.step=host.inSteps(run)
        n.search=nil
        if not search.step() then n.search=search end
    end
    -- said: that there will be no walk, where nothing else tells.
    local function dropSearch(said)
        if not n.search then return end
        n.search=nil
        if said then speak(walkRefused(),false) end
    end
    local function advanceSearch(whole)
        local s=n.search
        if not s then return end
        if n.actor.id~=s.actor then dropSearch(); return end
        if n.actor.combat and not s.combat then dropSearch(true); return end
        -- Cleared first: an error in the search ends it, as one in the key's own frame did.
        n.search=nil
        if not s.step(whole) then n.search=s end
    end
    -- A new command interrupts a long jump search. Finishing it in one frame could
    -- freeze the controls for seconds and start a jump after the player moved on.
    local function finishSearch()
        if not n.search then return end
        if n.search.jumping then
            dropSearch()
            speak(T("WalkStopped","Stopped"),false)
        else
            n.search.interrupted=true
            advanceSearch(true)
        end
    end
    -- At a passage on the way (walk above): with the setting on, the game's own use of it, as
    -- I on it (host.actChecked: the game's reason when it will not), then watchPassage waits
    -- for the party to come out on the far side and walks on toward the same target. Off, or
    -- when the passage cannot be found in the world: where it is and how to go through. An exit
    -- that is the target itself (Enter on it) is used with the setting off too.
    local function lockedText(p)
        return p.name and F("PassageLockedNamed","At %s on the way; it is locked: a key or picking the lock opens it, Enter acts on it",p.name)
            or T("PassageLocked","At the passage on the way; it is locked: a key or picking the lock opens it, Enter acts on it")
    end
    function usePassage(p)
        -- Locked: the opening is the player's (a key, picking the lock, I on it), as at a shut door.
        if host.passageLocked and host.passageLocked(p.id) then speak(lockedText(p)); return end
        local thing=p.id and host.resolve(p.id,n.actor)
        -- An exit that is the walk's own target (final: Enter on it) is gone through whatever
        -- the setting: the setting is for passages on the way to another target.
        local use=n.config.usePassages or p.final
        -- Right after a reload or an arrival the scan may not have the passage yet, nor its lock
        -- (live 2026-12-13: at the first tick the doors beside Tav were not resolved, a few
        -- seconds later resolved and locked): looked for until it is there.
        if use and not (thing and thing.entity) then
            local now=host.time()
            p.lookUntil=p.lookUntil or now+PASSAGE_FIND
            if now<p.lookUntil then n.passageRetry={passage=p,due=now+PASSAGE_LOOK}; return end
        end
        -- The exit itself not found in the world: Enter on it again would only say this again.
        if p.final and not (thing and thing.entity) then speak(T("InteractionUnavailable", "Interaction unavailable")); return end
        if not use or not (thing and thing.entity) then
            speak(p.name and F("AtPassageNamed","At %s on the way; V lists it, Enter goes through",p.name)
                or T("AtPassage","At the passage on the way; V lists it, Enter goes through"))
            return
        end
        local function said(ok,reason)
            if not ok then n.passageWatch=nil; speak(reason or T("InteractionUnavailable", "Interaction unavailable")); return end
            speak(p.name and F("GoingThroughPassageNamed","Going through %s",p.name) or T("GoingThroughPassage","Going through the passage"))
        end
        local now=host.time()
        n.passageWatch={from=copy(n.actor.position),last=copy(n.actor.position),at=now,item=p.item,guide=p.guide,count=p.count,passage=p,
            selected=p.item~=nil and p.item.id~=nil and n.selected==p.item.id or nil}
        journal("passage",{target=p.item and p.item.name,passage=p.id,count=p.count})
        -- The game's own no (locked, the character too big) ends the wait for the far side at once.
        local waiting=n.passageWatch
        local function heard(result) if result~="done" then waiting.refused=result end end
        if host.actChecked then host.actChecked(n.actor,thing.position,thing.entity,said,heard)
        else said(host.act(n.actor,thing.position,thing.entity,false)) end
    end
    -- The party came out on the far side when the character's position jumps (a passage moves
    -- it at once, often hundreds of metres in the level's coordinates). Then, once a scan has
    -- run there, the same walk again toward the same target, found afresh in the list (an
    -- unexplored place's row moves from its entrance to the place). No jump within
    -- PASSAGE_WAIT seconds: the passage did not take the party.
    local function watchPassage(now)
        local retry=n.passageRetry
        if retry and now>=retry.due then n.passageRetry=nil; if n.actor and not n.actor.combat then usePassage(retry.passage) end end
        local pw=n.passageWatch
        if not pw or not n.actor then return end
        if n.actor.combat then n.passageWatch=nil; return end
        local here=n.actor.position
        if not pw.jumped then
            if distance(here,pw.last)>PASSAGE_JUMP then pw.jumped=now; n.lastScan=-math.huge
            elseif pw.refused or now-pw.at>PASSAGE_WAIT then
                n.passageWatch=nil
                journal("arrive",{target=pw.item and pw.item.name,result="passageNotTaken",refused=pw.refused})
                -- Its state may have come since (a lock found on trying it).
                speak(pw.passage and (pw.refused=="locked" or host.passageLocked and host.passageLocked(pw.passage.id)) and lockedText(pw.passage)
                    or T("PassageNotTaken","The passage did not take the party"))
                return
            end
            pw.last=copy(here)
            return
        end
        if now-pw.jumped<PASSAGE_SETTLE or not (n.lastScan>pw.jumped) then return end
        n.passageWatch=nil
        -- An exit used as the walk's target: crossing it is the end, the game names the place.
        if pw.passage and pw.passage.final then journal("arrive",{target=pw.passage.name,result="passageCrossed",passages=pw.count}); return end
        local item=pw.item
        if item and item.id then
            local found
            for _,it in ipairs(n.items) do if it.id==item.id then found=it; break end end
            -- The place set out for, its row gone because the party now stands in it or it is
            -- explored (a cave entrance leads into the cave's own place): arrived. The fallbacks
            -- below took the next door's row and walked on through a second hatch to a place not
            -- chosen, unsaid (review of #8, 2026-12-21).
            local place=item.placeId or (item.placeRow and item.id) or nil
            if not found and place and host.placeExplored and host.placeExplored(place,n.actor.position) then
                journal("arrive",{target=item.name,result="placeReached",passages=pw.count})
                if host.placeVisited then host.placeVisited(place); n.lastScan=-math.huge end
                speak(T("GuideArrived", "Arrived; the target is near"))
                return
            end
            -- A door's row of unexplored places (host.unexploredPlaces) is gone on the far side,
            -- where each place has its own row: its first place, else of the others behind it the
            -- one nearest the cursor. A row the player had selected stays selected under its new id.
            if not found and item.places then
                for _,it in ipairs(n.items) do if it.id==item.placeId then found=it; break end end
                -- A place behind two doors in a row (a cellar room entered from a cave): past the
                -- first, its row is the second door's, which holds the place among its own. That row
                -- comes before the other places behind the first door, and takes the place set out
                -- for as its first, so the walk through the second door ends there too (review of
                -- #8, 2026-12-20: it stopped with "Unexplored or blocked" or went back and forth).
                if not found then for _,it in ipairs(n.items) do if it.places and it.places[item.placeId] then found=it; break end end end
                if not found then for _,it in ipairs(n.items) do if item.places[it.id] then found=it; break end end end
                -- Failing those, a door's row holding one of the others behind the first door.
                if not found then for _,it in ipairs(n.items) do
                    if it.places then for id in pairs(it.places) do if item.places[id] then found=it; break end end end
                    if found then break end
                end end
                if found and found.places and found.places[item.placeId] then found.placeId=item.placeId end
                if found and pw.selected and (n.selected==nil or n.selected==item.id) then
                    for i,id in ipairs(n.tour or {}) do if id==item.id then n.tour[i]=found.id end end
                    n.selected=found.id; n.tourAnchor=found.id
                end
            end
            item=found or item
        end
        journal("arrive",{target=item and item.name,result="passageCrossed",passages=pw.count})
        n.passageChain=pw.count
        walk(item,pw.guide)
        n.passageChain=nil
    end
    -- The walk's own jump (atEdge in walk): landed once the character stands within JUMP_LANDED
    -- m of the landing for JUMP_STILL s; then, once a scan has run there, the same walk again
    -- toward the same target. No landing within JUMP_WAIT s: the jump was not made, and the
    -- landing stays under the cursor for the player's own.
    local function watchJump(now)
        local jw=n.jumpWatch
        if not jw or not n.actor then return end
        if n.actor.combat then n.jumpWatch=nil; n.useOnArrival=nil; return end
        local here=n.actor.position
        if not jw.landed then
            local near=distance(here,jw.landing)<=JUMP_LANDED
            if near and jw.last and distance(here,jw.last)<0.2 then
                jw.stillSince=jw.stillSince or now
                if now-jw.stillSince>=JUMP_STILL then jw.landed=now; n.lastScan=-math.huge end
            else jw.stillSince=nil end
            jw.last=copy(here)
            if not jw.landed and now-jw.at>JUMP_WAIT then
                n.jumpWatch=nil; n.useOnArrival=nil; ontoLanding(jw.landing)
                journal("arrive",{target=jw.item and jw.item.name,result="jumpNotMade"})
                speak(F("JumpNotMade","The jump was not made; the landing is under the cursor. Ctrl+%s readies the jump, Enter jumps",gameKey("Z")))
            end
            return
        end
        if now-jw.landed<JUMP_SETTLE or not (n.lastScan>jw.landed) then return end
        n.jumpWatch=nil
        local item=jw.item
        if item and item.id then
            for _,it in ipairs(n.items) do if it.id==item.id then item=it; break end end
        end
        journal("arrive",{target=item and item.name,result="jumped",jumps=jw.count})
        n.jumpChain={count=jw.count,via=jw.via,previous=jw.previous,next=jw.next}
        walk(item,jw.guide)
        n.jumpChain=nil
    end
    -- How a watched walk ended: within 2 m of the destination (0.5 m for a jump), or standing still
    -- anywhere else (stopped): WALK_OVER s once the game runs no walk any more (host.walkEnded),
    -- and WALK_STUCK s while the game still says it walks (a door opening, an autosave). A walk that
    -- gets on has no time limit. A leg the server walks is over when the game says so
    -- (host.legEnded), which is never that it arrived: the place tells that. Being near its end is
    -- not its end: a leg ordered then waits behind it (seven in 0.31 s, 2026-12-26). WALK_UNKNOWN
    -- s of standing is the exit for a word that never comes.
    local WALK_OVER,WALK_UNKNOWN,WALK_STUCK=1,4,10
    -- The game gives a walk up now and then, on level ground with the way open: 4 of 27 on 28 December
    -- 2026, with 59, 41, 17 and 2 m to go, and the same order again went on. So a walk that stopped more
    -- than STOPPED_SHORT m from its goal is ordered again, AGAIN_MAX times at most, each time only when
    -- the last one gained AGAIN_GAIN m, and not after a screen, a dialogue or harm on the way: then
    -- going on is the player's to say.
    local STOPPED_SHORT,AGAIN_MAX,AGAIN_GAIN=3,3,3
    -- Something seen earlier that the party now stands before: in sight again, so Enter acts on it.
    local function seenAgain(item)
        if not (item and item.remembered and item.id) then return false end
        local fresh=host.resolve(item.id,n.actor)
        return fresh~=nil and fresh.entity~=nil and fresh.visible==true and not fresh.remembered
            and not (host.hasUse and not host.hasUse(fresh))
    end
    -- The way to the same spot again, from where the character stands: to the spot itself and not to
    -- the thing asked for by name, which may lie elsewhere by now (a room's exit is another point from
    -- the other side, and the character walked back to where it had come from, live 2026-12-28).
    -- True when it is on its way again.
    local function goOn(w,here)
        local g=w.again
        local to=w.final or w.position
        local left=distance(here,to)
        if not g or g.count>=AGAIN_MAX or left<=STOPPED_SHORT or (g.left and g.left-left<AGAIN_GAIN) then return false end
        g.left=left; g.count=g.count+1
        local route=reach(here,to,n.actor.entity,nil,1)
        if not (route and route.reached and route.destination) or left-distance(route.destination,to)<1 then return false end
        order(route,route.destination,function(ok,stop,_,leg,number)
            journal("leg",{target=w.target,quest=w.quest,leg=leg,again=g.count,ok=ok and true or false,left=math.floor(left+0.5)})
            -- Nobody takes it: the next look says that the walk stopped, and where.
            if not ok then g.count=AGAIN_MAX; return end
            local at=host.time()
            w.final=leg and copy(route.destination) or nil; w.legs=leg and (w.legs or 0)+1 or w.legs
            w.position=copy(stop); w.server=number; w.started=at; w.still=at; w.last=copy(here); w.expect,w.walked,w.prev=nil,nil,nil
        end)
        return true
    end
    local function watchWalk(now)
        local w=n.walkWatch
        -- While the server is asked for the walk or its next leg there is nothing to judge yet.
        if not w or not n.actor or n.asking then return end
        local here=n.actor.position
        -- In someone else's turn the character walks no more, and what was left of its way is no news.
        local turn=n.actor.combat and combat and combat.state
        if turn and turn.inCombat and not turn.myTurn then endWatch("turnOver"); return end
        local ended=w.server and host.legEnded and host.legEnded(w.server) or nil
        if ended and (ended.how=="combat" or w.jump and ended.how=="cancelled") then
            n.walkWatch=nil; n.useOnArrival=nil
            journal("arrive",{target=w.target,quest=w.quest,result=ended.how,legs=w.legs})
            return
        end
        -- The server's place of the character then; the client's is some frames behind.
        if ended and ended.position then here=copy(ended.position) end
        -- Where the character stood when the walk was given (w.last, on the first look).
        w.origin=w.origin or copy(w.last)
        local left=distance(here,w.position)
        local result
        -- How far the character has gone since the walk began, against the route's length.
        if w.expect then
            w.walked=(w.walked or 0)+(w.prev and distance(here,w.prev) or 0); w.prev=copy(here)
            if w.walked>w.expect*DETOUR_FACTOR+DETOUR_SLACK and left>2 and not n.actor.combat then
                local target=w.final or w.position
                local route=reach(here,target,n.actor.entity,nil,1)
                local pick=route and route.reached and route.nodes and farthest(route.nodes,here,SHORT_LEG)
                journal("detour",{target=w.target,walked=math.floor(w.walked+0.5),expected=math.floor(w.expect+0.5),
                    left=math.floor(distance(here,target)+0.5),rerouted=pick~=nil})
                w.expect=nil
                if pick and distance(pick,here)>1 and host.act(n.actor,pick,nil,true) then
                    w.final=copy(target); w.short=true; w.legs=(w.legs or 0)+1; w.server=nil
                    w.position=copy(pick); w.started=now; w.still=now; w.last=copy(here)
                    return
                end
            end
        end
        -- A jump needs a closer approach than an ordinary walk.
        local tolerance=w.jump and not w.final and 0.5 or 2
        if ended then result=left<=tolerance and "arrived" or "stopped"
        elseif left<=tolerance and not w.server then result="arrived"
        elseif distance(here,w.last)>0.2 then w.still=now; w.last=copy(here)
        elseif w.server then
            if now-w.still>=WALK_UNKNOWN then result=left<=tolerance and "arrived" or "stopped" end
        else
            local over=host.walkEnded and host.walkEnded(n.actor)
            if now-w.still>=(over and WALK_OVER or over==false and WALK_STUCK or WALK_UNKNOWN) then result="stopped" end
        end
        -- Where the game went by itself (interact) it stands as near as it comes, below someone who hangs higher up.
        if result=="stopped" and w.approach and left<=APPROACH then result="arrived" end
        -- Stopped on the way: the same way again from here. Not a hop, which goes on by itself below, nor
        -- beside the passage the walk was for.
        if result=="stopped" and not w.hop and not n.actor.combat
            and not (w.passage and distance(here,w.passage.position)<=PASSAGE_NEAR) and goOn(w,here) then return end
        -- The next leg: a fresh route from here to the end, ordered the same way. Not in a fight
        -- (the fight's own moves take over) and not past 60 legs.
        if result=="arrived" and w.final and distance(here,w.final)>2.5 then
            local route=not n.actor.combat and w.legs<60 and reach(here,w.final,n.actor.entity,nil,1)
            local function nextLeg(ok,stop,_,leg,number)
                local at=host.time()
                if ok then
                    w.legs=w.legs+1; w.position=copy(stop); w.started=at; w.still=at; w.last=copy(here); w.server=number
                    journal("leg",{target=w.target,quest=w.quest,leg=leg,legs=w.legs,left=math.floor(distance(here,w.final)+0.5)})
                    return
                end
                n.walkWatch=nil; n.useOnArrival=nil
                if not n.actor.combat then speak(T("GuideNoRoute", "No route toward the target")) end
                journal("arrive",{target=w.target,quest=w.quest,result=n.actor.combat and "combat" or "legRefused",
                    left=math.floor(distance(here,w.final)+0.5),legs=w.legs})
            end
            -- After a detour, legs to the points of the mod's own route.
            local pick=w.short and route and route.reached and route.nodes and farthest(route.nodes,here,SHORT_LEG)
            if pick and distance(pick,w.final)>2.5 and distance(pick,here)>1 then
                nextLeg(host.act(n.actor,pick,nil,true),copy(pick),nil,"short")
            elseif route and route.reached then order(route,route.destination or w.final,nextLeg)
            else nextLeg(false) end
            return
        elseif result=="stopped" and w.hop and not n.actor.combat then
            -- A hop that stood still on the way (live 2026-12-14: 26 m short of a 54 m hop's end,
            -- and silence): the same walk again from here, which must end nearer the goal than
            -- the character stands now, as any next hop must.
            n.walkWatch=nil
            local goal=w.hop.item and w.hop.item.position
            journal("arrive",{target=w.target,quest=w.quest,result="hopStalled",left=math.floor(left+0.5),legs=w.legs,hops=w.hop.count})
            n.hopChain={left=goal and distance(here,goal) or w.hop.left,count=w.hop.count,jumps=w.hop.jumps}
            walk(w.hop.item,w.hop.guide)
            n.hopChain=nil
            return
        elseif result=="arrived" and w.hop and not n.actor.combat then
            -- The end of a hop: the same walk again from here (a route now, a door, a jump or
            -- the next hop), which says what it does.
            n.walkWatch=nil
            journal("arrive",{target=w.target,quest=w.quest,result="hop",left=math.floor(left+0.5),legs=w.legs,hops=w.hop.count})
            n.hopChain={left=w.hop.left,count=w.hop.count,jumps=w.hop.jumps}
            walk(w.hop.item,w.hop.guide)
            n.hopChain=nil
            return
        elseif w.passage and result then
            -- The game's approach to the passage item stops a few metres from it (live
            -- 2026-12-13: 3.9 m from the crevice's portal end, and the walk ended silently), so
            -- anywhere within PASSAGE_NEAR is there: its use walks the rest itself.
            n.walkWatch=nil
            journal("arrive",{target=w.target,quest=w.quest,result="passage",legs=w.legs,left=math.floor(distance(here,w.passage.position)+0.5)})
            if distance(here,w.passage.position)<=PASSAGE_NEAR then usePassage(w.passage)
            else speak(T("GuideNoRoute", "No route toward the target")) end
            return
        elseif w.jump and result then
            -- A short server leg can finish near its end but still short of the takeoff.
            left=distance(here,w.takeoff)
            if result=="arrived" and left<=0.5 then w.jump()
            else
                result="stopped"
                speak(F("JumpApproachStopped","Stopped %s short of the jump point",length(left)))
                n.useOnArrival=nil
            end
        elseif result=="arrived" and w.door then
            n.useOnArrival=nil
            speak(F("AtShutDoor", "At the shut door; %s selects it, %s acts on it", n.keysFor("objects"), n.keysFor("interactCursor")),false)
        -- The use that waits for the walk's end speaks for itself.
        elseif result=="arrived" and n.useOnArrival then
        elseif result=="arrived" and (questThing(w.item) or seenAgain(w.item)) then speak(T("ArrivedActsOnIt","Arrived; the target is near, Enter acts on it"),false)
        elseif result=="arrived" and (w.guide or w.marker) then speak(T("GuideArrived", "Arrived; the target is near"),false)
        -- Every walk out of a fight has a word at its end: the player waited 11 to 21 s for one, six
        -- times on 28 December 2026.
        elseif result=="arrived" and not n.actor.combat then speak(T("WalkArrived","Arrived"),false) end
        -- Stood still from the start: the game took the order and did nothing with it. Said, so
        -- a walk never ends in silence (the use waiting for its end goes with it).
        if not w.jump and result=="stopped" and distance(here,w.origin)<0.5 then
            result="notStarted"; n.useOnArrival=nil
            speak(T("WalkNotStarted", "The walk did not start"),false)
        end
        -- Stopped on the way, it says so and how far is left; the use at its end, if one waits,
        -- is still tried and speaks for itself. In a fight the plan has said what is left.
        local short=not w.jump and result=="stopped" and not n.actor.combat
            and F("WalkStoppedShort", "The walk stopped, %s to go", length(distance(here,w.final or w.position))) or nil
        if short and not n.useOnArrival then speak(short,false) end
        if result then
            n.walkWatch=nil
            if result=="arrived" and w.place and host.placeVisited then host.placeVisited(w.place); n.lastScan=-math.huge end
            journal("arrive",{target=w.target,quest=w.quest,result=result,left=math.floor(left+0.5),legs=w.legs})
            -- Enter's walk ends in the use (useOnArrival), unless the walk goes on by a jump or
            -- a passage, which keep it for their own end.
            if not (n.jumpWatch or n.passageWatch or n.passageRetry) then
                if result=="arrived" or result=="stopped" then useOnArrival(short) else n.useOnArrival=nil end
            end
        end
    end
    -- Harm or a check out of a fight (a11y-combat): a walk the mod started in calm stops where
    -- the character stands, as a sighted player stops on seeing flames or a warning. A walk
    -- started within DANGER_CALM seconds of harm is the player getting away and goes on.
    function n.danger(now)
        now=now or host.time()
        local w=n.walkWatch
        -- A walk still searching its way begins no more, by the same rule.
        local dropped=n.search~=nil and (n.lastDanger==nil or now-n.lastDanger>=DANGER_CALM)
        if dropped then dropSearch() end
        n.lastDanger=now
        if not w or w.underFire or not n.actor or n.actor.combat then return dropped end
        n.walkWatch=nil; n.useOnArrival=nil; n.asking=nil
        journal("arrive",{target=w.target,quest=w.quest,result="danger",legs=w.legs})
        if host.walkStop then host.walkStop(n.actor) end
        host.act(n.actor,copy(n.actor.position),nil,true)
        return true
    end
    -- The scanner's place for what a log line begins with (the attacker in "X shoots Y"):
    -- the longest name of a listed thing that the line starts with, nearest to the character.
    function n.whereIs(line)
        if type(line)~="string" or not n.actor then return nil end
        local best
        for _,item in ipairs(n.items) do
            local name=item.name
            if type(name)=="string" and #name>1 and item.position and line:sub(1,#name)==name then
                local d=distance(item.position,n.actor.position)
                if not best or #name>#best.name or #name==#best.name and d<best.d then best={name=name,d=d,item=item} end
            end
        end
        return best and (best.name..", "..spatial(best.item.position,n.actor.position)) or nil
    end
    -- Where the character can stand at a point of a route, and what it costs to get there.
    local function groundAt(point)
        local a=n.actor; if not a then return nil end
        local r=host.path(a.position,point,a.entity,nil,1.5)
        if r and r.reached and r.destination then return copy(r.destination),r.cost end
    end
    -- What a fight's route costs against what is left, and the hazard it meets.
    local function costText(route)
        local hazard=host.hazardOnRoute and host.hazardOnRoute(route.nodes,n.actor.position)
        return T("PathLength", "Path length")..", "..length(route.length or route.cost)
            ..(route.length and route.cost>route.length+0.05 and ", "..F("PathCosts","costs %s",length(route.cost)) or "")
            ..movementPart(route)
            ..hazardPart(hazard)..dropPart(route)
    end
    -- The game's warning for the part of a way this turn's movement covers (a11y-combat watchWalk).
    -- asking: Enter's question stands, and its "press again" comes after the warning.
    local function watchRoute(route,to,asking)
        if not (combat and combat.watchWalk) then return end
        if not (route and route.reached) then if asking then combat.watchWalk(nil,true) end return end
        local left=n.actor.movement
        if left and route.cost>left+0.05 then
            to=combat.partialPoint and combat.partialPoint(route,{from=copy(n.actor.position),ground=groundAt},left)
        end
        if to or asking then combat.watchWalk(to,asking) end
    end
    -- Enter on something the world itself uses or goes to in a fight (a door, a person, a way out,
    -- bare ground): what it is and what the way costs first, the same press again does it.
    local function fightAsk(name,id,point,entity,near)
        if not n.actor.combat or not (combat and combat.confirm) then return true end
        local route
        local go=combat.confirm("go "..id,function()
            route=point and reach(n.actor.position,point,n.actor.entity,entity,near)
            return name..", "..(route and route.reached and costText(route) or T("NoRoute", "no route"))
        end,nil,true)
        if not go then watchRoute(route,route and route.destination or point,true) end
        return go
    end
    -- An action used (a11y-combat, c.used) is a new order: the walk under way and the use at its
    -- end go with it, as a sighted player's click replaces the walk. The character stood still
    -- after the spell, that counted as the walk's end, and four seconds later it set off for the
    -- chest again (review of #17, 2026-12-22). Readying one changes nothing: it can be aimed on
    -- the way. The jump a walk waits for the player to make keeps the walk's rest.
    if combat then
        function combat.asks() return n.config.confirmBattle end
        function combat.used(jump)
            if jump and n.jumpWatch then return end
            dropSearch()
            local w=n.walkWatch
            n.walkWatch=nil; n.jumpWatch=nil; n.passageWatch=nil; n.passageRetry=nil; n.useOnArrival=nil; n.asking=nil
            if w then journal("arrive",{target=w.target,quest=w.quest,result="actionUsed",legs=w.legs}) end
        end
    end
    -- Shift+Backspace: stop a walk. The game's own move order to where the character stands now,
    -- as a player clicks at their feet; a walk in legs goes no further.
    local function stopWalk()
        local w=n.walkWatch or n.jumpWatch
        n.walkWatch=nil; n.jumpWatch=nil; n.useOnArrival=nil; n.asking=nil; dropSearch()
        if combat and combat.cancelAuto then combat.cancelAuto() end
        if w then journal("arrive",{target=w.target,quest=w.quest,result="stoppedByPlayer",legs=w.legs}) end
        if not n.actor or n.actor.combat then speak(T("MovementUnavailable", "Movement unavailable")); return end
        -- A server leg stops on the server; a controller walk by an order at the character's feet.
        -- When the controller takes no order, the server's answer says whether it stopped.
        local function said(ok) speak(ok and T("WalkStopped", "Stopped") or T("MovementUnavailable", "Movement unavailable")) end
        local server=host.walkStop and ask(function(heard) return host.walkStop(n.actor,heard) end,said)
        local ok=host.act(n.actor,copy(n.actor.position),nil,true)
        if ok or not server then n.asking=nil; said(ok) end
        release()
    end
    -- Delete: the selected quest's target (or the selected object), walked to on
    -- the game's route: to it, to the walkable ground nearest it, or part of the way.
    local function guideWalk()
        local item=selected()
        if not item then speak(T("NothingSelected", "Nothing selected")); return end
        if item.questRow then
            local row=item
            item=activeTarget(item)
            if not item then speak(noTargetText(row)); return end
        end
        if item.travel then speak(F("QuestFastTravelHow", "Open the map with Ctrl+%s and travel to this waypoint", gameKey("M"))); return end
        return walk(item,true)
    end
    -- End: how far is left (the player's wish, 2026-12-13: while walking on, nothing
    -- said whether the target came closer, and the scanner measures from the cursor, which
    -- stays where it was). During a walk its target, else the selected object: the game's
    -- route from the character now, then the direction and straight distance from it.
    local function howFar()
        if not n.actor then speak(T("MovementUnavailable", "Movement unavailable")); return end
        local w=n.walkWatch
        local name,point,near
        if w and w.goal then
            name,point,near=w.named and w.target or nil,w.goal,w.goalNear
        else
            local item=activeTarget(selected())
            if not item or not item.position then speak(T("NothingSelected", "Nothing selected")); return end
            name,point,near=item.name,item.position,item.near
        end
        local route=routeText({position=point,near=near}):gsub("^, ","")
        local text=route..", "..spatial(point,n.actor.position)
        speak(name and (name..", "..text) or text)
    end
    local function interact(item)
        if not item then speak(T("NothingUnderTheCursor", "Nothing under the cursor")); return end
        -- A quest row is acted on through the target it stands for: going there.
        if item.questRow then
            local row=item
            item=activeTarget(item)
            if not item then speak(noTargetText(row)); return end
        end
        -- A shrine on another level is reached by the map's fast travel, not by walking.
        if item.travel then speak(F("QuestFastTravelHow", "Open the map with Ctrl+%s and travel to this waypoint", gameKey("M"))); return end
        -- There is nothing to use at an opening or a room exit; acting on it means going there. A
        -- quest target in sight is the object it stands for: acted on as a click on it does.
        local thing=questThing(item)
        if (item.marker or item.nearbyPlace) and not thing then return walk(item) end
        -- Resolve the entity, visibility and position again immediately before acting.
        local fresh=thing or host.resolve(item.id,n.actor)
        if not fresh or fresh.visible~=true then speak(T("TargetNoLongerAvailable", "Target no longer available")); return end
        -- The character itself is nothing to act on; the game only made it stand, and "Interacting with
        -- Myrana" was said (2026-12-27).
        if fresh.id~=nil and fresh.id==n.actor.id then speak(T("InteractionUnavailable", "Interaction unavailable")); return end
        local function said(ok,reason,walks)
            -- What the character does from now on is this.
            if ok then endWatch("replaced") end
            -- The game walks there itself: the keyboard's camera follows, as for the mod's walk.
            if ok and n.actor and not n.actor.combat then n.followWalk=true end
            if ok and walks and n.actor then
                -- The game has no use for it and only walks there (host.actChecked).
                local now=host.time()
                n.walkWatch={target=fresh.name,goal=copy(fresh.position),named=true,position=copy(fresh.position),started=now,
                    still=now,last=copy(n.actor.position),approach=true}
                speak(F("CombatWalkingTo","Walking to %s",fresh.name)); return
            end
            speak(ok and (fresh.entity and F("InteractingWithTarget", "Interacting with %s", fresh.name) or T("ActionAtCursor", "Action at cursor")) or (reason or T("InteractionUnavailable", "Interaction unavailable")))
        end
        -- An object is asked of the game first and followed after (host.actChecked): its reason
        -- when it will not, or when nothing came of it.
        if fresh.entity and host.actChecked then host.actChecked(n.actor,fresh.position,fresh.entity,said)
        else said(host.act(n.actor,fresh.position,fresh.entity,false)) end
        release()
    end
    -- The two actions on one target (the touched pointer, touch above):
    -- Enter or I (pad: A after a scanner step) walks there and uses it, Delete (pad: B + A) only
    -- walks. What the scanner touched is its selection; the spot is the object under the
    -- cursor, else the ground there.
    local function touchedItem()
        if n.touched=="scanner" then return selected() end
        refresh(host.time(),true)
        local item=cursorItem()
        -- The character itself is nothing to use: the ground it stands on is meant (C).
        if item and item.id==n.actor.id then return nil end
        -- Nor is a surface (a web, fire): the ground it lies on is meant. Taken for a thing, Enter
        -- asked, and the second press said "Target no longer available" (heard 2026-12-23).
        if item and item.surfaceType then return nil end
        return item
    end
    -- The use at the end of Enter's walk. Its refusals first: the target gone, out of sight
    -- where the walk ended (said so, nothing done), a fight begun (the fight's keys take over,
    -- nothing said); the game's own refusal is interact's to say.
    -- short: what to say in place of "Arrived" when the walk stopped on the way.
    function useOnArrival(short)
        local u=n.useOnArrival; n.useOnArrival=nil
        if not u or not n.actor or n.actor.combat then return end
        local item
        for _,list in ipairs({n.items,n.looted or {}}) do
            for _,it in ipairs(list) do if it.id==u.id then item=it end end
        end
        local fresh=host.resolve(u.id,n.actor)
        diagnose("use-on-arrival",{target=u.name,found=fresh~=nil,visible=fresh and fresh.visible==true or false})
        if not fresh then speak(T("TargetNoLongerAvailable", "Target no longer available")); return end
        if fresh.visible~=true then speak(short or F("ArrivedNotInSight", "Arrived; %s is not in sight", u.name)); return end
        interact(item or {id=u.id,name=u.name})
    end
    -- Walk and use. The game's own action when the target is in sight and within the camera's
    -- reach (the game routes there itself, as for a sighted click); otherwise the mod's walk
    -- there, out of sight too, and the use once it arrives (the player's rule, 2026-12-19: in
    -- sight and within 50 m, the game; else the mod's walk). An exit, an unexplored place or a
    -- marker is used by going there, bare ground by walking there.
    local function useItem(item)
        if item.questRow then
            local row=item
            item=activeTarget(item)
            if not item then speak(noTargetText(row)); return end
        end
        if item.travel then speak(F("QuestFastTravelHow", "Open the map with Ctrl+%s and travel to this waypoint", gameKey("M"))); return end
        n.useOnArrival=nil
        if not fightAsk(item.name,tostring(item.id),item.passageFrom or item.position,not item.marker and item.entity or nil,item.near) then return end
        -- A surface picked in the scanner is gone to: there is nothing on it to use.
        if item.surfaceType then return walk(item,true) end
        if item.marker or item.nearbyPlace or n.actor.combat then return interact(item) end
        local fresh=host.resolve(item.id,n.actor)
        local inSight=fresh and fresh.visible==true and fresh.entity~=nil and fresh.position
            and distance(fresh.position,n.actor.position)<=CAMERA_REACH
        diagnose("use-target",{target=item.name,touched=n.touched,game=inSight and true or false})
        if inSight then return interact(item) end
        walk(item,true,{id=item.id,name=item.name,actor=n.actor.id})
    end
    local function useTarget()
        local item=touchedItem()
        if item then return useItem(item) end
        if n.touched=="scanner" then speak(T("NothingSelected", "Nothing selected")); return end
        -- Bare ground: in a fight the game's own click there (the pad's A on its selector),
        -- out of one the mod's walk.
        if n.actor.combat then
            local ground=surface(n.cursor,0.4)
            if not ground then speak(T("UnexploredOrBlocked", "Unexplored or blocked")); return end
            if not fightAsk(T("Cursor", "Cursor"),string.format("%.1f/%.1f/%.1f",ground[1],ground[2],ground[3]),ground) then return end
            local ok,reason=host.act(n.actor,ground,nil,false)
            speak((ok and T("ActionAtCursor", "Action at cursor") or reason or T("InteractionUnavailable", "Interaction unavailable"))); release()
            return
        end
        n.useOnArrival=nil
        walk()
    end
    -- Walk only: always the mod's walk, never a use (to stand at a door without opening it,
    -- beside a person without talking, by a trapped chest).
    local function walkTarget()
        n.useOnArrival=nil
        if n.touched=="scanner" then return guideWalk() end
        walk()
    end

    -- Map mode (2026-12-20; docs/world-navigation.md, "The journal's map"): the journal's map as
    -- a place to look around, as Wrath Access's area map. With the map page's Map stop focused
    -- the graph holds only Tab and Escape (host.context gives actor.map), and every world key
    -- works on a map cursor of its own: it starts at the character, flies over walls (W, A, S, D
    -- at three times the cursor's speed, Shift with them 5 m steps, up is the map's north, no
    -- turning), stops at the map's edge, never moves the camera, and the scanner lists only what
    -- the map draws (host.mapScan). Leaving the stop gives the world cursor back; the map cursor
    -- is kept while the map stays open (Tab to the waypoints and back); opened again, it starts at
    -- the character. Enter on a waypoint travels by the waypoint row;
    -- elsewhere it puts the world cursor there and closes the map.
    -- Delete walks there (in a fight, the fight's own walk).
    -- On the pad the map cursor is the game's centre cursor (actor.mapLookat), the bare d-pad
    -- cycles, B + A walks, and A and Y stay the game's (its waypoint list and travel).
    -- Elsewhere in this file n.map changes: spatial (bearings from the map cursor), refresh (the
    -- map's list), describe, browse, cursorItem, the category cycle, step,
    -- movement (glide, no turning), padStep, the pad's chords (n.padmap) and tick (enter, leave,
    -- the pad's centre).
    local MAP_SPEED,MAP_STEP=3,5
    local function mapPlaceText(point)
        local name,explored
        if host.mapPlace then name,explored=host.mapPlace(point) end
        if explored==false then return T("Unexplored","unexplored"),false end
        return name,explored
    end
    -- The room there, on explored ground only: a room never seen stays nameless, as Wrath
    -- Access keeps it (the player, 2026-12-20: rooms are part of what the map reveals).
    local function mapRoomText(point,explored)
        if explored==false or not host.mapRoom then return nil end
        local room=host.mapRoom(point)
        return room and host.roomDescription(room) or nil,room
    end
    -- The map's square (host.mapBounds, read as the map opens): the map cursor stops at its
    -- edge and says so once.
    local function mapClamp(point)
        local b=n.map and n.map.bounds
        if not b then return point,false end
        local x=math.max(b[1],math.min(b[3],point[1]))
        local z=math.max(b[2],math.min(b[4],point[3]))
        return {x,point[2],z},x~=point[1] or z~=point[3]
    end
    local function mapEdge(held)
        if held and not n.map.atEdge then speak(T("MapEdge","Edge of the map")) end
        n.map.atEdge=held or nil
    end
    -- What the cursor rests over now, so the next glide plays only crossings still to come.
    local function mapSettleUnder()
        local under=cursorItem(); if under and under.id==n.actor.id then under=nil end
        n.underId=under and under.id
        local fog=host.fogAt and host.fogAt(n.cursor)
        if fog~=nil then n.inFog=fog==false end
    end
    local function mapWhere(point)
        local name,explored=mapPlaceText(point)
        local room=mapRoomText(point,explored)
        return (name or T("LocationUnknown","Location unknown"))..(room and (", "..room) or "")..", "..spatial(point,n.actor.position),explored
    end
    local function enterMap(now)
        -- The journal can open without losing actor context. Discard only a
        -- pending world search, before accepting any walk ordered on the map.
        dropSearch()
        local keep=n.mapMemory
        if not (keep and keep.scene==n.actor.context) then keep=nil end
        n.map={saved={cursor=copy(n.cursor),gridOrigin=n.gridOrigin and copy(n.gridOrigin),roomId=n.roomId,selected=n.selected,
            category=n.category,subcategory=n.subcategory,tour=n.tour,tourAnchor=n.tourAnchor,touched=n.touched,
            underId=n.underId,settledId=n.settledId,inFog=n.inFog},since=now}
        release(); n.audio.stop()
        -- On the pad the map cursor is the game's centre cursor, wherever the game's map is.
        local padAt=n.actor.keyboard==false and n.actor.mapLookat or nil
        n.cursor=padAt and {padAt[1],n.actor.position[2],padAt[2]} or copy(keep and keep.cursor or n.actor.position)
        n.map.padAt=padAt and {padAt[1],padAt[2]} or nil
        n.items={}; n.view={}; n.looted={}; n.tour=nil; n.tourAnchor=nil; n.touched=nil
        n.selected=keep and keep.selected or nil
        n.category=keep and keep.category or 1; n.subcategory=keep and keep.subcategory or 1
        n.lastScan=-math.huge; n.underId=nil; n.settledId=nil; n.inFog=nil; n.wasMoving=false
        n.map.bounds=host.mapBounds and host.mapBounds() or nil
        refresh(now,true)
        local name,explored=mapPlaceText(n.cursor)
        n.map.place=explored~=false and name or false
        local _,startRoom=mapRoomText(n.cursor,explored)
        n.map.roomId=startRoom and startRoom.id or nil
        -- The graph has just said the stop ("Map cursor"); this follows it, queued. Back on it with
        -- the map still open only what changed is said; what stands under the cursor is named,
        -- since Enter would travel there (review of #21, 2026-12-22).
        local text=mapWhere(n.cursor)
        local under=cursorItem(); if under and under.id==n.actor.id then under=nil end
        n.settledId=under and under.id
        local named=under and not (keep and keep.under==under.id) and under.name
            ..(under.typeWord and under.typeWord~=under.name and ", "..under.typeWord or "") or nil
        if padAt then text=T("MapCursorAtCentre","at the centre of the map")..", "..text
        elseif keep then text=T("MapCursorKept","where you left it")
        else text=T("MapCursorAtCharacter","at the character")..", "..(name or T("LocationUnknown","Location unknown")) end
        speak(named and text..", "..named or text,false)
        diagnose("map-mode",{on=true,kept=keep~=nil,pad=padAt~=nil,cursor=copy(n.cursor),place=name})
    end
    -- Enter on the map put the world cursor somewhere (mapAction): it comes back once the map
    -- is left, whether the world gets a fresh start first or not, if it is this scene's and
    -- the map was left recently (leaveMap starts the count: a map that did not close on Enter
    -- waits for Escape). Taken once either way.
    local function applyPendingCursor(actor,now)
        local pending=n.pendingCursor; n.pendingCursor=nil
        if not (pending and pending.scene==actor.context and now-pending.at<=10 and not actor.map) then return end
        n.cursor=copy(pending.point); n.gridOrigin=copy(n.cursor); n.touched="spot"; n.lastScan=-math.huge
        local room=host.roomAt and host.roomAt(n.cursor); n.roomId=room and room.id
        diagnose("map-cursor-applied",{cursor=copy(n.cursor),name=pending.name})
    end
    -- The map cursor's place is the open map's: once the page is closed, it is forgotten.
    local function forgetMap()
        if n.mapMemory and not (host.mapOpen and host.mapOpen()) then n.mapMemory=nil end
    end
    local function leaveMap(reason)
        local m=n.map; if not m then return end
        local under=cursorItem()
        n.mapMemory={cursor=copy(n.cursor),scene=n.actor and n.actor.context,under=under and under.id,selected=n.selected,
            category=n.category,subcategory=n.subcategory}
        local s=m.saved
        n.map=nil
        if n.pendingCursor then n.pendingCursor.at=host.time() end
        n.cursor=s.cursor; n.gridOrigin=s.gridOrigin or copy(s.cursor); n.roomId=s.roomId; n.selected=s.selected
        n.category,n.subcategory,n.tour,n.tourAnchor,n.touched=s.category,s.subcategory,s.tour,s.tourAnchor,s.touched
        n.underId,n.settledId,n.inFog=s.underId,s.settledId,s.inFog
        n.items={}; n.view={}; n.looted={}; n.lastScan=-math.huge; n.audio.lastHeight=nil; n.wasMoving=false
        release(); n.audio.stop()
        diagnose("map-mode",{on=false,reason=reason,cursor=copy(n.cursor),mapCursor=copy(n.mapMemory.cursor)})
        forgetMap()
    end
    -- The keys that do something on the map; the rest say so (MapKeyNotHere). Passed on to
    -- the world's own handling: the tour, the lists, Shift+K, marks, the guide, stop, End.
    local MAP_PASS={next=true,previous=true,categoryNext=true,categoryPrevious=true,subcategoryNext=true,
        subcategoryPrevious=true,partyPosition=true,stopWalk=true,toggle=true,keyHelp=true,
        listenIn=true,guide=true,mark=true,howFar=true,enemies=true,allies=true,neutrals=true,objects=true,markers=true,exits=true,
        enemiesPrevious=true,alliesPrevious=true,neutralsPrevious=true,objectsPrevious=true,markersPrevious=true,exitsPrevious=true}
    -- Enter on the map: travel to a waypoint by its row; elsewhere the world cursor there, on the
    -- floor found there, and the map closed. What was done or refused.
    local function mapEnter()
        local result
        local item=n.touched=="scanner" and activeTarget(selected()) or cursorItem()
        if item and item.waypoint then
            local ok,why,travelError=host.mapTravel(item)
            if ok then speak(F("MapTravelling","Travelling to %s",item.name))
            elseif why=="disabled" then speak(travelError and _G.Reasons and _G.Reasons.travel(travelError) or T("MapTravelBlocked","Fast travel is not possible now"))
            elseif why=="missing" then speak(F("MapWaypointNotListed","%s is not in the waypoint list",item.name))
            else speak(T("MapTravelRefused","The game did not travel")) end
            result={travel=item.name,ok=ok,why=why}
        else
            local point=item and item.position or n.cursor
            local away=flat(point,n.actor.position)
            -- The floor the game's sampler finds there, at any height: the map cursor
            -- carries the character's.
            local spot=groundNear(point,math.huge)
            if n.config.cameraFollows==true and away>CAMERA_REACH then
                speak(F("MapBeyondReach","%s from the character, beyond the camera's reach. Press %s to walk there",length(away),n.keysFor("move")))
                result={refused="beyond reach",away=away}
            elseif not spot then
                speak(T("MapNoGround","No walkable ground there"))
                result={refused="no ground",at=copy(point)}
            else
                -- The world cursor comes back when the world does (n.pendingCursor).
                n.pendingCursor={point=copy(spot),scene=n.actor.context,at=host.time(),name=item and item.name}
                local closed=host.mapClose and host.mapClose()
                local name=item and item.name or (mapPlaceText(point))
                speak((name and F("MapWorldCursorThere","World cursor on %s",name)
                    or F("MapWorldCursorAway","World cursor there, %s from the character",length(away)))
                    ..(closed and "" or (", "..T("MapCloseFailed","the map did not close; Escape closes it"))))
                result={cursor=spot,closed=closed,item=item and item.name}
            end
        end
        return result
    end
    local function mapAction(id)
        local m=n.map
        if MAP_PASS[id] then return false end
        local result
        if id=="interactCursor" then
            result=mapEnter()
        elseif id=="move" then
            -- In a fight Delete is the fight's own walk (the game's movement and its cost), as
            -- in the world: toward a quest target across a long room while the fight goes on.
            if n.actor.combat and combat then return false end
            local item
            if n.touched=="scanner" then
                item=selected()
                if not item then speak(T("NothingSelected","Nothing selected")); return true end
                result={walk=item.name,scanner=true}
                diagnose("map-action",{action=id,result=result})
                guideWalk(); return true
            end
            item=cursorItem()
            if not item then
                local name=mapPlaceText(n.cursor)
                item={id="map/cursor",name=name or T("MapCursorStop","Map cursor"),
                    position=groundNear(n.cursor,math.huge) or copy(n.cursor),kind="markers"}
            end
            result={walk=item.name,to=copy(item.position)}
            diagnose("map-action",{action=id,result=result})
            walk(item,true); return true
        elseif id=="recenter" then
            n.cursor=copy(n.actor.position); n.lastScan=-math.huge; touch("spot"); refresh(host.time(),true); mapSettleUnder()
            local name,explored=mapPlaceText(n.cursor); m.place=explored~=false and name or false
            n.settledId=nil
            speak(T("MapCursorAtCharacter","at the character")..", "..(name or T("LocationUnknown","Location unknown")))
        elseif id=="position" then
            speak(T("MapCursorStop","Map cursor")..", "..mapWhere(n.cursor))
        elseif id=="where" or id=="describePlace" then
            local text=mapWhere(n.cursor)
            local under=cursorItem()
            speak((under and (under.name..", ") or "")..text)
        elseif id=="describe" then
            local item=selected()
            if not item then speak(T("NothingSelected","Nothing selected"))
            elseif item.entity~=nil and host.description then speak(host.description(item))
            else speak(item.name..(item.typeWord and item.typeWord~=item.name and (", "..item.typeWord) or "")) end
        elseif id=="reviewToCursor" then
            local item=activeTarget(selected())
            if not item then speak(T("NothingSelected","Nothing selected")); return true end
            n.cursor=copy(item.position); n.lastScan=-math.huge; n.settledId=item.id; mapSettleUnder()
            local name,explored=mapPlaceText(n.cursor); m.place=explored~=false and name or false
            speak(F("CursorOnTarget","Cursor on %s",item.name)..(name and (", "..name) or ""))
        elseif id=="ping" then
            local item=activeTarget(selected())
            if item then host.audioActive(true); n.audio.cue("review_straight",n.cursor,item.position,0,n.config.volume)
            else speak(T("NothingSelected","Nothing selected")) end
        elseif id=="faceNorth" then speak(T("MapNorthUp","On the map, up is north"))
        else
            speak(T("MapKeyNotHere","Not on the map"))
            result={refused="not on the map"}
        end
        -- What was done or refused; plain readouts are in the command log already.
        if result then diagnose("map-action",{action=id,result=result,cursor=copy(n.cursor)}) end
        return true
    end
    -- Gliding over the map: the fog's edge and the markers crossed as sounds, a named place said
    -- as the cursor comes into it (explored ground only, as the map draws it), and on resting
    -- the marker there, or "unexplored". No walls, sonar, footsteps or hazards: the map has none.
    local function mapGlide(now,moved)
        host.audioActive(true)
        local m=n.map
        if moved and now-(n.cueAt or -math.huge)>=0.1 then
            n.cueAt=now
            local fog=host.fogAt and host.fogAt(n.cursor)
            if fog~=nil and n.inFog~=nil and (fog==false)~=n.inFog then
                n.audio.cue(fog==false and "fog_enter" or "fog_exit",n.cursor,n.cursor,0,n.config.volume)
            end
            if fog~=nil then n.inFog=fog==false end
            local under=cursorItem(); if under and under.id==n.actor.id then under=nil end
            local id=under and under.id
            if id~=n.underId then
                n.audio.cue(id and "object_enter" or "object_exit",n.cursor,under and under.position or n.cursor,0,n.config.volume)
                n.underId=id
            end
        end
        if moved and now-(m.placeAt or -math.huge)>=0.25 then
            m.placeAt=now
            local name,explored=mapPlaceText(n.cursor)
            local place=explored~=false and name or false
            if place and place~=m.place then speak(place,false) end
            m.place=place
            local text,room=mapRoomText(n.cursor,explored)
            local roomId=room and room.id or nil
            if text and roomId~=m.roomId then speak(text,false) end
            m.roomId=roomId
        end
        if n.wasMoving and not moved then
            local item=cursorItem()
            if item and item.id==n.actor.id then item=nil end
            if item and item.id~=n.settledId then describe(item)
            elseif not item and n.inFog then speak(T("Unexplored","unexplored"),false) end
            n.settledId=item and item.id
        end
        n.wasMoving=moved
    end
    local rows={
        {key="primary",label="Primary cursor mode",values={"continuous","steps"}},
        {key="speed",label="Cursor speed",delta=0.3048,min=0.5,max=15},
        {key="step",label="Cursor step size",delta=0.3048,min=0.15,max=5},
        {key="units",label="Distance units",values={"metres","feet"}},
        {key="wallSlide",label="Slide along walls",boolean=true},
        {key="northUp",label="Keep the camera facing north",boolean=true},
        -- The keyboard's cursor is the camera's spot, as the pad's is (2026-12-19). Off gives the
        -- cursor apart from the camera, as before.
        {key="cameraFollows",label="Camera follows the cursor",boolean=true},
        -- "changes": a11y-world-radar sounds a direction only when its way opens or closes.
        {key="walls",label="Wall tones",values={"off","moving","changes","continuous"}},
        {key="sonar",label="Sonar",values={"off","moving","continuous"}},
        -- The height tone (a beep per high-ground height); its id is the old slope tone's, kept
        -- for saved settings.
        {key="slope",label="Height tone",boolean=true},
        {key="hazardCues",label="Hazard sounds under the cursor",boolean=true},
        {key="footsteps",label="Footsteps under the cursor",boolean=true},
        {key="footstepVolume",label="Footstep volume",values={"veryQuiet","quiet","medium"}},
        {key="volume",label="Navigation audio volume",delta=0.1,min=0,max=1},
        {key="sonarRange",label="Sonar range",delta=1,min=2,max=50},
        {key="wallRange",label="Wall tone range",delta=0.3048,min=1,max=12},
        {key="range",label="Scanner range",delta=5,min=5,max=100},
        {key="sayCreatureRace",label="Speak species with names",boolean=true},
        {key="padChords",label="Pad chords",boolean=true},
        {key="padLayout",label="Pad layout",values={"dpad","chords"}},
        {key="hideLooted",label="Hide searched empty containers and bodies",boolean=true},
        {key="hideFurnishings",label="Furniture and tableware only in their own subcategory",boolean=true},
        {key="questHelp",label="Quest helper",values=QUEST_HELP},
        {key="hideTargetless",label="Hide quests without a target",boolean=true},
        -- Off by default: a place's name can tell what waits there (the no-spoilers rule).
        {key="placeNames",label="Names of unexplored places",boolean=true},
        -- On by default (the player's choice, 2026-12-13): a walk of the mod (Delete,
        -- Delete, the quest guide, an unexplored place) whose way runs through a passage the
        -- game does not route through uses it at the near end and goes on from the far side.
        -- Off, the walk stops there, as it did before.
        {key="usePassages",label="Go through passages on the way",boolean=true},
        {key="autoJump",label="Jump across gaps on the way",boolean=true},
        -- On by default (the player's choice, 2026-12-23): in a fight Enter and Delete say
        -- first what they would do, and the same press again does it (a11y-combat, c.confirm).
        {key="confirmBattle",label="Movement keys ask for confirmation in battle",boolean=true},
        {key="rememberSeen",label="Remember seen objects",boolean=true},
        {key="sayLit",label="Say which lights are lit",boolean=true},
        {key="marks",label="Own marks",boolean=true},
        -- Keys are said as printed on this keyboard (a11y-lang keyboard layouts); "automatic"
        -- goes by the game's language (AZERTY in French, QWERTZ in German, QWERTY otherwise).
        {key="keyboardLayout",label="Keyboard layout",values={"layoutAuto","qwerty","azerty","qwertz"}},
    }
    -- The mod settings: one model for both ways in, Ctrl+Shift+M here and the BG3Access tab the
    -- graph adds to the game's Options (a11y-graph-host, through n.settings). Three pages: the
    -- navigation settings, the world keys, and the audio glossary, each sound the layer plays
    -- with what it means (a11y-world-audio GLOSSARY).
    local PAGES={{page="navigation",label="Navigation"},{page="keys",label="Key bindings"},{page="glossary",label="Audio glossary"}}
    local settings={}
    n.settings=settings
    function settings.pages() return PAGES end
    function settings.rows(page)
        local out={}
        if page=="navigation" then
            for _,row in ipairs(rows) do out[#out+1]=row end
            out[#out+1]={reset=true,label="Restore navigation defaults"}
        elseif page=="keys" then
            for _,binding in ipairs(n.bindings) do out[#out+1]={binding=binding,label=binding.label} end
            out[#out+1]={resetKeys=true,label="Restore default keys"}
        elseif page=="glossary" then
            for _,entry in ipairs(audio.GLOSSARY or {}) do out[#out+1]={sample=entry,label=entry.label} end
        end
        return out
    end
    -- A row's stable name, for the graph's entry keys.
    function settings.id(row)
        return row.page or row.key or row.binding and row.binding.id or row.sample and row.sample.id
            or row.resetKeys and "resetKeys" or "reset"
    end
    function settings.label(row)
        if row.page then return T("ModSettingsPage"..row.page,row.label) end
        if row.binding then return T("WorldBinding"..row.binding.id,row.label) end
        if row.sample then return T("Glossary"..row.sample.id,row.label) end
        if row.resetKeys then return T("WorldSettingresetKeys",row.label) end
        return T("WorldSetting"..(row.key or "reset"),row.label)
    end
    function settings.value(row)
        if row.binding then
            local labels={}; for _,chord in ipairs(row.binding.chords) do labels[#labels+1]=keys.label(chord) end
            return table.concat(labels,", ")
        elseif row.key then
            local v=n.config[row.key]
            return type(v)=="boolean" and (v and T("On", "on") or T("Off", "off"))
                or type(v)=="number" and (math.abs(v-math.floor(v+0.5))<0.05 and string.format("%.0f",v) or tenths(v)) or E(v)
        end
        return ""
    end
    -- Left and Right on a setting (dir -1 or 1); an on/off one flips either way.
    function settings.change(row,dir)
        if not row.key then return false end
        if row.boolean then n.config[row.key]=not n.config[row.key]
        elseif row.values then
            local index=1; for i,v in ipairs(row.values) do if v==n.config[row.key] then index=i; break end end
            n.config[row.key]=row.values[(index-1+dir)%#row.values+1]
        else n.config[row.key]=math.max(row.min,math.min(row.max,n.config[row.key]+dir*row.delta)) end
        if row.key=="primary" then n.overlay=n.config.primary end
        save(); return true
    end
    -- Each page restores its own: the settings leave the keys alone, the keys the settings.
    function settings.reset(row)
        if row.reset then
            for k,v in pairs(defaults) do if k~="bindings" then n.config[k]=v end end
            n.overlay=n.config.primary
        elseif row.resetKeys then n.config.bindings={}; n.bindings,n.keymap=assert(keys.build())
        else return false end
        save(); return true
    end
    -- What a binding waiting for its new key captures: every key with every modifier.
    function settings.captureChords()
        local chords={}
        for mods=0,7 do for key=4,103 do chords[#chords+1]=key+mods*512 end end
        return chords
    end
    local captureChords=settings.captureChords()
    -- A key pressed while a binding waits for its new one: "cancelled" (Escape), "conflict"
    -- (refused, still waiting), "bound", or nil for a modifier alone (still waiting).
    function settings.capture(id,chord)
        local key=chord%512
        if key==keys.scan.ESCAPE then return "cancelled" end
        if key>=224 then return nil end
        local override={}; for k,v in pairs(n.config.bindings) do override[k]=v end
        override[id]={chord}
        local bindings,map=keys.build(override)
        if not bindings then return "conflict" end
        n.config.bindings=override; n.bindings,n.keymap=bindings,map
        save(); return "bound"
    end
    -- The graph's capture, where the world holds no keys of its own (the Options): the next
    -- chord goes to done(result) with capture's answer, through the world's own input
    -- (settingsTick). A conflict leaves it waiting, as the menu's own capture does.
    function settings.listen(id,done)
        n.listening={id=id,done=done,context="settings/capture/"..id}
        host.release()
    end
    function settings.listening() return n.listening~=nil end
    function settings.cancel() n.listening=nil; host.release() end
    -- Enter on a glossary entry: its sounds after SAMPLE_WAIT, so the word said on the way to it
    -- and the press itself are over, and the sound is heard alone (the player's wish, 2026-12-13).
    function settings.play(entry) n.sample={entry=entry,at=host.time()+SAMPLE_WAIT} end
    -- The menu walks other lists too (Shift+U's): opened with rows of its own, read(row) says
    -- one, enter(row) is Enter on it, escape() may take Escape first (a step back) and closed
    -- is what closing it says. Opened without them it is the mod settings: the pages, and a
    -- page's rows once one is open (n.menu.page).
    local function menuRows()
        if n.menu and n.menu.rows then return n.menu.rows end
        if n.menu and n.menu.page then return settings.rows(n.menu.page) end
        return PAGES
    end
    local function menuSpeak()
        local list=menuRows(); local row=list[n.menu.index]
        if not row then return end
        if n.menu.read then speak(n.menu.read(row)..", "..F("PositionOf", "%s of %s", n.menu.index, #list)); return end
        local value=settings.value(row)
        speak(settings.label(row)..(value~="" and ", "..value or "")..", "..F("PositionOf", "%s of %s", n.menu.index, #list))
    end
    local function menuKey(chord,repeated)
        local key=chord%512; local list=menuRows(); local row=list[n.menu.index]
        if n.menu.capture then
            if repeated then return end
            local result=settings.capture(n.menu.capture,chord)
            if not result then return end
            if result=="conflict" then speak(T("ConflictingOrInvalidKeyBinding", "Conflicting or invalid key binding")); return end
            n.menu.capture=nil; release(); menuSpeak(); return
        end
        local enter=(key==keys.scan.RETURN or key==keys.scan.KP_ENTER) and not repeated
        if key==keys.scan.ESCAPE then
            if n.menu.escape and n.menu.escape() then return end
            if n.menu.page then
                n.menu.page,n.menu.index,n.menu.back=nil,n.menu.back or 1,nil; menuSpeak(); return
            end
            local closed=n.menu.closed
            n.menu=nil; release(); speak(closed or T("ModSettingsClosed", "Mod settings closed")); return
        end
        if repeated and (key==keys.scan.RETURN or key==keys.scan.KP_ENTER or key==keys.scan.SPACE) then return end
        if key==keys.scan.UP or key==keys.scan.DOWN then
            n.menu.index=(n.menu.index-1+(key==keys.scan.UP and -1 or 1))%#list+1; menuSpeak()
        elseif key==keys.scan.HOME or key==keys.scan.END then
            n.menu.index=key==keys.scan.HOME and 1 or #list; menuSpeak()
        elseif n.menu.rows then
            if enter and n.menu.enter then n.menu.enter(row) end
        elseif key==keys.scan.SPACE then
            speak(row.page and T("PressEnterToOpen", "Press Enter to open. Escape goes back.")
                or row.sample and T("PressEnterToHearTheSound", "Press Enter to hear the sound. Escape goes back.")
                or row.binding and T("PressEnterThenTheNewKeyOrChordEscapeCancels", "Press Enter, then the new key or chord. Escape cancels.")
                or T("UseLeftAndRightToChangeThisSettingEscapeClosesSettings", "Use Left and Right to change this setting. Escape closes settings."))
        elseif enter and row.page then
            n.menu.back,n.menu.page,n.menu.index=n.menu.index,row.page,1; menuSpeak()
        elseif enter and row.sample then settings.play(row.sample)
        elseif enter and row.binding then
            n.menu.capture=row.binding.id; release(); speak(T("PressTheNewKeyOrChordEscapeCancels", "Press the new key or chord. Escape cancels."))
        elseif enter and (row.reset or row.resetKeys) then
            settings.reset(row); release(); menuSpeak()
        elseif row.key and (key==keys.scan.LEFT or key==keys.scan.RIGHT or key==keys.scan.RETURN and row.boolean) then
            settings.change(row,key==keys.scan.LEFT and -1 or 1); menuSpeak()
        end
    end
    -- U and Shift+U: who is around, as groups (a11y-world-field), in a fight or out of one. The
    -- people are the scanner's, so U and Period speak of the same creatures under the same rules
    -- of sight; the ones seen earlier are left out, as the game's minimap leaves them out. Places
    -- are said from where the scanner says them from (spatial), and that point is named first
    -- when it is not the character; the party is judged from the character wherever the cursor is.
    -- The party itself comes from the game's own list (host.party), wherever its members stand:
    -- the scanner holds only what is within its range of the cursor, and a sighted player has
    -- every portrait and every member on the minimap. Without that list, the scanner's party mark.
    local FIELD_AWAY=3
    local fieldWords
    local function fieldRead()
        refresh(host.time(),true)
        if not n.scanAvailable then return nil end
        local actor=n.actor
        local units={{name=actor.name,position=copy(actor.position),side="allies",actor=true,party=true}}
        local members=host.party and host.party()
        local partyUnit={}
        for _,m in ipairs(members or {}) do
            if m.id~=actor.id and type(m.position)=="table" then
                local u={name=m.name,position=copy(m.position),side="allies",party=true,downed=m.downed,
                    target={id=m.id,entity=m.entity,position=copy(m.position)}}
                partyUnit[m.id]=u; units[#units+1]=u
            end
        end
        for _,item in ipairs(n.items) do
            local isActor=item.id==actor.id or actor.entity~=nil and item.entity~=nil and tostring(item.entity)==tostring(actor.entity)
            if characterKinds[item.kind] and not item.remembered and not item.marker and not isActor then
                local u=partyUnit[item.id]
                if u then u.item=item
                elseif not (members and item.party) then
                    units[#units+1]={name=item.name,position=copy(item.position),side=item.kind,downed=item.downed,item=item,party=item.party}
                end
            end
        end
        local from,spot=spatialFrom()
        local away=not spot and math.sqrt((from[1]-actor.position[1])^2+(from[3]-actor.position[3])^2)>FIELD_AWAY
        local fromWord=spot and T("FieldFromSpot", "From the planned spot") or away and T("FieldFromCursor", "From the cursor") or nil
        fieldWords=fieldWords or {T=T,F=F,plural=host.plural,compass=compass,length=length,
            downed=T("h371b7c23g65beg45f4g8680gbcd03907e57f", "Downed")}
        return field.read(units,from,actor.position),fromWord,units,from
    end
    -- Every person counted and where, so real fights can show whether the groups' gap is right.
    local function fieldLog(kind,units,from,said)
        local people={}
        for _,u in ipairs(units) do people[#people+1]={name=u.name,side=u.side,position=u.position,actor=u.actor,party=u.party,downed=u.downed} end
        diagnose(kind,{from=copy(from),people=people,said=said})
    end
    local function fieldSummary()
        local report,fromWord,units,from=fieldRead()
        if not report then speak(T("WorldVisibilityUnavailable", "World visibility unavailable")); return end
        local said=field.line(report,fieldWords,fromWord)
        fieldLog("field-summary",units,from,said)
        speak(said)
    end
    -- Shift+U: the same, one line each, in the menu. Each line pings its group as Period pings a
    -- creature; Enter opens a group into its members, Escape goes back, and Enter on a member
    -- chooses it in the scanner as Period would. The list is read once, when it opens.
    local function fieldList()
        local report,fromWord,units,from=fieldRead()
        if not report then speak(T("WorldVisibilityUnavailable", "World visibility unavailable")); return end
        local groups=field.rows(report,fieldWords,fromWord)
        fieldLog("field-list",units,from,groups[1].text)
        local menu
        -- A party member out of the scanner's range has no scanner item: its ping sounds on where
        -- it stands, and Enter cannot choose it in the scanner.
        local function ping(u)
            local t=u and (u.item or u.target)
            if t and n.actor then n.audio.review(t,n) end
        end
        local function member(u,ref)
            return (u.downed and (u.name.." "..fieldWords.downed) or u.name)..", "..spatial(u.position,ref)
        end
        menu={index=1,rows=groups,closed=T("FieldListClosed", "List closed"),
            read=function(row) ping(row.ping); return row.text end,
            enter=function(row)
                if row.members then
                    -- The party's members are said from the character, as its row is.
                    local ref=row.party and n.actor and copy(n.actor.position) or from
                    local list={}
                    for _,u in ipairs(row.members) do if not u.actor then list[#list+1]={text=member(u,ref),ping=u,unit=u} end end
                    if #list==0 then menuSpeak(); return end
                    table.sort(list,function(a,b) return distance(a.unit.position,ref)<distance(b.unit.position,ref) end)
                    local back=menu.index
                    menu.rows,menu.index=list,1
                    menu.escape=function()
                        menu.rows,menu.index,menu.escape=groups,back,nil
                        menuSpeak(); return true
                    end
                    menuSpeak()
                elseif row.unit and row.unit.item then
                    n.menu=nil; release()
                    n.selected=row.unit.item.id; n.tourAnchor=n.selected; touch("scanner")
                    describe(row.unit.item)
                else
                    -- Nothing to open or choose (the counts, a member out of the scanner's range):
                    -- the line again, so the key is never silent.
                    menuSpeak()
                end
            end}
        n.menu=menu; release(); n.audio.stop(); menuSpeak()
    end
    -- The key list (Ctrl+F1, both triggers, B and both triggers): the keys that matter on the world,
    -- named from the tables they are bound in, so a rebinding is said as it is. A fight adds its
    -- own keys; a modifier's list leaves out what only works in a fight while there is none.
    local HELP={"interactCursor","move","menuReview","stopWalk","howFar","next","previous","categoryNext","categoryPrevious","describe","combatSummary","fieldList","faceNorth"}
    local HELP_FIGHT={"combatHud","combatStatus","combatOrder","combatLog","aimDetails","castNow","combatThreat"}
    local FIGHT_ONLY={combatHud=true,combatOrder=true,aimDetails=true,combatThreat=true}
    local function bindingNamed(id) for _,b in ipairs(n.bindings) do if b.id==id then return b end end end
    -- A binding's first chord, for words said elsewhere (the notices' "Ctrl+Shift+L listens in").
    function n.chordOf(id) local b=bindingNamed(id); return b and b.chords and b.chords[1] or nil end
    local function actionName(id) local b=bindingNamed(id); return b and T("WorldBinding" .. id, b.label) or id end
    local function padName(button)
        local name=keys.padNames[button]
        return name and (name[1] and T(name[1],name[2]) or name[2]) or tostring(button)
    end
    local function padChordName(chord)
        local button,modifier=keys.padParts(chord)
        if not modifier then return padName(button) end
        return F("PadChord", "%s + %s", padName(modifier), padName(button))
    end
    local function helpIds(fight)
        local ids={}
        for _,id in ipairs(HELP) do ids[#ids+1]=id end
        if fight then for _,id in ipairs(HELP_FIGHT) do ids[#ids+1]=id end end
        if n.minigames and n.minigames.current then ids[#ids+1]="minigameHelp" end
        return ids
    end
    -- The first key, or pad button, bound to each action, for a sentence that names them.
    function n.keysFor(...)
        local names={}
        for _,id in ipairs({...}) do
            if n.actor and n.actor.keyboard==false then
                for _,entry in ipairs(keys.padFor(n.config.padLayout)) do
                    if entry.id==id then names[#names+1]=padChordName(entry.chord); break end
                end
            else
                local b=bindingNamed(id)
                if b and b.chords[1] then names[#names+1]=keys.label(b.chords[1]) end
            end
        end
        return table.concat(names,", ")
    end
    local MAP_HELP={{"interactCursor","MapKeyEnter","on a waypoint, travel there; elsewhere, the world cursor there"},
        {"move","MapKeyBackspace","walk there"},{"next"},{"previous"},{"categoryNext"},{"categoryPrevious"},
        {"reviewToCursor","MapKeyHome","map cursor to what was heard"},{"position"},{"where"},{"recenter","MapKeyRecenter","map cursor to the character"},
        {"howFar"},{"mark"},{"describe"}}
    -- The cursor keys' labels, and one key line: a label and every keyboard chord bound to id.
    local function moveKeyNames()
        local move={}
        for _,id in ipairs({"forward","left","backward","right"}) do
            local b=bindingNamed(id); if b and b.chords[1] then move[#move+1]=keys.label(b.chords[1]) end
        end
        return table.concat(move,", ")
    end
    local function keyLine(id,label)
        local b=bindingNamed(id)
        if not (b and #b.chords>0) then return nil end
        local names={}; for _,chord in ipairs(b.chords) do names[#names+1]=keys.label(chord) end
        return F("PadPrompt","%s, %s",label or actionName(id),table.concat(names,", "))
    end
    local function sayKeys()
        local fight=n.actor and n.actor.combat
        local lines={}
        if n.map then
            lines[1]=T("MapKeysLead","Map cursor. Tab leaves the map, Escape closes it")
            lines[2]=F("MapKeysMove","%s, move the map cursor, Shift with them 5 metre steps",moveKeyNames())
            for _,row in ipairs(MAP_HELP) do lines[#lines+1]=keyLine(row[1],row[2] and T(row[2],row[3])) end
            speak(table.concat(lines,". "))
            return
        end
        lines[1]=F("KeysCursor", "%s, move the cursor", moveKeyNames())
        local ids=helpIds(fight)
        -- While aiming, first how to leave it.
        if combat and combat.armed then table.insert(ids,1,"cancelAim") end
        for _,id in ipairs(ids) do lines[#lines+1]=keyLine(id) end
        speak(table.concat(lines,". "))
    end
    -- A chord bound to a helper only while that helper is on (the quest guide's, lead), else
    -- left free: under a held B or Back it reaches the game neither way.
    local function padWanted(entry) return not entry.lead or n.config.questHelp=="lead" end
    local function padEntries()
        local out={}
        for _,entry in ipairs(keys.padFor(n.config.padLayout)) do if padWanted(entry) then out[#out+1]=entry end end
        return out
    end
    -- An action and every pad chord that runs it (Describe: bare R3 and B + Y).
    local function padLine(entry,chords)
        local names={}; for _,chord in ipairs(chords or {entry.chord}) do names[#names+1]=padChordName(chord) end
        local line=F("PadPrompt", "%s, %s", actionName(entry.id), table.concat(names,", "))
        if entry.armed then line=line..", "..F("KeysWhileAiming", "while aiming %s", actionName(entry.armed)) end
        return line
    end
    -- The first pad entry for id and every chord that runs it; wanted(entry) narrows them.
    local function padChordsFor(id,wanted)
        local first,chords=nil,{}
        for _,entry in ipairs(padEntries()) do
            if entry.id==id and (not wanted or wanted(entry)) then first=first or entry; chords[#chords+1]=entry.chord end
        end
        return first,chords
    end
    local function sayPadKeys()
        local fight=n.actor and n.actor.combat
        if n.map then
            -- The game's own buttons on its map page first: the stick pans under the centre
            -- cursor, Y opens the waypoint list, A travels (JournalMap_c.xaml).
            local lines={T("MapKeysPadLead","Map cursor, at the centre of the game's map. Left stick, pan the map. Y, the game's waypoint list. A, travel from a row of it or from a waypoint at the centre")}
            -- The map's own buttons: no taps under B (the game's), no A (the game's).
            local function ours(entry) return not entry.tap and not entry.scanner end
            for _,row in ipairs(MAP_HELP) do
                local first,chords=padChordsFor(row[1],ours)
                if first then
                    local names={}; for _,chord in ipairs(chords) do names[#names+1]=padChordName(chord) end
                    lines[#lines+1]=F("PadPrompt","%s, %s",row[2] and T(row[2],row[3]) or actionName(row[1]),table.concat(names,", "))
                end
            end
            speak(table.concat(lines,". "))
            return
        end
        -- In a fight the game's stick moves its cursor and A walks there (combat on the pad).
        local lines={fight and T("KeysPadStickFight", "Left stick, the game's cursor, A goes or acts there")
            or T("KeysPadStick", "Left stick, walk"),
            T("KeysPadAUse", "A, walk to and use: after a scanner step its object, else the game's own target"),
            T("KeysPadX", "X, the game's menu for it")}
        local ids=helpIds(fight)
        for _,id in ipairs(ids) do
            -- A is said in its own line above.
            if id=="interactCursor" then goto continue end
            local first,chords=padChordsFor(id)
            if first then lines[#lines+1]=padLine(first,chords) end
            ::continue::
        end
        lines[#lines+1]=F("KeysPadHolds", "Hold %s for navigation, hold %s for information. %s and both triggers name them all",
            padName("B"), padName("BACK"), padName("B"))
        speak(table.concat(lines,". "))
    end
    local function sayPadHolds()
        local fight=n.actor and n.actor.combat
        local lines,flick={},false
        for _,modifier in ipairs({"B","BACK"}) do
            for _,entry in ipairs(padEntries()) do
                local _,held=keys.padParts(entry.chord)
                if held==modifier and entry.id~="padHoldHelp" and not (FIGHT_ONLY[entry.id] and not fight) then
                    if entry.step then
                        if not flick then flick=true; lines[#lines+1]=F("KeysPadFlick", "%s + left stick, step the cursor one cell", padName(modifier)) end
                    elseif entry.tap then
                        lines[#lines+1]=F("PadPrompt", "%s, %s", T("KeysPadTap" .. (entry.label or entry.tap), entry.label or entry.tap), padChordName(entry.chord))
                    elseif entry.id then lines[#lines+1]=padLine(entry) end
                end
            end
        end
        speak(table.concat(lines,". "))
    end
    function n.action(id)
        diagnose("command",{action=id})
        if id=="toggle" then n.enabled=not n.enabled; n.menu=nil; release(); n.audio.stop(); speak((n.enabled and T("NavigationFocusOn", "Navigation focus on") or T("NavigationFocusOff", "Navigation focus off"))); return end
        if not n.enabled then return end
        if id=="settings" then n.menu={index=1}; release(); n.audio.stop(); menuSpeak(); return end
        if id=="keyHelp" then sayKeys(); return end
        if id=="padHelp" then sayPadKeys(); return end
        if id=="padHoldHelp" then sayPadHolds(); return end
        if id=="minigameHelp" then
            if n.minigames and n.actor then n.minigames.explain(n.actor,n.keysFor) end
            return
        end
        if field and n.actor and id=="combatSummary" then fieldSummary(); return end
        if field and n.actor and id=="fieldList" then fieldList(); return end
        if n.map and mapAction(id) then return end
        if combat and (not n.map or id=="move") then
            local actor=n.actor
            local target=activeTarget(selected())
            -- Enter after a scanner step is what I on the scanner's object was (attack, or use
            -- the readied action on it); after a move of the spot, what Enter at the cursor was.
            local fightId=id
            if id=="interactCursor" and n.touched=="scanner" then fightId="interactReview" end
            -- Delete after a scanner step walks toward that object, to the end of the game's
            -- route to it, checked first (two presses); a spot the cursor rested on was checked
            -- when it settled (previewed: one press).
            local spot,spotRoute=copy(n.cursor),nil
            -- One press only with the confirmation off, and only while what was said still
            -- holds: the same character at the same place, turn and movement, and the game's
            -- warning for the way already answered.
            local said=n.previewedAt
            local previewed=not n.config.confirmBattle and said~=nil and same(said.point,n.cursor) and said.actor==actor.id
                and distance(said.from,actor.position)<0.5 and said.movement==actor.movement and said.turn==combat.turnKey
                and not (combat.walk and combat.walk.at)
            -- The map cursor carries the character's height: the walk goes to the floor found
            -- there, as the map's Enter and its walk out of a fight take it, and none is refused.
            if n.map and id=="move" and n.touched~="scanner" then
                spot=groundNear(n.cursor,math.huge); previewed=false
                if not spot then
                    speak(T("MapNoGround","No walkable ground there"))
                    diagnose("map-action",{action=id,result={refused="no ground",at=copy(n.cursor)}})
                    return
                end
            end
            if id=="move" and n.touched=="scanner" and actor.combat and not (combat.status().armed) then
                local item=activeTarget(selected())
                spotRoute=item and item.position and reach(actor.position,item.position,actor.entity,item.entity,item.near or 1.5)
                if spotRoute and spotRoute.reached and spotRoute.destination then spot=copy(spotRoute.destination) end
                previewed=false
            end
            local handled=combat.action(fightId,{item=selected(),cursor=spot,from=copy(actor.position),previewed=previewed,
                -- What the cursor stands on: Enter with an action readied uses it on that.
                under=cursorItem(),
                -- What the cursor stands on, for the partial-move announcement.
                name=n.touched=="scanner" and target and target.name or (cursorItem() or {}).name or (selected() or {}).questRow and target and target.name or nil,
                route=function()
                    if spotRoute then return spotRoute end
                    return host.path(actor.position,spot,actor.entity)
                end,
                -- From wherever the character stands when asked (a goal kept across turns).
                routeTo=function(point,entity)
                    local a=n.actor; if not a then return nil end
                    return host.path(a.position,point,a.entity,entity)
                end,
                -- Where the party can stand at a point of a route, and what it costs to get
                -- there: the end of the game's own route to within 1.5 m of it. A point cut out
                -- of a long straight leg floats (live 2026-11-28: 1.45 m above the ground under
                -- it on a 41 m leg), so the ground is the game's to choose.
                ground=groundAt,
                walkTo=function(point)
                    local a=n.actor; if not a then return false end
                    local ok
                    if a.combat and host.combatMove then ok=host.combatMove(a,point) else ok=host.act(a,point,nil,true) end
                    release(); return ok
                end})
            if handled then
                -- An attack or an action used: what the character was walking to before is over.
                if id=="interactReview" or id=="interactCursor" then endWatch("replaced") end
                -- A game command can replace what the input context is about.
                if id=="interactReview" or id=="interactCursor" or id=="move" or id=="menuReview" then release() end
                return
            end
        end
        if id=="next" or id=="previous" then browse(id=="next" and 1 or -1)
        elseif id=="categoryNext" or id=="categoryPrevious" then
            n.selected=nil
            switch("category",#categories,id=="categoryNext" and 1 or -1)
            -- On the pad Quest targets are on the map's cycle only (the player, 2026-12-20: on
            -- the d-pad all day it is mostly one press too many); the keyboard keeps them.
            if n.actor and n.actor.keyboard==false and not n.map and categories[n.category].id=="quests" then
                switch("category",#categories,id=="categoryNext" and 1 or -1)
            end
            browse(1,nil,T("WorldCategory" .. categories[n.category].id, categories[n.category].label),true)
        elseif (id=="subcategoryNext" or id=="subcategoryPrevious") and categories[n.category].id=="quests" then
            -- Inside Quest targets these step through the selected quest's own targets.
            local item=selected()
            if not item or not item.questRow then speak(T("NothingSelected", "Nothing selected")); return end
            local list=item.targets or {}
            if #list==0 then speak(T("NoQuestTarget", "no target on this level")); return end
            local _,i=activeTarget(item)
            i=(i-1+(id=="subcategoryNext" and 1 or -1))%#list+1
            n.questTarget[item.id]=list[i].id
            speak(targetText(list[i])..", "..F("TargetOf", "target %s of %s", i, #list)); n.audio.review(list[i],n)
        elseif id=="listenIn" then
            -- Another player's conversation, joined as the ear on their portrait joins it (a11y-notices).
            -- Portraits that could not be looked through are not "nobody is talking" (review of
            -- the multiplayer branch, 2026-12-20).
            local joined,why
            if _G.Notices and _G.Notices.listenIn then joined,why=_G.Notices.listenIn() end
            if joined==nil then speak(T("NoConversationToJoin", "No other player is talking to anyone"))
            elseif joined==false and why=="unread" then speak(T("ListenInUnread", "The player portraits could not be read"))
            elseif joined==false then speak(T("ListenInRefused", "The game did not let you listen in"))
            else speak(type(joined)=="string" and F("ListeningIn", "Listening in: %s", joined) or T("ListeningInPlain", "Listening in")) end
        elseif id=="followQuest" then
            local item=selected()
            if not item or not item.questRow or not item.questId or not host.setFollowed then
                speak(T("SelectQuestToFollow", "Select a quest in Quest targets")); return
            end
            local on=host.setFollowed(item.questId,not item.followed)
            item.followed=on or nil; n.lastScan=-math.huge
            speak(on and F("QuestFollowed", "Following: %s", item.name) or F("QuestUnfollowed", "No longer following: %s", item.name))
        elseif id=="subcategoryNext" or id=="subcategoryPrevious" then
            local subs=categories[n.category].subs
            n.selected=nil
            switch("subcategory",#subs,id=="subcategoryNext" and 1 or -1)
            browse(1,nil,E(subs[n.subcategory]),true)
        elseif id=="recenter" then
            -- The cursor's own move: Enter and Delete act at the character now, not on the
            -- scanner's object of before (review of #17, 2026-12-22).
            recenter(); touch("spot"); speak(T("CursorAtCharacter", "Cursor at character")..", "..spatial(n.cursor,n.actor.position))
        elseif id=="position" then
            local room=host.roomAt and host.roomAt(n.cursor)
            speak(T("Cursor", "Cursor")..", "..spatial(n.cursor,n.actor.position)..(room and ", "..host.roomDescription(room) or ""))
        elseif id=="partyPosition" then speak(n.actor.name..", "..spatial(n.actor.position))
        elseif id=="reviewToCursor" then
            local item=activeTarget(selected())
            if item then
                -- The cursor goes to the scanner's object, and that is what Enter uses, also
                -- where the ground at it lies outside its reach.
                touch("scanner")
                -- An object's transform can sit inside a wall or above the floor (a door's
                -- centre); browsing from there was refused at the first step. Stand the cursor
                -- on the walkable ground at the object when there is some.
                --
                -- A quest target, or an object with no ground at it, takes the end of the game's
                -- own route instead: the nearest point the party can actually be brought to
                -- (2026-11-28: on the captive's pod, 2.3 m above its floor, Delete said "no
                -- path"). The scanner then searches around where the party will stand.
                local spot=not item.questMarker and groundNear(item.position)
                -- In a fight the spot must be one the game can walk to: an enemy on a gallery
                -- above the party had ground under it, out of reach, and the game's A said "Not
                -- reachable" (2026-12-04, Torgga). The end of the game's own route is taken then.
                local fight=n.actor and n.actor.combat
                if spot and fight then
                    local route=reach(n.actor.position,spot,n.actor.entity)
                    if not (route and route.reached) then spot=nil end
                end
                local gap
                if not spot and n.actor and not item.nearbyPlace then
                    local route=reach(n.actor.position,item.position,n.actor.entity,item.entity,item.near or 3)
                    if route and route.reached and route.destination then
                        spot=copy(route.destination); gap=distance(spot,item.position)
                    end
                end
                n.cursor=spot or groundNear(item.position) or copy(item.position); n.audio.lastHeight=nil
                n.lastScan=-math.huge
                -- Within the camera's reach only (leash): beyond it the cursor stops at its
                -- edge on the way there, and says how far is left.
                local wanted=copy(n.cursor)
                local held
                n.cursor,held=leash(n.cursor)
                n.followWalk=nil
                -- On the pad the cursor is the layer's own until the stick or the camera moves,
                -- as after a flick (padStep). In a fight the game's hover goes there too, so the
                -- game's own A walks to it, as Delete does: a metre short of the item, on the
                -- character's side, since A on the item itself is its action (none on an ally).
                local actor=n.actor
                if actor and actor.keyboard==false then
                    if actor.combat and actor.selector and host.aimPoint then
                        local from=actor.position
                        local dx,dz=from[1]-n.cursor[1],from[3]-n.cursor[3]
                        local d=math.sqrt(dx*dx+dz*dz)
                        if d>0.05 then
                            local short=math.min(PAD_SHORT,d)
                            local near={n.cursor[1]+dx/d*short,n.cursor[2],n.cursor[3]+dz/d*short}
                            n.cursor=surface(near,1.5) or near
                        end
                    end
                    n.padOwn={at=copy(n.padAt or actor.position),target=actor.target,from=copy(actor.position)}
                    if actor.combat and actor.selector and host.aimPoint then
                        n.padOwn.aim=copy(n.cursor); host.aimPoint(n.padOwn.aim)
                    end
                    diagnose("pad-cursor-to-target",{item=item.name,cursor=copy(n.cursor),aim=n.padOwn.aim~=nil})
                end
                local text=F("CursorOnTarget", "Cursor on %s", item.name)
                if held then text=F("CursorAtReachEdge", "%s is beyond the camera's reach; cursor at its edge, %s from it", item.name, length(distance(n.cursor,wanted)))
                elseif gap and gap>1 then text=text..", "..F("NearestReachable", "nearest reachable point, %s from it", length(gap))
                elseif not spot and (item.questMarker or fight) then text=text..", "..T("NoRoute", "no route") end
                speak(text)
            else speak(T("NothingSelected", "Nothing selected")) end
        elseif id=="move" then walkTarget()
        elseif id=="interactReview" then interact(selected())
        elseif id=="menuReview" then
            local item=standsFor(touchedItem())
            -- The object's menu aims at the object; a stepped cell's aim would take it over.
            dropPadAim()
            if not item then speak(T("NothingSelected", "Nothing selected"))
            elseif not host.contextMenu or not host.contextMenu(item) then speak(T("GameMenuUnavailable", "Game menu unavailable")) end
        elseif id=="guide" then guideWalk()
        elseif id=="stopWalk" then stopWalk()
        elseif id=="howFar" then howFar()
        elseif id=="interactCursor" then useTarget()
        elseif id=="faceNorth" then
            n.facing=0
            speak(T("Facing", "Facing").." "..compass(0))
        elseif id=="where" or id=="describePlace" then
            local room=host.roomAt and host.roomAt(n.cursor)
            local fogged=host.fogAt and host.fogAt(n.cursor)==false
            speak((host.place(n.cursor,n.actor) or T("LocationUnknown", "Location unknown"))..(room and ", "..host.roomDescription(room) or "")
                ..(fogged and ", "..T("Unexplored", "unexplored") or ""))
        elseif id=="describe" then
            local item=standsFor(selected())
            if item and item.nearbyPlace then return describe(item,nil,nil,nil,nil,true) end
            speak(item and host.description(item) or T("NothingSelected", "Nothing selected"))
        elseif id=="inspectReview" or id=="inspectCursor" then
            local item=id=="inspectReview" and standsFor(selected()) or cursorItem()
            if not item or not host.inspect(item) then speak(T("InspectionUnavailable", "Inspection unavailable")) end
            release()
        elseif id=="upFloor" or id=="downFloor" then
            local dir=id=="upFloor" and 1 or -1; local best
            for _,height in ipairs(host.heights(n.cursor[1],n.cursor[3]) or {}) do
                if (height-n.cursor[2])*dir>0.2 and (not best or (height-best)*dir<0) then
                    local sample=surface({n.cursor[1],height,n.cursor[3]},0.3)
                    if sample then best=sample[2] end
                end
            end
            if best then n.cursor[2]=best; n.audio.lastHeight=nil; n.lastScan=-math.huge; n.followWalk=nil; touch("spot"); speak((dir>0 and T("SurfaceAbove", "Surface above") or T("SurfaceBelow", "Surface below"))..", "..spatial(n.cursor,n.actor.position))
            else speak((dir>0 and T("NoWalkableSurfaceAbove", "No walkable surface above") or T("NoWalkableSurfaceBelow", "No walkable surface below"))) end
        elseif id=="mark" then
            if not n.config.marks then speak(T("MarksOff", "Marks are off in the navigation settings")); return end
            local item=selected()
            if item and item.mark then
                host.removeMark(item.id); n.selected=nil; n.lastScan=-math.huge
                speak(F("MarkRemoved", "Mark removed: %s", item.name))
            else
                -- A mark goes where the exploration cursor stands, named after the object there
                -- or the room around it. On the map, on the floor found there at any height (the
                -- map cursor carries the character's), as the map's Enter takes it.
                local spot
                if n.map then
                    spot=groundNear(n.cursor,math.huge)
                    if not spot then speak(T("MapNoGround","No walkable ground there")); return end
                else spot=surface(n.cursor,0.6) or copy(n.cursor) end
                local there=cursorItem()
                local room=host.roomAt and host.roomAt(spot)
                local label=there and not there.mark and there.name or room and host.roomDescription(room,true) or nil
                local mark=host.addMark(spot,label); n.lastScan=-math.huge
                speak(F("MarkPlaced", "Mark placed: %s", mark.name)..", "..spatial(spot,n.actor.position))
            end
        elseif id=="ping" then local item=activeTarget(selected()); if item then n.audio.review(item,n) else speak(T("NothingSelected", "Nothing selected")) end
        elseif id=="overlay" then
            n.overlay=n.overlay=="continuous" and "steps" or n.overlay=="steps" and "off" or "continuous"
            n.audio.stop(); speak(T("NavigationOverlay", "Navigation overlay")..", "..E(n.overlay))
        elseif id=="wallMode" or id=="sonarMode" then
            local key=id=="wallMode" and "walls" or "sonar"
            -- "changes" sits before "continuous", so continuous still turns off in one press.
            n.config[key]=n.config[key]=="off" and "moving"
                or key=="walls" and n.config[key]=="moving" and "changes"
                or (n.config[key]=="moving" or n.config[key]=="changes") and "continuous" or "off"
            save(); speak((id=="wallMode" and T("WallTones", "Wall tones") or T("Sonar", "Sonar"))..", "..E(n.config[key]))
        elseif id=="turnStepLeft" or id=="turnStepRight" then
            n.facing=((math.floor(n.facing/45)+(id=="turnStepLeft" and -1 or 1))*45)%360
            speak(T("Facing", "Facing").." "..spatial({n.cursor[1]+math.sin(n.facing*math.pi/180),n.cursor[2],n.cursor[3]+math.cos(n.facing*math.pi/180)}))
        else
            local previous=id:match("^(.-)Previous$")
            local group=previous or id
            if matches(group,"all") and (characterKinds[group] or objectKinds[group] or group=="markers" or group=="unexplored" or group=="exits") then browse(previous and -1 or 1,group) end
        end
    end
    -- Each command is timed into the tick that ran it (a slow tick names it).
    do
        local act=n.action
        local function timed(id,started,...) tally("commands",clock()-started,id); return ... end
        function n.action(id)
            if n.search and id~="stopWalk" then finishSearch() end
            return timed(id,clock(),act(id))
        end
    end
    -- One cell of the cursor grid (dx right, dz forward, turned to the facing's 45-degree
    -- sector), with WrathAccess's cell readout. Held step keys repeat it; on the pad, B and a
    -- flick of the left stick give exactly one.
    local function step(dx,dz,now)
        -- On the map: MAP_STEP m toward the map's north, east, south or west, then what is
        -- there, the place (or unexplored), and where from the character.
        if n.map then
            local from,held=n.cursor,nil
            n.cursor,held=mapClamp({from[1]+dx*MAP_STEP,from[2],from[3]+dz*MAP_STEP}); n.lastMoveStepped=true
            touch("spot"); refresh(now,true); mapSettleUnder(); mapEdge(held)
            local parts,names={},{}
            for _,item in ipairs(n.items) do
                if item.id~=n.actor.id and flat(n.cursor,item.position)<=math.max(MAP_STEP/2,math.min(10,item.radius or 0)) then names[#names+1]=item.name end
            end
            if #names>0 then parts[#parts+1]=table.concat(names,", ") end
            local name,explored=mapPlaceText(n.cursor)
            n.map.place=explored~=false and name or false
            if name then parts[#parts+1]=name end
            local roomText,room=mapRoomText(n.cursor,explored)
            n.map.roomId=room and room.id or nil
            if roomText then parts[#parts+1]=roomText end
            parts[#parts+1]=spatial(n.cursor,n.actor.position)
            speak(table.concat(parts,"; "))
            return true
        end
        local r=math.floor((n.facing+22.5)/45)*45*math.pi/180
        dx,dz=dx*math.cos(r)+dz*math.sin(r),-dx*math.sin(r)+dz*math.cos(r)
        local from=n.cursor
        local intended={from[1]+dx*n.config.step,from[2],from[3]+dz*n.config.step}
        intended[1]=n.gridOrigin[1]+math.floor((intended[1]-n.gridOrigin[1])/n.config.step+0.5)*n.config.step
        intended[3]=n.gridOrigin[3]+math.floor((intended[3]-n.gridOrigin[3])/n.config.step+0.5)*n.config.step
        local ground=surface(intended,10)
        n.stepFrom=copy(from)
        local held
        n.cursor,held=leash(ground or intended); n.lastMoveStepped=true
        n.followWalk=nil; touch("spot"); reachEdge(held)
        refresh(now,true)
        -- WrathAccess's cell readout: where from the party; the ground; fog; what is here.
        local parts={spatial(n.cursor,n.actor.position)}
        local floor,fogged=host.surface(n.cursor)
        if not floor then parts[#parts+1]=T("NotWalkable", "not walkable")
        else
            -- The radar's bands: walked up to the character's climb height, then an edge down
            -- (no way back up), a fall where the drop hurts, and too high up.
            local dy=floor[2]-n.stepFrom[2]
            local climb=n.actor.climbHeight or 2.1
            local fall=host.extraData and host.extraData("FallDamageMinimumDistance",4) or 4
            if dy<-fall then parts[#parts+1]=F("FallDrop", "fall damage, drop %s", length(-dy))
            elseif dy<-climb then parts[#parts+1]=F("EdgeDrop", "edge, drop %s", length(-dy))
            elseif dy>climb then parts[#parts+1]=F("TooHighUp", "too high to climb, up %s", length(dy))
            elseif dy>0.15 then parts[#parts+1]=F("WalkableUp", "walkable, up %s", length(dy))
            elseif dy<-0.15 then parts[#parts+1]=F("WalkableDown", "walkable, down %s", length(-dy))
            else parts[#parts+1]=T("Walkable", "walkable") end
        end
        if fogged or host.fogAt and host.fogAt(n.cursor)==false then parts[#parts+1]=T("FogOfWar", "fog of war") end
        local names={}
        for _,item in ipairs(n.items) do
            if not item.nearbyPlace and math.abs(n.cursor[2]-item.position[2])<0.8 and distance(n.cursor,item.position)<=math.max(n.config.step/2,math.min(2.5,item.radius or 0.7)) then
                names[#names+1]=item.name
            end
        end
        if #names>0 then parts[#parts+1]=table.concat(names,", ") end
        speak(table.concat(parts,"; "))
        return not same(from,n.cursor)
    end
    -- B and a flick of the left stick (the extender's PadInput): one step of Shift+W, A, S, D.
    -- On the pad the cursor is otherwise the game's: a stepped cursor stays while the game's
    -- own spot, its d-pad target and the character stay put. In a fight on our turn the game's
    -- hover is put on it, so the game's A acts there, as Enter does on the keyboard.
    local function padStep(dx,dz)
        if not n.actor or n.overlay=="off" then return end
        local now=host.time()
        -- On the map a step moves the map cursor alone; the next pan of the game's map takes it back.
        if n.map then
            if step(dx,dz,now) then n.padStepped=true end
            return
        end
        n.padOwn=n.padOwn or {at=copy(n.padAt or n.cursor),target=n.actor.target,from=copy(n.actor.position)}
        if step(dx,dz,now) then n.padStepped=true end
        if n.actor.combat and n.actor.selector and host.aimPoint then n.padOwn.aim=copy(n.cursor); host.aimPoint(n.padOwn.aim) end
        diagnose("pad-step",{step={dx,dz},cursor=copy(n.cursor),aim=n.padOwn.aim~=nil})
    end
    local function movement(dt,now)
        if n.overlay=="off" then return false end
        local held=n.held
        local turning=(held.turnRight and 1 or 0)-(held.turnLeft and 1 or 0)
        -- The map cursor does not turn: up is the map's north. Said once per press.
        if n.map then
            if turning~=0 and not n.map.turnSaid then speak(T("MapNorthUp","On the map, up is north")) end
            n.map.turnSaid=turning~=0 or nil
            turning=0
        end
        if turning~=0 then
            local old=math.floor((n.facing+22.5)/45)%8; n.facing=(n.facing+turning*90*dt)%360
            if old~=math.floor((n.facing+22.5)/45)%8 then
                n.audio.cue("compass_north",n.cursor,{n.cursor[1],n.cursor[2],n.cursor[3]+6},n.facing,n.config.volume)
            end
        end
        local secondary=held.stepForward or held.stepBackward or held.stepLeft or held.stepRight
        local dx=(held[secondary and "stepRight" or "right"] and 1 or 0)-(held[secondary and "stepLeft" or "left"] and 1 or 0)
        local dz=(held[secondary and "stepForward" or "forward"] and 1 or 0)-(held[secondary and "stepBackward" or "backward"] and 1 or 0)
        if dx==0 and dz==0 then n.stepAt=0; return false end
        local stepped=(n.overlay=="steps")~=not not secondary
        if stepped then
            if now<n.stepAt then return true end
            n.stepAt=now+(n.stepAt==0 and 0.35 or 0.1)
            return step(dx,dz,now)
        end
        -- On the map: the map's north is up, and the cursor flies over walls, faster.
        if n.map then
            local scale=n.config.speed*MAP_SPEED*dt/math.sqrt(dx*dx+dz*dz)
            local from,held=n.cursor,nil
            n.cursor,held=mapClamp({from[1]+dx*scale,from[2],from[3]+dz*scale}); n.lastMoveStepped=false
            touch("spot"); mapEdge(held)
            return true
        end
        local r=n.facing*math.pi/180
        dx,dz=dx*math.cos(r)+dz*math.sin(r),-dx*math.sin(r)+dz*math.cos(r)
        local scale=n.config.speed*dt/math.sqrt(dx*dx+dz*dz)
        local from=n.cursor
        local intended={from[1]+dx*scale,from[2],from[3]+dz*scale}
        local traced=host.trace(from,intended)
        -- A blocked diagonal carries on along whichever axis is free (WrathAccess).
        if traced and same(traced,from) and dx~=0 and dz~=0 then
            traced=host.trace(from,{intended[1],from[2],from[3]})
            if same(traced,from) then traced=host.trace(from,{from[1],from[2],intended[3]}) end
        end
        local held
        n.cursor,held=leash(traced or from); n.lastMoveStepped=false
        reachEdge(held)
        if not same(from,n.cursor) then n.followWalk=nil; touch("spot") end
        return not same(from,n.cursor)
    end
    -- Let the game select other party members and center the camera. Take only
    -- the current group's key when it can switch to or from a summon.
    local summonKey
    local function publish()
        local chords={}
        summonKey=nil
        if n.menu then
            if n.menu.capture then
                chords=captureChords
            else for _,key in ipairs({"UP","DOWN","LEFT","RIGHT","RETURN","KP_ENTER","ESCAPE","SPACE","HOME","END"}) do chords[#chords+1]=keys.chord(key) end end
        else
            local armed=combat~=nil and combat.armed~=nil
            for _,binding in ipairs(n.bindings) do
                if (n.enabled or binding.id=="toggle") and (armed or not keys.aiming[binding.id]) then for _,chord in ipairs(binding.chords) do chords[#chords+1]=chord end end
            end
            if n.enabled and n.actor.keyboard~=false and n.actor.plain and not n.map and host.summonSlot then
                local slot=host.summonSlot(n.actor)
                local key=slot and keys.scan["F"..slot]
                if key and not n.keymap[key] then
                    summonKey=key
                    chords[#chords+1]=key
                end
            end
        end
        n.context="world/"..n.actor.context.."/"..n.serial
        if n.actor.keyboard~=false then host.publish(n.context,chords) end
        if not host.padPublish then return end
        local pads={}
        if n.menu then for chord in pairs(n.padMenu) do pads[#pads+1]=chord end
        elseif n.enabled then
            if n.padLayout~=n.config.padLayout then
                n.padLayout,n.padmap=n.config.padLayout,{}
                for _,entry in ipairs(keys.padFor(n.padLayout)) do n.padmap[entry.chord]=entry end
            end
            -- Bare buttons only on the plain world HUD: aiming, d-pad left and right are the game's
            -- target cycle. Up and down stay ours while an action is readied (not on the radial).
            local aiming=n.actor.armed and not n.actor.radials
            for chord,entry in pairs(n.padmap) do
                -- A is ours only after a scanner step and off the radial (keys scannerA), and while
                -- that step's object is still selected: gone from the scan (out of range, another
                -- level), A is the game's again rather than ours saying nothing is selected.
                local scannerOk=not entry.scanner or n.touched=="scanner" and n.selected~=nil and not n.actor.radials
                if n.map then
                    -- On the map the bare buttons are ours (the game's page eats its d-pad), the
                    -- game's own buttons under B (Jump, Sneak) are not, and A is the game's: it
                    -- travels from a shrine under the centre cursor, and the pad has no world
                    -- cursor of ours to put.
                    if padWanted(entry) and not entry.tap and not entry.scanner then pads[#pads+1]=chord end
                elseif padWanted(entry) and scannerOk and (not entry.plain or n.actor.plain or (entry.aiming and aiming)) then pads[#pads+1]=chord end
            end
        end
        n.padContext="pad/"..n.context
        host.padPublish(n.padContext,pads)
    end
    -- Pad chords run the same actions as their keys; in settings, bare buttons stand for keys.
    local function padPoll()
        local context=n.padContext
        for _=1,32 do
            local eventContext,chord=host.padPoll()
            if not eventContext then break end
            if eventContext==context then
                if n.menu then
                    local key=n.padMenu[chord]; if key then menuKey(key,false) end
                else
                    local entry=n.padmap and n.padmap[chord]
                    if entry and not padWanted(entry) then entry=nil end
                    local id=entry and (entry.armed and combat and combat.armed and entry.armed or entry.id)
                    if entry and entry.step then padStep(entry.step[1],entry.step[2])
                    elseif entry and entry.tap then
                        local ok=host.padTap and host.padTap(keys.padButtons[entry.tap])
                        diagnose("pad-tap",{button=entry.tap,chord=chord,accepted=ok==true})
                    elseif id then n.action(id); diagnose("pad-command-result",{action=id,chord=chord}) end
                end
                if not n.actor or context~="pad/world/"..n.actor.context.."/"..n.serial then break end
            end
        end
    end
    -- The keyboard's camera, with "Camera follows the cursor" on (2026-12-19): the cursor is
    -- where the camera looks, as the pad's cursor is the camera's spot. Written on each change
    -- of the cursor (host.cameraTo), never held against the game frame by frame; every
    -- CAMERA_CHECK s the camera's destination is compared with the last write, and one the game
    -- moved more than a metre is written back (logged). Out of a fight the cursor goes with the
    -- walking character, quietly, as the pad's camera does, until the player moves it. In a
    -- fight, while another acts, the game's camera shows who acts and nothing is written; at
    -- the start of our turn the cursor comes back to the character, as the pad's selector does.
    -- A change of the character steered brings it there too, as the game's camera goes there.
    -- Also the passive camera log (host.cameraWatch), on the keyboard with the setting on or off.
    local CAMERA_CHECK=0.5
    local function cameraTick(now)
        local a=n.actor
        if not a then return end
        local switched=n.camActorId~=nil and n.camActorId~=a.id
        n.camActorId=a.id
        if n.camActorAt and distance(n.camActorAt,a.position)>0.02 then n.camMovedAt=now end
        n.camActorAt=copy(a.position)
        local moving=n.camMovedAt~=nil and now-n.camMovedAt<PAD_SETTLE
        if a.keyboard~=false and host.cameraWatch then
            local w=n.walkWatch
            host.cameraWatch({position=a.position,moving=moving,follows=follows(),written=n.camWritten,lastKey=n.lastKey,
                combat=a.combat==true,walk=w and {target=w.target,legs=w.legs,order=n.lastOrder,
                since=math.floor((now-w.started)*10+0.5)/10} or nil})
        end
        if not follows() or not host.cameraTo then giveCamera(); n.wasOurTurn=nil; return end
        -- The Options can turn it on again in between.
        if host.holdEdgePan and now-(n.edgePanAt or -math.huge)>=CAMERA_CHECK then n.edgePanAt=now; host.holdEdgePan(true) end
        if switched then recenter(); n.followWalk=nil end
        local ours=a.combat and combat and combat.ourTurn and combat.ourTurn() or false
        if ours and not n.wasOurTurn then
            recenter(); n.followWalk=nil
            diagnose("camera-turn-home",{cursor=copy(n.cursor)})
        end
        n.wasOurTurn=ours
        if a.combat and not ours then n.camWritten=nil; return end
        if not a.combat and n.followWalk and moving and not same(n.cursor,a.position) then
            if distance(n.cursor,a.position)>3 then n.audio.lastHeight=nil end
            n.cursor=copy(a.position)
            -- The rooms passed on the way are not said afterwards at the next key (heard
            -- 2026-12-19): the cursor's room is kept quietly while it follows.
            if host.roomAt and now-(n.followRoomAt or -math.huge)>=0.5 then
                n.followRoomAt=now
                local room=host.roomAt(n.cursor); if room then n.roomId=room.id end
            end
        end
        local write=not n.camWritten or distance(n.camWritten,n.cursor)>0.05
        if not write and now-(n.camCheckAt or -math.huge)>=CAMERA_CHECK then
            n.camCheckAt=now
            local state=host.cameraState and host.cameraState()
            local d=state and state.destination
            if d and math.sqrt((d[1]-n.camWritten[1])^2+(d[3]-n.camWritten[3])^2)>1 then
                -- Not in the player's control and on the character itself: the game brought its
                -- camera home, as after a way out that moved the party (2026-12-21: 127 m, the
                -- old spot written back every half second). The cursor goes there too.
                if state.inControl==false and math.sqrt((d[1]-a.position[1])^2+(d[3]-a.position[3])^2)<=2 then
                    recenter(); n.followWalk=nil
                    diagnose("camera-home-by-game",{destination=d,written=copy(n.camWritten)})
                else
                    diagnose("camera-taken",{destination=d,written=copy(n.camWritten),inControl=state.inControl})
                end
                write=true
            end
        end
        if write and host.cameraTo(n.cursor) then n.camWritten=copy(n.cursor) end
    end
    local tickBody
    -- The glossary's sound and the graph's key capture, before the world's own tick: both run
    -- in the Options, where the world has no character and its tick ends at once.
    local function settingsTick(now)
        local s=n.sample
        if s and not s.played and now>=s.at then
            s.played,s.untilAt=true,now+SAMPLE_HOLD
            host.audioActive(true)
            for _,name in ipairs(s.entry.sounds) do host.cue(name,n.config.volume,s.entry.pan or 0,s.entry.pitch or 1) end
        elseif s and s.played and now>=s.untilAt then n.sample=nil
        elseif s and s.played then host.audioActive(true) end
        local l=n.listening
        if not l then return end
        host.publish(l.context,captureChords)
        for _=1,32 do
            local context,chord,repeated=host.poll()
            if not context then break end
            if context==l.context and not repeated then
                local result=settings.capture(l.id,chord)
                if result and result~="conflict" then n.listening=nil; host.release() end
                if result then l.done(result) end
                if not n.listening then break end
            end
        end
    end
    function n.tick()
        watch={start=clock(),parts={}}; watch.last=watch.start
        settingsTick(host.time())
        tickBody()
        lap("rest"); report()
    end
    function tickBody()
        local actor=host.context()
        lap("context")
        if watch then watch.contextParts=host.contextParts end
        if not n.map and not (actor and actor.map) then forgetMap() end
        if not actor then
            dropSearch(true)
            -- The journal's map opens and closes through ticks with no context: the world
            -- cursor as it stood (leaveMap has given it back) is kept for the map's side of them.
            local wasMap=n.map~=nil
            if n.map then leaveMap("context lost") end
            if n.actor then
                release(); n.audio.stop()
                if n.walkWatch then n.walkWatch.lost=host.time() end -- weighed when the world is back, below
                n.blockedCursor={cursor=copy(n.cursor),gridOrigin=n.gridOrigin and copy(n.gridOrigin),roomId=n.roomId,
                    scene=n.actor.context,fromMap=wasMap}
            end
            forgetPad(); n.actor=nil; n.menu=nil; n.lastTime=nil; return
        end
        local now=host.time()
        if not n.actor or actor.context~=n.actor.context then
            -- The way under way: another character's, or another level's, is watched no more; ordered again
            -- (goOn), it sent the new one there. Nor is it ordered again after a screen or a dialogue. The
            -- game's own save takes the HUD away too, for a second, and stops the walk: that one goes on.
            local last=n.actor and n.actor.context or n.blockedCursor and n.blockedCursor.scene
            if last and last~=actor.context then endWatch("switched") end
            local w=n.walkWatch
            local saved=w and w.lost and now-w.lost<=SAVE_GAP and host.savedSince and host.savedSince(w.lost)
            if w and w.lost and not saved then w.again=nil end
            if w then w.lost=nil end
            local use=saved and n.useOnArrival or nil
            dropSearch()
            if n.map then leaveMap("scene changed") end
            release(); dropPadAim(); n.actor=actor; recenter(); n.items={}; n.view={}; n.selected=nil; n.menu=nil; n.trapsSaid={}
            n.useOnArrival=nil; n.asking=nil
            -- Back from the map, or on to it, on the same level and character: the world cursor
            -- where it was (the map keeps it for Escape). Any other return recenters.
            local kept=n.blockedCursor; n.blockedCursor=nil
            if kept and kept.scene==actor.context and (kept.fromMap or actor.map==true) then
                n.cursor=kept.cursor; n.gridOrigin=kept.gridOrigin or copy(kept.cursor); n.roomId=kept.roomId
                diagnose("map-world-cursor-kept",{cursor=copy(n.cursor),fromMap=kept.fromMap})
            end
            applyPendingCursor(actor,now)
            n.useOnArrival=use
        else
            -- Carried off within the level (the camp, a waypoint, a door that leads far away): the cursor
            -- comes along. Left behind, it listed the place that was left, a kilometre off, and Delete
            -- began a walk of 262 m on the beach for a target in the camp (2026-12-28).
            local from=n.actor.position
            local carried=distance(from,actor.position)>CARRIED
            n.actor=actor
            if carried then
                diagnose("carried",{from=copy(from),to=copy(actor.position)})
                -- A walk whose end is further off now is no walk under way. One the game leads through a
                -- passage of its own goes on, and what was chosen for it stays chosen.
                local w=n.walkWatch
                local goal=w and (w.final or w.position)
                local on=goal and distance(actor.position,goal)<distance(from,goal)
                if w and not on then endWatch("carried"); n.useOnArrival=nil end
                if not (on or n.passageWatch or n.passageRetry) then n.selected=nil end
                dropPadAim(); n.items={}; n.view={}
                -- On the journal's map it is the world's cursor, kept there for the way back.
                if n.map then n.map.saved.cursor,n.map.saved.gridOrigin,n.map.saved.roomId=copy(actor.position),copy(actor.position),nil
                else recenter() end
            end
        end
        -- Saved keys that clashed went back to their defaults (keys.restore): said once, when the
        -- world first has a character, and saved so.
        if n.keysGivenUp then
            for _,id in ipairs(n.keysGivenUp) do
                for _,binding in ipairs(n.bindings) do
                    if binding.id==id then
                        speak(F("KeyBackToDefault","The key for \"%s\" clashed with another and is back to its default, %s",
                            settings.label({binding=binding,label=binding.label}),settings.value({binding=binding})),false)
                    end
                end
            end
            if #n.keysGivenUp>0 then save() end
            n.keysGivenUp=nil
        end
        -- Enter's use is the character's who was given it: another taken over on the way walked
        -- off and used it.
        if n.useOnArrival and n.useOnArrival.actor~=actor.id then n.useOnArrival=nil end
        -- The journal's map cursor (map mode): on with the map page's Map stop, off with anything else.
        local wantMap=actor.map==true
        if wantMap and not n.map then enterMap(now)
        elseif not wantMap and n.map then leaveMap("map stop left"); applyPendingCursor(actor,now) end
        -- Following the cursor, the camera faces the way Q and E turned the listener.
        if host.keepNorth then host.keepNorth(n.config.northUp~=false,follows() and n.facing or 0) end
        if n.minigames and n.enabled and not n.menu and not n.map then n.minigames.tick(actor,n.keysFor) end
        -- On the pad the layer moves no cursor of its own: the cursor is where the game's camera
        -- looks in its pan mode (left stick click), else the character; the listener faces the
        -- way the camera does (controller plan 5a).
        local padMoved=false
        if actor.keyboard==false and n.map then
            -- The pad's map cursor is the game's centre cursor (host.mapPadState): it follows the
            -- game's map as the left stick pans it, and stays where a step or Home put it until then.
            local at,m=actor.mapLookat,n.map
            if at and not m.padAt then
                -- The centre read only after the map cursor started: it goes there, and says so.
                n.cursor={at[1],n.cursor[2],at[2]}; touch("spot"); n.lastScan=-math.huge; n.settledId=nil
                speak(T("MapCursorAtCentre","at the centre of the map")..", "..mapWhere(n.cursor))
                m.padAt={at[1],at[2]}
            elseif at and not (math.abs(at[1]-m.padAt[1])<0.05 and math.abs(at[2]-m.padAt[2])<0.05) then
                local to={at[1],n.cursor[2],at[2]}
                if flat(n.cursor,to)>=0.05 then n.cursor=to; padMoved=true; n.padMovedAt=now; touch("spot") end
                m.padAt={at[1],at[2]}
            end
        elseif actor.keyboard==false then
            -- Not the view in a fight: the game swings it onto whoever acts there. But on our
            -- turn the game's selector is up, moved by the left stick, and A walks to it: the
            -- cursor follows it, as W, A, S, D move the keyboard's (2026-12-03).
            local aim=actor.combat and actor.selector or not actor.combat and actor.aim or nil
            local at=aim and (surface(aim,3) or aim) or actor.position
            -- A flick-stepped cursor is given back when the game's spot, its d-pad target or the
            -- character moves, or our turn's selector goes.
            local own=n.padOwn
            if own and (distance(own.at,at)>=0.05 or own.target~=actor.target or distance(own.from,actor.position)>=0.5
                or own.aim and not (actor.combat and actor.selector)) then
                dropPadAim()
            elseif own and own.aim and host.aimPoint then host.aimPoint(own.aim) end
            n.padAt=copy(at)
            -- Aiming, the game jumps its selector onto the target it picks; the keyboard's cursor
            -- stays where it was while period and comma choose, so the pad's does too. A move the
            -- left stick made is followed while aiming as well, so a spot can be planned with an
            -- action readied (2026-12-06; held still for every move since 1336678).
            local aiming=actor.combat and combat and combat.armed~=nil
            if aiming and actor.stick and not n.padAimLogged then
                n.padAimLogged=true
                diagnose("pad-aim-stick",{selector=actor.selector and copy(actor.selector) or nil,cursor=copy(n.cursor),armed=combat.armed and combat.armed.name})
            elseif not actor.stick then n.padAimLogged=nil end
            -- Only a push made with the action already readied and the radial shut: the stick
            -- that points on the radial is the same stick, and the selector jumps onto the
            -- target right after the pick.
            if aiming and actor.stick and not actor.radials then n.padAimSteering=true
            elseif not n.padSteering then n.padAimSteering=nil end
            if aiming and n.padAimSteering and aim~=nil then aiming=false end
            -- The cursor follows the camera's spot always, but speaks only for a move the left
            -- stick made: from the push until it has rested after the stick is let go. The game
            -- moves that spot by itself too (onto whoever acts, back to the character, onto the
            -- target after an action), and those moves would be said over the turn and the log.
            if actor.stick then n.padSteering=true; touch("spot") end
            if not n.padOwn and not aiming and not same(n.cursor,at) then
                padMoved=aim~=nil and n.padSteering==true and distance(n.cursor,at)>=0.05
                -- Each glide the game made on its own is logged once, where it began.
                if not padMoved and aim~=nil and distance(n.cursor,at)>=0.05 then
                    if now-(n.padQuietAt or -math.huge)>=PAD_SETTLE then
                        diagnose("pad-follow-quiet",{from=copy(n.cursor),to=copy(at),combat=actor.combat==true})
                    end
                    n.padQuietAt=now
                end
                -- The height tone counts on along a glide (the stick's pan, the character
                -- walking); a jump onto another spot starts it over, as the radar does.
                if distance(n.cursor,at)>3 then n.audio.lastHeight=nil end
                n.cursor=copy(at)
            end
            if padMoved then n.padMovedAt=now; n.lastMoveStepped=false
            elseif n.padSteering and not actor.stick and (n.padMovedAt==nil or now-n.padMovedAt>=PAD_SETTLE) then
                n.padSteering=nil
            end
            if actor.yaw then n.facing=actor.yaw end
            -- Walking with the left stick out of a fight moves and looks at once, and the party
            -- follows: the game's target passes from one companion to the next, and their earcons
            -- would play over the walk. The stick pushed with the camera on the
            -- character, or the character still on its way, counts as walking, until it has stood
            -- PAD_SETTLE. A panned camera or a fight's cursor searching a world that stands still
            -- keeps its earcons.
            local walking=not actor.combat and (actor.stick and actor.aim==nil
                or n.padFrom~=nil and distance(n.padFrom,actor.position)>=0.02)
            n.padFrom=copy(actor.position)
            if walking then n.padWalkedAt=now end
            n.padWalking=n.padWalkedAt~=nil and now-n.padWalkedAt<PAD_SETTLE
            -- The game's own target cycle (the d-pad): each new target is said as period and
            -- comma say a creature, with the combat preview after it, and nothing while it stays.
            -- What the game writes under its cursor is not read: the game rewrites it by itself
            -- at the start of a turn and after every action, which would cut the combat log off.
            local key=actor.target~=nil and tostring(actor.target) or nil
            local moved=key~=n.padTargetKey
            if moved then
                n.padTargetKey=key
                if actor.target~=nil and not n.describeEntity(actor.target,n.padWalking) then
                    speak(host.entityName and host.entityName(actor.target) or T("h036798aag09c4g43abg9d5dg1e2c5153d973", "target"))
                end
            end
            -- A press of previous or next target (d-pad left, right) is said by the target change
            -- above, and only there, whenever the game's cycle holds more than one: the game
            -- moves its target a few frames after the press, so reading on the press would say
            -- the old target first. A cycle that cannot change
            -- is said on the press itself, by the game's own count of what it holds: none is
            -- "no target", and one already held is said again (the pad's general rule, as
            -- a11y-graph-nav on screens). Out of a fight that one target may be only hovered,
            -- with no Selection (Mage Armour by Gale).
            -- The game's A on its target with an action readied: a target the game will not take
            -- is refused in silence, so the game's reason is said, as I says it on the keyboard.
            -- Only once the action has stood readied with the radial shut a tick: the A that
            -- picks it on the radial aims at the character itself.
            if actor.confirm and n.padReadied==actor.armed and combat and combat.padConfirm then combat.padConfirm() end
            -- The game's own A acts on its own target: the spot's.
            if actor.confirm then touch("spot") end
            n.padReadied=not actor.radials and actor.armed or nil
            local serial,button
            if host.padNavPress then serial,button=host.padNavPress() end
            if serial and serial~=n.padPressSeen then
                local fresh=n.padPressSeen~=nil
                n.padPressSeen=serial
                local current=actor.target or actor.hovered
                if fresh and actor.armed and not moved and (button=="DPadLeft" or button=="DPadRight") then
                    if actor.selectable==0 then speak(T("CombatNoTarget", "No target"))
                    elseif actor.selectable==1 and current~=nil then n.describeEntity(current) end
                end
            end
        else forgetPad() end
        lap("pad")
        if host.padEnabled and n.padEnabled~=n.config.padChords then
            n.padEnabled=n.config.padChords; host.padEnabled(n.padEnabled)
            -- Switched off from the pad's own settings: nothing could close them then.
            if not n.padEnabled and actor.keyboard==false then n.menu=nil end
        end
        local dt=math.max(0,math.min(0.05,n.lastTime and now-n.lastTime or 0)); n.lastTime=now
        hearAnswer(now)
        -- One begun in this tick has had its share of the frame.
        local searching=n.search
        if not searching then
            watchWalk(now)
            watchPassage(now)
            watchJump(now)
        end
        -- Standing in a hazard (fire, acid, a poison cloud): said once on stepping in.
        if host.hazardAt and now-(n.hazardCheckAt or -math.huge)>=0.5 then
            n.hazardCheckAt=now
            local name=host.hazardAt(n.actor.position)
            if name and name~=n.standingIn then speak(F("StandingInHazard", "Standing in: %s",name)) end
            n.standingIn=name
        end
        lap("walk and hazard")
        publish()
        lap("publish")
        local context=n.context
        local pressedHeld={}
        for _=1,96 do
            local eventContext,chord,repeated=host.poll()
            if not eventContext then break end
            if eventContext==context then
                if n.menu then menuKey(chord,repeated)
                elseif chord==summonKey and not repeated then
                    local target=host.cycleSummon(n.actor,chord-keys.scan.F1+1)
                    diagnose("summon-switch",{chord=chord,target=target})
                    if target then
                        -- The next tick reads the new actor. Do not move or finish a route for the old one.
                        dropSearch()
                        return
                    end
                else
                    local binding=n.keymap[chord]
                    if binding then n.lastKey=binding.id end
                    if binding and not binding.held and (not repeated or binding.repeatable) then
                        n.action(binding.id); diagnose("command-result",{action=binding.id,chord=chord})
                    elseif binding and binding.held and not repeated then
                        finishSearch()
                        pressedHeld[chord]=true
                        diagnose("held-key",{action=binding.id,chord=chord})
                    end
                end
                if n.context~=context or not n.actor or context~="world/"..n.actor.context.."/"..n.serial then break end
            end
        end
        lap("keys")
        if host.padPoll and n.actor then padPoll() end
        lap("pad chords")
        -- After the keys: the search's end gives the keys back (release), which would drop one waiting.
        if searching and n.search==searching then advanceSearch() end
        lap("way search")
        n.held={}
        for _,chord in ipairs(host.held() or {}) do
            local binding=n.keymap[chord]; if binding then n.held[binding.id]=true end
        end
        local tapped=false
        if n.context==context and not n.menu then
            -- A complete press/release can arrive between two game ticks. The
            -- broker still queued that press; give it one frame of movement.
            for chord in pairs(pressedHeld) do
                local binding=n.keymap[chord]
                if binding and not n.held[binding.id] then n.held[binding.id]=true; tapped=true end
            end
        end
        -- A walk the mod started stops at the first press of a cursor key, as the player's
        -- autowalks in other games stop at a movement key (the player's wish, 2026-12-12): there
        -- was no way to call the party back but Shift+Backspace. The cursor still moves as ever.
        local cursorKeys=n.held.forward or n.held.backward or n.held.left or n.held.right
            or n.held.stepForward or n.held.stepBackward or n.held.stepLeft or n.held.stepRight
        -- Not on the map: its cursor looks around while the party walks there.
        if cursorKeys and not n.cursorKeysHeld and (n.walkWatch or n.jumpWatch) and n.actor and not n.actor.combat
            and n.context==context and not n.menu and not n.map then stopWalk() end
        n.cursorKeysHeld=cursorKeys
        if n.enabled and not n.menu then
            -- The pad's cursor is the camera's, read every 0.2 s: it counts as moving until it
            -- has stood still a little longer, so what settling says comes once, when the stick
            -- rests, and not after every reading (only once was heard, 2026-12-03).
            local padGliding=n.padMovedAt~=nil and now-n.padMovedAt<PAD_SETTLE
            local moved=movement(tapped and math.max(dt,1/60) or dt,now) or padMoved or padGliding or n.padStepped==true
            n.padStepped=nil
            lap("movement")
            local attempting=n.held.forward or n.held.backward or n.held.left or n.held.right
                or n.held.stepForward or n.held.stepBackward or n.held.stepLeft or n.held.stepRight
            local outcome=attempting and (moved and "moving" or "blocked") or "idle"
            if outcome~=n.lastMovementOutcome or attempting and now-(n.lastMovementDiagnostic or -math.huge)>=2 then
                diagnose("cursor-movement",{outcome=outcome,held=n.held,dt=dt,trace=host.lastTrace})
                n.lastMovementOutcome=outcome; n.lastMovementDiagnostic=now
            end
            -- The map's markers are read at a key (each asks for a fresh list) and as a glide begins,
            -- not all the time: nothing but a person moves on the open map.
            if not n.map then refresh(now,false)
            elseif n.lastScan==-math.huge or moved and not n.wasMoving then refresh(now,true) end
            lap("refresh")
            if n.map then mapGlide(now,moved); lap("map"); return end
            -- Crossing into another room is said once, without cutting off other speech, and
            -- not on ground the fog still hides (WH40KRTAccess).
            local fogged=moved and host.fogAt and host.fogAt(n.cursor)==false
            local room=moved and not fogged and host.roomAt and host.roomAt(n.cursor)
            if room and room.id~=n.roomId then
                if n.roomId then speak(host.roomDescription(room),false) end
                n.roomId=room.id
            end
            -- Footsteps (WrathAccess's terrain sound under the cursor): the game's own step on
            -- the ground's material each 0.75 m the cursor travels, so its pace is heard. Not
            -- while the character itself walks, whose real steps play then (on the pad the
            -- cursor is the walking character), and not across a jump of the cursor.
            local footFrom,footActor=n.footFrom,n.footActor
            n.footFrom,n.footActor=copy(n.cursor),copy(n.actor.position)
            if n.config.footsteps and moved and footFrom and host.footstep
                and not (footActor and distance(footActor,n.actor.position)>0.02) then
                local d=distance(footFrom,n.cursor)
                n.footTravel=d>3 and 0 or (n.footTravel or 0)+d
                if n.footTravel>=0.75 then
                    n.footTravel=0
                    local material=host.groundMaterial and host.groundMaterial(n.cursor)
                    local level=FOOTSTEP_LEVELS[n.config.footstepVolume] or "Medium"
                    local posted=material and host.footstep(material,level) or false
                    -- Each change of material, or of the game's answer, is logged once.
                    local said=tostring(material)..":"..tostring(posted)
                    if said~=n.footLogged then
                        n.footLogged=said
                        diagnose("footstep",{material=material,level=level,posted=posted})
                    end
                end
            end
            -- Earcons while gliding: crossing the fog boundary, entering and leaving an
            -- object's footprint (WrathAccess fog_enter/fog_exit, object_enter/object_exit).
            if moved and now-(n.cueAt or -math.huge)>=0.1 then
                n.cueAt=now
                local fog=host.fogAt and host.fogAt(n.cursor)
                if fog~=nil and n.inFog~=nil and (fog==false)~=n.inFog then
                    n.audio.cue(fog==false and "fog_enter" or "fog_exit",n.cursor,n.cursor,n.facing,n.config.volume)
                end
                if fog~=nil then n.inFog=fog==false end
                -- The party stands round the cursor wherever it starts: passing over it is as
                -- quiet as its sonar (a11y-world-audio), unless the scanner is on Characters.
                local under=cursorItem(); if under and under.party and not n.partyAudible then under=nil end
                local id=under and under.id
                if id~=n.underId then
                    n.audio.cue(id and "object_enter" or "object_exit",n.cursor,under and under.position or n.cursor,n.facing,n.config.volume)
                    n.underId=id
                end
                -- Crossing onto a dangerous surface plays the hazard sound, crossing off it the
                -- same sound lower, so a quick sweep hears where each patch begins and ends
                -- (the player's design, 2026-12-09: no loop, no name).
                local hazard=host.hazardAt and host.hazardAt(n.cursor)~=nil
                if n.config.hazardCues and n.onHazard~=nil and hazard~=n.onHazard then
                    n.audio.cue("hazard-zone",n.cursor,n.cursor,n.facing,n.config.volume,hazard and 1 or 0.7)
                    n.hazardCueAt=now
                end
                n.onHazard=hazard
            end
            lap("room and cues")
            if n.wasMoving and not moved then
                -- On settling on a dangerous surface, its sound once more: the spot the party
                -- would be sent to. Not twice when the crossing itself has just sounded.
                if n.config.hazardCues and host.hazardAt and host.hazardAt(n.cursor) and now-(n.hazardCueAt or -math.huge)>=0.3 then
                    n.audio.cue("hazard-zone",n.cursor,n.cursor,n.facing,n.config.volume)
                end
                -- On settling, the object under the cursor, only when it changed.
                local item=cursorItem()
                -- Not the character itself: the cursor rests beside it after every walk it
                -- followed (heard 2026-12-19: "lenar, north, 0.1 metres" at each nudge). A
                -- companion the cursor rests on is still named. In a fight resting on the
                -- character is said: it gives up the planned spot.
                local quiet=item and n.actor and not n.actor.combat and item.id==n.actor.id
                if item and item.id~=n.settledId and not quiet then describe(item) end
                n.settledId=item and item.id
                -- Resting on the character itself is no place to walk to: the game finds no
                -- route to the ground it stands on, which was said as "No path to cursor"
                -- (heard 2026-12-04).
                -- In a fight, a reachable resting place is the planned spot, with an action
                -- readied or not (2026-12-06): a target's preview then answers from there
                -- (a11y-combat's planSpot, the pad's first Delete). Resting on the character
                -- gives it up.
                -- With an action readied that is used at the ground (Jump), the resting place is
                -- where it goes, not a walk: no planned spot and no route; a11y-combat's restAt
                -- below says the game's answer for the point (heard 2026-12-09: the walking route
                -- said at every rest while aiming a jump).
                local atGround=n.actor.combat and combat and combat.aimsAtGround and combat.aimsAtGround()
                local planning=n.actor.combat and combat and combat.planSpot and not atGround
                if planning and item and item.id==n.actor.id then combat.clearSpot() end
                if n.actor.combat and not atGround and not (item and item.id==n.actor.id) then
                    local route=host.path(n.actor.position,n.cursor,n.actor.entity)
                    if planning then
                        local reach=route and route.reached and (not n.actor.movement or route.cost<=n.actor.movement+0.05)
                        if reach then combat.planSpot(copy(n.cursor)) else combat.clearSpot(); watchRoute(route) end
                    end
                    -- After a step it follows the cell readout instead of cutting it off. A hazard
                    -- the walk there ends in or crosses follows, where it can still change the
                    -- choice (WH40KRTAccess's path preview).
                    -- Said here, so with the confirmation off Delete on this spot walks at once
                    -- (a11y-combat planMove), while all this still holds.
                    n.previewedAt={point=copy(n.cursor),from=copy(n.actor.position),actor=n.actor.id,movement=n.actor.movement,
                        turn=combat and combat.turnKey}
                    speak(route and route.reached and costText(route) or T("NoPathToCursor", "No path to cursor"),
                        not n.lastMoveStepped)
                end
                -- With an area spell readied, who the area would catch where the cursor rests
                -- (a11y-combat's restAt), queued after the path once the game has aimed there;
                -- on the creature aimed at, its preview stays the answer.
                if combat and combat.restAt then combat.restAt(copy(n.cursor),item and item.id) end
                -- Hidden, in a fight or not: what the spot would be like, queued after the rest.
                local stealth=host.stealthAt and host.stealthAt(n.cursor,n.items)
                if stealth then
                    local text=stealthText(stealth)
                    if text then speak(text,false) end
                else n.stealthLight=nil end
            end
            lap("settle")
            -- "While moving" includes pressing against a wall, so the cue
            -- explaining the stop remains audible while movement is attempted.
            n.wasMoving=moved; n.audio.tick(n,now,moved or not not attempting)
            lap("audio")
        elseif not n.sample then n.audio.stop() end
        cameraTick(now)
        lap("camera")
    end
    -- For the pad's left stick (a11y-pad onAxis): a walk the mod watches, and stopping it.
    function n.walking() return (n.walkWatch~=nil or n.jumpWatch~=nil or n.search~=nil) and n.actor~=nil and not n.actor.combat end
    -- The keyboard's camera is the cursor's (cameraTick): off the character on purpose, so the
    -- old "camera is far away" warning (a11y-nav cameraTick) keeps quiet.
    function n.holdsCamera() return follows() and n.camWritten~=nil end
    -- The map cursor is on (a11y-pad: the left stick pans the map there and stops no walk).
    function n.inMap() return n.map~=nil end
    function n.stopWalk() if n.walking() then stopWalk() end end
    function n.stop()
        giveCamera()
        release(); dropPadAim(); n.audio.stop(); n.actor=nil; n.menu=nil; dropSearch()
        if n.minigames then n.minigames.stop() end
        if host.keepNorth then host.keepNorth(false) end
    end
    function n.status() return {active=n.actor~=nil and n.enabled,keyboard=n.actor~=nil and n.actor.keyboard~=false,cursor=n.cursor and copy(n.cursor),selected=n.selected,
        touched=n.touched,map=n.map~=nil,
        cameraFollows=n.config.cameraFollows,
        facing=n.facing,overlay=n.overlay,items=#n.items,settings=n.menu~=nil,scanAvailable=n.scanAvailable,
        category=categories[n.category].id,subcategory=categories[n.category].subs[n.subcategory],
        audio={walls=n.config.walls,sonar=n.config.sonar,volume=n.config.volume}} end
    n.spatial=spatial; n.refresh=function() refresh(host.time(),true) end
    return n
end
return M
