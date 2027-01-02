local root=assert(arg[1]); local function module(name) return assert(loadfile(root.."/lua/"..name..".lua"))() end
local Keys,Core,Audio=module("a11y-world-keys"),module("a11y-world"),module("a11y-world-audio")
local Field=module("a11y-world-field")
local checks=0
local function check(ok,message) checks=checks+1; assert(ok,message) end
local function near(a,b) return math.abs(a-b)<0.0001 end
local function fixture(combat,savedConfig)
    local clock,context,queue,held=0,nil,{},{}
    local pad={context=nil,chords={},queue={},enabled=nil,released=0,taps={}}
    local actor={context="A/player",position={0,0,0},entity="player",name="Player",combat=false}
    local spoken,acted,cues,loops,diagnostics,interrupts={},{},{},{},{},{}
    local marks={}
    local items={
        {id="door",entity="door",name="Door",kind="doors",position={0,0,2},visible=true,roomExit=true},
        {id="upper",entity="upper",name="Upper",kind="enemies",position={0,6,0},visible=true},
        {id="hidden",name="Hidden",kind="items",position={0,0,1},visible=false},
    }
    local route={reached=true,cost=2,straight=true}; local blocked=false; local saved
    local host
    host={time=function() return clock end,context=function() return actor end,
        diagnostic=function(kind,data) diagnostics[#diagnostics+1]={kind=kind,data=data} end,
        translate=function(key, fallback) return fallback or key end,format=function(_, fallback, ...) return string.format(fallback, ...) end,speak=function(s,interrupt) spoken[#spoken+1]=s; interrupts[#interrupts+1]=interrupt end,
        plural=function(count,_,word) return count.." "..word..(count==1 and "" or "s") end,
        addMark=function(position,label) marks[#marks+1]={id="mark/"..(#marks+1),name="Mark "..(#marks+1)..(label and ", "..label or ""),position=position}; return marks[#marks] end,
        removeMark=function(id) for i,m in ipairs(marks) do if m.id==id then return table.remove(marks,i) end end end,
        loadConfig=function() return savedConfig or {} end,saveConfig=function(c) saved=c end,
        publish=function(c,chords) context=c;host.chords=chords end,release=function() context=nil;queue={};held={} end,
        padPublish=function(c,chords) pad.context=c; pad.chords=chords end,
        padRelease=function() pad.context=nil; pad.queue={}; pad.released=pad.released+1 end,
        padPoll=function() local e=table.remove(pad.queue,1); if e then return table.unpack(e) end end,
        padEnabled=function(on) pad.enabled=on end,
        padTap=function(button) pad.taps[#pad.taps+1]=button; return true end,
        poll=function() local e=table.remove(queue,1); if e then return table.unpack(e) end end,
        held=function() return held end,scan=function() return items end,
        surface=function(p) if not blocked then return {p[1],p[2]>3 and 6 or 0,p[3]} end end,
        heights=function() return {6,0} end,
        trace=function(a,b) return blocked and a or {b[1],a[2],b[3]} end,
        path=function() return route end,
        resolve=function(id) for _,i in ipairs(items) do if i.id==id and i.visible then return i end end end,
        act=function(a,p,target,move) acted[#acted+1]={position=p,target=target,move=move}; return true end,
        inspect=function() return true end,place=function() return "Place" end,description=function(i) return i.name end,
        cue=function(name,gain,pan,pitch) cues[#cues+1]={name=name,gain=gain,pan=pan,pitch=pitch}; return true end,
        loop=function(slot,name,gain,pan,pitch) loops[slot]={name=name,gain=gain,pan=pan,pitch=pitch}; return true end,
        audioActive=function() end,stopAudio=function() end,tone=function() end}
    function host.keepNorth(enabled) host.north=enabled end
    local nav=Core.new(host,Keys,Audio,combat,Field)
    local f={nav=nav,spoken=spoken,interrupts=interrupts,acted=acted,cues=cues,loops=loops,items=items,host=host,diagnostics=diagnostics,pad=pad,marks=marks}
    function f.button(button,modifier)
        if not pad.context then f.tick(0) end
        pad.queue[#pad.queue+1]={pad.context,Keys.padChord(button,modifier)}; f.tick()
    end
    function f.context() return context end
    function f.tick(dt) clock=clock+(dt or 0.02); nav.tick() end
    function f.key(key,mods,repeatEvent)
        if not context then f.tick(0) end
        queue[#queue+1]={context,Keys.chord(key,mods),repeatEvent or false}; f.tick()
    end
    function f.hold(key,mods) held={Keys.chord(key,mods)}; f.tick() end
    function f.unhold() held={}; f.tick() end
    function f.block(value) blocked=value end
    function f.route(value) route=value end
    function f.actor(value) actor=value end
    function f.saved() return saved end
    f.tick(); return f
end
do
    local f=fixture()
    local slot,calls=2,0
    f.host.summonSlot=function() return slot end
    f.host.cycleSummon=function(_,pressed) calls=calls+1; return pressed==slot and "raven" end
    local function owns(key,mods)
        for _,chord in ipairs(f.host.chords) do if chord==Keys.chord(key,mods) then return true end end
    end
    f.nav.actor.plain=true
    f.tick()
    check(owns("F2") and not owns("F1") and not owns("F3") and not owns("F4"),"only the current group gets its key")
    f.key("F2")
    f.key("F2",0,true)
    check(calls==1,"a held key switches only once")
    f.nav.actor.combat=true
    f.key("F2")
    check(calls==2,"the same key works in combat")
    f.nav.actor.plain=false
    f.tick()
    check(not owns("F2"),"leave the key to the game when aiming")
    f.nav.actor.plain=true
    slot=nil
    f.tick()
    check(not owns("F2"),"the camera key is free without summons")
    slot=1
    f.tick()
    check(owns("F1") and owns("F1",2),"Ctrl+F1 remains key help")
    f.nav.keymap[Keys.chord("F1")]=f.nav.keymap[Keys.chord("F1",2)]
    f.key("F1")
    check(calls==2,"a custom binding takes priority")
end
do
    local f=fixture()
    local settings=f.nav.settings
    local raceSetting
    for _, row in ipairs(settings.rows("navigation")) do
        if row.key=="sayCreatureRace" then raceSetting=row; break end
    end
    local lang=module("a11y-lang")
    local resource=assert(io.open(root.."/BG3Access/Mods/BG3Access/Localization/English/bg3access.xml"))
    local format=assert(resource:read("*a"):match('contentuid="BG3AccessScannerNameWithRace" version="%d+">(.-)</content>'))
    resource:close()
    local previousExt=Ext
    Ext={Loca={GetTranslatedString=function(handle, fallback)
        if handle=="BG3AccessScannerNameWithRace" then return format end
        return fallback
    end}}
    f.host.format=lang.f
    local lookups=0
    f.host.creatureRace=function() lookups=lookups+1; return "Wolf" end
    f.key("PERIOD")
    check(settings.value(raceSetting)=="off" and lookups==0, "race speech is off by default")
    settings.change(raceSetting,1)
    f.key("PERIOD")
    local reopened=fixture(nil,f.saved())
    check(reopened.nav.settings.value(raceSetting)=="on" and f.spoken[#f.spoken]:find("Upper, Wolf,",1,true),
        "the option adds race to the enemy quick list and survives reloading the saved settings")
    f.host.creatureRace=function() return "upper" end
    f.key("PERIOD")
    local speech=f.spoken[#f.spoken]
    check(speech:find("^Upper,") and not speech:find("Upper, upper",1,true),
        "the scanner skips a duplicate race name")
    Ext=previousExt
end
local approach=fixture(); local approachTarget
approach.host.path=function(_,_,_,target)
    approachTarget=target; return {reached=true,cost=1,destination={0,0,1}}
end
approach.key("PAGEDOWN"); approach.key("HOME"); approach.key("DELETE")
check(approachTarget=="door" and #approach.acted==1 and approach.acted[1].position[3]==1
    and approach.acted[1].move and not approach.acted[1].target,
    "walking to an object uses its approach point without activating it")
-- An unexplored opening lies beyond the party's sight, at the edge of the fog. Walking to it
-- (Delete with the cursor on it) or pressing I on it goes there on the game's path, even
-- though its ground is not yet seen; I never tries to "use" it.
for _,keyName in ipairs({"DELETE","RETURN"}) do
    local fog=fixture()
    fog.items[#fog.items+1]={id="frontier/1:1",name="Unexplored boundary",kind="unexplored",marker=true,position={9,0,0},visible=true}
    fog.block(true)
    -- Unexplored is its own scanner category, the last one: one step back from Everything.
    fog.key("PAGEUP",2)
    check((fog.spoken[#fog.spoken] or ""):find("^Unexplored, Unexplored boundary"),
        "the Unexplored category names itself with its first opening: "..tostring(fog.spoken[#fog.spoken]))
    if keyName=="DELETE" then fog.key("HOME") end
    fog.key(keyName)
    local a=fog.acted[1]
    check(a and a.move and not a.target and a.position[1]==9,
        keyName.." walks to an unexplored opening beyond sight: "..tostring(fog.spoken[#fog.spoken]))
end
do
    local f=fixture()
    local group={}
    f.items[#f.items+1]={id="nearby/grove",name="Grove",kind="places",nearbyPlace=group,position={0,0,8},visible=true}
    f.items[#f.items+1]={id="nearby/forest",name="Forest",kind="places",nearbyPlace={},position={0,0,0},inside=true,visible=true}
    f.items[#f.items+1]={id="place/cave",name="Cave",kind="places",placeRow=true,position={100,0,0},visible=true}
    f.host.placeApproach=function(g)
        if g==group then return {2,0,10},{reached=true,cost=12,destination={2,0,10}} end
        return {0,0,0}
    end
    f.tick(1)
    check(#f.nav.view==2,"places stay out of Everything")
    f.key("PAGEUP",2)
    check(#f.nav.view==1 and f.nav.selected=="place/cave","Unexplored keeps its own list")
    f.key("PAGEUP",2)
    check(#f.nav.view==2 and f.spoken[#f.spoken]:find("^Places, Forest, here"),"the current place is first")
    f.key("DELETE")
    check(#f.acted==0,"no walk when already inside")
    f.key("PAGEDOWN")
    check(f.spoken[#f.spoken]:find("^Grove, north"),"the nearest edge gives the direction")
    f.key("DELETE")
    check(#f.acted==1 and f.acted[1].position[1]==2 and f.acted[1].position[3]==10,
        "Delete walks to the reachable point inside the area")
    f.host.placeApproach=function() return {2,0,10} end
    f.host.doorOnWay=function(_,to)
        check(to[1]==2 and to[3]==10,"the door search uses the interior point, not the boundary")
        return {id="gate",seen=true,position={1,0,6},entity="gate",along=6}
    end
    f.route({reached=true,cost=6,destination={1,0,5}})
    f.key("DELETE")
    check(#f.acted==2 and f.acted[2].position[3]==5,"Delete approaches the gate on the way into the place")
    f.key("HOME")
    f.key("DELETE")
    check(#f.acted==3 and f.acted[3].position[3]==5,"Delete after Home uses the same entrance")
    f.host.doorOnWay=function() return {id="hidden",position={1,0,6},entity="hidden",along=6} end
    f.key("DELETE")
    check(#f.acted==3,"a nearby place never points to an unseen door")
    f.host.placeApproach=function() return {2,0,10},{reached=true,cost=12,destination={2,0,10}} end
    f.key("RETURN")
    check(#f.acted==4 and f.acted[4].move and not f.nav.useOnArrival,"Enter walks to a place without trying to use it")
end
-- Delete goes onto a marker's very ground, as Home and Delete do; I stops within its
-- nearness (the player's wish, 2026-12-12).
for _,keyName in ipairs({"DELETE","RETURN"}) do
    local g=fixture()
    g.items[#g.items+1]={id="frontier/2:2",name="Unexplored boundary",kind="unexplored",marker=true,near=3,position={9,0,0},visible=true}
    local resolve=g.host.resolve
    g.host.resolve=function(id,actor)
        if id=="frontier/2:2" then return {id=id,position={9,0,0},near=3,visible=true} end
        return resolve(id,actor)
    end
    local asked
    g.host.reach=function(_,to,_,_,near) asked={to=to,near=near}
        return {reached=true,cost=9,destination={to[1],to[2],to[3]}} end
    g.key("PAGEUP",2); g.key(keyName)
    if keyName=="DELETE" then
        check(asked and asked.near==nil and asked.to[1]==9,"Delete walks onto the marker's own ground: near "..tostring(asked and asked.near))
    else
        check(asked and asked.near==3,"I keeps the marker's nearness: "..tostring(asked and asked.near))
    end
end
-- A quest target is the game's own map marker: the second category, spoken with its quest and
-- the game's route (length and ladders); I walks to the walkable ground near it.
local quest=fixture(); local questNear
local helmTarget={id="quest/helm",name="Helm",quest="Escape the Nautiloid",kind="quests",
    marker=true,questMarker=true,near=3,position={9,6,0},visible=true}
quest.items[#quest.items+1]={id="questrow/escape",questRow=true,name="Escape the Nautiloid",kind="quests",
    marker=true,visible=true,position={9,6,0},targets={helmTarget}}
local questResolve=quest.host.resolve
quest.host.resolve=function(id) if id==helmTarget.id then return helmTarget end return questResolve(id) end
quest.host.path=function(_,_,_,target,near) questNear=near; return {reached=true,cost=43,ladders=1,destination={8,6,0}} end
quest.key("PAGEDOWN",2)
check((quest.spoken[#quest.spoken] or ""):find("^Quest targets, Escape the Nautiloid. Helm, route 43.0 metres, 1 ladder"),
    "the quest category names the quest, its target and the route: "..tostring(quest.spoken[#quest.spoken]))
quest.key("RETURN")
check(questNear==3 and quest.acted[1] and quest.acted[1].move and quest.acted[1].position[1]==8,
    "I on a quest target walks to the route's end near the marker")
quest.host.path=function() return {reached=false} end
quest.key("PAGEDOWN")
check((quest.spoken[#quest.spoken] or ""):find("no route",1,true),"an unreachable quest target says so: "..tostring(quest.spoken[#quest.spoken]))
-- Category switching: the name and the first object in one utterance; empty ones passed over.
local cats=fixture()
local function said() return cats.spoken[#cats.spoken] or "" end
cats.key("PAGEDOWN",2)
check(said():find("^Characters, Upper, enemy"),"next category names itself with its first object: "..said())
cats.key("PAGEDOWN",2)
check(said():find("^Exits, Door"),"a door is under Exits, not Interactables: "..said())
cats.key("PAGEDOWN",2)
check(said():find("^Everything, "),"empty Items, Hazards and Points of interest are skipped: "..said())
cats.key("PAGEUP",2)
check(said():find("^Exits, Door"),"previous category skips empty ones too: "..said())
cats.key("PAGEDOWN",1)
check(said():find("^all, Door"),"a category with one subcategory stays on it: "..said())
for _,item in ipairs(cats.items) do item.visible=false end
cats.key("PAGEDOWN",2)
check(said():find("No objects in this category",1,true),"with nothing in range the category stays and says so: "..said())
local staleApproach=fixture(); staleApproach.key("PAGEDOWN"); staleApproach.key("HOME")
staleApproach.items[1].visible=false; local staleTarget
staleApproach.host.path=function(_,_,_,target) staleTarget=target; return {reached=false} end
staleApproach.key("DELETE")
check(not staleTarget and #staleApproach.acted==0,"stale objects cannot supply a movement target")
local onlyV=fixture(); onlyV.key("M")
check((onlyV.spoken[#onlyV.spoken] or ""):find("No objects in this category",1,true),"M does not list doors or exits; only V does")
onlyV.key("V"); check(onlyV.nav.selected=="door","V lists the door of the cursor's room")
local f=fixture()
check(f.nav.status().items==2,"hidden objects excluded")
-- Searched-and-empty containers and bodies drop out of the scanner by default; unsearched
-- ones and those still holding loot stay. The setting brings them back.
do
    local loot=fixture()
    for _,item in ipairs({
        {id="emptyChest",name="Chest",kind="containers",contents="empty",position={1,0,0},visible=true},
        {id="newChest",name="Crate",kind="containers",contents="unsearched",position={2,0,0},visible=true},
        {id="fullChest",name="Barrel",kind="containers",position={3,0,0},visible=true},
        {id="emptyBody",name="Imp",kind="corpses",contents="empty",position={4,0,0},visible=true},
    }) do loot.items[#loot.items+1]=item end
    loot.tick(1)
    check(loot.nav.status().items==4,"searched empty chest and body are hidden, the rest remain")
    loot.nav.config.hideLooted=false; loot.tick(1)
    check(loot.nav.status().items==6,"turning the setting off lists searched empty ones again")
    -- Shown, a body with nothing on it says so, so the player knows not to walk there.
    loot.items[#loot.items+1]={id="bareBody",name="Mind flayer",kind="corpses",contents="none",position={0.5,0,0},visible=true}
    loot.tick(1); loot.key("PAGEDOWN")
    check((loot.spoken[#loot.spoken] or ""):find("Mind flayer, corpse, nothing to search",1,true),
        "a body with no inventory is announced as nothing to search")
end
-- Hidden from the lists is not hidden from the world: the pad's target or the cursor resting on
-- a searched, empty body says it is empty (live 2026-12-03: the bare name was all there was).
do
    local loot=fixture()
    loot.items[#loot.items+1]={id="emptyBody",entity="emptyBody",name="Imp",kind="corpses",contents="empty",
        position={0.3,0,0},visible=true}
    loot.tick(1)
    local before=#loot.spoken
    check(loot.nav.describeEntity("emptyBody")==true and #loot.spoken==before+1,
        "the pad's target on a hidden empty body is described, not left to its bare name")
    local said=loot.spoken[#loot.spoken] or ""
    check(said:find("Imp, corpse, empty",1,true) and not said:find(" of ",1,true),
        "it is said empty, with no place in a list it is not in: "..said)
    check(loot.nav.selected~="emptyBody","it does not become the lists' selection")
    loot.key("PAGEDOWN")
    check(not (loot.spoken[#loot.spoken] or ""):find("Imp",1,true),"browsing still passes over it")
end
-- Bodies are listed with containers under Interactables, not under Characters (the player's
-- choice, 2026-12-07). What the setting hides is listed in "searched" there, bodies and
-- containers together, and nowhere else (live 2026-12-07: a looted drow was in no list at all).
-- With the setting off it is in the lists again and "searched" is empty, so stepping the
-- subcategories passes it over.
do
    local loot=fixture()
    for _,item in ipairs({
        {id="emptyChest",name="Chest",kind="containers",contents="empty",position={1,0,0},visible=true},
        {id="emptyBody",name="Drow",kind="corpses",contents="empty",position={2,0,0},visible=true},
        {id="bareBody",name="Mind flayer",kind="corpses",contents="none",position={3,0,0},visible=true},
        {id="newBody",name="Goblin",kind="corpses",contents="unsearched",position={4,0,0},visible=true},
    }) do loot.items[#loot.items+1]=item end
    local function view(category,sub)
        loot.nav.category,loot.nav.subcategory=category,sub; loot.tick(1)
        local ids={}; for _,item in ipairs(loot.nav.view) do ids[item.id]=true end
        return ids
    end
    check(not view(4,1).newBody,"Characters no longer list bodies")
    check(view(5,1).newBody and view(5,3).newBody and not view(5,3).emptyBody,
        "Interactables and their corpses list the body still to search")
    local searched=view(5,6)
    check(searched.emptyBody and searched.bareBody and searched.emptyChest and not searched.newBody,
        "Interactables, searched lists the emptied bodies and chest together")
    check(not view(1,1).emptyBody and not view(5,2).emptyChest,"they stay out of Everything and containers")
    loot.nav.category,loot.nav.subcategory=5,5; loot.tick(1); loot.key("PAGEDOWN",1)
    local said=loot.spoken[#loot.spoken] or ""
    check(said:find("^searched, Chest, container, empty") and said:find("1 of 3",1,true),
        "the subcategory names itself, then the nearest with its place: "..said)
    check(loot.nav.selected=="emptyChest","a searched one can be the selection, so I walks to it")
    loot.nav.config.hideLooted=false
    check(view(5,3).emptyBody and not next(view(5,6)),"with the setting off they are back and searched is empty")
    loot.nav.category,loot.nav.subcategory=5,5; loot.tick(1); loot.key("PAGEDOWN",1)
    check(not (loot.spoken[#loot.spoken] or ""):find("^searched"),"and stepping the subcategories passes searched over")
end
-- Furniture and tableware (the host's clutter mark) are out of every list, Everything too, and
-- listed in their own subcategory; a story mark or the game's map marker keeps one in the lists.
-- They stay in the scanner: the game's own target still describes one. The setting lists them
-- everywhere again, and their subcategories keep them.
do
    local room=fixture()
    for _,item in ipairs({
        {id="chair",entity="chair",name="Rickety Chair",kind="objects",clutter="furniture",position={1,0,0},visible=true},
        {id="fork",name="Fork",kind="items",clutter="tableware",position={2,0,0},visible=true},
        {id="altar",name="Altar",kind="objects",clutter="furniture",story=true,position={3,0,0},visible=true},
        {id="statue",name="Statue",kind="objects",clutter="furniture",poi=true,position={4,0,0},visible=true},
        {id="lever",name="Lever",kind="objects",position={5,0,0},visible=true},
    }) do room.items[#room.items+1]=item end
    local function view(category,sub)
        room.nav.category,room.nav.subcategory=category,sub; room.tick(1)
        local ids={}; for _,item in ipairs(room.nav.view) do ids[item.id]=true end
        return ids
    end
    local everything=view(1,1)
    check(not everything.chair and not everything.fork and everything.altar and everything.statue and everything.lever,
        "Everything leaves out chair and fork, keeps the story, marked and lever")
    local objects=view(5,1)
    check(not objects.chair and objects.lever,"Interactables leave out the chair")
    local furniture=view(5,5)
    check(furniture.chair and furniture.altar and not furniture.lever and not furniture.fork,"the furniture subcategory lists furniture alone")
    local tableware=view(7,3)
    check(tableware.fork and not tableware.chair,"the tableware subcategory lists the fork")
    check(room.nav.describeEntity("chair")==true,"the pad's target on a set-aside chair is described")
    room.nav.config.hideFurnishings=false
    check(view(1,1).chair and view(7,1).fork,"turning the setting off lists them everywhere again")
    check(view(5,5).chair,"and their subcategory keeps them")
end
-- A story item in sight says so, unless the setting is off. A body holding one does not: what
-- is inside stays unknown until searched (no-spoilers rule, 2026-11-30).
do
    local story=fixture()
    story.items[#story.items+1]={id="thrall",name="Dead Thrall",kind="corpses",contents="unsearched",
        storyInside=true,position={0.5,0,0},visible=true}
    story.items[#story.items+1]={id="idol",name="Idol",kind="items",story=true,position={0.6,0,0},visible=true}
    story.tick(1); story.key("PAGEDOWN")
    local said=story.spoken[#story.spoken] or ""
    check(said:find("Dead Thrall, corpse, not searched",1,true) and not said:find("story item",1,true),
        "a body holding a story item does not tell what is inside: "..said)
    story.key("PAGEDOWN")
    check((story.spoken[#story.spoken] or ""):find("Idol, item, story item",1,true),
        "a story item in sight is marked: "..tostring(story.spoken[#story.spoken]))
    story.nav.config.questHelp="off"; story.key("PAGEUP"); story.key("PAGEDOWN")
    check(not (story.spoken[#story.spoken] or ""):find("story item",1,true),"the quest helper off turns story-item hints off")
end
-- What an object shows, said after its name (2026-12-08): one door word (open, else locked, else
-- closed); a lever's position, a glow, a named effect and the facing of a moved object; a flame
-- only with the lights setting on.
do
    local shown=fixture()
    shown.items[#shown.items+1]={id="gate",name="Gate",kind="doors",closed=true,locked=true,position={0.5,0,0},visible=true}
    shown.items[#shown.items+1]={id="lever",name="Lever",kind="objects",switch="on",liftEnd="high",lift="below",lit=true,glow=true,
        effects={"Force Curtain"},facing="east",position={0.6,0,0},visible=true}
    shown.tick(1); shown.key("PAGEDOWN")
    local said=shown.spoken[#shown.spoken] or ""
    check(said:find("Gate, door, locked",1,true) and not said:find("closed",1,true),"a locked door says locked alone: "..said)
    shown.key("PAGEDOWN"); said=shown.spoken[#shown.spoken] or ""
    check(said:find("Lever, object, on, upper end, platform below, Force Curtain, glowing, facing east",1,true) and not said:find("lit",1,true),
        "a lever says its position, effects and facing, and no flame with the setting off: "..said)
    shown.nav.config.sayLit=true; shown.key("PAGEUP"); shown.key("PAGEDOWN"); said=shown.spoken[#shown.spoken] or ""
    check(said:find("Lever, object, on, upper end, platform below, lit, Force Curtain",1,true),"with the setting on a flame is said: "..said)
end
-- A thing that belongs to someone outside the party says so after its name, as the game turns
-- its name red; one that does not says nothing.
do
    local shown=fixture()
    shown.items[#shown.items+1]={id="pack",name="Old backpack",kind="containers",steal=true,position={0.5,0,0},visible=true}
    shown.items[#shown.items+1]={id="chest",name="Travel chest",kind="containers",forbidden=true,position={0.55,0,0},visible=true}
    shown.items[#shown.items+1]={id="crate",name="Crate",kind="containers",position={0.6,0,0},visible=true}
    shown.tick(1); shown.key("PAGEDOWN")
    local said=shown.spoken[#shown.spoken] or ""
    check(said:find("Old backpack, container, steal",1,true),"a thing someone else owns says steal: "..said)
    shown.key("PAGEDOWN"); said=shown.spoken[#shown.spoken] or ""
    check(said:find("Travel chest, container, forbidden",1,true) and not said:find("steal",1,true),
        "a thing only forbidden to open says forbidden: "..said)
    shown.key("PAGEDOWN"); said=shown.spoken[#shown.spoken] or ""
    check(said:find("Crate",1,true) and not said:find("steal",1,true) and not said:find("forbidden",1,true),"a thing nobody owns does not: "..said)
end
-- Quest targets: one row per quest, followed first; its targets are stepped inside the row.
do
    local q=fixture()
    local helm={id="quest/helm",name="Helm",kind="quests",questMarker=true,marker=true,near=3,position={0,0,30},visible=true}
    local rune={id="trigger/rune",name="Dead Thrall",kind="quests",act="search",body=true,
        questMarker=true,marker=true,near=3,position={5,0,0},visible=true}
    local captive={id="quest/captive",name="Captive",kind="quests",questMarker=true,marker=true,near=3,position={0,0,8},visible=true}
    q.items[#q.items+1]={id="questrow/escape",questRow=true,questId="ESC",name="Escape the Nautiloid",objective="Reach the helm",
        main=true,rank=10,kind="quests",marker=true,visible=true,position={0,0,30},targets={helm}}
    q.items[#q.items+1]={id="questrow/rescue",questRow=true,questId="RES",name="Rescue the captive",objective="Free her",
        followed=true,main=true,rank=10,kind="quests",marker=true,visible=true,position={5,0,0},targets={rune,captive}}
    local follows={}
    q.host.setFollowed=function(id,on) follows[#follows+1]={id=id,on=on}; return on end
    local resolve=q.host.resolve
    q.host.resolve=function(id)
        for _,t in ipairs({helm,rune,captive}) do if t.id==id then return t end end
        return resolve(id)
    end
    q.tick(1); q.key("PAGEDOWN",2)
    local said=q.spoken[#q.spoken] or ""
    check(said:find("Quest targets, followed, Rescue the captive, Free her. Dead Thrall, search",1,true)
        and said:find("target 1 of 2",1,true) and said:find("1 of 2",1,true),
        "the followed quest comes first and its row says the objective and the first target: "..said)
    check(not said:find("Helm",1,true),"the quest's row says only its own targets")
    q.key("PAGEDOWN",1)
    said=q.spoken[#q.spoken] or ""
    check(said:find("^Captive")==1 and said:find("target 2 of 2",1,true),"Shift+Page Down steps to the quest's next target: "..said)
    q.route({reached=true,cost=8,destination={0,0,7}})
    q.key("RETURN")
    check(#q.acted==1 and q.acted[1].move and q.acted[1].position[3]==7,"interacting with a quest row walks to its chosen target")
    -- Home puts the cursor where the game's route ends, the nearest point the party can reach.
    q.route({reached=true,cost=5,destination={0,0,5}})
    q.key("HOME")
    said=q.spoken[#q.spoken] or ""
    check(said:find("Cursor on Captive, nearest reachable point, 3.0 metres from it",1,true),
        "the cursor goes to the nearest reachable point of a quest target: "..said)
    q.key("DELETE")
    check(#q.acted==2 and q.acted[2].move and q.acted[2].position[3]==5,"and Delete walks the party there")
    q.key("PAGEDOWN")
    said=q.spoken[#q.spoken] or ""
    check(said:find("Escape the Nautiloid, Reach the helm. Helm",1,true) and said:find("2 of 2",1,true),
        "Page Down moves to the next quest: "..said)
    q.key("F",3)
    check(follows[1] and follows[1].id=="ESC" and follows[1].on==true
        and (q.spoken[#q.spoken] or ""):find("Following: Escape the Nautiloid",1,true),"Ctrl+Shift+F follows the selected quest")
    local all=fixture(); all.items[#all.items+1]=q.items[#q.items]; all.tick(1); all.key("PAGEDOWN")
    check(not (all.spoken[#all.spoken] or ""):find("Rescue",1,true),"a quest row is not listed under Everything")
end
-- I on a quest target in sight acts on the object it stands for, and one the character already
-- stands at is not walked round (live 2026-12-25 on the Nautiloid: beside the transponder every
-- press of I ran to its other side and back until the turn's movement was gone, and none used it).
do
    local function at(combat,movement)
        local fight={status=function() return {} end,action=function() return false end,review=function() end}
        local q=fixture(fight)
        q.actor({context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=combat==true,movement=movement})
        local nerves={id="quest/nerves",name="Transponder",kind="quests",questMarker=true,marker=true,near=3,position={0,0,1.6},visible=true}
        q.items[#q.items+1]={id="questrow/escape",questRow=true,questId="ESC",name="Escape",objective="Connect the nerves",
            kind="quests",marker=true,visible=true,position={0,0,1.6},targets={nerves}}
        local resolve=q.host.resolve
        q.host.resolve=function(id) if id==nerves.id then return nerves end return resolve(id) end
        function q.said() return q.spoken[#q.spoken] or "" end
        return q
    end
    local here={reached=true,here=true,cost=0,nodes={},destination={0,0,0}}
    local thing={id="console",name="Transponder",kind="objects",entity="console",position={0,0,1.6},visible=true}
    -- In sight: used, on the first press, with no walk of the mod's own.
    local q=at(); q.host.questThing=function(t) return t.id=="quest/nerves" and thing or nil end
    q.route(here); q.tick(1); q.key("PAGEDOWN",2)
    check(q.said():find("Transponder, already there, ",1,true),"a target the character stands at has no route to say: "..q.said())
    q.key("I")
    check(#q.acted==1 and q.acted[1].target=="console" and not q.acted[1].move and q.said()=="Interacting with Transponder",
        "I on a quest target in sight acts on its object: "..q.said())
    -- Delete never acts: it says that the target is here and what does.
    q.key("DELETE")
    check(#q.acted==1 and q.said()=="Arrived; the target is near, Enter acts on it","Delete beside it neither walks nor acts: "..q.said())
    -- Home says the cursor is on it, from beside it; Enter then acts on it, not on whoever stands there.
    q.items[#q.items+1]={id="player",name="Player",kind="allies",entity="player",position={0,0,0},visible=true}
    q.tick(1); q.key("HOME")
    check(q.said():find("Cursor on Transponder",1,true),"Home puts the cursor on the target: "..q.said())
    q.key("RETURN")
    check(#q.acted==2 and q.acted[2].target=="console","Enter acts on what the cursor was said to be on: "..q.said())
    -- Its menu, Examine and description are the object's as well.
    local asked={}
    q.host.contextMenu=function(i) asked.menu=i.id; return true end
    q.host.inspect=function(i) asked.examine=i.id; return true end
    q.host.description=function(i) asked.describe=i.id; return i.name end
    q.key("BACKSPACE"); q.key("Y"); q.key("X")
    check(asked.menu=="console" and asked.examine=="console" and asked.describe=="console",
        "Backspace, Y and X on a quest target in sight ask about its object")
    for _,key in ipairs({"RETURN","DELETE"}) do
        q.key("C"); q.key(key)
        check(#q.acted==2 and q.said()=="already there","the cursor brought back to the character is where it stands, no walk by "..key..": "..q.said())
    end
    q.key("HOME"); q.key("D"); q.key("RETURN")
    check(q.acted[#q.acted].target~="console" or #q.acted==2,"and a moved one is not on the target any more")
    -- Out of sight there is nothing to act on: walked to, and nothing walked once there.
    q=at(); q.host.questThing=function() return nil end
    q.route({reached=true,cost=9,destination={0,0,9}}); q.tick(1); q.key("PAGEDOWN",2); q.key("I")
    check(#q.acted==1 and q.acted[1].move and not q.acted[1].target,"I on a target out of sight walks to it")
    q.route(here); q.key("I")
    check(#q.acted==1 and q.said():find("Transponder, already there, ",1,true),"and walks no more once there: "..q.said())
    q.route({reached=true,here=true,approach=true,cost=0,nodes={},destination={0,0,0}}); q.key("I")
    check(#q.acted==1 and q.said():find("Transponder, nearest reachable point, 1.6 metres from it, ",1,true),
        "where the game has no way to the target itself, that is what is said: "..q.said())
    -- The walk's end tells that the target can be acted on now.
    q=at(); q.route({reached=true,cost=9,destination={0,0,9}}); q.tick(1); q.key("PAGEDOWN",2); q.key("I")
    q.host.questThing=function() return thing end
    q.actor({context="A/player",position={0,0,8},entity="player",id="player",name="Player",combat=false}); q.tick(0.1)
    check(q.said()=="Arrived; the target is near, Enter acts on it","arriving says that Enter acts on it now: "..q.said())
    -- In a fight the game's refusal is said, as for any object: part of the way is Delete's to walk.
    q=at(true,9); q.host.questThing=function() return thing end
    q.host.actChecked=function(_,_,_,done) done(false,"Not enough movement") end
    q.route({reached=true,cost=12,nodes={{0,0,12}},destination={0,0,12}}); q.tick(1); q.key("PAGEDOWN",2); q.key("I")
    check(#q.acted==0 and q.said()=="Not enough movement","a refusal in a fight is said, and nothing walked: "..q.said())
    -- An object the character stands beside is not walked round either; from further off it is approached.
    q=fixture(); function q.said() return q.spoken[#q.spoken] or "" end
    q.actor({context="A/player",position={0,0,0.5},entity="player",id="player",name="Player",combat=false})
    q.route({reached=true,cost=5,destination={0,0,3.4}}); q.tick(1); q.key("PAGEDOWN"); q.key("DELETE")
    check(#q.acted==0 and q.said():find("Door, already there, ",1,true),"beside a door Delete does not run round it: "..q.said())
    q.route({reached=true,cost=0.8,destination={0,0,1.3}}); q.key("DELETE")
    check(#q.acted==1 and q.acted[1].position[3]==1.3,"an approach that brings the character nearer is walked")
end
-- A walk that ends far from its goal says so; one that ends beside it has nothing to add.
do
    local q=fixture(); function q.said() return q.spoken[#q.spoken] or "" end
    q.actor({context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=false})
    q.route({reached=true,cost=30,destination={0,0,30}}); q.tick(1); q.key("PAGEDOWN"); q.key("I")
    q.nav.cursor={0,0,30}; q.nav.touched="spot"; q.key("DELETE")
    check(q.nav.walkWatch~=nil,"a walk is watched: "..q.said())
    q.actor({context="A/player",position={0,0,12},entity="player",id="player",name="Player",combat=false})
    -- Ordered once more (below), then given up.
    for _=1,20 do q.tick(0.5) end
    check(q.said()=="The walk stopped, 18.0 metres to go" and q.nav.walkWatch==nil,"a walk that stands still on the way says how far is left: "..q.said())
end
-- Finds of the player's sessions of 26 to 28 December 2026.
do
    local function stand(q,z,combat) q.actor({context="A/player",position={0,0,z},entity="player",id="player",name="Player",combat=combat==true}) end
    local function new(combat)
        local q=fixture(combat); stand(q,0)
        function q.said() return q.spoken[#q.spoken] or "" end
        -- The game runs the walk no more whenever the character stands (host.walkEnded): 1 s of it counts.
        q.host.walkEnded=function() return true end
        function q.pause() for _=1,3 do q.tick(0.5) end end
        return q
    end
    -- A walk to the cursor has a word at the end of the way, as one to a thing has.
    local q=new(); q.route({reached=true,cost=20,destination={0,0,20}}); q.tick(1)
    q.nav.cursor={0,0,20}; q.nav.touched="spot"; q.key("DELETE")
    stand(q,19); q.tick(0.1)
    check(q.said()=="Arrived" and q.nav.walkWatch==nil,"a walk to the cursor tells of its end: "..q.said())
    check(q.interrupts[#q.interrupts]==false,"without cutting off what is being said")
    -- Delete on something seen earlier walks there; once it is in sight again, Enter is said to act on it.
    q=new(); q.route({reached=true,cost=20,destination={0,0,20}})
    local chest={id="chest",name="Chest",kind="containers",position={0,0,20},visible=true,remembered=true,marker=true,near=3}
    q.items[1]=chest; q.items[2]=nil; q.tick(1); q.key("PAGEDOWN"); q.key("DELETE")
    check(#q.acted==1 and q.acted[1].move and q.nav.walkWatch~=nil,"something seen earlier is walked to: "..q.said())
    q.items[1]={id="chest",name="Chest",kind="containers",entity="chest",position={0,0,20},visible=true}
    stand(q,19); q.tick(0.1)
    check(q.said()=="Arrived; the target is near, Enter acts on it","and once there, that Enter acts on it: "..q.said())
    -- Not of what the game has no use for, a crate one can only push or climb: Enter had nothing to do there
    -- (2026-12-29).
    q=new(); q.route({reached=true,cost=20,destination={0,0,20}})
    q.items[1]={id="crate",name="Crate",kind="items",position={0,0,20},visible=true,remembered=true,marker=true,near=3}; q.items[2]=nil
    q.host.hasUse=function(item) return item.id~="crate" end
    q.tick(1); q.key("PAGEDOWN"); q.key("DELETE")
    q.items[1]={id="crate",name="Crate",kind="items",entity="crate",position={0,0,20},visible=true}
    stand(q,19); q.tick(0.1)
    check(q.said()=="Arrived; the target is near","of a crate nobody can use Enter is not promised: "..q.said())
    -- The next thing done ends the watch: no "arrived" for a way that is no longer walked.
    q=new(); q.route({reached=true,cost=20,destination={0,0,20}}); q.tick(1)
    q.nav.cursor={0,0,20}; q.nav.touched="spot"; q.key("DELETE"); q.key("PAGEDOWN"); q.key("I")
    check(q.nav.walkWatch==nil,"an interaction ends the watch over the walk before it")
    local before=#q.spoken; stand(q,19); q.tick(0.1); for _=1,10 do q.tick(0.5) end
    check(#q.spoken==before,"and nothing is said of that walk any more: "..q.said())
    -- Nor in the turn of someone else.
    local fight={status=function() return {} end,action=function() return false end,state={inCombat=true,myTurn=true},review=function() end}
    q=new(fight); q.host.combatMove=function() return true end
    stand(q,0,true); q.route({reached=true,cost=9,destination={0,0,9}}); q.tick(1); q.key("PAGEDOWN"); q.key("DELETE")
    check(q.nav.walkWatch~=nil,"a walk in a fight is watched: "..q.said())
    fight.state.myTurn=false; before=#q.spoken
    for _=1,12 do q.tick(0.5) end
    check(q.nav.walkWatch==nil and #q.spoken==before,"the end of the turn ends the watch unsaid: "..q.said())
    -- A thing the game only walks to is said as a walk, and its end too.
    q=new(); q.tick(1); q.key("PAGEDOWN")
    q.host.actChecked=function(_,_,_,done) done(true,nil,true) end
    q.key("I")
    check(q.said()=="Walking to Door" and q.nav.walkWatch~=nil,"what the game has no use for is walked to, not interacted with: "..q.said())
    -- It stops as near as it comes, below someone who hangs higher up: that is there (2026-12-29: "The walk
    -- stopped, 2.3 metres to go").
    q.nav.walkWatch.position[2]=2.1; stand(q,q.nav.walkWatch.position[3]-1.5); q.pause()
    check(q.said()=="Arrived" and q.nav.walkWatch==nil,"as near as the game goes is there: "..q.said())
    -- A walk the game gives up on the way is ordered again, unsaid, while it gets on; then it says so.
    q=new(); q.route({reached=true,cost=60,destination={0,0,60}}); q.tick(1)
    q.nav.cursor={0,0,60}; q.nav.touched="spot"; q.key("DELETE"); local orders=#q.acted; before=#q.spoken
    stand(q,20); q.pause()
    check(#q.acted==orders+1 and #q.spoken==before,"standing still on the way, the walk is ordered once more, unsaid: "..q.said())
    stand(q,40); q.pause()
    check(#q.acted==orders+2,"and again after it got on")
    for _=1,12 do q.tick(0.5) end
    check(#q.acted==orders+2 and q.said()=="The walk stopped, 20.0 metres to go","without getting on it is not ordered for ever: "..q.said())
    -- To the same spot, even when the thing asked for lies elsewhere by then: a room's exit is another
    -- point from the other side of it, and the character walked back (live 2026-12-28).
    q=new(); q.items[1]={id="exit/1",name="Exit",kind="exits",marker=true,near=3,position={0,0,60},visible=true}; q.items[2]=nil
    local resolve=q.host.resolve
    q.host.resolve=function(id,actor) if id=="exit/1" then return q.items[1] end return resolve(id,actor) end
    q.host.path=function(_,to) return {reached=true,cost=60,destination={to[1],to[2],to[3]}} end
    q.tick(1); q.key("PAGEUP",2); q.key("PAGEDOWN",2); q.key("PAGEDOWN"); q.key("I"); orders=#q.acted
    check(orders==1 and q.acted[1].position[3]==60,"I on an exit walks there: "..q.said())
    q.items[1]={id="exit/1",name="Exit",kind="exits",marker=true,near=3,position={0,0,0},visible=true}
    stand(q,50); for _=1,6 do q.tick(0.5) end
    check(#q.acted==orders+1 and q.acted[#q.acted].position[3]==60,"ordered again, it still goes to where it was going: "..tostring(q.acted[#q.acted].position[3]))
    -- Another character chosen on the way: the walk was the last one's, and the new one is not sent after it
    -- (2026-12-29; walks are ordered again since the day before).
    q=new(); q.route({reached=true,cost=60,destination={0,0,60}}); q.tick(1)
    q.nav.cursor={0,0,60}; q.nav.touched="spot"; q.key("DELETE"); orders,before=#q.acted,#q.spoken
    q.actor({context="A/other",position={0,0,20},entity="other",id="other",name="Other",combat=false})
    for _=1,12 do q.tick(0.5) end
    check(q.nav.walkWatch==nil and #q.acted==orders and #q.spoken==before,"another character is not sent after the last one's goal: "..q.said())
    -- The game's own save takes the HUD away for a second and stops the walk: it goes on by itself, and Enter's
    -- walk still ends in the use (live 2026-12-29, 37 m short of it).
    q=new(); q.route({reached=true,cost=60,destination={0,0,60}})
    q.items[1]={id="chest",name="Chest",kind="containers",entity="chest",position={0,0,60},visible=true}; q.items[2]=nil
    q.tick(1); q.key("PAGEDOWN"); q.key("I"); orders=#q.acted
    local use=q.nav.useOnArrival
    check(orders==1 and q.acted[1].move and use~=nil,"Enter on something far off walks there to use it: "..q.said())
    q.host.savedSince=function() return true end
    q.actor(nil); q.tick(0.9); stand(q,20); before=#q.spoken; q.pause()
    check(#q.acted==orders+1 and #q.spoken==before and q.nav.walkWatch~=nil,"after a save the walk goes on, unsaid: "..q.said())
    check(q.nav.useOnArrival==use,"with what Enter does at its end")
    -- One that lasted longer had something else in it.
    q=new(); q.route({reached=true,cost=60,destination={0,0,60}}); q.tick(1)
    q.host.savedSince=function() return true end
    q.nav.cursor={0,0,60}; q.nav.touched="spot"; q.key("DELETE"); orders=#q.acted
    q.actor(nil); q.tick(1); q.tick(9); stand(q,20); for _=1,12 do q.tick(0.5) end
    check(#q.acted==orders and q.said():find("The walk stopped",1,true),"a long pause is no save: "..q.said())
    -- After a screen on the way going on is the player's to say.
    q=new(); q.route({reached=true,cost=60,destination={0,0,60}}); q.tick(1)
    q.nav.cursor={0,0,60}; q.nav.touched="spot"; q.key("DELETE"); orders=#q.acted
    q.actor(nil); q.tick(1); stand(q,20); for _=1,12 do q.tick(0.5) end
    check(#q.acted==orders and q.said():find("The walk stopped",1,true),"a dialogue on the way: not ordered again: "..q.said())
    -- Carried off within the level: the cursor comes along, and the list begins there.
    q=new(); q.tick(1); q.nav.cursor={3,0,3}
    q.actor({context="A/player",position={900,0,500},entity="player",id="player",name="Player",combat=false}); q.tick(0.1)
    check(q.nav.cursor[1]==900 and q.nav.cursor[3]==500 and q.nav.selected==nil,"after a teleport the cursor is at the character")
    -- A walk under way to the place left is over, unsaid; one the game leads through a passage goes on.
    q=new(); q.route({reached=true,cost=60,destination={0,0,60}}); q.tick(1); q.key("PAGEDOWN"); q.nav.cursor={0,0,60}; q.nav.touched="spot"; q.key("DELETE")
    before=#q.spoken; stand(q,-900); q.tick(0.1); for _=1,12 do q.tick(0.5) end
    check(q.nav.walkWatch==nil and #q.spoken==before and q.nav.selected==nil,"carried away from its goal, a walk is no longer watched: "..q.said())
    q=new(); q.route({reached=true,cost=60,destination={0,0,60}}); q.tick(1); q.key("PAGEDOWN"); q.nav.cursor={0,0,60}; q.nav.touched="spot"; q.key("DELETE")
    stand(q,40); q.tick(0.1)
    check(q.nav.walkWatch~=nil and q.nav.selected=="door" and q.nav.cursor[3]==40,"carried toward it, it is, and the choice stays")
    q=new(); q.tick(1); q.actor({context="A/player",position={900,0,500},entity="player",id="player",name="Player",combat=false}); q.tick(0.1)
    q.nav.cursor={903,0,503}
    q.actor({context="A/player",position={905,0,500},entity="player",id="player",name="Player",combat=false}); q.tick(0.1)
    check(q.nav.cursor[1]==903,"a walk leaves it where it is")
    -- After C a list begins with the nearest, though something further off is still selected.
    q=new()
    for i=1,4 do q.items[i]={id="thing"..i,name="Thing "..i,kind="objects",entity="thing"..i,position={0,0,i},visible=true} end
    q.tick(1); q.key("PAGEDOWN"); q.key("PAGEDOWN"); q.key("PAGEDOWN")
    check(q.said():find("Thing 3",1,true),"three steps into the list: "..q.said())
    q.key("C")
    check(q.nav.selected=="thing3","C leaves the selection")
    q.key("PAGEDOWN")
    check(q.said():find("Thing 1",1,true),"and the list begins with the nearest: "..q.said())
end
-- Where the game leads only near a marker, how far its end is from it, and nothing when it is there.
do
    local q=fixture(); q.items[1]={id="exit/1",name="Exit",kind="exits",marker=true,near=3,position={0,0,20},visible=true}; q.items[2]=nil
    local resolve=q.host.resolve
    q.host.resolve=function(id,actor) if id=="exit/1" then return q.items[1] end return resolve(id,actor) end
    q.route({reached=true,approach=true,cost=18,destination={0,0,17.5}}); q.tick(1); q.key("PAGEDOWN"); q.key("I")
    check(q.spoken[#q.spoken]=="Moving to the nearest reachable spot, 2.5 metres from the target","the end's distance from the marker: "..tostring(q.spoken[#q.spoken]))
    q.route({reached=true,approach=true,cost=18,destination={0,0,19.8}}); q.key("I")
    check(q.spoken[#q.spoken]=="Moving","one that ends at it needs none: "..tostring(q.spoken[#q.spoken]))
end
-- A fall on the way that hurts is said before the walk begins, with the route and with the order.
do
    local q=fixture(); q.tick(1)
    q.route({reached=true,cost=30,destination={0,0,30},drop={height=4.6,at=12}})
    q.nav.cursor={0,0,30}; q.nav.touched="spot"; q.key("DELETE")
    check((q.spoken[#q.spoken] or ""):find("on the way: a fall of 4.6 metres",1,true)~=nil,"a fall on the way is told: "..tostring(q.spoken[#q.spoken]))
end
-- Escape is the game's until an action is readied, and then gives it up.
do
    local taken={}
    local fight={status=function() return {} end,action=function(id) taken[#taken+1]=id; return true end,review=function() end}
    local q=fixture(fight); local chords
    q.host.publish=function(context,list) chords={}; for _,chord in ipairs(list) do chords[chord]=true end; q.published=context end
    q.tick(1)
    check(not chords[Keys.chord("ESCAPE")] and chords[Keys.chord("BACKSPACE")],"without a readied action Escape stays with the game")
    fight.armed={name="Fire Bolt"}; q.tick(0.1)
    check(chords[Keys.chord("ESCAPE")]==true,"with one it is ours")
    q.nav.action("cancelAim"); check(taken[#taken]=="cancelAim","and goes to the fight's layer")
    fight.armed=nil; q.tick(0.1)
    check(not chords[Keys.chord("ESCAPE")],"and is given back with the action")
end
-- A config saved with story hints off before the helper existed starts with the helper off.
do
    local old=fixture(nil,{storyHints=false})
    check(old.nav.config.questHelp=="off","old story-hints-off becomes quest helper off")
    check(fixture(nil,{questHelp="bogus"}).nav.config.questHelp=="hints","an unknown helper level falls back to hints")
end
-- Remembered objects say so; marks are placed at the cursor, named after what is there, and
-- removed again from the Marks category. Both follow their settings.
do
    local seen=fixture()
    seen.items[#seen.items+1]={id="crate",entity="crate",name="Crate",kind="containers",remembered=true,marker=true,
        near=3,position={0.5,0,0},visible=true}
    seen.tick(1); seen.key("PAGEDOWN")
    check((seen.spoken[#seen.spoken] or ""):find("Crate, container, seen earlier",1,true),
        "a remembered object is announced as seen earlier: "..tostring(seen.spoken[#seen.spoken]))
    local m=fixture()
    m.key("B",3)
    check(#m.marks==1 and (m.spoken[#m.spoken] or ""):find("^Mark placed: Mark 1"),
        "Ctrl+Shift+B places a mark at the cursor: "..tostring(m.spoken[#m.spoken]))
    m.items[#m.items+1]={id=m.marks[1].id,name=m.marks[1].name,kind="marks",mark=true,marker=true,near=1.5,position={0,0,0},visible=true}
    m.tick(1); m.key("PAGEDOWN",2)
    check(m.nav.selected==m.marks[1].id,"the Marks category lists the mark")
    m.key("B",3)
    check(#m.marks==0 and (m.spoken[#m.spoken] or ""):find("^Mark removed"),"Ctrl+Shift+B on a selected mark removes it")
    m.nav.config.marks=false; m.key("B",3)
    check(#m.marks==0 and (m.spoken[#m.spoken] or ""):find("off",1,true),"with marks off no mark is placed")
end
local marker=fixture(); marker.items[1].poi=true; marker.key("B")
check(marker.nav.selected=="door","visible map marker remains a point of interest and an interactable")
f.key("PAGEDOWN"); check(f.nav.selected=="door" and f.nav.cursor[3]==0,"review cursor does not move exploration cursor")
f.key("HOME"); check(f.nav.cursor[3]==2,"explicit transfer moves exploration cursor")
f.key("PERIOD"); check(f.nav.selected=="upper" and f.spoken[#f.spoken]:find("above 6.0",1,true),"overlapping floor is spoken as above")
f.key("C"); f.key("COMMA",2); check(f.nav.cursor[2]==6,"Ctrl comma moves up a floor")
f.route({reached=false,cost=0}); f.key("DELETE"); check(#f.acted==0,"partial path never dispatches movement on another floor")
f.key("PERIOD",2); check(f.nav.cursor[2]==0,"Ctrl period moves down a floor")
f.route({reached=true,cost=2}); f.key("DELETE"); check(#f.acted==1 and f.acted[1].move,"complete path dispatches explicit movement")
f.key("V"); f.items[1].visible=false; f.key("RETURN"); check(#f.acted==1,"stale target rechecked before interaction")
f.items[1].visible=true; f.key("V"); f.key("RETURN"); f.key("RETURN",0,true); check(#f.acted==2,"activation repeat does not repeat action")
f.key("C"); f.hold("W"); check(f.nav.cursor[3]>0 and near(f.nav.cursor[3],f.nav.config.speed*0.02),"continuous cursor uses seconds and metres")
f.block(true); local z=f.nav.cursor[3]; f.tick(); check(near(f.nav.cursor[3],z),"continuous cursor stops at blocked ground")
check(f.diagnostics[#f.diagnostics].kind=="cursor-movement" and f.diagnostics[#f.diagnostics].data.detail.outcome=="blocked"
    and f.diagnostics[#f.diagnostics].data.detail.held.forward,"diagnostics distinguish a held key blocked by terrain from missing input")
local recorded=f.diagnostics[#f.diagnostics].data.state.cursor
f.unhold(); f.block(false); f.key("C"); f.hold("W",1); check(near(f.nav.cursor[3],1.524),"secondary cursor moves a five-foot step")
check(recorded[3]==z,"later cursor changes cannot rewrite the recorded blocked position")
local tap=fixture(); tap.key("W")
check(tap.nav.cursor[3]>0,"movement press and release between ticks still advances the cursor once")
local tappedZ=tap.nav.cursor[3]; tap.tick()
check(tap.nav.cursor[3]==tappedZ,"released movement taps do not continue moving on later ticks")
f.tick(0.02); check(near(f.nav.cursor[3],1.524),"held step respects initial repeat delay")
f.unhold(); f.key("O",3); f.key("C"); f.block(true); f.hold("W"); check(near(f.nav.cursor[3],1.524),"grid cursor may inspect blocked cells")
f.unhold(); f.key("DELETE"); check(#f.acted==2,"blocked grid cell cannot move actor")
f.key("COMMA",2); check(f.nav.cursor[2]==0,"cannot switch to unseen or blocked floor")
f.block(false); f.key("COMMA",2); check(f.nav.cursor[2]==6,"floor browsing works in step overlay")
f.key("M",3); local before=f.nav.cursor[3]; f.hold("W"); check(f.nav.cursor[3]==before,"settings do not move world cursor")
f.unhold(); check(f.spoken[#f.spoken]=="Navigation, 1 of 3","Ctrl+Shift+M opens the mod settings on their pages")
f.key("RETURN"); check(f.spoken[#f.spoken]:find("^Primary cursor mode, continuous, 1 of "),"Enter opens a page")
f.key("RIGHT"); check(f.saved() and f.nav.config.primary=="steps","settings persist")
f.key("ESCAPE"); check(f.nav.menu and f.spoken[#f.spoken]=="Navigation, 1 of 3","Escape goes back to the pages")
-- The glossary: Enter plays its sound after half a second, the menu still open.
f.key("END"); f.key("RETURN"); check(f.spoken[#f.spoken]:find("^Enemy, 1 of "),"the audio glossary names each sound")
local heard=#f.cues; f.key("RETURN"); f.tick(0.3)
check(#f.cues==heard,"its sound waits after Enter")
f.tick(0.3); check(#f.cues==heard+1 and f.cues[#f.cues].name=="units-enemy","then plays")
f.key("ESCAPE"); f.key("UP"); f.key("RETURN")
check(f.spoken[#f.spoken]:find("^Navigation focus, Ctrl%+Shift%+A, 1 of "),"Key bindings lists the world keys: "..f.spoken[#f.spoken])
f.key("END"); f.key("RETURN"); check(f.nav.config.primary=="steps","the keys' reset leaves the settings alone")
f.key("ESCAPE"); f.key("ESCAPE"); check(not f.nav.menu and f.spoken[#f.spoken]=="Mod settings closed","escape closes settings")
f.key("A",3); f.hold("W"); check(not f.nav.enabled and f.nav.cursor[3]==before,"navigation focus off yields movement")
f.unhold(); f.key("A",3); check(f.nav.enabled,"focus can be restored")
f.actor(nil); f.tick(); check(not f.nav.status().active,"menu/loading/no actor releases world ownership")
local list,map=Keys.build(); check(list and map and not map[Keys.chord("SPACE")],"Space keeps vanilla gameplay semantics")
check(not Keys.build({move={Keys.chord("RETURN")}}),"conflicting binding rejected")
-- The pad's own target (the game's d-pad cycle) is said with the keyboard's period line.
do
    -- Period's line, with the kind: the game's d-pad cycle mixes kinds, period's list does not.
    -- Without period's place in the list: the game picked it, nobody stepped through a category.
    local kb=fixture(); kb.key("PERIOD"); local periodLine=kb.spoken[#kb.spoken]
    local keyboardLine=periodLine:gsub("^Upper, ","Upper, enemy, "):gsub(", %d+ of %d+$","")
    check(keyboardLine~=periodLine:gsub("^Upper, ","Upper, enemy, "),"period's line counts its place: "..periodLine)
    local p=fixture(); local before=#p.spoken
    check(p.nav.describeEntity("upper")==true and p.spoken[#p.spoken]==keyboardLine and #p.spoken==before+1,
        "the pad's target is said as period says it, with its kind and no place: "..tostring(p.spoken[#p.spoken]).." / "..tostring(keyboardLine))
    check(p.nav.selected=="upper","the pad's target becomes the scanner's selection")
    check(p.nav.describeEntity("nobody")==false,"a target the host cannot read at all is left to the caller")
    -- One the scanner does not hold (another of the party sees it, 2026-12-04: far enemies by
    -- name alone) is said whole from the creature, with its kind, and aimed for the one preview.
    local reviewed={}
    local far=fixture({review=function(item) reviewed[#reviewed+1]=item.id end,action=function() return false end})
    far.host.targetItem=function(e)
        if e~="far" then return nil end
        return {id="far",entity="far",name="Barton",kind="enemies",position={0,0,20},visible=true,health="13 of 18"}
    end
    local farBefore=#far.spoken
    check(far.nav.describeEntity("far")==true and #far.spoken==farBefore+1,"a target outside the scanner is said once")
    local farLine=far.spoken[#far.spoken] or ""
    check(farLine:find("^Barton, enemy, ")~=nil and farLine:find("20.0 metres",1,true)~=nil and farLine:find("13 of 18",1,true)~=nil
        and farLine:find("health 13 of 18$")~=nil,"with kind, place and health, and no place in a list: "..farLine)
    check(#reviewed==1 and reviewed[1]=="far","and handed to the fight once, for its preview")
    -- The game's target is the spot's, in the scanner or not: bare A goes back to the game
    -- (a scanner step before held it for the scanner's object).
    for _,case in ipairs({"outside","looted"}) do
        local s=fixture({review=function() end,action=function() return false end})
        s.items[#s.items+1]={id="box",entity="box",name="Box",kind="containers",contents="empty",position={0,0,3},visible=true}
        s.host.targetItem=function(e) if e=="far" then return {id="far",entity="far",name="Barton",kind="enemies",position={0,0,20},visible=true} end end
        s.key("PAGEDOWN"); check(s.nav.touched=="scanner","a scanner step touches the scanner")
        check(s.nav.describeEntity(case=="outside" and "far" or "box")==true and s.nav.touched=="spot",
            "the game's target "..case.." the scanner is the spot's: "..tostring(s.nav.touched))
    end
    -- The world layer itself follows the game's target on the pad (actor.target), once per target.
    local t=fixture(); t.host.entityName=function(e) return "Name of "..tostring(e) end
    local function target(id) t.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,target=id}) end
    target(nil); t.tick(); local count=#t.spoken
    target("upper"); t.tick()
    check(#t.spoken==count+1 and t.spoken[#t.spoken]==keyboardLine,"a new d-pad target is said with the period line: "..tostring(t.spoken[#t.spoken]))
    t.tick(); t.tick(0.5)
    check(#t.spoken==count+1,"a target that stays is not said again")
    target("nobody"); t.tick()
    check(t.spoken[#t.spoken]=="Name of nobody","a target the scanner does not hold is named by the game")
    target(nil); t.tick(); target("nobody"); t.tick()
    check(t.spoken[#t.spoken]=="Name of nobody" and #t.spoken==count+3,"the same target after none is said again")
    -- Walking with the left stick out of a fight, the party following: a new target is named
    -- without its earcon; standing still, or a fight's cursor, keeps it (2026-12-07).
    local w=fixture()
    local function reviews() local k=0; for _,c in ipairs(w.cues) do if c.name:find("^review_") then k=k+1 end end; return k end
    local function walk(fields)
        local a={context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false}
        for k,v in pairs(fields) do a[k]=v end
        w.actor(a)
    end
    walk({}); w.tick(); local cuesBefore,saidBefore=reviews(),#w.spoken
    walk({stick=true,target="upper"}); w.tick()
    check(#w.spoken==saidBefore+1 and reviews()==cuesBefore,"walking with the stick, the new target is said without its earcon")
    walk({target="upper"}); w.tick(1)
    walk({target="door",position={0,0,0.5}}); w.tick()
    check(#w.spoken==saidBefore+2 and reviews()==cuesBefore,"the character still on its way counts as walking")
    w.tick(1); w.tick(); walk({target="upper",position={0,0,0.5}}); w.tick()
    check(#w.spoken==saidBefore+3 and reviews()==cuesBefore+1,"standing still, the target's earcon is back")
    walk({stick=true,aim={0,0,4},target="door",position={0,0,0.5}}); w.tick()
    check(reviews()==cuesBefore+2,"a panned camera searching with the stick keeps the earcon")
    walk({stick=true,combat=true,target="upper",position={0,0,0.5}}); w.tick()
    check(reviews()==cuesBefore+3,"so does a fight's cursor")
    -- Previous or next target (d-pad left, right) is said once: by the game's target change
    -- when its cycle holds more than one, on the press itself when it cannot change (2026-12-04:
    -- every name was heard twice, the old one on the press, the new one a few frames later).
    local c=fixture(); c.host.entityName=function(e) return "Name of "..tostring(e) end
    local serial,button=0,nil
    c.host.padNavPress=function() return serial,button end
    local function pad(fields)
        local a={context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,armed="Mage Armour"}
        for k,v in pairs(fields) do a[k]=v end
        c.actor(a)
    end
    local function press(b) serial,button=serial+1,b end
    -- A cycle of one (Mage Armour by Gale, only hovered) says its one target on the press.
    pad({hovered="upper",selectable=1}); c.tick(); local said=#c.spoken
    press("DPadRight"); c.tick()
    check(#c.spoken==said+1 and c.spoken[#c.spoken]==keyboardLine,"a cycle of one says its one target on the press: "..tostring(c.spoken[#c.spoken]))
    c.tick(); c.tick()
    check(#c.spoken==said+1,"and only once")
    pad({selectable=0}); press("DPadLeft"); c.tick()
    check(c.spoken[#c.spoken]=="No target","an empty cycle says so: "..tostring(c.spoken[#c.spoken]))
    -- A cycle of several: nothing on the press, the new target when the game moves to it.
    pad({target="upper",selectable=6}); c.tick(); said=#c.spoken
    press("DPadRight"); c.tick(); c.tick()
    check(#c.spoken==said,"in a cycle of several the press says nothing while the game's target stays")
    pad({target="nobody",selectable=6}); c.tick(); c.tick()
    check(#c.spoken==said+1 and c.spoken[#c.spoken]=="Name of nobody","the game's new target is said once: "..tostring(c.spoken[#c.spoken]))
    said=#c.spoken
    press("DPadDown"); c.tick(); c.tick()
    check(#c.spoken==said,"d-pad down (the game's examine) is no step of the cycle")
    pad({target="upper",armed=false}); c.tick(); said=#c.spoken; press("DPadRight"); c.tick(); c.tick()
    check(#c.spoken==said,"with nothing readied the d-pad is not the target cycle")
    -- The game's A with an action readied asks the fight for the game's refusal, but not the A
    -- that picked the action on the radial (it aims at the character itself).
    local confirms=0
    local p=fixture({action=function() return false end,padConfirm=function() confirms=confirms+1 end})
    local function padA(fields)
        local a={context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,armed="Charge"}
        for k,v in pairs(fields) do a[k]=v end
        p.actor(a); p.tick()
    end
    padA({radials=true,confirm=true}); padA({confirm=true})
    check(confirms==0,"the A that picks the action on the radial asks nothing")
    padA({}); padA({confirm=true})
    check(confirms==1,"the A on a target with the action readied asks for the game's refusal")
    local kb2=fixture(); local n2=#kb2.spoken
    kb2.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,target="upper"}); kb2.tick()
    check(#kb2.spoken==n2,"on the keyboard the game's target is not followed")
end
local a=fixture(); a.key("PERIOD"); check(a.cues[#a.cues].name=="review_straight","reachable route plays original review cue")
check(a.cues[#a.cues].pitch>1 and a.cues[#a.cues].gain<0.6,"sonar height and full 3D distance affect audio")
a.route({reached=false}); a.key("SEMICOLON"); check(a.cues[#a.cues].name=="review_unreachable","failed route plays unreachable cue")
check(a.loops[0].name=="walltones/1/north" and a.loops[4]==nil,"original wall assets selected, and no slope loop on level ground")
check(a.host.north==true,"the camera is kept facing north by default")
a.nav.config.northUp=false; a.nav.tick(); check(a.host.north==false,"northUp false lets the camera turn")
local wall=fixture(); wall.nav.config.walls="moving"; wall.block(true); wall.hold("W")
wall.tick(0.1)
check(wall.loops[0].gain>0,"while-moving wall tones remain audible when a held movement key hits a wall")
wall.unhold(); check(wall.loops[0].gain==0,"while-moving wall tones stop after movement input is released")
wall.host.wallTrace=function() return nil end; wall.hold("W"); wall.tick(0.1)
check(wall.loops[0].gain==0,"visibility boundaries do not masquerade as physical walls")
-- The party walks with the player: the sonar leaves it out unless the scanner is on Characters,
-- and leaves the player's own character out always. A party member is said by name alone, and
-- no entry repeats the kind its list is made of.
local party=fixture()
party.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,id="me"})
party.items[#party.items+1]={id="me",entity="player",name="Player",kind="allies",party=true,position={0,0,0},visible=true}
party.items[#party.items+1]={id="gale",entity="gale",name="Gale",kind="allies",party=true,position={3,0,0},visible=true}
local function allyPings(seconds)
    local from=#party.cues
    for _=1,math.floor(seconds/0.04) do party.tick(0.04) end
    local count=0
    for i=from+1,#party.cues do if party.cues[i].name=="units-ally" then count=count+1 end end
    return count
end
check(allyPings(3)==0,"the sonar leaves the party out outside Characters")
-- Gliding the cursor (keys or the pad's stick) over the party is as quiet as the sonar
-- (heard 2026-12-04): no enter sound for the player or a companion outside Characters.
local function enterCues(key)
    local from=#party.cues
    party.hold(key); for _=1,20 do party.tick(0.04) end; party.unhold()
    local count=0
    for i=from+1,#party.cues do if party.cues[i].name=="object_enter" then count=count+1 end end
    return count
end
check(enterCues("D")==0,"the cursor passes over the party without a sound outside Characters")
party.key("PAGEDOWN",2)
check(party.spoken[#party.spoken]:find("^Characters, ")~=nil,"the scanner is on Characters: "..tostring(party.spoken[#party.spoken]))
local heard={}; for _=1,3 do party.key("PAGEDOWN"); heard[#heard+1]=party.spoken[#party.spoken] end
local all=table.concat(heard," / ")
check(all:find("Gale, ",1,true)~=nil and all:find("allies",1,true)==nil,"a party member is said without allies: "..all)
check(all:find("Upper, enemy",1,true)~=nil,"others keep their kind in Characters, all: "..all)
check(allyPings(3)>0,"on Characters the sonar plays the party")
check(enterCues("A")>0,"on Characters the cursor sounds over a companion again")
party.items[#party.items]=nil; party.tick(0.5)
check(allyPings(3)==0,"the player's own character never pings")
party.key("PAGEDOWN",1)
check(party.spoken[#party.spoken]:find("Upper",1,true)~=nil and party.spoken[#party.spoken]:find("Upper, enemy",1,true)==nil,
    "the enemies subcategory does not repeat enemies: "..tostring(party.spoken[#party.spoken]))
-- The change-only radar is the fourth wall-tone mode (a11y-world-radar, tests/world-radar.lua).
-- A running minigame's sounds play by themselves, from the cursor like everything else, the
-- sonar's crowd is quiet, and all of it ends with the game.
do
    local c=fixture(); local running=nil
    c.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,id="me"})
    c.nav.minigames={tick=function() end,stop=function() end,sounds=function()
        return running and {{id="runner",sound="units-neutral",at=running.runner,every=0.4},{id="goal",sound="buff-zone",at=running.goal,every=1.6}}
    end}
    c.nav.config.sonar="continuous"; c.nav.facing=0
    local function play(seconds)
        local from,out=#c.cues,{}
        for _=1,math.floor(seconds/0.04+0.5) do c.tick(0.04) end
        for i=from+1,#c.cues do local q=c.cues[i]; out[q.name]=out[q.name] or {}; table.insert(out[q.name],q) end
        return out
    end
    check(play(4)["buff-zone"]==nil,"without a chase nothing stands for the posts")
    running={runner={-4,0,0},goal={-30,0,16}}
    play(0.6); c.nav.cursor={-30,0,0}
    local got=play(4)
    local runner,goal=got["units-neutral"] or {},got["buff-zone"] or {}
    check(#runner>=8 and #goal>=2 and #runner>#goal*2,"the runner ticks faster than the posts: "..#runner..", "..#goal)
    check(runner[1].pan>0.9,"the runner is heard from the cursor, not the character: "..tostring(runner[1].pan))
    check(math.abs(goal[1].pan)<0.1 and goal[1].pitch==1,"the posts straight ahead are in the middle")
    check(goal[1].gain>0.2,"the posts are heard across the course: "..goal[1].gain)
    check(got["units-enemy"]==nil,"the sonar is quiet during the chase")
    running={goal={-30,0,-16}}
    play(0.6); got=play(4)
    check(got["units-neutral"]==nil and got["buff-zone"][1].pitch<1,"no runner found: the posts alone, lower behind")
    running=nil; play(0.6); c.nav.cursor={0,0,0}; got=play(4)
    check(got["buff-zone"]==nil and got["units-enemy"]~=nil,"after the chase the posts are silent and the sonar is back")
end
-- The minigame key, on the keyboard and the pad, and the names it gives.
do
    local c=fixture(); local asked
    c.nav.minigames={tick=function() end,stop=function() end,sounds=function() end,
        explain=function(actor,key) asked=key("reviewToCursor").."; "..key("stepForward","stepLeft").."; "..key("minigameHelp") end}
    c.key("F2",2)
    check(asked=="Home; Shift+W, Shift+A; Ctrl+F2","Ctrl+F2 explains, with the keys as bound: "..tostring(asked))
    c.key("F1",2)
    check(not c.spoken[#c.spoken]:find("Explain the minigame",1,true),"the key list leaves it out without a game")
    c.nav.minigames.current={}; c.key("F1",2)
    check(c.spoken[#c.spoken]:find("Explain the minigame, Ctrl+F2",1,true)~=nil,"and names it with one: "..c.spoken[#c.spoken])
    c.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false})
    asked=nil; c.button("DPAD_UP","BACK")
    check(asked and asked:find("B + Left stick press",1,true)~=nil and asked:find("View button + ",1,true)~=nil,"the pad's buttons on the pad: "..tostring(asked))
end
local modes=fixture(); local heard={}
for _=1,4 do modes.key("F1",3); heard[#heard+1]=modes.nav.config.walls end
check(table.concat(heard,",")=="off,moving,changes,continuous","Ctrl+Shift+F1 turns continuous off in one press and passes changes on the way back")
check(modes.spoken[#modes.spoken-1]=="Wall tones, changes","the changes mode is announced")
-- The radar is asked while the cursor moves and for half a second after, then not until it
-- moves again (2026-12-07, the d-pad lag).
do
    local still=fixture(); local polls=0
    still.nav.config.walls="changes"
    still.host.radar=function() polls=polls+1; return {} end
    still.tick(0.1); still.tick(0.1)
    local early=polls
    for _=1,10 do still.tick(0.1) end
    local rested=polls
    for _=1,10 do still.tick(0.1) end
    check(early>0 and rested>early and polls==rested,"a resting cursor stops the radar's polls: "..early..", "..rested..", "..polls)
    still.nav.cursor={still.nav.cursor[1]+1,still.nav.cursor[2],still.nav.cursor[3]}; still.tick(0.1)
    check(polls>rested,"and a moved cursor asks again")
end
local sonar=fixture(); local sonarHeard={}
for _=1,3 do sonar.key("F2",3); sonarHeard[#sonarHeard+1]=sonar.nav.config.sonar end
check(table.concat(sonarHeard,",")=="off,moving,continuous","the sonar cycle has no changes mode")
-- A slide is heard on the wall's side, stuck is not (2026-12-08): the stick held while the walk
-- goes more than 25 degrees off the push, two quarter-second samples in a row; a turning stick
-- or a single sample says nothing.
do
    local function walk(steps)
        local f=fixture(); local lines={}
        f.nav.config.walls="changes"
        f.host.radar=function() return {} end
        f.host.radarLog=function(line) lines[#lines+1]=line end
        local x,z,stick=0,0,{1,0}
        f.host.stick=function() return stick[1],stick[2],true end
        local heard={}
        for _,step in ipairs(steps) do
            stick=step.stick; x,z=x+step.dx,z+step.dz
            f.actor({context="A/player",position={x,0,z},entity="player",name="Player",combat=false})
            f.tick(0.25); f.tick(0.02)
            for slot=0,3 do
                local l=f.loops[slot]
                if l and l.gain>0 then heard[#heard+1]=l.name end
            end
        end
        return heard,lines
    end
    -- Pushed east, the walk bends north-east: the wall stands east, the right wall tone sounds.
    local east={}; for k=1,4 do east[k]={stick={1,0},dx=0.4,dz=0.7} end
    local heard,lines=walk(east)
    check(#heard>0 and heard[1]=="walltones/1/east","a held slide plays the wall tone on the wall's side: "..table.concat(heard,","))
    check(lines[#lines]:find(": slide, heard right",1,true)~=nil,"and the walk line says so: "..tostring(lines[#lines]))
    -- The same bend with the stick swinging 30 degrees each sample is the character still turning.
    local turning={}
    for k=1,4 do local a=math.rad(k%2==0 and 90 or 120); turning[k]={stick={math.sin(a),-math.cos(a)},dx=0.4,dz=0.7} end
    heard=walk(turning)
    check(#heard==0,"a turning stick is no slide: "..table.concat(heard,","))
    -- One sample off the push alone is no slide.
    heard=walk({{stick={1,0},dx=0.7,dz=0},{stick={1,0},dx=0.4,dz=0.7},{stick={1,0},dx=0.7,dz=0}})
    check(#heard==0,"a single sample off the push says nothing: "..table.concat(heard,","))
    -- Stuck stays silent.
    heard=walk({{stick={1,0},dx=0,dz=0},{stick={1,0},dx=0,dz=0},{stick={1,0},dx=0,dz=0}})
    check(#heard==0,"stuck plays nothing")
end
local Fixture=assert(loadfile(root.."/tests/localization-fixture.lua"))()
local ru=Fixture.read(root,"Russian")
for _,entry in ipairs(Keys.defaults) do check(type(ru["BG3AccessWorldBinding"..entry.id])=="string","Russian binding label: "..entry.label) end
-- Browsing keeps its order while things move (2026-11-30): the second object moving behind the
-- third between presses is still heard second, and the third after it, none skipped or repeated.
do
    local tour=fixture()
    for i=#tour.items,1,-1 do table.remove(tour.items,i) end
    local a={id="a",entity="a",name="Alpha",kind="items",position={1,0,0},visible=true}
    local b={id="b",entity="b",name="Beta",kind="items",position={2,0,0},visible=true}
    local c={id="c",entity="c",name="Gamma",kind="items",position={3,0,0},visible=true}
    tour.items[1],tour.items[2],tour.items[3]=a,b,c
    tour.tick(1); tour.key("PAGEDOWN")
    check((tour.spoken[#tour.spoken] or ""):find("Alpha",1,true),"the tour starts nearest first")
    b.position={5,0,0}
    tour.tick(1); tour.key("PAGEDOWN")
    check((tour.spoken[#tour.spoken] or ""):find("Beta",1,true),"an object that moved farther is still next: "..tostring(tour.spoken[#tour.spoken]))
    tour.tick(1); tour.key("PAGEDOWN")
    check((tour.spoken[#tour.spoken] or ""):find("Gamma",1,true),"and the one after it is not skipped")
    -- The selected object leaves the list: the next press goes on from where it stood.
    table.remove(tour.items,3)
    tour.tick(1); tour.key("PAGEDOWN")
    check((tour.spoken[#tour.spoken] or ""):find("Alpha",1,true),"after the last one gone, the tour wraps to the first")
end
-- Goal 4 (2026-11-30): a quest whose target is on another level says where and how to go.
do
    local far=fixture()
    local toward={id="toward/f1",name="passage toward the target",kind="quests",questMarker=true,marker=true,near=3,
        otherLevel=true,position={8,0,0},visible=true}
    far.items[#far.items+1]={id="questrow/far",questRow=true,questId="FAR",name="Far Quest",objective="Go there",
        rank=1,kind="quests",marker=true,visible=true,position={8,0,0},targets={toward}}
    local resolve=far.host.resolve
    far.host.resolve=function(id) if id==toward.id then return toward end return resolve(id) end
    far.tick(1); far.key("PAGEDOWN",2)
    local said=far.spoken[#far.spoken] or ""
    check(said:find("Far Quest, Go there. target in another area, passage toward the target",1,true)
        and said:find("metres",1,true),"a way toward a target on another level is said with its direction and distance: "..said)
    local travel={id="travel/L",name="fast travel: Shrine",kind="quests",questMarker=true,marker=true,near=3,
        otherLevel=true,travel=true,area="The Lands",position={0,0,0},visible=true}
    far.items[#far.items].targets={travel}
    far.tick(1); far.key("PAGEUP",2); far.key("PAGEDOWN",2)
    said=far.spoken[#far.spoken] or ""
    check(said:find("target in The Lands, fast travel: Shrine",1,true) and not said:find("metres",1,true),
        "a shrine to travel to names the visited area and says no route: "..said)
    far.key("RETURN")
    check((far.spoken[#far.spoken] or ""):find("Ctrl+M",1,true) and #far.acted==0,"I on a shrine says how to travel instead of walking")
end
-- Goal 5 (2026-11-30): what a quest row says when there is no target.
do
    local none=fixture()
    local explore={id="explore/f2",name="unexplored place",kind="quests",questMarker=true,marker=true,near=3,
        explore=true,position={0,0,6},visible=true}
    local row={id="questrow/none",questRow=true,questId="NONE",name="Lost Quest",objective="Find it",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,6},targets={explore},noTarget="map"}
    none.items[#none.items+1]=row
    local resolve=none.host.resolve
    none.host.resolve=function(id) if id==explore.id then return explore end return resolve(id) end
    none.tick(1); none.key("PAGEDOWN",2)
    local said=none.spoken[#none.spoken] or ""
    check(said:find("Lost Quest, Find it. No target on the map, unexplored place",1,true) and said:find("metres",1,true),
        "no target: the row says so and offers the nearest unexplored place with its distance: "..said)
    row.targets={}; row.noTarget="combat"; row.position={0,0,0}
    none.tick(1); none.key("PAGEUP",2); none.key("PAGEDOWN",2)
    check((none.spoken[#none.spoken] or ""):find("Lost Quest, Find it. Fight; when it is quiet, a target will appear",1,true),
        "in a fight the row says to fight first: "..tostring(none.spoken[#none.spoken]))
    none.key("RETURN")
    check((none.spoken[#none.spoken] or ""):find("Fight; when it is quiet",1,true),"I on it says the same instead of walking")
    row.noTarget="explored"
    none.tick(1); none.key("PAGEUP",2); none.key("PAGEDOWN",2)
    check((none.spoken[#none.spoken] or ""):find("this level is explored: look in the journal",1,true),
        "a fully explored level says to look in the journal")
    -- The player's setting (2026-12-04): Quest targets lists only quests with a target to walk to.
    local marker={id="quest/m1",name="Helm",kind="quests",questMarker=true,marker=true,near=3,position={0,0,4},visible=true}
    none.items[#none.items+1]={id="questrow/marked",questRow=true,questId="MARKED",name="Marked Quest",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,4},targets={marker}}
    none.items[#none.items+1]={id="questrow/bare",questRow=true,questId="BARE",name="Bare Quest",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,0},targets={}}
    none.items[#none.items+1]={id="questrow/story",questRow=true,storyRow=true,name="Other story items",
        kind="quests",marker=true,visible=true,position={0,0,2},targets={marker}}
    row.noTarget="map"; row.targets={explore}
    none.tick(1)
    local before=none.nav.status().items
    none.nav.config.hideTargetless=true; none.tick(1)
    check(none.nav.status().items==before-2,"hidden: the quest offered only an unexplored place and the quest with no target")
    none.key("PAGEUP",2); none.key("PAGEDOWN",2)
    local first=none.spoken[#none.spoken] or ""
    check(first:find("Marked Quest",1,true) and not first:find("Lost Quest",1,true),"the quest with a marker stays: "..first)
    none.nav.config.hideTargetless=false; none.tick(1)
    check(none.nav.status().items==before,"turning the setting off lists them again")
end
-- No route to a far target (live 2026-11-30: a quest lead 160 m off, ErrorCause 1): walk part of
-- the way toward it instead of saying "no path".
do
    local hop=fixture()
    local far={id="trigger/far",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={0,0,100},visible=true}
    hop.items[#hop.items+1]={id="questrow/hop",questRow=true,questId="HOP",name="Hop Quest",objective="Reach it",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,100},targets={far}}
    local resolve=hop.host.resolve
    hop.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    hop.host.path=function(from,to)
        local d=math.sqrt((to[1]-from[1])^2+(to[3]-from[3])^2)
        if d>35 then return {reached=false} end
        return {reached=true,cost=d,destination={to[1],to[2],to[3]}}
    end
    hop.tick(1); hop.key("PAGEDOWN",2); hop.key("RETURN")
    local said=hop.spoken[#hop.spoken] or ""
    local walked=hop.acted[#hop.acted]
    check(walked and walked.move and walked.position[3]>25 and walked.position[3]<35 and said:find("Moving toward it",1,true)
        and said:find("70",1,true), "with no route to a far target the party walks the farthest routable stretch toward it: "..said)
    -- At the hop's end the walk goes on by itself (live 2026-12-12: one hop, then silence).
    local hops=1
    for _=1,6 do
        local last=hop.acted[#hop.acted]
        hop.actor({context="A/player",position={last.position[1],last.position[2],last.position[3]},entity="player",name="Player",combat=false})
        hop.tick(0.1)
        if hop.acted[#hop.acted]~=last then hops=hops+1 end
        if hop.acted[#hop.acted].position[3]>=97 then break end
    end
    local final=hop.acted[#hop.acted]
    check(hops>=3 and final.position[3]>=97,"hop after hop until a route reaches the target: "..hops.." orders, last at "..final.position[3])
    -- The same for a walk to the cursor (Delete): it goes on toward the cursor's point, not
    -- toward the end of its first hop (live 2026-12-14: it "arrived" there, 88 m short).
    local cur=fixture()
    cur.host.path=hop.host.path
    cur.tick(1); cur.nav.cursor={0,0,100}; cur.key("DELETE")
    local cursorHops=1
    for _=1,6 do
        local last=cur.acted[#cur.acted]
        cur.actor({context="A/player",position={last.position[1],last.position[2],last.position[3]},entity="player",name="Player",combat=false})
        cur.tick(0.1)
        if cur.acted[#cur.acted]~=last then cursorHops=cursorHops+1 end
        if cur.acted[#cur.acted].position[3]>=97 then break end
    end
    check(cursorHops>=3 and cur.acted[#cur.acted].position[3]>=97,
        "a walk to the cursor goes hop after hop to the cursor: "..cursorHops.." orders, last at "..cur.acted[#cur.acted].position[3])
    -- When the straight line toward it has no route (a ravine across it), a hop fanned out to
    -- one side that ends nearer is walked (live 2026-12-14, north of the windmill).
    local fan=fixture()
    fan.host.path=function(from,to)
        local d=math.sqrt((to[1]-from[1])^2+(to[3]-from[3])^2)
        if d>45 or to[1]>-5 then return {reached=false} end
        return {reached=true,cost=d,destination={to[1],to[2],to[3]}}
    end
    fan.tick(1); fan.nav.cursor={0,0,100}; fan.key("DELETE")
    local side=fan.acted[#fan.acted]
    check(side and side.move and side.position[1]<-5 and side.position[3]>30 and (fan.spoken[#fan.spoken] or ""):find("Moving toward it",1,true),
        "with the straight line blocked a hop off to one side is walked: "..(fan.spoken[#fan.spoken] or ""))
    -- A hop that stands still on the way goes on from where the character stands.
    local stall=fixture()
    stall.host.path=hop.host.path
    stall.tick(1); stall.nav.cursor={0,0,100}; stall.key("DELETE")
    local orders=#stall.acted
    stall.actor({context="A/player",position={0,0,15},entity="player",name="Player",combat=false})
    for _=1,25 do stall.tick(0.2) end
    local again=stall.acted[#stall.acted]
    check(#stall.acted>orders and again.move and again.position[3]>40,"a hop that stood still goes on from there: "..table.concat(stall.spoken," | "))
    -- A hop that gets no closer ends the walk and says so, instead of circling.
    local stuck=fixture()
    stuck.items[#stuck.items+1]=hop.items[#hop.items]
    stuck.host.resolve=hop.host.resolve
    local first=true
    stuck.host.path=function(from,to)
        local d=math.sqrt((to[1]-from[1])^2+(to[3]-from[3])^2)
        if d>35 then return {reached=false} end
        -- Every hop from the first's end leads sideways, no nearer.
        if not first then return {reached=true,cost=d,destination={from[1]+30,from[2],from[3]}} end
        return {reached=true,cost=d,destination={to[1],to[2],to[3]}}
    end
    stuck.tick(1); stuck.key("PAGEDOWN",2); stuck.key("RETURN")
    first=false
    local at=stuck.acted[#stuck.acted]; local orders=#stuck.acted
    stuck.actor({context="A/player",position={at.position[1],at.position[2],at.position[3]},entity="player",name="Player",combat=false})
    stuck.tick(0.1)
    check(#stuck.acted==orders and (stuck.spoken[#stuck.spoken] or ""):find("No route toward the target",1,true),
        "a hop that gets no closer ends the walk: "..(stuck.spoken[#stuck.spoken] or ""))
end
-- A cursor key stops a walk the mod started (the player's wish, 2026-12-12), once per press;
-- with no walk it only moves the cursor.
do
    local g=fixture()
    g.host.path=function() return {reached=true,cost=30,destination={0,0,30}} end
    g.tick(1); g.key("PAGEDOWN"); g.key("HOME"); g.key("DELETE")
    local before=#g.acted
    g.hold("W"); g.unhold()
    check(#g.acted==before+1 and g.acted[#g.acted].position[3]==0 and (g.spoken[#g.spoken] or ""):find("Stopped",1,true),
        "W stops the walk with an order at the character's feet: "..(g.spoken[#g.spoken] or ""))
    g.actor({context="A/player",position={0,0,30},entity="player",name="Player",combat=false}); g.tick(0.1)
    local spoken=#g.spoken
    g.hold("UP"); g.unhold()
    local stopped=false
    for i=spoken+1,#g.spoken do if g.spoken[i]:find("Stopped",1,true) then stopped=true end end
    check(#g.acted==before+1 and not stopped,"with no walk an arrow key only moves the cursor")
end
-- No way but through a door the character cannot open (GO Mods' idea): the route is said
-- through it, and Enter walks up to the door instead of part of the way.
for _,keyboard in ipairs({true,false}) do
    local g=fixture()
    local far={id="trigger/gated",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={0,0,100},visible=true}
    g.items[#g.items+1]={id="questrow/gated",questRow=true,questId="GATE",name="Gate Quest",objective="Go in",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,100},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    local door={id="gate",entity="gate entity",position={0,0,20},along=20}
    g.host.doorOnWay=function() return door end
    g.host.path=function(from,to,entity,target)
        if target=="gate entity" then return {reached=true,cost=19,nodes={{0,0,10},{0,0,19}},destination={0,0,19}} end
        return {reached=false}
    end
    g.tick(1); g.key("PAGEDOWN",2)
    local said=table.concat(g.spoken," | ")
    check(said:find("route through a shut door, 20",1,true),"a target behind a shut door says the door and how far: "..said)
    door.name="Iron gate"; door.locked=true; g.key("PAGEDOWN")
    check((g.spoken[#g.spoken] or ""):find("route through a locked door, Iron gate, 20",1,true),
        "a door in sight is named and said locked")
    g.key("RETURN")
    local walked=g.acted[#g.acted]; said=g.spoken[#g.spoken] or ""
    check(walked and walked.move and walked.position[3]==19 and said:find("Moving to the shut door on the way",1,true),
        "Enter walks up to the door in the way: "..said)
    g.actor({context="A/player",position={0,0,19},entity="player",name="Player",keyboard=keyboard,combat=false}); g.tick(0.1)
    local prompt=keyboard and "M selects it, Enter acts on it" or "B + View button selects it, A acts on it"
    check((g.spoken[#g.spoken] or ""):find(prompt,1,true),"arrival names both current door controls: "..tostring(g.spoken[#g.spoken]))
end
-- A walk whose character goes far more than its route without getting there (live 2026-12-14:
-- a 24 m route to an edge walked round the village for 90 s) is walked again in short legs to
-- the points of the mod's own route from where it stands.
do
    local g=fixture()
    g.host.path=function(from,to)
        local d=math.sqrt((to[1]-from[1])^2+(to[3]-from[3])^2)
        local nodes={}
        for i=1,8 do local f=i/8; nodes[i]={from[1]+(to[1]-from[1])*f,0,from[3]+(to[3]-from[3])*f} end
        return {reached=true,cost=d,destination={to[1],to[2],to[3]},nodes=nodes}
    end
    g.tick(1); g.nav.cursor={0,0,40}; g.key("DELETE")
    local orders=#g.acted
    check(g.acted[orders].position[3]==40,"the walk orders the route's end")
    for x=5,110,5 do
        g.actor({context="A/player",position={x,0,0},entity="player",name="Player",combat=false}); g.tick(0.5)
    end
    local leg=g.acted[#g.acted]
    check(#g.acted>orders and leg.move and leg.position[3]<40,"far off its route the walk goes on in a short leg of its own route: "..
        tostring(#g.acted-orders).." new orders, last at z "..tostring(leg.position[3]))
end
-- A walk whose searches take several frames (host.inSteps): the answer comes at their end, and what
-- the player or the game does before it leaves the order of things as if it had come at once.
local function steppedSearch(g)
    local pausing
    g.host.inSteps=function(fn)
        local co=coroutine.create(fn)
        return function(whole)
            pausing=not whole
            local ok,err=coroutine.resume(co); pausing=false
            if not ok then error(err,0) end
            return coroutine.status(co)=="dead"
        end
    end
    return function() if pausing then coroutine.yield() end end
end
do
    local function slow(pauseAtRoute)
        local g=fixture()
        local pause=steppedSearch(g)
        g.host.path=function()
            if pauseAtRoute then pause() end
            return {reached=false,errorCause=1}
        end
        g.host.doorOnWay=pause
        g.host.jumpToward=function()
            g.jumpChecks=(g.jumpChecks or 0)+1
            pause()
            return {takeoff={0,0,12},landing={0,0.5,17},gap=5,walk={reached=true,cost=12,nodes={{0,0,6},{0,0,12}},destination={0,0,12}}} end
        g.tick(1); g.nav.cursor={0,0,40}
        g.key("DELETE")
        return g
    end
    local g=slow()
    check(#g.acted==0 and g.nav.walking(),"the way is still searched after the key's own frame")
    g.tick(); check(#g.acted==0,"one search a frame, the key's own included")
    g.tick()
    check(#g.acted==1 and g.acted[1].position[3]==12 and (g.spoken[#g.spoken]):find("needs a jump",1,true),
        "and the walk begins once it is found: "..tostring(g.spoken[#g.spoken]))
    for _,pauseAtRoute in ipairs({true,false}) do
        g=slow(pauseAtRoute); g.key("C"); g.tick()
        check(not g.jumpChecks and #g.acted==0 and not g.nav.walking() and g.nav.cursor[3]==0,
            "recentring during the route or door check cancels the walk before the jump search")
    end
    g=slow(); g.tick(); g.key("C"); g.tick()
    check(#g.acted==0 and not g.nav.walking(),"a key during the jump search interrupts it without starting a walk")
    g=slow(); g.key("BACKSPACE",1); g.tick(); g.tick()
    check(#g.acted==1 and g.acted[1].position[3]==0,"stopping ends the search: only the order to stand is given")
    g=slow(); g.actor({context="A/other",position={0,0,0},entity="other",name="Other",combat=false}); g.tick(); g.tick()
    check(#g.acted==0 and not g.nav.walking(),"another character does not walk for the one who asked")
    g=slow()
    g.nav.actor.plain=true
    g.host.summonSlot=function() return 1 end
    g.host.cycleSummon=function()
        g.actor({context="A/raven",position={2,0,0},entity="raven",id="raven",name="Raven",plain=true})
        return "raven"
    end
    g.tick() -- The next step would give the order to walk to the jump.
    g.key("F1")
    check(#g.acted==0 and not g.nav.walking(),"switching to a summon cancels the owner's search before it can order a walk")
    g.tick()
    check(#g.acted==0 and g.nav.actor.id=="raven" and g.nav.cursor[1]==2,"the next frame starts at the summon")
    g=slow(); g.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true}); local before=#g.spoken; g.tick(); g.tick()
    check(#g.acted==0 and #g.spoken>before,"a fight beginning ends it, and says so")
    g=slow(); before=#g.spoken; g.actor(nil); g.tick(); g.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false}); g.tick(); g.tick()
    check(#g.acted==0 and #g.spoken>before,"a page opening ends it, and says so")
    g=slow()
    g.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,map=true})
    g.tick(); g.tick()
    check(g.nav.inMap() and #g.acted==0 and not g.nav.walking(),"opening the map cancels a pending world search")
    g.nav.cursor={0,0,40}; g.key("DELETE"); g.tick(); g.tick()
    check(#g.acted==1 and g.acted[1].position[3]==12,"a walk requested on the map can still finish searching")
    g=slow(); check(g.nav.danger()==true,"harm ends it as it ends a walk"); g.tick(); g.tick()
    check(#g.acted==0,"and no walk begins into it")
    -- A walk going on hop by hop knows across the pause how far was left: a next hop that gets no
    -- closer ends it.
    g=slow(); g.tick(); g.tick(); g.nav.walkWatch=nil
    g.host.jumpToward=nil
    g.host.path=function(from,to)
        if to[3]>90 then return {reached=false,errorCause=1} end
        local z=from[3]<1 and 50 or from[3]-1
        return {reached=true,cost=50,nodes={{0,0,z}},destination={0,0,z}}
    end
    g.nav.cursor={0,0,100}; g.key("DELETE"); g.tick(); g.tick()
    local orders=#g.acted
    check(g.acted[orders].position[3]==50,"part of the way is walked: "..tostring(g.acted[orders].position[3]))
    g.actor({context="A/player",position={0,0,50},entity="player",name="Player",combat=false}); g.tick(0.1); g.tick(); g.tick()
    check(#g.acted==orders and not g.nav.walking(),"a hop back is not walked: "..tostring(g.spoken[#g.spoken]))
end
-- A character stopped just short of the jump point needs a warning, not a jump order.
do
    local g=fixture()
    g.host.path=function() return {reached=false} end
    g.host.jumpToward=function()
        return {takeoff={0,0,12},landing={0,0,16},gap=4,walk={reached=true,cost=12,destination={0,0,12}}}
    end
    g.nav.cursor={0,0,40}; g.key("DELETE")
    g.actor({context="A/player",position={0,0,11.25},entity="player",name="Player",combat=false})
    g.tick(0.1); local before=#g.spoken
    for i=1,20 do g.tick(0.3) end
    check(not g.nav.walking() and not g.nav.jumpWatch and #g.spoken==before+1
        and g.spoken[#g.spoken]:find("short of the jump point",1,true),
        "a stop 0.75 metres short is announced once without starting the jump")
end
-- A server leg must finish at the takeoff before the guide can jump.
for _,ending in ipairs({"short","cancelled","arrived"}) do
    local jumps=0
    local g=fixture({action=function() return false end,review=function() end,
        useAtPoint=function() jumps=jumps+1; return true end})
    g.host.path=function() return {reached=false} end
    g.host.jumpToward=function()
        return {takeoff={0,0,12},landing={0,0,16},gap=4,
            walk={reached=true,cost=12,nodes={{0,0,6},{0,0,12}},destination={0,0,12}}}
    end
    g.host.act=function() return false end
    g.host.walkMove=function(_,_,done) done(true,7); return true end
    g.nav.cursor={0,0,40}; g.key("DELETE"); g.tick()
    local z=ending=="short" and 11.25 or 12
    g.actor({context="A/player",position={0,0,z},entity="player",name="Player",combat=false})
    g.tick()
    check(jumps==0 and g.nav.walkWatch.server==7,"the jump waits for the server to finish the walk")
    g.host.legEnded=function(number)
        if number==7 then return {number=7,how=ending=="cancelled" and "cancelled" or "over",position={0,0,z}} end
    end
    g.tick()
    check(jumps==(ending=="arrived" and 1 or 0) and not g.nav.walkWatch,"server leg before jump: "..ending)
    if ending=="short" then
        check(g.spoken[#g.spoken]:find("short of the jump point",1,true),"the server stopped short of the takeoff")
    end
end
-- Enter keeps the intended use across a paused search and a jump. Delete only walks.
for _,key in ipairs({"RETURN","DELETE"}) do
    local g=fixture({action=function() return false end,review=function() end,
        useAtPoint=function(_,_,done) done(true); return true end})
    local chest={id="chest",entity="chest",name="Chest",kind="containers",position={0,0,20},visible=true}
    g.items[#g.items+1]=chest
    g.host.resolve=function() return {id="chest",entity="chest",position=chest.position,visible=false} end
    local pause=steppedSearch(g)
    g.host.path=function(from)
        if from[3]<4 then return {reached=false} end
        return {reached=true,cost=15,destination={0,0,19}}
    end
    g.host.jumpToward=function(from)
        pause()
        return {takeoff=from,landing={0,0,4},gap=4,walk={reached=true,cost=0,destination=from}}
    end
    g.tick(1); g.nav.selected="chest"; g.nav.touched="scanner"; g.key(key); g.tick()
    g.actor({context="A/player",position={0,0,4},entity="player",name="Player",combat=false})
    for i=1,10 do g.tick(0.3) end
    check(g.acted[1] and g.acted[1].position[3]==19,"the walk resumes toward the chest after landing")
    g.host.resolve=function() return chest end
    g.actor({context="A/player",position={0,0,19},entity="player",name="Player",combat=false})
    g.tick()
    check(key=="RETURN" and #g.acted==2 and g.acted[2].target=="chest" or key=="DELETE" and #g.acted==1,
        "only Enter uses the chest after the jump")
end
-- No way but a jump across a gap (GO Mods' idea): I walks to the edge, and there the landing
-- goes under the cursor; the jump itself is the player's.
do
    local g=fixture()
    local far={id="trigger/across",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={0,0,40},visible=true}
    g.items[#g.items+1]={id="questrow/across",questRow=true,questId="JUMP",name="Jump Quest",objective="Cross",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,40},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    g.host.path=function() return {reached=false} end
    local asked
    g.host.jumpToward=function(from,goal,entity,near) asked={goal=goal,near=near}
        return {takeoff={0,0,12},landing={0,0.5,17},gap=5,walk={reached=true,cost=12,nodes={{0,0,6},{0,0,12}},destination={0,0,12}}}
    end
    g.tick(1); g.key("PAGEDOWN",2); g.key("RETURN")
    local walked=g.acted[#g.acted]; local said=g.spoken[#g.spoken] or ""
    check(asked and asked.goal[3]==40 and walked and walked.move and walked.position[3]==12 and said:find("needs a jump of 5",1,true),
        "with no route but a jump, I walks to the edge and says the jump: "..said)
    g.actor({context="A/player",position={0,0,10.5},entity="player",name="Player",combat=false}); g.tick(0.1)
    check(g.nav.walkWatch and g.nav.walkWatch.jump,"the walk continues until close enough to the takeoff")
    g.actor({context="A/player",position={0,0,12},entity="player",name="Player",combat=false}); g.tick(0.1)
    said=table.concat(g.spoken," | ")
    local cursor=g.nav.status().cursor
    check(said:find("At the edge; the landing is under the cursor",1,true) and cursor and math.abs(cursor[3]-17)<0.01,
        "at the edge the landing is under the cursor: "..said)
end
do
    local g=fixture()
    g.host.path=function() return {reached=false} end
    g.host.jumpToward=function(_,_,_,_,remaining)
        check(remaining==4,"a new walk can plan four jumps")
        return nil,true
    end
    g.tick(1); g.nav.cursor={0,0,40}; g.key("DELETE")
    check(#g.acted==0 and g.spoken[#g.spoken]=="Jump search limit reached",
        "a limited search gives its own message and does not start a walk")
end
-- With "Jump across gaps on the way" on (the default) and the combat layer able to use an action
-- at a point, the walk jumps itself at the edge with the game's Jump, and once landed walks on to
-- the same target. The game's refusal there is said with the player's own way; off, the jump
-- stays the player's.
for _,case in ipairs({"jump","refused","off"}) do
    local used,fought
    local g=fixture({action=function(id) fought=id; return false end,review=function() end,
        useAtPoint=function(spell,point,done) used={spell=spell,point=point,done=done}; return true end})
    g.nav.config.autoJump=case~="off"
    local far={id="trigger/leap",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={0,0,40},visible=true}
    g.items[#g.items+1]={id="questrow/leap",questRow=true,questId="LEAP",name="Leap Quest",objective="Cross",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,40},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    local across=false
    g.host.path=function(from) if across then return {reached=true,cost=22,destination={0,0,39},nodes={{0,0,30},{0,0,39}}} end return {reached=false} end
    g.host.jumpToward=function() return {takeoff={0,0,12},landing={0,0.5,17},gap=5,walk={reached=true,cost=12,nodes={{0,0,6},{0,0,12}},destination={0,0,12}}} end
    g.tick(1); g.key("PAGEDOWN",2); g.key("RETURN")
    g.actor({context="A/player",position={0,0,12},entity="player",name="Player",combat=false}); g.tick(0.1)
    local said=g.spoken[#g.spoken] or ""
    if case=="off" then
        check(used==nil and said:find("At the edge; the landing is under the cursor",1,true),"with the setting off the jump is the player's: "..said)
        -- The landing under the cursor is the spot's: Enter (the jump readied) acts there, not on
        -- the scanner's object the walk began from.
        fought=nil; g.key("RETURN")
        check(g.nav.touched=="spot" and fought=="interactCursor","Enter at the edge acts at the landing: "..tostring(fought))
    elseif case=="refused" then
        check(used and used.spell=="Projectile_Jump" and said:find("Jumping across, 5",1,true),"at the edge the walk jumps itself: "..said)
        used.done(false,"Target is too far!")
        said=g.spoken[#g.spoken] or ""
        check(said:find("The jump is not made: Target is too far. At the edge; the landing is under the cursor",1,true),
            "a jump the game will not make is said with the player's own way: "..said)
    else
        check(used and used.spell=="Projectile_Jump" and math.abs(used.point[3]-17)<0.01 and said:find("Jumping across, 5",1,true),
            "at the edge the walk jumps itself, at the landing: "..said)
        used.done(true)
        local orders=#g.acted
        across=true
        g.actor({context="A/player",position={0,0.5,16.5},entity="player",name="Player",combat=false})
        for _=1,10 do g.tick(0.3) end
        local walked=g.acted[#g.acted]
        check(#g.acted>orders and walked.move and walked.position[3]==39,"once landed the walk goes on to the target: "..table.concat(g.spoken," | "))
    end
end
-- Recheck the walk after landing. The intermediate point must never replace the quest.
do
    local g=fixture({action=function() return false end,review=function() end,
        useAtPoint=function(_,_,done) done(true); return true end})
    local via={0,0,50}
    local calls=0
    g.host.jumpToward=function(from,goal,_,_,remaining,point,previous)
        calls=calls+1
        check(goal[3]==300 and remaining==5-calls,"the destination and remaining jump count survive the crossing")
        if calls==2 then check(point==via and previous[3]==0,"the second search keeps the local point and avoids the first takeoff") end
        return {takeoff=from,landing={0,0,from[3]+4},gap=4,via=via,walk={reached=true,cost=0,destination=from}}
    end
    g.host.path=function(from,to)
        if from[3]>=8 and to[3]==50 then return {reached=true,cost=42,destination=via} end
        return {reached=false}
    end
    g.nav.cursor={0,0,300}; g.key("DELETE")
    for _,z in ipairs({4,8}) do
        g.actor({context="A/player",position={0,0,z},entity="player",name="Player",combat=false})
        for i=1,10 do g.tick(0.3) end
    end
    check(calls==2 and g.nav.walkWatch and g.nav.walkWatch.hop and g.nav.walkWatch.goal[3]==300
        and g.acted[#g.acted].position[3]==50,"two jumps lead to a walk toward the original target")
end
do
    local g=fixture({action=function() return false end,review=function() end,
        useAtPoint=function(_,_,done) done(true); return true end})
    local plan={takeoff={0,0,12},landing={0,0,16},gap=4}
    local searches=0
    g.host.path=function() return {reached=false} end
    g.host.jumpToward=function(from)
        searches=searches+1
        return {takeoff=from,landing={0,0,4},gap=4,next=plan,walk={reached=true,cost=0,destination=from}}
    end
    g.host.resumeJump=function(from,_,nextJump)
        check(nextJump==plan and from[1]==0.5,"the next jump is checked from the actual landing")
        return {takeoff=plan.takeoff,landing=plan.landing,gap=4,walk={reached=true,cost=8,destination=plan.takeoff}}
    end
    g.nav.cursor={0,0,40}; g.key("DELETE")
    g.actor({context="A/player",position={0.5,0,4.5},entity="player",name="Player",combat=false})
    for i=1,10 do g.tick(0.3) end
    check(searches==1 and g.nav.walkWatch and g.nav.walkWatch.jump and g.acted[#g.acted].position[3]==12,
        "a valid planned crossing continues without a second grid search")
end
-- A stop in flight must cancel the continuation, even if the game lands the jump.
do
    local g=fixture({action=function() return false end,review=function() end,
        useAtPoint=function(_,_,done) done(true); return true end})
    g.host.path=function() return {reached=false} end
    g.host.jumpToward=function(from)
        return {takeoff=from,landing={0,0,4},gap=4,walk={reached=true,cost=0,destination=from}}
    end
    g.nav.cursor={0,0,40}; g.key("DELETE")
    check(g.nav.walking() and g.nav.jumpWatch,"the guide is active during a jump")
    g.key("BACKSPACE",1)
    g.actor({context="A/player",position={0,0,4},entity="player",name="Player",combat=false})
    for i=1,10 do g.tick(0.3) end
    check(not g.nav.walking() and not g.nav.jumpWatch and #g.acted==1 and g.acted[1].position[3]==0,
        "Shift+Backspace stops the guide and landing does not start another walk")
end
-- A jump that never lands is said, and the landing stays under the cursor.
do
    local used
    local g=fixture({action=function() return false end,review=function() end,
        useAtPoint=function(spell,point,done) used={done=done}; return true end})
    local far={id="trigger/stay",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={0,0,40},visible=true}
    g.items[#g.items+1]={id="questrow/stay",questRow=true,questId="STAY",name="Stay Quest",objective="Cross",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,40},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    g.host.path=function() return {reached=false} end
    g.host.jumpToward=function() return {takeoff={0,0,0},landing={0,0.5,5},gap=5,walk={reached=true,cost=0,destination={0,0,0}}} end
    g.tick(1); g.key("PAGEDOWN",2); g.key("RETURN")
    used.done(true)
    for _=1,50 do g.tick(0.3) end
    check((g.spoken[#g.spoken] or ""):find("The jump was not made",1,true) and g.nav.touched=="spot",
        "a jump that never lands is said, with Enter on the landing: "..(g.spoken[#g.spoken] or "")..", "..tostring(g.nav.touched))
end
-- A target on another island of the level, behind a passage the game does not route through
-- (live 2026-12-13: nine of eleven near Tav): the walk goes to the passage, uses it ("Go through
-- passages on the way", on by default), and walks on to the target from the far side. Off, it
-- stops at the passage and says how to go through.
for _,use in ipairs({true,false}) do
    local g=fixture()
    g.nav.config.usePassages=use
    local far={id="trigger/below",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/below",questRow=true,questId="DOWN",name="Down Quest",objective="Go down",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,10},visible=true}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far elseif id=="hatch" then return hatch end return resolve(id) end
    local asked
    g.host.passageOnWay=function(from,goal) asked=goal; if from[1]<100 then return {id="hatch",name="wooden hatch",position={0,0,10}} end end
    g.host.passageName=function() return "wooden hatch" end
    g.host.path=function(from,to,entity,target)
        if target=="hatch entity" then return {reached=true,cost=9,nodes={{0,0,5},{0,0,9}},destination={0,0,9}} end
        if from[1]>=100 then return {reached=true,cost=20,nodes={{500,0,510},{500,0,518}},destination={500,0,518}} end
        return {reached=false}
    end
    g.tick(1); g.key("PAGEDOWN",2); g.key("RETURN")
    local walked=g.acted[#g.acted]; local said=g.spoken[#g.spoken] or ""
    check(asked and asked[3]==520 and walked and walked.move and walked.position[3]==9
        and said:find("Moving to wooden hatch on the way, 9",1,true),
        "with no route but through a passage, the walk goes to the passage: "..said)
    local orders=#g.acted
    g.actor({context="A/player",position={0,0,9},entity="player",name="Player",combat=false}); g.tick(0.1)
    said=g.spoken[#g.spoken] or ""
    if use then
        local used=g.acted[#g.acted]
        check(#g.acted==orders+1 and used.target=="hatch entity" and not used.move and said:find("Going through wooden hatch",1,true),
            "at the passage the walk uses it: "..said)
        g.actor({context="A/player",position={500,0,500},entity="player",name="Player",combat=false})
        g.tick(0.1); g.tick(2); g.tick(0.1)
        local on=g.acted[#g.acted]; said=g.spoken[#g.spoken] or ""
        check(on and on.move and on.position[3]==518 and said:find("Moving",1,true),
            "out on the far side the walk goes on to the target: "..said)
    else
        check(#g.acted==orders and said:find("At wooden hatch on the way; V lists it, Enter goes through",1,true),
            "with the setting off the walk stops at the passage and says how to go through: "..said)
    end
end
-- The game's own no to a passage (host.actChecked's heard: locked, or the character too big for it,
-- the narrow crevice of 2026-12-08) ends the wait for the far side at once, not after 15 s.
for _,case in ipairs({{"locked","it is locked"},{"refused","The passage did not take the party"},{"done",nil}}) do
    local g=fixture()
    local hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,1},visible=true}
    g.items[#g.items+1]={id="questrow/shut",questRow=true,questId="DOWN",name="Down Quest",objective="Go down",rank=1,kind="quests",
        marker=true,visible=true,position={500,0,520},targets={{id="trigger/shut",name="someone",kind="quests",questMarker=true,marker=true,
            near=3,act="talk",position={500,0,520},visible=true}}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id=="hatch" then return hatch end return resolve(id) end
    g.host.passageOnWay=function() return {id="hatch",name="wooden hatch",position={0,0,1}} end
    g.host.path=function() return {reached=false} end
    local heard
    g.host.actChecked=function(_,_,_,done,said) heard=said; done(true) end
    g.tick(1); g.key("PAGEDOWN",2); g.key("DELETE")
    local before=#g.spoken
    check(heard and (g.spoken[before] or ""):find("Going through wooden hatch",1,true),"the passage is used: "..tostring(g.spoken[before]))
    heard(case[1]); g.tick(0.1)
    if case[2] then
        check(#g.spoken==before+1 and g.spoken[#g.spoken]:find(case[2],1,true) and g.nav.passageWatch==nil,
            "a passage "..case[1].." says so at once: "..tostring(g.spoken[#g.spoken]))
    else check(#g.spoken==before and g.nav.passageWatch~=nil,"a passage taken is waited for on the far side") end
end
-- Enter on a way off this island (host.portalExits) walks to the ground the portal is used from
-- and goes through there, and walks on to nothing beyond it (live 2026-12-20: a cave exit 1.5 m
-- below the floor at a rock edge; the walk to its object stopped 5.8 m short and nothing was
-- used, twice). Delete only walks there. Enter on the exit goes through it with "Go through
-- passages on the way" off too: the setting is for passages on the way to another target (the
-- player's decision, 2026-12-21; off, it said "V lists it, Enter goes through" for ever).
for _,case in ipairs({{"RETURN",true},{"RETURN",false},{"DELETE",true},{"DELETE",false}}) do
    local keyName,use=case[1],case[2]
    local g=fixture()
    g.nav.config.usePassages=use
    local exit={id="cave exit",entity="cave entity",name="Cave exit",kind="exits",marker=true,portal=true,remembered=true,
        roomExit=true,near=2,position={0,-1.5,15},passage="cave exit",passageFrom={0,0,10},visible=true}
    g.items[#g.items+1]=exit
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==exit.id then return exit end return resolve(id) end
    g.host.passageName=function() return "cave exit" end
    g.host.path=function(from,to)
        if to[3]==10 and to[2]==0 then return {reached=true,cost=9,nodes={{0,0,5},{0,0,10}},destination={0,0,10}} end
        return {reached=false}
    end
    g.key("PAGEUP",2)
    while g.nav.status().selected~=exit.id and #g.spoken<40 do g.key("PAGEDOWN") end
    check(g.nav.status().selected==exit.id,"the cave exit is selected: "..tostring(g.nav.status().selected))
    g.key(keyName)
    local walked=g.acted[#g.acted]
    check(walked and walked.move and walked.position[3]==10 and walked.position[2]==0,
        keyName..": the walk goes to the ground the exit is used from: "..(g.spoken[#g.spoken] or ""))
    local orders=#g.acted
    g.actor({context="A/player",position={0,0,10},entity="player",name="Player",combat=false}); g.tick(0.1)
    if keyName=="RETURN" then
        check(#g.acted==orders+1 and g.acted[#g.acted].target=="cave entity" and not g.acted[#g.acted].move
            and (g.spoken[#g.spoken] or ""):find("Going through cave exit",1,true),
            "there Enter goes through the exit, setting "..tostring(use)..": "..(g.spoken[#g.spoken] or ""))
        orders=#g.acted
        g.actor({context="A/player",position={500,0,500},entity="player",name="Player",combat=false})
        g.tick(0.1); g.tick(2); g.tick(0.1)
        check(#g.acted==orders,"out on the far side nothing more is walked: "..(g.spoken[#g.spoken] or ""))
    else
        check(#g.acted==orders,"Delete only walks to the exit: "..(g.spoken[#g.spoken] or ""))
    end
end
-- Enter on an exit the world does not give (no entity, looked for five seconds): refused once, not
-- "Enter goes through", which only sent the player round again.
do
    local g=fixture()
    g.nav.config.usePassages=false
    local exit={id="cave exit",name="Cave exit",kind="exits",marker=true,portal=true,remembered=true,
        roomExit=true,near=2,position={0,-1.5,15},passage="cave exit",passageFrom={0,0,10},visible=true}
    g.items[#g.items+1]=exit
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==exit.id then return exit end return resolve(id) end
    g.host.passageName=function() return "cave exit" end
    g.actor({context="A/player",position={0,0,10},entity="player",name="Player",combat=false})
    g.key("PAGEUP",2)
    while g.nav.status().selected~=exit.id and #g.spoken<40 do g.key("PAGEDOWN") end
    local orders=#g.acted
    g.key("RETURN"); local before=#g.spoken
    for _=1,8 do g.tick(0.5) end
    check(#g.acted==orders and #g.spoken==before,"four seconds on it is still looked for: "..(g.spoken[#g.spoken] or ""))
    for _=1,4 do g.tick(0.5) end
    local said=g.spoken[#g.spoken] or ""
    check(#g.acted==orders and said=="Interaction unavailable",
        "an exit not found in the world is refused, not sent round again: "..said)
    -- There after three seconds, as the doors after a reload were (2026-12-13): it is gone through.
    g.key("RETURN"); for _=1,6 do g.tick(0.5) end
    exit.entity="cave entity"; g.tick(0.5); g.tick(0.5)
    check(#g.acted==orders+1 and g.acted[#g.acted].target=="cave entity","one that comes late is still used: "..(g.spoken[#g.spoken] or ""))
end
-- Unexplored places behind a door are one row under the door's id (host.unexploredPlaces); once
-- through, each place has its own row under its own id, and the walk goes on to the place it set
-- out for, the row staying selected (blindadventurer, review of #8, 2026-12-19: the walk went
-- back and forth through the hatch, or stopped with "Unexplored or blocked").
do
    local g=fixture()
    local cave={id="place/A/CAVE",name="Unexplored place",kind="places",placeRow=true,marker=true,near=3,
        position={500,0,520},visible=true}
    local yard={id="place/A/YARD",name="Unexplored place",kind="places",placeRow=true,marker=true,near=3,
        position={500,0,560},visible=true}
    local row={id="placedoor/A/3",name="2 unexplored places",kind="places",placeRow=true,marker=true,near=3,
        position={0,0,10},visible=true,entrance=true,door=3,passage="hatch",behind=2,
        placeId=cave.id,places={[cave.id]=true,[yard.id]=true}}
    g.items[#g.items+1]=row
    local hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,10},visible=false}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id=="hatch" then return hatch end return resolve(id) end
    g.host.passageName=function() return "wooden hatch" end
    g.host.path=function(from,to)
        if from[1]>=100 then return {reached=true,cost=20,nodes={{500,0,510},{to[1],0,to[3]-2}},destination={to[1],0,to[3]-2}} end
        return {reached=true,cost=9,nodes={{0,0,5},{0,0,9}},destination={0,0,9}}
    end
    g.key("PAGEUP",2)
    while g.nav.status().selected~=row.id and #g.spoken<40 do g.key("PAGEDOWN") end
    check(g.nav.status().selected==row.id,"the door's row of places is selected: "..tostring(g.nav.status().selected))
    g.key("RETURN")
    check(g.acted[#g.acted] and g.acted[#g.acted].position[3]==9,"the walk goes to the door first: "..(g.spoken[#g.spoken] or ""))
    g.actor({context="A/player",position={0,0,9},entity="player",name="Player",combat=false}); g.tick(0.1)
    check(g.acted[#g.acted].target=="hatch entity" and (g.spoken[#g.spoken] or ""):find("Going through wooden hatch",1,true),
        "at the door the walk goes through it: "..(g.spoken[#g.spoken] or ""))
    -- Through it: the door's row is gone, each place has its own.
    for i=#g.items,1,-1 do if g.items[i]==row then table.remove(g.items,i) end end
    g.items[#g.items+1]=yard; g.items[#g.items+1]=cave
    g.actor({context="A/player",position={500,0,500},entity="player",name="Player",combat=false})
    g.tick(0.1); g.tick(2); g.tick(0.1)
    local on=g.acted[#g.acted]; local said=g.spoken[#g.spoken] or ""
    check(on and on.move and on.position[1]==500 and on.position[3]==518 and said:find("Moving",1,true),
        "through the door the walk goes on to the place it set out for: "..said)
    check(g.nav.status().selected==cave.id,"and the place's own row is selected: "..tostring(g.nav.status().selected))
end
-- A place behind two doors in a row: past the first, the place's row is the second door's, and
-- the walk goes on through it to the place it set out for, not to the other place behind that
-- door (review of #8, 2026-12-20: it stopped with "Unexplored or blocked" or went back and forth).
do
    local g=fixture()
    local function place(id,z) return {id=id,name="Unexplored place",kind="places",placeRow=true,marker=true,near=3,
        position={900,0,z},visible=true} end
    local room,store,yard=place("place/B/ROOM",930),place("place/B/STORE",960),place("place/A/YARD",560)
    local first={id="placedoor/A/3",name="2 unexplored places",kind="places",placeRow=true,marker=true,near=3,
        position={0,0,10},visible=true,entrance=true,door=3,passage="hatch",behind=2,
        placeId=room.id,places={[room.id]=true,[yard.id]=true}}
    -- The second door lists the other place first: its row's own first place is not the target.
    local second={id="placedoor/A/7",name="2 unexplored places",kind="places",placeRow=true,marker=true,near=3,
        position={500,0,540},visible=true,entrance=true,door=7,passage="cellar",behind=2,
        placeId=store.id,places={[store.id]=true,[room.id]=true}}
    g.items[#g.items+1]=first
    local doors={hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,10},visible=false},
        cellar={id="cellar",entity="cellar entity",name="Cellar door",kind="exits",position={500,0,540},visible=false}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) return doors[id] or resolve(id) end
    g.host.passageName=function(p) return p=="cellar" and "cellar door" or "wooden hatch" end
    g.host.path=function(from,to)
        if from[1]>=100 then return {reached=true,cost=20,nodes={{from[1],0,from[3]+5},{to[1],0,to[3]-2}},destination={to[1],0,to[3]-2}} end
        return {reached=true,cost=9,nodes={{0,0,5},{0,0,9}},destination={0,0,9}}
    end
    g.key("PAGEUP",2)
    while g.nav.status().selected~=first.id and #g.spoken<40 do g.key("PAGEDOWN") end
    g.key("RETURN")
    g.actor({context="A/player",position={0,0,9},entity="player",name="Player",combat=false}); g.tick(0.1)
    check(g.acted[#g.acted].target=="hatch entity","the walk goes through the first door")
    -- Past the first door: the place's row is now the second door's.
    for i=#g.items,1,-1 do if g.items[i]==first then table.remove(g.items,i) end end
    g.items[#g.items+1]=yard; g.items[#g.items+1]=second
    g.actor({context="A/player",position={500,0,500},entity="player",name="Player",combat=false})
    g.tick(0.1); g.tick(2); g.tick(0.1)
    local on=g.acted[#g.acted]; local said=g.spoken[#g.spoken] or ""
    check(on and on.move and on.position[1]==500 and on.position[3]==538 and said:find("Moving",1,true),
        "past the first door the walk goes on to the second: "..said)
    check(g.nav.status().selected==second.id,"and the second door's row is selected: "..tostring(g.nav.status().selected))
    g.actor({context="A/player",position={500,0,538},entity="player",name="Player",combat=false}); g.tick(0.1)
    check(g.acted[#g.acted].target=="cellar entity" and (g.spoken[#g.spoken] or ""):find("Going through cellar door",1,true),
        "at the second door the walk goes through it: "..(g.spoken[#g.spoken] or ""))
    -- Past the second door: each place has its own row, the other one listed first.
    for i=#g.items,1,-1 do if g.items[i]==second then table.remove(g.items,i) end end
    g.items[#g.items+1]=store; g.items[#g.items+1]=room
    g.actor({context="A/player",position={900,0,900},entity="player",name="Player",combat=false})
    g.tick(0.1); g.tick(2); g.tick(0.1)
    on=g.acted[#g.acted]; said=g.spoken[#g.spoken] or ""
    check(on and on.move and on.position[1]==900 and on.position[3]==928 and said:find("Moving",1,true),
        "past the second door the walk ends at the place it set out for: "..said)
    check(g.nav.status().selected==room.id,"and that place's row is selected: "..tostring(g.nav.status().selected))
end
-- The place set out for is reached through the first door (a cave entrance leads into the
-- cave's own place): its row is gone, and the walk ends there, arrived, instead of taking the
-- next door's row and going on through a second hatch (review of #8, 2026-12-21).
do
    local g=fixture()
    local cave={id="place/A/CAVE",name="Unexplored place",kind="places",placeRow=true,marker=true,near=3,
        position={500,0,520},visible=true}
    local yard={id="place/A/YARD",name="Unexplored place",kind="places",placeRow=true,marker=true,near=3,
        position={500,0,560},visible=true}
    local first={id="placedoor/A/3",name="2 unexplored places",kind="places",placeRow=true,marker=true,near=3,
        position={0,0,10},visible=true,entrance=true,door=3,passage="hatch",behind=2,
        placeId=cave.id,places={[cave.id]=true,[yard.id]=true}}
    -- Inside the cave, the next door holds the other place behind the first one.
    local next={id="placedoor/A/9",name="Unexplored place",kind="places",placeRow=true,marker=true,near=3,
        position={500,0,540},visible=true,entrance=true,door=9,passage="cellar",behind=1,
        placeId=yard.id,places={[yard.id]=true}}
    g.items[#g.items+1]=first
    local doors={hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,10},visible=false},
        cellar={id="cellar",entity="cellar entity",name="Cellar door",kind="exits",position={500,0,540},visible=false}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) return doors[id] or resolve(id) end
    g.host.passageName=function(p) return p=="cellar" and "cellar door" or "wooden hatch" end
    g.host.path=function(from,to)
        if from[1]>=100 then return {reached=true,cost=20,nodes={{from[1],0,from[3]+5},{to[1],0,to[3]-2}},destination={to[1],0,to[3]-2}} end
        return {reached=true,cost=9,nodes={{0,0,5},{0,0,9}},destination={0,0,9}}
    end
    local inCave=false
    g.host.placeExplored=function(id) return inCave and id==cave.id end
    g.key("PAGEUP",2)
    while g.nav.status().selected~=first.id and #g.spoken<40 do g.key("PAGEDOWN") end
    g.key("RETURN")
    g.actor({context="A/player",position={0,0,9},entity="player",name="Player",combat=false}); g.tick(0.1)
    check(g.acted[#g.acted].target=="hatch entity","the walk goes through the door")
    local orders=#g.acted
    for i=#g.items,1,-1 do if g.items[i]==first then table.remove(g.items,i) end end
    g.items[#g.items+1]=next
    inCave=true
    g.actor({context="A/player",position={500,0,500},entity="player",name="Player",combat=false})
    g.tick(0.1); g.tick(2); g.tick(0.1)
    local said=g.spoken[#g.spoken] or ""
    check(#g.acted==orders and said=="Arrived; the target is near",
        "in the place set out for the walk ends, arrived, and goes through no other door: "..said)
end
-- A passage the game keeps from plain use (live 2026-12-13, the stony crevice: InteractionDisabled,
-- I did nothing) is said and not walked to; a walk to a passage that stops a few metres short
-- (the game's approach to the item) uses it from there.
do
    local g=fixture()
    local far={id="trigger/crevice",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/crevice",questRow=true,questId="CREVICE",name="Crevice Quest",objective="Go in",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    g.host.passageOnWay=function() return {id="crevice",name="stony crevice",position={0,0,10},disabled=true,fits="small"} end
    g.host.path=function() return {reached=false} end
    g.tick(1); g.key("PAGEDOWN",2)
    local orders=#g.acted
    g.key("RETURN")
    local said=g.spoken[#g.spoken] or ""
    check(#g.acted==orders and said:find("the way on is through stony crevice, which cannot be used plainly, only a small character fits through",1,true),
        "a passage the game disables is said and not walked to: "..said)
end
do
    local g=fixture()
    local far={id="trigger/short",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/short",questRow=true,questId="SHORT",name="Short Quest",objective="Go in",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,10},visible=true}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far elseif id=="hatch" then return hatch end return resolve(id) end
    g.host.passageOnWay=function() return {id="hatch",position={0,0,10}} end
    g.host.path=function(_,_,_,target)
        if target=="hatch entity" then return {reached=true,cost=9,nodes={{0,0,5},{0,0,9}},destination={0,0,9}} end
        return {reached=false}
    end
    g.tick(1); g.key("PAGEDOWN",2); g.key("RETURN")
    g.actor({context="A/player",position={0,0,6},entity="player",name="Player",combat=false})
    for _=1,6 do g.tick(1) end
    local used=g.acted[#g.acted]
    check(used and used.target=="hatch entity" and (table.concat(g.spoken," | ")):find("Going through the passage",1,true),
        "a walk that stops 4 m short of the passage uses it from there")
end
-- A locked passage (live 2026-12-13, the old wooden doors): said at once, not tried; one found
-- locked only on trying it is said so when nothing came of it.
for _,known in ipairs({true,false}) do
    local g=fixture()
    local far={id="trigger/locked",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/locked",questRow=true,questId="LOCKED",name="Locked Quest",objective="Go in",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local doors={id="doors",entity="doors entity",name="Old doors",kind="exits",position={0,0,1},visible=true}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far elseif id=="doors" then return doors end return resolve(id) end
    g.host.passageOnWay=function() return {id="doors",name="old doors",position={0,0,1}} end
    g.host.path=function() return {reached=false} end
    local locked=known
    g.host.passageLocked=function() return locked end
    g.tick(1); g.key("PAGEDOWN",2)
    local orders=#g.acted
    g.key("RETURN")
    if known then
        check(#g.acted==orders and (g.spoken[#g.spoken] or ""):find("At old doors on the way; it is locked",1,true),
            "a locked passage is said and not tried: "..(g.spoken[#g.spoken] or ""))
    else
        locked=true
        for _=1,20 do g.tick(1) end
        check((g.spoken[#g.spoken] or ""):find("it is locked: a key or picking the lock opens it",1,true),
            "a passage found locked on trying says so: "..(g.spoken[#g.spoken] or ""))
    end
end
-- A passage not yet in the scan when the walk gets there is asked again a moment later.
do
    local g=fixture()
    local far={id="trigger/late",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/late",questRow=true,questId="LATE",name="Late Quest",objective="Go in",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,1},visible=true}
    local known=false
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far elseif id=="hatch" then return known and hatch or nil end return resolve(id) end
    g.host.passageOnWay=function() return {id="hatch",position={0,0,1}} end
    g.host.path=function() return {reached=false} end
    g.tick(1); g.key("PAGEDOWN",2); g.key("RETURN")
    known=true; g.tick(1); g.tick(1)
    local used=g.acted[#g.acted]
    check(used and used.target=="hatch entity" and (g.spoken[#g.spoken] or ""):find("Going through the passage",1,true),
        "a passage resolved a moment late is still used: "..(g.spoken[#g.spoken] or ""))
end
-- A passage that does not take the party: said after a while, and the walk ends.
do
    local g=fixture()
    local far={id="trigger/stuck",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/stuck",questRow=true,questId="STUCK",name="Stuck Quest",objective="Go down",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,1},visible=true}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far elseif id=="hatch" then return hatch end return resolve(id) end
    g.host.passageOnWay=function() return {id="hatch",position={0,0,1}} end
    g.host.path=function() return {reached=false} end
    g.tick(1); g.key("PAGEDOWN",2); g.key("RETURN")
    check((g.spoken[#g.spoken] or ""):find("Going through the passage",1,true),"a passage within reach is used at once: "..(g.spoken[#g.spoken] or ""))
    for _=1,20 do g.tick(1) end
    check((g.spoken[#g.spoken] or ""):find("The passage did not take the party",1,true),
        "a passage that moves nobody is said: "..(g.spoken[#g.spoken] or ""))
end
-- Delete, the quest guide (2026-11-30): toward a target out of sight, to the nearest ground the
-- game routes to; I keeps its standard meaning and refuses a target it cannot see.
do
    local g=fixture()
    local far={id="laezel",entity="laezel",name="someone",kind="quests",act="talk",near=3,position={0,26,150},visible=false}
    g.items[#g.items+1]={id="questrow/guide",questRow=true,questId="G",name="Guide Quest",objective="Find her",
        rank=1,kind="quests",marker=true,visible=true,position={0,26,150},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    local asked
    g.host.reach=function(_,to,_,target,near)
        asked={to=to,target=target,near=near}
        return {reached=true,approach=true,cost=160,destination={0,22,148}}
    end
    g.tick(1); g.key("PAGEDOWN",2); g.key("RETURN")
    -- Enter on a target out of sight (the player's rule, 2026-12-19) walks there with the mod's
    -- walk and keeps the use for the arrival.
    check(#g.acted==1 and g.acted[1].move and (g.spoken[#g.spoken] or ""):find("nearest reachable spot",1,true),
        "Enter walks toward a target out of sight: "..tostring(g.spoken[#g.spoken]))
    g.key("DELETE")
    local walked=g.acted[#g.acted]; local said=g.spoken[#g.spoken] or ""
    check(walked and walked.move and not walked.target and walked.position[3]==148 and asked and asked.target==nil and asked.near==3
        and said:find("nearest reachable spot",1,true),"Delete walks toward an unseen target to the nearest ground: "..said)
    g.host.reach=function() return {reached=false} end
    g.host.path=function() return {reached=false} end
    g.key("DELETE")
    check((g.spoken[#g.spoken] or ""):find("No route toward the target",1,true),"with no route at all the guide says so")
end
-- Enter's walk to a target out of sight ends in its use once it is in sight
-- on arrival; out of sight there, it is said and nothing is used; Delete never uses.
do
    for _,case in ipairs({{key="RETURN",seen=true},{key="RETURN",seen=false},{key="I",seen=true},{key="DELETE",seen=true},
        {key="RETURN",seen=true,slow=true},{key="I",seen=true,slow=true},{key="DELETE",seen=true,slow=true}}) do
        local g=fixture()
        -- Listed as seen earlier (the scanner's visible), out of sight to the game (resolve).
        g.items[#g.items+1]={id="chest",entity="chest",name="Chest",kind="containers",position={0,0,20},visible=true,remembered=true}
        local chest={id="chest",entity="chest",name="Chest",kind="containers",position={0,0,20},visible=false}
        local resolve=g.host.resolve
        g.host.resolve=function(id) if id==chest.id then return chest end return resolve(id) end
        local pause=case.slow and steppedSearch(g)
        g.host.reach=function()
            if pause then pause() end
            return {reached=true,cost=19,destination={0,0,19}}
        end
        g.tick(1)
        g.nav.selected="chest"; g.nav.touched="scanner"
        g.key(case.key)
        if pause then
            check(g.nav.walking() and #g.acted==0,"the chest approach is still being searched")
            g.tick()
        end
        local walked=g.acted[#g.acted]
        check(walked and walked.move and walked.position[3]==19,"the walk goes to the chest first ("..case.key..")")
        chest.visible=case.seen
        g.actor({context="A/player",position={0,0,19},entity="player",name="Player",combat=false}); g.tick(0.1)
        local last=g.acted[#g.acted]
        if case.key=="DELETE" then
            check(last==walked,"Delete walks only")
        elseif case.seen then
            check(last~=walked and last.target=="chest" and not last.move,"on arrival "..case.key.." uses the chest")
        else
            check(last==walked and (g.spoken[#g.spoken] or ""):find("is not in sight",1,true),
                "out of sight on arrival it is said: "..tostring(g.spoken[#g.spoken]))
        end
    end
end
-- An Enter whose walk never starts (no route) leaves the use with nobody: the Delete walk
-- still watched ends as its own, with its "Arrived", and uses nothing.
for _,mode in ipairs({"immediate","delayed","cancelled"}) do
    local g=fixture()
    g.items[#g.items+1]={id="chestA",entity="chestA",name="Chest A",kind="containers",position={0,0,20},visible=true,remembered=true}
    g.items[#g.items+1]={id="chestB",entity="chestB",name="Chest B",kind="containers",position={0,0,10},visible=true,remembered=true}
    local chests={chestA={id="chestA",entity="chestA",name="Chest A",kind="containers",position={0,0,20},visible=false},
        chestB={id="chestB",entity="chestB",name="Chest B",kind="containers",position={0,0,10},visible=false}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) return chests[id] or resolve(id) end
    local pause=mode~="immediate" and steppedSearch(g)
    g.host.reach=function(_,to)
        if to[3]==10 then
            if pause then pause() end
            return {reached=false}
        end
        return {reached=true,cost=19,destination={0,0,19}}
    end
    g.tick(1)
    g.nav.selected="chestA"; g.nav.touched="scanner"; g.key("DELETE")
    local walked=g.acted[#g.acted]
    g.nav.selected="chestB"; g.key("RETURN")
    if pause then check(g.nav.search,"the second target is still being searched") end
    if mode=="cancelled" then
        g.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,map=true})
        g.tick()
        check(not g.nav.search and g.acted[#g.acted]==walked,"opening the map discards the second search")
    else
        if pause then g.tick() end
        check(g.acted[#g.acted]==walked and (g.spoken[#g.spoken] or ""):find("No route toward the target",1,true),
            "Enter with no route says so and orders nothing: "..tostring(g.spoken[#g.spoken]))
    end
    chests.chestB.visible=true
    g.actor({context="A/player",position={0,0,19},entity="player",name="Player",combat=false}); g.tick(0.1)
    check(g.acted[#g.acted]==walked and (g.spoken[#g.spoken] or ""):find("Arrived; the target is near",1,true),
        "the older walk arrives as its own and uses nothing: "..tostring(g.spoken[#g.spoken]))
end
-- The use at the end of Enter's walk is the character's who was given it: another character
-- taken over on the way, or another level, uses nothing; the same character still does.
for _,case in ipairs({"same","switched","level"}) do
    local g=fixture()
    g.actor({id="tav",context="A/player",position={0,0,0},entity="player",name="Player",combat=false}); g.tick(1)
    g.items[#g.items+1]={id="chest",entity="chest",name="Chest",kind="containers",position={0,0,20},visible=true,remembered=true}
    local chest={id="chest",entity="chest",name="Chest",kind="containers",position={0,0,20},visible=false}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==chest.id then return chest end return resolve(id) end
    g.host.reach=function() return {reached=true,cost=19,destination={0,0,19}} end
    g.tick(1)
    g.nav.selected="chest"; g.nav.touched="scanner"; g.key("RETURN")
    local walked=g.acted[#g.acted]
    chest.visible=true
    g.actor({id=case=="switched" and "gale" or "tav",context=case=="level" and "B/player" or "A/player",
        position={0,0,19},entity=case=="switched" and "gale" or "player",name="Player",combat=false}); g.tick(0.1); g.tick(0.1)
    local last=g.acted[#g.acted]
    if case=="same" then check(last~=walked and last.target=="chest","the same character uses the chest on arrival")
    else check(last==walked,"after a "..case.." on the way the chest is not used") end
end
-- With "Camera follows the cursor" the keyboard's cursor is written as the
-- camera's spot on each change, held within the camera's 50 m reach of the character, and Q
-- turns the camera with the listener; off, nothing is written.
do
    local g=fixture()
    local writes,yaw={},nil
    g.host.cameraTo=function(p) writes[#writes+1]={p[1],p[2],p[3]}; return true end
    g.host.keepNorth=function(on,y) yaw=y end
    g.tick(0.1)
    check(#writes==1 and writes[1][3]==0,"the camera is written onto the cursor at the start")
    g.tick(0.1)
    check(#writes==1,"an unmoved cursor is not written again")
    g.hold("W"); for _=1,20 do g.tick(0.05) end; g.unhold()
    local last=writes[#writes]
    check(#writes>2 and math.abs(last[3]-g.nav.cursor[3])<0.001,"the camera follows the moving cursor")
    g.nav.cursor={0,0,49.9}; g.hold("W"); for _=1,20 do g.tick(0.05) end; g.unhold()
    check(g.nav.cursor[3]<=50.001,"the cursor stays within the camera's reach: "..g.nav.cursor[3])
    local edge=false; for _,line in ipairs(g.spoken) do if line=="Edge of the camera's reach" then edge=true end end
    check(edge,"meeting the edge is said")
    g.hold("E"); for _=1,10 do g.tick(0.05) end; g.unhold()
    check(yaw and yaw>10 and math.abs(yaw-g.nav.facing)<0.001,"E turns the camera with the listener: "..tostring(yaw))
    g.key("C",1)
    g.tick(0.05)
    check(g.nav.facing==0 and yaw==0,"Shift+C faces north again")
    g.nav.config.cameraFollows=false
    local before=#writes
    g.nav.cursor={0,0,80}; g.tick(0.1)
    check(#writes==before+1 and writes[#writes][3]==0 and yaw==0,"turned off, the camera is given back onto the character once")
    g.tick(0.1)
    check(#writes==before+1,"off, the camera is left alone")
end
-- Walking, the cursor follows the character until the player moves it: Home onto an object
-- during the walk keeps it there (the walk goes on); the camera is not taken back to the feet.
do
    local g=fixture()
    local me={context="A/player",id="me",position={0,0,0},entity="player",name="Player",combat=false}
    g.actor(me)
    g.host.cameraTo=function() return true end
    g.tick(0.1)
    g.nav.cursor={20,0,0}; g.key("DELETE")
    for i=1,10 do me.position={i*0.3,0,0}; g.tick(0.05) end
    check(math.abs(g.nav.cursor[1]-me.position[1])<0.001,"the cursor follows the walking character: "..g.nav.cursor[1])
    g.key("PAGEDOWN"); g.key("HOME")
    check((g.spoken[#g.spoken] or ""):find("^Cursor on Door"),"Home puts the cursor on the door: "..tostring(g.spoken[#g.spoken]))
    for i=11,20 do me.position={i*0.3,0,0}; g.tick(0.05) end
    check(g.nav.cursor[1]==0 and g.nav.cursor[3]==2,"the cursor stays where Home put it while the walk goes on: "..g.nav.cursor[1]..","..g.nav.cursor[3])
end
-- The game brings its camera onto the character itself (a way out that moved the party 127 m,
-- heard 2026-12-21): the cursor comes home there, as the game's camera does for a sighted
-- player, instead of being written back to where it was. A destination the game moved anywhere
-- else is still written back.
do
    local g=fixture()
    local me={context="A/player",id="me",position={0,0,0},entity="player",name="Player",combat=false}
    g.actor(me)
    local writes={}
    g.host.cameraTo=function(p) writes[#writes+1]={p[1],p[2],p[3]}; return true end
    local state={destination={20,0,0},inControl=true}
    g.host.cameraState=function() return state end
    g.tick(0.1)
    g.nav.cursor={20,0,0}; g.tick(0.1)
    check(writes[#writes][1]==20,"the cursor is written as the camera's spot")
    state={destination={5,0,40},inControl=true}
    for _=1,12 do g.tick(0.05) end
    check(writes[#writes][1]==20 and g.nav.cursor[1]==20,"a destination the game moved elsewhere is written back")
    me.position={130,0,0}
    state={destination={130,0,0},inControl=false}
    for _=1,12 do g.tick(0.05) end
    check(g.nav.cursor[1]==130 and writes[#writes][1]==130,
        "the game's camera brought onto the character brings the cursor home: "..g.nav.cursor[1]..", written "..writes[#writes][1])
end
-- Navigation focus off (Ctrl+Shift+A) or the layer stopped: the camera is given back once,
-- onto the character, and not written again while the game's keys move it.
do
    local g=fixture()
    local writes={}
    g.host.cameraTo=function(p,back) writes[#writes+1]={p[1],p[2],p[3],back=back}; return true end
    g.host.cameraState=function() return {destination={30,0,30},inControl=true} end
    local held
    g.host.holdEdgePan=function(hold) held=hold end
    g.tick(0.1)
    g.nav.cursor={0,0,10}; g.tick(0.1)
    check(held==true,"the game's edge panning is held off while the layer holds the camera")
    local before=#writes
    g.key("A",3); g.tick(0.05)
    check(held==false,"and given back with the camera")
    for _=1,40 do g.tick(0.05) end
    check(#writes==before+1 and writes[#writes].back==true and writes[#writes][3]==0,
        "focus off gives the camera back onto the character once: "..(#writes-before).." writes")
    g.key("A",3); g.tick(0.1)
    before=#writes
    g.nav.stop()
    check(#writes==before+1 and writes[#writes].back==true,"stopping the layer gives the camera back")
end
-- Resting beside the character after a walk does not read the character itself, but a
-- companion the cursor rests on is named, the scanner on any category.
do
    local g=fixture()
    g.actor({context="A/player",id="me",position={0,0,0},entity="player",name="Player",combat=false})
    g.items[#g.items+1]={id="me",entity="player",name="Player",kind="allies",party=true,position={0,0,0},visible=true}
    g.items[#g.items+1]={id="shart",entity="shart",name="Shadowheart",kind="allies",party=true,position={0,0,6},visible=true}
    g.nav.refresh(); g.tick(0.1)
    local function settle(key,ticks)
        local mark=#g.spoken
        g.hold(key); for _=1,ticks do g.tick(0.05) end; g.unhold(); g.tick(0.05); g.tick(0.05)
        local said={}; for i=mark+1,#g.spoken do said[#said+1]=g.spoken[i] end
        return table.concat(said," / ")
    end
    g.nav.cursor={0,0,5.5}
    local said=settle("W",4)
    check(said:find("Shadowheart",1,true),"a companion the cursor rests on is named: "..said)
    g.nav.cursor={0,0,1}
    said=settle("S",4)
    check(not said:find("Player",1,true),"the character itself is not read on resting beside it: "..said)
end
-- The game refuses a move order 236 m into unexplored ground (live 2026-11-30): the guide orders
-- the farthest point of the game's route it accepts, goes on from each leg's end, and Shift+Delete
-- stops it with an order at the character's feet.
do
    local g=fixture()
    local journal={}
    g.host.playtest=function(kind,detail) journal[#journal+1]={kind=kind,detail=detail} end
    local far={id="far",entity="far",name="someone",kind="quests",act="talk",near=3,position={0,0,100},visible=false}
    g.items[#g.items+1]={id="questrow/legs",questRow=true,questId="L",name="Leg Quest",objective="Go",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,100},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    local here={0,0,0}
    g.host.reach=function(from,to)
        local nodes={}
        for z=math.floor(from[3])+5,99,5 do nodes[#nodes+1]={0,0,z} end
        nodes[#nodes+1]={0,0,99}
        return {reached=true,cost=99-from[3],nodes=nodes,destination={0,0,99}}
    end
    local orders={}
    g.host.act=function(_,p,target,move)
        orders[#orders+1]=p
        if math.abs(p[3]-here[3])>60 then return false end
        g.acted[#g.acted+1]={position=p,target=target,move=move}; return true
    end
    g.tick(1); g.key("PAGEDOWN",2); g.key("DELETE")
    local first=g.acted[#g.acted]
    check(first and first.position[3]==50 and #orders==3,"a refused far order falls back to the farthest accepted point of the route: "
        ..tostring(first and first.position[3]))
    here={0,0,50}; g.actor({context="A/player",position=here,entity="player",name="Player",combat=false}); g.tick(0.1)
    local second=g.acted[#g.acted]
    check(second and second.position[3]==99,"arriving at a leg's end orders the next leg")
    here={0,0,99}; g.actor({context="A/player",position=here,entity="player",name="Player",combat=false}); g.tick(0.1)
    check((g.spoken[#g.spoken] or ""):find("Arrived; the target is near",1,true),"the guide says when it has arrived")
    local ended; for _,e in ipairs(journal) do if e.kind=="arrive" then ended=e.detail end end
    check(ended and ended.result=="arrived" and ended.legs==2,"the journal counts the legs")
    here={0,0,0}; g.actor({context="A/player",position=here,entity="player",name="Player",combat=false}); g.tick(0.1)
    g.key("PAGEDOWN"); g.key("DELETE"); local before=#g.acted
    check(g.nav.walkWatch~=nil,"selected again after the step back, it is walked to")
    g.key("BACKSPACE",1)
    local stopAt=g.acted[#g.acted]
    check(#g.acted==before+1 and stopAt.position[3]==0 and (g.spoken[#g.spoken] or ""):find("Stopped",1,true),
        "Shift+Delete orders a move to the character's own spot")
    here={0,0,50}; g.actor({context="A/player",position=here,entity="player",name="Player",combat=false}); g.tick(0.1)
    check(#g.acted==before+1,"after a stop no further leg is ordered")
end
-- When the controller refuses every point, the server walks a leg of at most 40 m of the route.
do
    local g=fixture()
    local far={id="far2",entity="far2",name="someone",kind="quests",act="talk",near=3,position={0,0,100},visible=false}
    g.items[#g.items+1]={id="questrow/server",questRow=true,questId="S",name="Server Quest",objective="Go",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,100},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    g.host.reach=function()
        local nodes={}; for z=5,95,5 do nodes[#nodes+1]={0,0,z} end
        return {reached=true,cost=99,nodes=nodes,destination={0,0,99}}
    end
    g.host.act=function() return false end
    local legs={}
    -- The answer as the host's accept gets it: moveResult with ok, why and the request's number
    -- (log line "combat-move-result"). The leg's end is what host.legEnded keeps.
    local answers={}
    g.host.walkMove=function(_,p,done) legs[#legs+1]=p; answers[#answers+1]=done; return true end
    local ended
    g.host.legEnded=function(number) return ended and ended.number==number and ended or nil end
    local stops=0
    g.host.walkStop=function(_,done) stops=stops+1; answers[#answers+1]=done; return true end
    local function last() return g.spoken[#g.spoken] or "" end
    local function at(z) g.actor({context="A/player",position={0,0,z},entity="player",name="Player",combat=false}) end
    g.tick(1); g.key("PAGEDOWN",2)
    local quiet=#g.spoken; g.key("DELETE")
    check(#legs==1 and legs[1][3]==40,"the server leg is the farthest route point within 40 m: "..tostring(legs[1] and legs[1][3]))
    check(#g.spoken==quiet and g.nav.walkWatch==nil,"nothing is said before the server has taken the walk: "..last())
    answers[1](true,1); check(#g.spoken==quiet,"nor in the network event, where the game takes no order")
    g.tick(0.1); check(last():find("Moving",1,true) and g.nav.walkWatch and g.nav.walkWatch.server==1,"then it moves: "..last())
    -- Near the leg's end is not its end: a leg ordered then would wait behind it (2026-12-26).
    at(39); g.tick(0.1); check(#legs==1,"no next leg while the server still walks this one")
    ended={number=7,how="over",position={0,0,40}}; g.tick(0.1); check(#legs==1,"the end of an older leg is not this one's")
    ended={number=1,how="over",position={0,0,40}}; g.tick(0.1)
    check(#legs==2,"the game's word ends the leg, and the next is asked for")
    answers[2](true,2); g.tick(0.1)
    check(g.nav.walkWatch.legs==2 and g.nav.walkWatch.server==2,"the next leg is watched by its own number")
    -- The event is no arrival: 2026-12-11, 17 m short of the leg's end in a web.
    -- Asked for once more (goOn), and when nobody takes it, said.
    quiet=#g.spoken; ended={number=2,how="over",position={0,0,56}}; at(56); g.tick(0.1)
    check(#g.spoken==quiet,"a leg over short of its end is ordered again first, unsaid: "..last())
    g.tick(0.1)
    check(g.nav.walkWatch==nil and last():find("The walk stopped",1,true),"refused, it says so at once: "..last())
    -- Set back to the start (a step that far is a teleport, which gives up what was selected).
    local function restart() at(0); g.tick(0.1); g.key("PAGEDOWN"); g.key("DELETE") end
    restart(); answers[3](true,3); g.tick(0.1)
    g.key("BACKSPACE",1); check(stops==1 and not last():find("Stopped",1,true),"a stop waits for the server's word: "..last())
    answers[4](true,4); g.tick(0.1); check(last():find("Stopped",1,true),"Shift+Delete stops a server leg on the server")
    -- Refused: the shorter legs are tried, and only then is it said, once (2026-12-27: "Moving",
    -- then "Movement unavailable", four times).
    restart()
    local before=#g.spoken; local tried={}
    g.host.act=function(_,p) tried[#tried+1]=p[3]; return p[3]==30 end
    answers[5](false,5); g.tick(0.1)
    check(#g.spoken==before+1 and last():find("Moving",1,true) and g.nav.walkWatch.position[3]==30 and g.nav.walkWatch.server==nil,
        "a refused server leg goes on to the shorter ones: "..last())
    g.host.act=function() return false,"Movement unavailable" end
    g.key("BACKSPACE",1); answers[6](true,6); g.tick(0.1); g.key("DELETE"); before=#g.spoken
    answers[7](false,7); g.tick(0.1)
    check(#g.spoken==before+1 and last()=="Movement unavailable" and g.nav.walkWatch==nil,"refused altogether, it is said once: "..last())
    -- An answer of a request the player has replaced, and one that never comes.
    g.key("DELETE"); g.key("DELETE"); before=#g.spoken
    answers[8](true,8); g.tick(0.1); check(#g.spoken==before and g.nav.walkWatch==nil,"an older request's answer starts nothing")
    g.tick(1.1); check(#g.spoken==before+1 and last()=="Movement unavailable" and g.nav.walkWatch==nil,"no answer is no walk: "..last())
    answers[9](true,9); g.tick(0.1); check(#g.spoken==before+1,"and one that comes after that changes nothing")
end
-- The live test's journal: a walk, and how it ended (2026-11-30).
do
    local trip=fixture()
    local journal={}
    trip.host.playtest=function(kind,detail) journal[#journal+1]={kind=kind,detail=detail} end
    trip.host.path=function() return {reached=true,cost=4,destination={0,0,4}} end
    trip.tick(1); trip.key("PAGEDOWN"); trip.key("HOME"); trip.key("DELETE")
    local started; for _,e in ipairs(journal) do if e.kind=="walk" then started=e.detail end end
    check(started and started.route=="reached" and started.target and started.metres==4,"a walk is journaled with its route")
    trip.actor({context="A/player",position={0,0,3},entity="player",name="Player",combat=false})
    trip.tick(0.1)
    local ended; for _,e in ipairs(journal) do if e.kind=="arrive" then ended=e.detail end end
    check(ended and ended.result=="arrived","reaching the target ends the walk as arrived")
    trip.host.path=function() return {reached=true,cost=6,destination={0,0,9}} end
    trip.key("DELETE"); trip.tick(0.1)
    trip.actor({context="A/player",position={0,0,5},entity="player",name="Player",combat=false})
    -- Twice the wait: the walk is ordered once more in between (goOn).
    for _=1,20 do trip.tick(0.5) end
    ended=nil; for _,e in ipairs(journal) do if e.kind=="arrive" then ended=e.detail end end
    check(ended and ended.result=="stopped" and ended.left>=1,"standing still short of it ends the walk as stopped")
    check(trip.spoken[#trip.spoken]=="The walk stopped, 4.0 metres to go","and says how far is left: "..tostring(trip.spoken[#trip.spoken]))
    -- A walk the game took but never began is said (the movement trial, 2026-12-19).
    trip.key("DELETE")
    for _=1,20 do trip.tick(0.5) end
    ended=nil; for _,e in ipairs(journal) do if e.kind=="arrive" then ended=e.detail end end
    check(ended and ended.result=="notStarted" and trip.spoken[#trip.spoken]=="The walk did not start",
        "a walk that never moved says so: "..tostring(trip.spoken[#trip.spoken]))
    -- The game's own word on the walk (2026-12-28): over, it is said after a second; still walking,
    -- a character held up (a door, an autosave) is waited for; and a walk that gets on is never
    -- ended by the clock.
    local over=false
    trip.host.walkEnded=function() return over end
    local function arrives() local k=0; for _,e in ipairs(journal) do if e.kind=="arrive" then k=k+1 end end return k end
    trip.host.path=function() return {reached=true,cost=400,destination={0,0,400}} end
    trip.key("DELETE"); trip.tick(0.1)
    local count=arrives()
    for k=1,200 do trip.actor({context="A/player",position={0,0,5+k},entity="player",name="Player",combat=false}); trip.tick(1) end
    check(arrives()==count,"a walk of 200 s that gets on goes on being watched")
    for _=1,12 do trip.tick(0.5) end
    check(arrives()==count,"six seconds held up, with the game still walking, end nothing")
    over=true; trip.tick(0.1)
    check(arrives()==count,"over for the game, it is ordered once more")
    for _=1,3 do trip.tick(0.5) end
    check(arrives()==count+1 and trip.spoken[#trip.spoken]:find("The walk stopped, 195",1,true),
        "over for the game, it is over here: "..tostring(trip.spoken[#trip.spoken]))
end
-- A route that ends in a hazard says that, not what it crosses (WH40KRTAccess's path preview).
do
    local d=fixture()
    d.host.path=function() return {reached=true,cost=9,destination={0,0,9},nodes={{0,0,4},{0,0,9}}} end
    d.host.hazardOnRoute=function() return {name="Acid",at=9,ends=true} end
    d.tick(1); d.key("PAGEDOWN"); d.key("HOME"); d.key("DELETE")
    check((d.spoken[#d.spoken] or ""):find("ends in Acid",1,true),"a route ending in acid says so: "..tostring(d.spoken[#d.spoken]))
end
-- Danger out of a fight (2026-12-01): a walk started in calm stops at harm; one started right
-- after harm (the player getting away) goes on; a found trap is said once with its place; the
-- attacker a log line begins with is placed by the scanner; a route through fire says so.
do
    local d=fixture()
    local journal={}
    d.host.playtest=function(kind,detail) journal[#journal+1]={kind=kind,detail=detail} end
    local stops=0
    d.host.walkStop=function() stops=stops+1; return true end
    d.host.path=function() return {reached=true,cost=9,destination={0,0,9},nodes={{0,0,4},{0,0,9}}} end
    d.host.hazardOnRoute=function() return {name="Fire",at=4} end
    d.tick(1); d.key("PAGEDOWN"); d.key("HOME"); d.key("DELETE")
    check((d.spoken[#d.spoken] or ""):find("on the way: Fire, in 4.0 metres",1,true),"a route through fire says so: "..tostring(d.spoken[#d.spoken]))
    local acted=#d.acted
    check(d.nav.danger(d.host.time())==true and stops==1 and #d.acted==acted+1,"harm stops a walk started in calm")
    local ended; for _,e in ipairs(journal) do if e.kind=="arrive" then ended=e.detail end end
    check(ended and ended.result=="danger","the stop is journaled as danger")
    d.key("DELETE")
    check(d.nav.danger(d.host.time())==false and stops==1,"a walk started right after harm is not stopped")
    d.items[#d.items+1]={id="statue",entity="statue",name="Statue",kind="neutrals",position={0,0,-6},visible=true}
    d.items[#d.items+1]={id="plate",entity="plate",name="Pressure plate",kind="traps",position={3,0,0},visible=true}
    d.tick(0.5)
    local trapSaid=0
    for _,line in ipairs(d.spoken) do if line:find("^.*Trap: Pressure plate, east, 3.0 metres") then trapSaid=trapSaid+1 end end
    d.tick(0.5); d.tick(0.5)
    local again=0
    for _,line in ipairs(d.spoken) do if line:find("Trap: Pressure plate",1,true) then again=again+1 end end
    check(trapSaid==1 and again==1,"a found trap is said once with its place: "..tostring(d.spoken[#d.spoken]))
    check(d.nav.whereIs("Statue shoots Player for 7")=="Statue, south, 6.0 metres","the attacker is placed: "..tostring(d.nav.whereIs("Statue shoots Player for 7")))
end
-- Parser coverage uses the game's Lua dialect, including injected bootstrap chunks.
for _,name in ipairs({"a11y-world-host","a11y-world-server","a11y-world-ui"}) do check(loadfile(root.."/lua/"..name..".lua")~=nil,"parse "..name) end
-- The pad (controller plan 5a): hold B for navigation, hold Back for information.
do
    local ids={}
    for _,binding in ipairs(Keys.defaults) do ids[binding.id]=true end
    -- The pad's own key lists: both triggers, and B with both triggers.
    ids.padHelp,ids.padHoldHelp=true,true
    for _,layout in ipairs({"dpad","chords"}) do
        local seen,layers,bare={},{},{}
        for _,entry in ipairs(Keys.padFor(layout)) do
            check(entry.tap and Keys.padButtons[entry.tap] or entry.step or ids[entry.id] and (not entry.armed or ids[entry.armed]),
                layout..": pad chord "..tostring(entry.id or entry.tap).." runs an existing keyboard action or a game button")
            check(not seen[entry.chord],layout..": pad chord "..tostring(entry.id or entry.tap).." is unique"); seen[entry.chord]=true
            local modifier=entry.chord//32-1
            if modifier<0 and entry.id=="padHelp" then
                check(entry.chord==Keys.padButtons.TRIGGERS,"both triggers alone name the keys, wherever the world is")
            elseif modifier<0 and entry.scanner then
                -- A, only after a scanner step (a11y-world publish).
                check(entry.chord==Keys.padButtons.A and entry.id=="interactCursor","bare A after a scanner step walks there and uses it")
            elseif modifier<0 then check(entry.plain,"a bare button is only taken on the plain HUD"); bare[entry.chord%32]=entry.id
            else
                check(modifier==Keys.padButtons.B or modifier==Keys.padButtons.BACK,"every chord holds B or Back")
                layers[modifier]=(layers[modifier] or 0)+1
            end
        end
        check(layers[Keys.padButtons.BACK]==11,layout..": eleven information chords (markers, how far and the minigame among them; the quest guide's is free)")
        if layout=="chords" then
            check(next(bare)==nil and layers[Keys.padButtons.B]==23,"chords only: fifteen navigation chords (walk on B + A, the threat on the left trigger, the list on both), eight flicks and no bare button but A")
        else
            local b=Keys.padButtons
            check(bare[b.DPAD_LEFT]=="previous" and bare[b.DPAD_RIGHT]=="next" and bare[b.DPAD_UP]=="categoryPrevious"
                and bare[b.DPAD_DOWN]=="categoryNext" and bare[b.RIGHTSTICK]=="describe","scanner on d-pad: the bare d-pad and R3")
            check(layers[b.B]==23,"scanner on d-pad: fifteen B chords, walk on B + A, Jump, Sneak, the threat on the left trigger and the list on both among them, and eight flicks")
            check(Keys.padChord("LEFTTRIGGER","B")==22+(1+1)*32,"the left trigger is the extender's virtual button 22")
        end
    end
    -- Scanner on the d-pad, the default.
    local plainHud={context="A/player",position={0,0,0},entity="player",name="Player",combat=false,plain=true}
    local d,k=fixture(),fixture()
    check(d.nav.config.padLayout=="dpad","the scanner on the d-pad is the default layout")
    d.actor(plainHud); d.tick(); d.tick()
    k.key("PAGEDOWN"); d.button("DPAD_RIGHT")
    check(d.spoken[#d.spoken]==k.spoken[#k.spoken],"bare d-pad right is the next scanner item: "..tostring(d.spoken[#d.spoken]))
    d.button("DPAD_DOWN")
    check((d.spoken[#d.spoken] or ""):find("^Characters, Upper"),"bare d-pad down is the next category")
    d.button("DPAD_RIGHT","B")
    check((d.spoken[#d.spoken] or ""):find("enemies"),"B + d-pad right is the next subcategory: "..tostring(d.spoken[#d.spoken]))
    d.button("RIGHTSTICK"); check(d.spoken[#d.spoken]=="Upper","bare R3 describes the review target")
    -- B + X and Backspace: the game's own menu for the target, the same command.
    local menus={}; d.host.contextMenu=function(item) menus[#menus+1]=item.id; return true end
    k.host.contextMenu=d.host.contextMenu
    d.button("X","B"); k.key("BACKSPACE")
    check(menus[1]=="upper" and menus[2]==k.nav.selected,"B + X and Backspace open the game's menu for the target")
    d.host.contextMenu=function() return false end
    d.button("X","B"); check(d.spoken[#d.spoken]=="Game menu unavailable","a refused menu says so")
    local spoken=#d.spoken
    d.button("DPAD_UP","B"); d.button("DPAD_DOWN","B")
    check(d.pad.taps[1]==Keys.padButtons.DPAD_UP and d.pad.taps[2]==Keys.padButtons.DPAD_DOWN and #d.spoken==spoken,
        "B + d-pad up and down hand Jump and Sneak to the game, silently")
    local function published(f,button,modifier)
        for _,chord in ipairs(f.pad.chords) do if chord==Keys.padChord(button,modifier) then return true end end
    end
    check(published(d,"DPAD_LEFT") and published(d,"RIGHTSTICK"),"the plain HUD publishes the bare buttons")
    d.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,plain=false}); d.tick()
    check(not published(d,"DPAD_LEFT") and not published(d,"DPAD_UP") and not published(d,"RIGHTSTICK") and published(d,"DPAD_UP","B"),
        "readied action or unknown HUD: the bare d-pad and R3 are the game's, the chords stay")
    -- With an action readied, bare up and down stay the scanner's, so the game's own (Jump, and
    -- Examine on a held down) stays under B (2026-12-04: Examine opened unasked); left and right
    -- are the game's target cycle. On the radial all are the game's.
    d.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,plain=false,armed="Mage Armour"}); d.tick()
    check(published(d,"DPAD_UP") and published(d,"DPAD_DOWN") and not published(d,"DPAD_LEFT") and not published(d,"RIGHTSTICK")
        and published(d,"DPAD_UP","B"),"aiming: bare up and down are the scanner's, left and right the game's")
    d.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,plain=false,armed="Mage Armour",radials=true}); d.tick()
    check(not published(d,"DPAD_UP") and not published(d,"DPAD_DOWN"),"on the radial the bare d-pad is the game's")
    check(published(d,"TRIGGERS") and published(d,"TRIGGERS","B"),"both triggers name the keys even on the radial")
    -- B + A walks only, always; bare A is ours only after a scanner step,
    -- the game's after a move of the stick; the right trigger chords are free.
    d.actor(plainHud); d.tick()
    check(published(d,"A","B") and not published(d,"RIGHTTRIGGER","B") and not published(d,"RIGHTTRIGGER","BACK"),
        "B + A walks, the right trigger chords are free")
    d.button("DPAD_RIGHT"); d.tick()
    check(d.nav.touched=="scanner" and published(d,"A"),"after a scanner step bare A is the layer's")
    d.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,plain=true,stick=true,keyboard=false}); d.tick()
    check(d.nav.touched=="spot" and not published(d,"A"),"after the stick moved bare A is the game's")
    -- The scanner's object gone from the scan (out of range, a level change): bare A is the
    -- game's again; Enter on the keyboard still says nothing is selected.
    do
        local e,kb=fixture(),fixture()
        e.actor(plainHud); e.tick(); e.button("DPAD_RIGHT"); e.tick()
        check(e.nav.selected~=nil and published(e,"A"),"a scanner step holds bare A")
        for i=#e.items,1,-1 do e.items[i]=nil end
        e.tick(1); e.tick()
        check(e.nav.selected==nil and not published(e,"A"),"with the selection gone bare A is the game's")
        kb.key("PAGEDOWN"); for i=#kb.items,1,-1 do kb.items[i]=nil end
        kb.tick(1); local before=#kb.acted; kb.key("RETURN")
        check(#kb.acted==before and kb.spoken[#kb.spoken]=="Nothing selected","Enter with the selection gone says so: "..tostring(kb.spoken[#kb.spoken]))
    end
    -- The key lists: Ctrl+F1 on the keyboard, both triggers on the pad, B and both triggers for every chord.
    do
        local h=fixture()
        h.actor(plainHud); h.tick()
        h.key("F1",2)
        local said=h.spoken[#h.spoken] or ""
        check(said:find("^W, A, S, D, move the cursor%. Walk to and use the target, Enter, I%. Walk to the target, Delete")
            and said:find("Game menu for the target, Backspace") and not said:find("Turn order"),"Ctrl+F1 names the world's keys: "..said)
        local planned=0; h.host.path=function() planned=planned+1; return {reached=true,cost=2,straight=true} end
        h.button("TRIGGERS")
        said=h.spoken[#h.spoken] or ""
        check(said:find("^Left stick, walk%. A, walk to and use") and said:find("Next scanner item, D%-pad Right")
            and said:find("Walk to the target, B %+ A") and not said:find("Walk to and use the target, A") and said:find("Describe review target, B %+ Y, Right stick press")
            and said:find("Hold B for navigation, hold View button for information"),"both triggers name the pad's: "..said)
        h.button("TRIGGERS","B")
        said=h.spoken[#h.spoken] or ""
        check(said:find("Walk to the target, B %+ A") and said:find("B %+ left stick, step the cursor one cell")
            and said:find("Jump, B %+ D%-pad Up") and said:find("Where am I, View button %+ A")
            and not said:find("Who can reach") and not said:find("Turn order") and not said:find("both triggers"),
            "B and both triggers name every chord, the fight's left out in calm: "..said)
        h.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,plain=true}); h.tick()
        h.button("TRIGGERS","B")
        said=h.spoken[#h.spoken] or ""
        check(said:find("Who can reach the spot, B %+ Left trigger") and said:find("Character status, View button %+ Y, while aiming Aiming details"),
            "in a fight the B list has the fight's chords: "..said)
        h.button("TRIGGERS")
        said=h.spoken[#h.spoken] or ""
        check(said:find("^Left stick, the game's cursor") and said:find("Turn order, View button %+ X"),"in a fight the pad list adds the fight's: "..said)
        h.key("F1",2)
        said=h.spoken[#h.spoken] or ""
        check(said:find("Open the action bar, Tab") and said:find("Who can reach the spot, Shift%+semicolon"),"in a fight Ctrl+F1 adds the fight's keys: "..said)
        check(planned==0,"asking for the keys plans no move")
    end
    -- Chords only.
    local keyed,padded=fixture(),fixture()
    padded.nav.config.padLayout="chords"; padded.tick()
    keyed.key("PAGEDOWN"); padded.button("DPAD_DOWN","B")
    check(padded.spoken[#padded.spoken]==keyed.spoken[#keyed.spoken],"B + d-pad down is Page Down: "..tostring(padded.spoken[#padded.spoken]))
    check(#padded.pad.chords==#Keys.padFor("chords")-1 and padded.pad.context:find("^pad/world/"),"the world publishes its pad chords beside its keys, the quest guide's only with the guide on")
    padded.button("DPAD_RIGHT","B")
    check((padded.spoken[#padded.spoken] or ""):find("^Characters, Upper"),"B + d-pad right is the next category")
    local count=#padded.spoken
    padded.pad.queue[1]={"pad/world/old/0",Keys.padChord("DPAD_DOWN","B")}; padded.tick()
    check(#padded.spoken==count,"a chord from an old context does nothing")
    check(padded.pad.enabled==true,"pad chords are on by default")
    padded.nav.config.padChords=false; padded.tick()
    check(padded.pad.enabled==false,"the setting switches pad chords off in the extender")
    -- On the pad: no keyboard context, and the cursor is the character.
    local onPad=fixture()
    onPad.actor({context="A/player",position={3,0,0},entity="player",name="Player",combat=false,keyboard=false})
    onPad.host.release(); onPad.tick()
    check(onPad.context()==nil and onPad.pad.context~=nil,"on the pad only the pad context is published")
    check(onPad.nav.status().keyboard==false and onPad.nav.status().cursor[1]==3,"on the pad the cursor follows the character")
    onPad.button("START","B"); onPad.tick()
    check(onPad.nav.status().settings and #onPad.pad.chords==6,"B + Start opens navigation settings, read with bare pad buttons")
    local before=onPad.spoken[#onPad.spoken]
    onPad.button("DPAD_DOWN")
    check(onPad.spoken[#onPad.spoken]~=before,"d-pad down moves through the settings")
    onPad.button("B")
    check(not onPad.nav.status().settings and onPad.spoken[#onPad.spoken]=="Mod settings closed","B closes them")
    -- The saved off switch reaches the extender when the layer starts, before any character.
    local switched
    Core.new(setmetatable({loadConfig=function() return {padChords=false} end,padEnabled=function(on) switched=on end},
        {__index=onPad.host}),Keys,Audio)
    check(switched==false,"pad chords switched off in the settings are off from the start")
    -- The game's pan mode: the cursor is the camera's look-at point, the listener faces its way.
    local pan=fixture()
    pan.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,aim={6,0,0},yaw=90})
    pan.tick()
    check(pan.nav.status().cursor[1]==6 and pan.nav.status().facing==90,"in pan mode the cursor is the camera's aim and the listener its yaw")
    pan.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,aim={6,0,0},yaw=180})
    pan.tick()
    check(pan.nav.status().cursor[1]==0 and pan.nav.status().facing==180,"in a fight the view swings on its own: the cursor stays the character")
    pan.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,aim={0,0,2},stick=true})
    pan.tick()
    pan.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,aim={0,0,2}})
    pan.tick(0.5)
    local said=pan.spoken[#pan.spoken] or ""
    check(said:find("Door",1,true),"panning onto an object names it when the view settles: "..said)
    -- In a fight, on our turn, the cursor follows the game's selector, and the path is said
    -- once, when the stick rests, as when the keyboard's cursor settles.
    local sel=fixture()
    sel.route({reached=true,cost=4,straight=true})
    local function fighter(selector,stick)
        sel.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector=selector,stick=stick,movement=9,yaw=0})
    end
    fighter({0,0,1}); sel.tick()
    local before=#sel.spoken
    for z=2,4 do fighter({0,0,z},true); sel.tick(0.2) end
    fighter({0,0,4})
    local paths=0
    for i=before+1,#sel.spoken do if sel.spoken[i]:find("Path length",1,true) then paths=paths+1 end end
    check(sel.nav.status().cursor[3]==4 and paths==0,"in a fight the cursor follows the selector, quiet while it moves")
    sel.tick(0.2); sel.tick(0.3)
    said=sel.spoken[#sel.spoken] or ""
    check(said=="Path length, 4.0 metres, 5.0 metres left after","the path is said when the selector rests: "..said)
    sel.tick(0.5); check(sel.spoken[#sel.spoken]==said and #sel.spoken==before+1,"and only once")
    -- A resting place in fire is said with the path, where it can still change the choice.
    sel.host.hazardOnRoute=function() return {name="Fire",at=4,ends=true} end
    fighter({0,0,6},true); sel.tick(0.2); fighter({0,0,6}); sel.tick(0.2); sel.tick(0.3)
    said=sel.spoken[#sel.spoken] or ""
    check(said=="Path length, 4.0 metres, 5.0 metres left after, ends in Fire","a resting place in fire says so: "..said)
    sel.host.hazardOnRoute=nil
    -- In a web the way costs double: what it costs is said beside its length.
    do
        local before=sel.host.path
        sel.host.path=function() return {reached=true,cost=8,length=4,destination={0,0,8}} end
        fighter({0,0,8},true); sel.tick(0.2); fighter({0,0,8}); sel.tick(0.2); sel.tick(0.3)
        said=sel.spoken[#sel.spoken] or ""
        check(said=="Path length, 4.0 metres, costs 8.0 metres, 1.0 metres left after","a way that costs more than its length says both: "..said)
        sel.host.path=before
    end
    -- With an action readied that is used at the ground (Jump), a resting place is where it
    -- goes: no walking route, and the combat module answers for the point.
    local rested={}
    local jumping=fixture({aimsAtGround=function() return true end,restAt=function(p) rested[#rested+1]=p end,
        review=function() end,planSpot=function() error("no planned spot while jumping") end,clearSpot=function() end})
    jumping.route({reached=true,cost=4,straight=true})
    local function jumper(selector,stick)
        jumping.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector=selector,stick=stick,movement=9,yaw=0})
    end
    jumper({0,0,1}); jumping.tick()
    for z=2,4 do jumper({0,0,z},true); jumping.tick(0.2) end
    jumper({0,0,4}); jumping.tick(0.2); jumping.tick(0.3)
    local routes=0
    for _,line in ipairs(jumping.spoken) do if line:find("Path length",1,true) then routes=routes+1 end end
    check(routes==0 and #rested>=1,"aiming at the ground, a resting place gets no walking route but the game's answer")
    fighter(nil); sel.tick()
    check(sel.nav.status().cursor[3]==0,"an enemy's turn, no selector: the cursor is the character again")
    -- Hidden, out of a fight: where the cursor rests, the light there when it changed, then who
    -- would see the character there or roll against its Stealth, by the game's rule.
    do
        local hid=fixture()
        local answer
        hid.host.stealthAt=function(point,items) return answer end
        local function settle(z)
            hid.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,aim={0,0,z},stick=true})
            hid.tick()
            hid.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,aim={0,0,z}})
            hid.tick(0.5)
            return hid.spoken[#hid.spoken] or ""
        end
        answer={light=2,watchers={
            {name="Andorn",inSight=true,distance=8,darkvision=0},
            {name="Haseid",inSight=true,distance=1.5,darkvision=0},
            {name="Mari",inSight=false,distance=4,darkvision=12},
            {name="Barton",inSight=true,distance=10,darkvision=12}}}
        local said=settle(3)
        check(said=="Lightly Obscured, seen by Haseid, Barton, Stealth check, Andorn",
            "lightly obscured: inside darkvision or 2 m seen, else a Stealth check, unseen not named: "..said)
        answer={light=2,watchers={}}
        local count=#hid.spoken
        settle(5)
        check(#hid.spoken==count,"the same light and no one watching says nothing: "..tostring(hid.spoken[#hid.spoken]))
        answer={light=3,watchers={{name="Andorn",inSight=true,distance=8,darkvision=0},{name="Haseid",inSight=true,distance=1.5,darkvision=0}}}
        said=settle(7)
        check(said=="Heavily Obscured, Stealth check, Haseid","heavily obscured: only within darkvision, and then a roll: "..said)
        answer={light=1,watchers={{name="Andorn",inSight=true,distance=14,darkvision=0}}}
        said=settle(9)
        check(said=="Clear Area, seen by Andorn","a clear area is seen by anyone who sees the spot: "..said)
        answer=nil; settle(11)
        answer={light=1,watchers={}}
        said=settle(13)
        check(said=="Clear Area","after the character was not hidden, the light is said again: "..said)
    end
    -- Resting on the character itself asks for no path: the game has no route to the ground it
    -- stands on, and that was said as "No path to cursor" (heard 2026-12-04).
    local me=fixture()
    me.items[#me.items+1]={id="me",entity="player",name="Player",kind="allies",party=true,position={0,0,0},visible=true}
    me.route({reached=false})
    local function rest(z)
        me.actor({context="A/player",id="me",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector={0,0,z},stick=true,movement=9,yaw=0})
    end
    rest(3); me.tick(); me.tick(0.5); local mark=#me.spoken
    rest(0); me.tick(); me.tick(0.5)
    local onSelf={}
    for i=mark+1,#me.spoken do onSelf[#onSelf+1]=me.spoken[i] end
    check(#onSelf>0 and not table.concat(onSelf," / "):find("No path",1,true),
        "resting on the character asks for no path: "..table.concat(onSelf," / "))
    -- Back from the keyboard, a stick pushed before is forgotten: the game's own glide is not said.
    local back=fixture({action=function() return false end})
    back.route({reached=true,cost=3,straight=true})
    local function backAt(z,stick,keyboard)
        back.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=keyboard or false,
            selector={0,0,z},stick=stick,movement=9,yaw=0})
    end
    backAt(0); back.tick(); backAt(3,true); back.tick()
    backAt(3,nil,true); back.tick()
    local before=#back.spoken
    backAt(6); back.tick(); back.tick(0.5)
    check(#back.spoken==before,"back on the pad, a glide the stick did not make is not said: "..tostring(back.spoken[#back.spoken]))
    -- Aiming, the game jumps its selector onto the target it picks: the cursor stays where it
    -- was, as the keyboard's does while period chooses, and nothing is said for the jump.
    local aimCombat={action=function() return false end}
    local am=fixture(aimCombat)
    am.route({reached=true,cost=3,straight=true})
    local function selectorAt(z,stick)
        am.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector={0,0,z},stick=stick,movement=9,yaw=0})
    end
    selectorAt(0); am.tick(); selectorAt(3,true); am.tick(); selectorAt(3); am.tick(0.5)
    local heard=#am.spoken
    aimCombat.armed={name="Sacred Flame"}
    selectorAt(8); am.tick(); am.tick(0.5)
    check(am.nav.status().cursor[3]==3 and #am.spoken==heard,"aiming: the selector's jump moves no cursor and says nothing")
    -- A move the stick makes while aiming is followed and heard, as without an action.
    selectorAt(6,true); am.tick(); selectorAt(6); am.tick(0.5)
    check(am.nav.status().cursor[3]==6 and (am.spoken[#am.spoken] or ""):find("^Path length"),"aiming: the stick's own move is followed and heard")
    selectorAt(8); am.tick(); am.tick(0.5)
    heard=#am.spoken
    check(am.nav.status().cursor[3]==6,"and the selector's next jump on its own is not")
    aimCombat.armed=nil
    am.tick(); am.tick(0.5)
    check(am.nav.status().cursor[3]==8 and #am.spoken==heard,"the action done, the cursor joins the selector without a word")
    selectorAt(10,true); am.tick(); selectorAt(10); am.tick(0.5)
    check((am.spoken[#am.spoken] or ""):find("^Path length"),"and the stick is followed and heard again")
    -- The game moves its spot by itself: onto whoever acts, back to the character when our turn
    -- begins. The cursor goes along without a word (heard 2026-12-04: the character and "No
    -- path to cursor" over the turn and the combat log).
    heard=#am.spoken
    for z=9,1,-2 do selectorAt(z); am.tick(0.2) end
    am.tick(0.5)
    check(am.nav.status().cursor[3]==1 and #am.spoken==heard,"a move the stick did not make is followed without a word")
    selectorAt(4,true); am.tick(); selectorAt(4); am.tick(0.5)
    check(#am.spoken==heard+1 and (am.spoken[#am.spoken] or ""):find("^Path length"),"the stick's next move is said again")
    -- The stick at rest in a fight with nothing readied plants the planned spot (a11y-combat's
    -- planSpot): a reachable one is kept, one beyond the movement left is given up.
    local planned,cleared={},0
    local rests={}
    local planCombat={action=function() return false end,review=function() end,planSpot=function(p) planned[#planned+1]=p end,clearSpot=function() cleared=cleared+1 end,
        restAt=function(p) rests[#rests+1]=p end}
    local ps=fixture(planCombat)
    ps.route({reached=true,cost=3,straight=true})
    local function stickTo(z,stick)
        ps.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector={0,0,z},stick=stick,movement=9,yaw=0})
    end
    stickTo(0); ps.tick(); stickTo(4,true); ps.tick(); stickTo(4); ps.tick(0.5)
    check(#planned==1 and planned[1][3]==4,"the stick at rest plants the planned spot there")
    ps.route({reached=true,cost=12,straight=true})
    stickTo(7,true); ps.tick(); stickTo(7); ps.tick(0.5)
    check(#planned==1 and cleared>=1,"a spot beyond the movement left is no planned spot")
    planCombat.armed={name="Fire Bolt"}
    local before=#planned
    ps.route({reached=true,cost=3,straight=true})
    stickTo(2,true); ps.tick(); stickTo(2); ps.tick(0.5)
    check(#planned==before+1 and planned[#planned][3]==2,"with an action readied the stick at rest plants the spot too")
    check(rests[#rests] and rests[#rests][3]==2,"and each rest is handed to combat for an area readied (restAt)")
    -- With a planned spot in a fight, places are said from there, as the preview is.
    local spotCombat={action=function() return false end,review=function() end,spot={point={0,0,10}}}
    local sp=fixture(spotCombat)
    sp.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=true,yaw=0})
    sp.tick(); sp.tick(0.5)
    local doorLine
    for _=1,4 do sp.nav.action("next"); local last=sp.spoken[#sp.spoken] or ""; if last:find("^Door") then doorLine=last end end
    check(doorLine and doorLine:find("south",1,true),"the door 8 m south of the planned spot is said from there: "..tostring(doorLine))
    -- B and a flick of the left stick: one step of Shift+W, A, S, D, said the same way.
    local kb,fl=fixture(),fixture()
    fl.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,yaw=0})
    fl.tick(); kb.tick()
    local kbBefore,flBefore=#kb.spoken,#fl.spoken
    kb.key("W",1); fl.button("FLICK_UP","B")
    check(fl.spoken[flBefore+1]~=nil and fl.spoken[flBefore+1]==kb.spoken[kbBefore+1],
        "B + flick up says the cell as Shift+W does: "..tostring(fl.spoken[flBefore+1]))
    check(near(fl.nav.status().cursor[3],1.524) and near(kb.nav.status().cursor[3],1.524),"and steps the cursor one cell forward")
    fl.button("FLICK_UP_RIGHT","B")
    check(near(fl.nav.status().cursor[1],1.524) and near(fl.nav.status().cursor[3],3.048),"a diagonal flick steps one cell each way")
    fl.tick(0.5)
    check(near(fl.nav.status().cursor[3],3.048),"the stepped cursor stays while the game's spot stays put")
    fl.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,yaw=0,aim={6,0,0}})
    fl.tick()
    check(fl.nav.status().cursor[1]==6,"moving the view takes the cursor back to the game's spot")
    -- In a fight on our turn the game's hover is put on the stepped cell, so the game's A acts
    -- there; the path follows the cell readout instead of cutting it off.
    local st=fixture(); local hover,interrupts={}, {}
    st.host.aimPoint=function(p) hover[#hover+1]=p or false end
    st.host.speak=function(s,interrupt) st.spoken[#st.spoken+1]=s; interrupts[#st.spoken]=interrupt end
    st.route({reached=true,cost=1.5,straight=true})
    local function turn(selector,position)
        st.actor({context="A/player",position=position or {0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector=selector,movement=9,yaw=0})
    end
    turn({0,0,0}); st.tick(); st.tick(0.5)
    local stBefore=#st.spoken
    st.button("FLICK_RIGHT","B"); st.tick(0.1)
    check(hover[#hover] and near(hover[#hover][1],1.524),"a flick in a fight puts the game's hover on the stepped cell")
    local last=st.spoken[#st.spoken] or ""
    check(#st.spoken==stBefore+2 and last:find("^Path length") and interrupts[#st.spoken]==false and interrupts[#st.spoken-1]==true,
        "the cell is said, then the path after it: "..last)
    turn({0,0,0},{1.5,0,0}); st.tick()
    check(hover[#hover]==false and st.nav.status().cursor[1]==0,"once the character walks, the hover and the cursor go back to the game")
    -- A screen over the world (a reaction, a dialogue) ends the stepped aim too.
    turn({0,0,0}); st.tick(); st.tick(0.5)
    st.button("FLICK_RIGHT","B"); st.tick(0.1)
    check(hover[#hover] and near(hover[#hover][1],1.524),"stepped again")
    st.actor(nil); st.tick()
    local count=#hover; st.tick()
    check(hover[count]==false and #hover==count,"a screen taking the world away gives the hover back, once")
    -- The object's menu aims at the object, so a stepped cell lets go first.
    turn({0,0,0}); st.tick(); st.tick(0.5)
    st.button("FLICK_RIGHT","B"); st.tick(0.1)
    st.host.contextMenu=function() return true end
    st.nav.action("menuReview")
    check(hover[#hover]==false,"the object's menu drops the stepped cell's aim")
    -- B + L3 is the keyboard's Home: the cursor to the scanner item. In a fight the game's hover
    -- goes a metre short of it, so the game's own A walks there (A on an ally does nothing);
    -- out of a fight the cursor only jumps, as Home does, and nothing walks.
    local wk=fixture(); local wkHover={}
    wk.host.aimPoint=function(p) wkHover[#wkHover+1]=p or false end
    for i=#wk.items,1,-1 do wk.items[i]=nil end
    wk.items[1]={id="ally",entity="ally",name="Ally",kind="allies",position={0,0,5},visible=true}
    wk.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
        selector={0,0,0},movement=9,yaw=0})
    wk.tick(); wk.tick(0.5); wk.nav.action("next")
    wk.button("LEFTSTICK","B"); wk.tick(0.1)
    local aimed=wkHover[#wkHover]
    check(aimed and near(aimed[3],4) and near(wk.nav.status().cursor[3],4),"B + L3 in a fight puts the game's hover a metre short of the item")
    check(table.concat(wk.spoken," / "):find("Cursor on Ally",1,true),"and says the cursor is on it")
    wk.tick(0.5)
    check(near(wk.nav.status().cursor[3],4) and wkHover[#wkHover]==aimed,"the cursor stays while the game's spot stays put")
    wk.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
        selector={2,0,0},movement=9,yaw=0}); wk.tick()
    check(wkHover[#wkHover]==false,"moving the stick gives the hover back to the game")
    local hoverCount=#wkHover
    wk.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,yaw=0}); wk.tick()
    wk.button("LEFTSTICK","B"); wk.tick(0.1)
    check(near(wk.nav.status().cursor[3],5) and #wkHover==hoverCount and #wk.acted==0,"out of a fight the cursor only jumps onto the item")
    -- In a fight, ground at the item the game cannot walk to (an enemy on a gallery above)
    -- gives the end of the game's own route instead, said as the nearest reachable point.
    local up=fixture(); local upHover={}
    up.host.aimPoint=function(p) upHover[#upHover+1]=p or false end
    up.host.reach=function(_,to,_,target)
        if target=="archer" then return {reached=true,cost=6,destination={0,0,3}} end
        return {reached=false}
    end
    for i=#up.items,1,-1 do up.items[i]=nil end
    up.items[1]={id="archer",entity="archer",name="Archer",kind="enemies",position={0,0,7},visible=true}
    up.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
        selector={0,0,0},movement=9,yaw=0})
    up.tick(); up.tick(0.5); up.nav.action("next")
    up.button("LEFTSTICK","B"); up.tick(0.1)
    check(near(up.nav.status().cursor[3],2) and near(upHover[#upHover][3],2),
        "B + L3 on an enemy out of reach aims at the end of the game's route, a metre short")
    check(table.concat(up.spoken," / "):find("nearest reachable point",1,true),"and says it is the nearest reachable point")
    up.host.reach=function() return {reached=false} end
    up.button("LEFTSTICK","B"); up.tick(0.1)
    check(table.concat(up.spoken," / "):find("Cursor on Archer, no route",1,true),"with no route at all it says so: "..up.spoken[#up.spoken])
    local markersChord
    for _,entry in ipairs(Keys.padFor("dpad")) do if entry.id=="markers" then markersChord=entry.chord end end
    check(markersChord==Keys.padChord("LEFTSTICK","BACK"),"markers moved to Back + L3")
    -- Back + Y: status, or the aiming details while an action is readied.
    local calls={}
    local combat={action=function(id) calls[#calls+1]=id; return true end}
    local fight=fixture(combat)
    fight.button("Y","BACK"); check(calls[#calls]=="combatStatus","Back + Y is character status")
    combat.armed={name="Fire Bolt"}
    fight.button("Y","BACK"); check(calls[#calls]=="aimDetails","Back + Y is aiming details while an action is readied")
end
do
    -- A slow tick is logged with its parts, the command it ran and the scan that took the time;
    -- a fast tick logs nothing.
    local timed=fixture()
    local ms,lines=0,{}
    timed.host.clock=function() return ms end
    timed.host.timing=function(line) lines[#lines+1]=line end
    local scan=timed.host.scan
    timed.host.scan=function(...) ms=ms+30; return scan(...) end
    timed.tick(1)
    check(#lines==1 and lines[1]:find("^tick 30%.0 ms at ") and lines[1]:find("scans 30.0 x1",1,true),"a slow scan is logged: "..tostring(lines[1]))
    timed.host.scan=scan; lines={}
    timed.tick(0.02)
    check(#lines==0,"a fast tick logs nothing")
    timed.host.scan=function(...) ms=ms+25; return scan(...) end
    lines={}
    for _,entry in ipairs(Keys.padFor("dpad")) do if entry.id=="categoryNext" then timed.pad.queue[#timed.pad.queue+1]={timed.pad.context,entry.chord} end end
    timed.tick(0.02)
    check(#lines==1 and lines[1]:find("commands 25.0 x1 (categoryNext)",1,true) and lines[1]:find("forced",1,true),
        "a category switch names its command and its forced scan: "..tostring(lines[1]))
end
do
    -- Hazard sounds under the cursor: crossing onto fire plays the hazard sound, crossing off
    -- it the same lower, and coming to rest on it plays it once more. No loop, nothing spoken.
    local h=fixture()
    h.host.hazardAt=function(p) return (p[3]>1 and p[3]<2 or p[3]>3) and "Fire" or nil end
    local function hazards() local out={}; for _,c in ipairs(h.cues) do if c.name=="hazard-zone" then out[#out+1]=c end end return out end
    h.key("C"); local said=#h.spoken; h.hold("W")
    while h.nav.cursor[3]<2.6 do h.tick() end
    local crossed=hazards()
    check(#crossed==2 and crossed[1].pitch==1 and crossed[2].pitch<1,"crossing a strip of fire plays the hazard sound on, and lower off: "..#crossed)
    check(#h.spoken==said,"nothing is spoken while crossing it: "..tostring(h.spoken[#h.spoken]))
    while h.nav.cursor[3]<6 do h.tick() end
    h.unhold(); for _=1,20 do h.tick() end
    local rested=hazards()
    check(#rested==4 and rested[4].pitch==1,"stopping on fire plays it once more: "..#rested)
    h.nav.config.hazardCues=false; h.hold("S")
    while h.nav.cursor[3]>0.5 do h.tick() end
    check(#hazards()==4,"with the setting off nothing plays")
end
do
    -- Footsteps under the cursor, off by default: one of the game's steps on the ground's
    -- material each 0.75 m of travel, none while the character itself walks.
    local f=fixture(); local steps={}
    local grassFrom=math.huge
    f.host.groundMaterial=function(p) return p[3]<grassFrom and "Stone" or "Grass" end
    f.host.footstep=function(m,level) steps[#steps+1]=m; f.level=level; return true end
    f.key("C"); f.hold("W"); for _=1,30 do f.tick() end
    check(#steps==0,"footsteps are off by default")
    f.unhold(); f.nav.config.footsteps=true
    local z=f.nav.cursor[3]; grassFrom=z+2; f.hold("W")
    while f.nav.cursor[3]<z+3.4 do f.tick() end
    check(#steps==4 and steps[1]=="Stone" and steps[4]=="Grass","a step each 0.75 m, on the material under the cursor: "..table.concat(steps,", "))
    f.unhold(); local n=#steps; f.hold("W")
    for _=1,30 do f.tick(); local a=f.host.context(); a.position={a.position[1],0,a.position[3]+0.1} end
    check(#steps==n,"silent while the character itself walks")
    local logged; for _,d in ipairs(f.diagnostics) do if d.kind=="footstep" then logged=d.data.detail end end
    check(logged and logged.material=="Grass" and logged.level=="Medium","each change of material is logged with the loudness")
end
-- U and Shift+U: who is around, as groups, from the scanner's people (a11y-world-field). Out of
-- a fight too; a creature seen earlier is not counted.
do
    -- Under a foot from the cursor a direction says nothing: a companion standing in the character.
    local f=fixture(); local lae={id="lae",entity="lae",name="Lae'zel",kind="allies",party=true,position={0.2,0,0},visible=true}
    f.items[#f.items+1]=lae
    f.items[1].visible=false; f.items[2].visible=false
    local function said() f.tick(3); f.key("K"); f.key("PAGEDOWN"); return f.spoken[#f.spoken] end
    local close=said(); lae.position={0.4,0,0}; f.tick(3); local beside=said()
    check(close:find("Lae'zel",1,true) and close:find("here",1,true) and not close:find("metre",1,true),"0.2 m is here: "..close)
    check(beside:find("east, 0.4 metres",1,true),"0.4 m is not: "..beside)
end
do
    local PLURAL={enemy="enemies",ally="allies"}
    local function plural(count,_,word) return count.." "..(count==1 and word or PLURAL[word] or word.."s") end
    local f=fixture(); f.host.plural=plural
    local add=function(item) item.visible=true; f.items[#f.items+1]=item end
    add({id="gob1",entity="gob1",name="Goblin",kind="enemies",position={0,0,8}})
    add({id="gob2",entity="gob2",name="Goblin",kind="enemies",position={1,0,8}})
    add({id="lae",entity="lae",name="Lae'zel",kind="allies",party=true,position={1,0,1}})
    add({id="old",entity="old",name="Ghoul",kind="enemies",remembered=true,position={0,0,-5}})
    f.key("U")
    check(f.spoken[#f.spoken]=="3 enemies, 2 allies. Party together. Upper here, above. 2 Goblin close north",
        "U says the field: "..f.spoken[#f.spoken])
    local logged; for _,d in ipairs(f.diagnostics) do if d.kind=="field-summary" then logged=d.data.detail end end
    check(logged and #logged.people==5 and logged.said==f.spoken[#f.spoken],"U logs every person counted and where")
    f.key("U",1)
    check(f.nav.menu and f.spoken[#f.spoken]=="3 enemies, 2 allies, 1 of 4","Shift+U opens the list on the counts: "..f.spoken[#f.spoken])
    f.key("DOWN"); check(f.spoken[#f.spoken]=="Party together, 2 of 4","then the party: "..f.spoken[#f.spoken])
    f.key("END"); local cues=#f.cues
    check(f.spoken[#f.spoken]=="2 Goblin, 8.0 metres north, 1.0 metres across, 4 of 4","then each group in metres: "..f.spoken[#f.spoken])
    f.key("UP"); check(#f.cues>cues,"a group's line pings it")
    f.key("DOWN"); f.key("RETURN")
    check(f.spoken[#f.spoken]=="Goblin, north, 8.0 metres, 1 of 2","Enter opens a group into its members: "..f.spoken[#f.spoken])
    f.key("ESCAPE"); check(f.nav.menu and f.spoken[#f.spoken]:find("^2 Goblin") and f.spoken[#f.spoken]:find("4 of 4$"),
        "Escape goes back to the groups: "..f.spoken[#f.spoken])
    f.nav.touched="spot"
    f.key("RETURN"); f.key("DOWN"); f.key("RETURN")
    check(not f.nav.menu and f.nav.selected=="gob2" and f.spoken[#f.spoken]:find("^Goblin"),"Enter on a member chooses it in the scanner")
    check(f.nav.touched=="scanner","and Enter and Delete act on it after a move of the cursor: "..tostring(f.nav.touched))
    f.key("U",1); f.key("ESCAPE")
    check(not f.nav.menu and f.spoken[#f.spoken]=="List closed","Escape closes the list")
    -- Said from the cursor when it stands away from the character.
    f.key("C"); f.nav.cursor={0,0,20}; f.key("U")
    check(f.spoken[#f.spoken]:find("^From the cursor: 3 enemies, 2 allies%. Party together%."),"from the cursor: "..f.spoken[#f.spoken])
    -- The settings menu is the same menu, unchanged.
    f.key("M",3); check(f.spoken[#f.spoken]:find(", 1 of ",1,true) and not f.spoken[#f.spoken]:find("enemies",1,true),"settings still open as settings")
    f.key("ESCAPE"); check(f.spoken[#f.spoken]=="Mod settings closed","and close as settings")
    -- The party from the game's own list, wherever its members stand: Gale, 60 m off and out of
    -- the scanner's range, is apart; her line in the list is said from the character, and Enter
    -- on the counts or on a member with no scanner item says the line again.
    f.key("C")
    f.host.party=function() return {{id="lae",name="Lae'zel",position={1,0,1}},{id="gale",name="Gale",position={0,0,60}}} end
    f.key("U")
    check(f.spoken[#f.spoken]=="3 enemies, 3 allies. Party together, except Gale far north. Upper here, above. 2 Goblin close north",
        "the party from the game's list: "..f.spoken[#f.spoken])
    f.key("U",1); f.key("RETURN")
    check(f.nav.menu and f.spoken[#f.spoken]=="3 enemies, 3 allies, 1 of 4","Enter on the counts says them again: "..f.spoken[#f.spoken])
    f.key("DOWN"); f.key("RETURN")
    check(f.spoken[#f.spoken]=="Lae'zel, northeast, 1.4 metres, 1 of 2","the party's members, from the character: "..f.spoken[#f.spoken])
    f.key("DOWN"); f.key("RETURN")
    check(f.nav.menu and f.spoken[#f.spoken]=="Gale, north, 60.0 metres, 2 of 2","Enter on a member out of range says it again: "..f.spoken[#f.spoken])
    f.key("ESCAPE"); f.key("ESCAPE"); f.host.party=nil
    local alone=fixture(); alone.host.plural=plural; for i=#alone.items,1,-1 do if alone.items[i].kind=="enemies" then table.remove(alone.items,i) end end
    alone.key("U"); check(alone.spoken[#alone.spoken]=="Nobody around","alone: "..alone.spoken[#alone.spoken])
end

-- The journal's map cursor (map mode, 2026-12-20): the world's keys on a cursor of its own over
-- what the map draws (host.mapScan), never the world's scan, the camera or the walls.
do
    local m=fixture()
    local writes,travels,closes={},{},0
    m.host.cameraTo=function(p) writes[#writes+1]={p[1],p[2],p[3]}; return true end
    local mapItems={
        {id="wp",name="Roadside Cliffs",kind="objects",typeWord="Waypoint",waypoint=true,position={100,0,0},visible=true,mapMarker="Waypoint"},
        {id="grat",name="Grat",kind="neutrals",typeWord="Trader",position={20,0,0},visible=true,mapMarker="Trader"},
        {id="note",name="Camp",kind="marks",typeWord="Custom marker",gameMark=true,position={0,0,30},visible=true,mapMarker="Custom"},
        {id="cave",name="Cave entrance",kind="exits",typeWord="portal",roomExit=true,position={-10,0,0},visible=true,mapMarker="Portal"},
    }
    -- Two rooms of the room map: west of x=5 the hall, east of it the kitchen.
    m.host.mapRoom=function(p) return p[1]<5 and {id=1,name="hall"} or {id=2,name="kitchen"} end
    m.host.roomDescription=function(room) return "Room "..room.id..", "..room.name end
    local scanned=0
    m.host.mapScan=function() scanned=scanned+1; return mapItems end
    m.host.mapPlace=function(p) if p[1]>150 then return nil,false end return "Riverside",true end
    m.host.mapTravel=function(item) travels[#travels+1]=item.name; return true end
    m.host.mapClose=function() closes=closes+1; return true end
    local worldScans=0
    local scan=m.host.scan; m.host.scan=function(...) worldScans=worldScans+1; return scan(...) end
    m.tick()
    local actor={context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=false,map=true}
    m.actor(actor); m.tick()
    local writtenBefore=#writes
    check(m.nav.status().map,"the map stop turns the map cursor on")
    -- A minigame that waits in the world is not explained over the map; the world hears of it again.
    do
        local games,ticks=m.nav.minigames,0
        m.nav.minigames={tick=function() ticks=ticks+1 end,stop=function() end,sounds=function() end}
        m.tick(); check(ticks==0,"no minigame is explained while the map is open")
        m.nav.minigames=games
    end
    check((m.spoken[#m.spoken] or ""):find("at the character, Riverside",1,true),"the map cursor starts at the character: "..tostring(m.spoken[#m.spoken]))
    local before=worldScans
    m.key("PERIOD")
    check(worldScans==before and scanned>0,"on the map the lists come from the map, not the world's scan")
    m.key("N")
    check((m.spoken[#m.spoken] or ""):find("^Grat, Trader"),"a trader is said with the map's word for him: "..tostring(m.spoken[#m.spoken]))
    m.key("M")
    check((m.spoken[#m.spoken] or ""):find("^Roadside Cliffs, Waypoint"),"waypoints are under the interactables: "..tostring(m.spoken[#m.spoken]))
    m.key("V")
    check((m.spoken[#m.spoken] or ""):find("^Cave entrance, portal"),"ways out are exits on V, as in the world: "..tostring(m.spoken[#m.spoken]))
    m.key("M")
    -- Enter on a waypoint travels by the waypoint row.
    m.key("RETURN")
    check(travels[1]=="Roadside Cliffs" and closes==0,"Enter on a waypoint travels there")
    -- Refused, the reason is the game's sentence for the player's TravelError (JournalTemplates.xaml),
    -- never the code word; a value the game has no sentence for leaves the plain refusal.
    do
        local travel,reasons,ext,print=m.host.mapTravel,_G.Reasons,_G.Ext,_G._P
        local logged={}; _G._P=function(line) logged[#logged+1]=line end
        _G.Ext={Loca={GetTranslatedString=function(handle)
            return handle=="h5c1ae8e5g296cg4507g88ebg820ccb9b0192" and "You cannot fast travel in combat." or "" end}}
        _G.Reasons=assert(loadfile(root.."/lua/a11y-reasons.lua"))()
        local why="Combat"
        m.host.mapTravel=function() return false,"disabled",why end
        m.key("RETURN")
        check(m.spoken[#m.spoken]=="You cannot fast travel in combat.","a refused travel gives the game's sentence: "..tostring(m.spoken[#m.spoken]))
        why="SomethingNew"; m.key("RETURN")
        check(m.spoken[#m.spoken]=="Fast travel is not possible now","an unknown reason is not read as a code word: "..tostring(m.spoken[#m.spoken]))
        check(#logged==1 and logged[1]:find("SomethingNew",1,true),"it goes to the log instead")
        m.host.mapTravel,_G.Reasons,_G.Ext,_G._P=travel,reasons,ext,print
    end
    -- Gliding flies over walls and is not leashed to the character.
    m.block(true)
    local start=m.nav.status().cursor
    for _=1,30 do m.hold("D") end
    m.unhold()
    local now=m.nav.status().cursor
    check(near(now[1]-start[1],30*0.02*4.572*3),"the map cursor flies over walls, three times as fast: "..tostring(now[1]-start[1]))
    m.block(false)
    local heardRoom=false
    for _,line in ipairs(m.spoken) do if line=="Room 2, kitchen" then heardRoom=true end end
    check(heardRoom,"gliding into another room of explored ground says the room")
    check(#writes==writtenBefore,"the camera is never moved from the map")
    -- Shift steps 5 m.
    local at=m.nav.status().cursor
    m.key("W",1)
    check(near(m.nav.status().cursor[3]-at[3],5),"Shift with a cursor key steps 5 m on the map")
    -- Enter beyond the camera's reach refuses with the way to get there, while the camera
    -- follows the cursor.
    m.key("C")
    for _=1,250 do m.hold("D") end
    m.unhold()
    m.key("RETURN")
    check((m.spoken[#m.spoken] or ""):find("beyond the camera's reach. Press Delete to walk there",1,true) and closes==0,
        "Enter beyond the camera's reach says so and does nothing: "..tostring(m.spoken[#m.spoken]))
    -- The key list on the map names the map's keys.
    m.key("F1",2)
    check((m.spoken[#m.spoken] or ""):find("^Map cursor%. Tab leaves the map, Escape closes it%. ") and (m.spoken[#m.spoken] or ""):find("walk there",1,true),
        "Ctrl+F1 on the map names the map's keys: "..tostring(m.spoken[#m.spoken]))
    -- A key with no meaning on the map says so.
    m.key("APOSTROPHE")
    check(m.spoken[#m.spoken]=="Not on the map","a key with nothing to do on the map says so")
    -- The map's quest rows carry no quest to follow: Ctrl+Shift+F is not a map key.
    m.key("F",3)
    check(m.spoken[#m.spoken]=="Not on the map","following a quest is not offered on the map: "..tostring(m.spoken[#m.spoken]))
    -- Delete walks to the map cursor.
    local acted=#m.acted
    m.route({reached=true,cost=60,destination={68,0,0}})
    m.key("DELETE")
    check(#m.acted==acted+1 and m.acted[#m.acted].move,"Delete walks toward the map cursor: "..tostring(m.spoken[#m.spoken]))
    -- Enter near by puts the world cursor there and closes the map.
    m.key("C"); m.key("N"); m.key("HOME"); m.key("RETURN")
    check(closes==1 and (m.spoken[#m.spoken] or ""):find("World cursor on Grat",1,true),"Enter within reach puts the world cursor there: "..tostring(m.spoken[#m.spoken]))
    -- The journal closes: the world comes back, the world cursor where Enter put it.
    m.actor(nil); m.tick()
    check(not m.nav.status().map,"leaving the map stop ends the map cursor")
    local back={context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=false}
    m.actor(back); m.tick()
    local c=m.nav.status().cursor
    check(near(c[1],20) and near(c[3],0),"the world cursor stands where Enter put it: "..c[1]..","..c[3])
    -- Closed and opened again, the map cursor starts at the character, however soon.
    m.actor(actor); m.tick()
    check((m.spoken[#m.spoken] or ""):find("at the character",1,true),"a map opened again starts at the character: "..tostring(m.spoken[#m.spoken]))
    -- Tab to the waypoints and back, the page open all the time: where it was left, however
    -- long it took, and only what changed is said.
    m.host.mapOpen=function() return true end
    m.nav.walkWatch=nil; m.key("N"); m.key("HOME")
    m.actor(nil); m.tick(600)
    m.actor(actor); m.tick()
    check(m.spoken[#m.spoken]=="where you left it" and near(m.nav.status().cursor[1],20),
        "back on the stop the cursor stands where it was, and nothing known is said again: "..tostring(m.spoken[#m.spoken]))
    m.actor(nil); m.tick()
    mapItems[2].position={60,0,0}; mapItems[1].position={20,0,0}
    m.actor(actor); m.tick()
    check(m.spoken[#m.spoken]=="where you left it, Roadside Cliffs, Waypoint","what stands under the cursor now is named: "..tostring(m.spoken[#m.spoken]))
    mapItems[2].position={20,0,0}; mapItems[1].position={100,0,0}
    -- The map is read at a key and as a glide begins, not while nothing is pressed.
    local reads=scanned
    for _=1,50 do m.tick(0.1) end
    check(scanned==reads,"nothing pressed, the markers are not read: "..(scanned-reads))
    for _=1,20 do m.hold("D") end
    m.unhold()
    check(scanned==reads+1,"a glide reads them once: "..(scanned-reads))
    m.key("PERIOD"); check(scanned>reads+1,"and a key again")
    -- A marker under the cursor as the map opens is named.
    m.host.mapOpen=function() return false end
    m.actor(nil); m.tick()
    mapItems[1].position={0,0,0}
    m.actor(actor); m.tick()
    check((m.spoken[#m.spoken] or ""):find("at the character, Riverside, Roadside Cliffs, Waypoint",1,true),"a waypoint at the character is named as the map opens: "..tostring(m.spoken[#m.spoken]))
    -- A jump a walk from the map leaves to the player: the landing goes under the world cursor.
    m.actor(actor); m.tick()
    m.nav.landing({7,0.5,17})
    check(not near(m.nav.status().cursor[1],7),"the map cursor stays where it is")
    m.actor(nil); m.tick(); m.actor(back); m.tick()
    check(near(m.nav.status().cursor[1],7) and near(m.nav.status().cursor[3],17) and m.nav.touched=="spot","after Escape the landing is under the world cursor")
end
-- The map cursor's fixes after the review of 2026-12-21: the world cursor comes back however
-- the map is left, ground at any height, unnamed ground, no turning, the map's edge, the fight's
-- own walk, bearings from the map cursor, and a pad picked up with the map open.
do
    local calls,handed={},nil
    local fightModule={action=function(id,ctx) calls[#calls+1]=id; handed=ctx; return id=="move" end,status=function() return {} end,spot={point={50,0,50}}}
    local m=fixture(fightModule)
    local closes=0
    local mapItems={{id="grat",name="Grat",kind="neutrals",typeWord="Trader",position={20,0,0},visible=true,mapMarker="Trader"}}
    m.host.mapScan=function() return mapItems end
    local placeName="Riverside"
    m.host.mapPlace=function() return placeName,true end
    m.host.mapClose=function() closes=closes+1; return true end
    m.host.mapBounds=function() return {-40,-40,40,40} end
    local actor={context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=false,map=true,keyboard=true}
    m.actor(actor); m.tick()
    check(m.nav.status().map,"the map cursor is on")
    -- Enter on Grat, and the world comes straight back with no tick in between.
    m.key("N"); m.key("HOME"); m.key("RETURN")
    check(closes==1,"Enter within reach closes the map")
    local world={context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=false,keyboard=true}
    m.actor(world); m.tick()
    local c=m.nav.status().cursor
    check(not m.nav.status().map and near(c[1],20) and near(c[3],0),"the world cursor stands where Enter put it, the journal closed at once: "..c[1]..","..c[3])
    -- Unnamed ground is said by its distance, not as "on 12 metres".
    m.actor(actor); m.tick(); m.key("C")
    placeName=nil
    for _=1,30 do m.hold("D") end
    m.unhold(); m.key("RETURN")
    check((m.spoken[#m.spoken] or ""):find("^World cursor there, .* from the character"),"Enter on unnamed ground says the distance: "..tostring(m.spoken[#m.spoken]))
    placeName="Riverside"
    -- Ground on a cliff 10 m above the character is found at its own height.
    m.actor(actor); m.tick(); m.key("C")
    local surface=m.host.surface
    m.host.surface=function(p) return {p[1],10,p[3]} end
    for _=1,10 do m.hold("D") end
    m.unhold(); m.key("RETURN")
    m.actor(world); m.tick()
    check(near(m.nav.status().cursor[2],10),"the world cursor is put on the cliff's floor: "..m.nav.status().cursor[2])
    -- No walkable ground at all: refused, said, the map stays.
    m.actor(actor); m.tick(); m.key("C")
    m.host.surface=function() return nil end
    local closed=closes
    m.key("RETURN")
    check(m.spoken[#m.spoken]=="No walkable ground there" and closes==closed,"no ground there is said and nothing done")
    -- A mark on the map goes on the floor found there, at any height, and none is refused.
    m.key("B",3)
    check(#m.marks==0 and m.spoken[#m.spoken]=="No walkable ground there","a mark on the map over no ground is refused: "..tostring(m.spoken[#m.spoken]))
    m.host.surface=function(p) return {p[1],-5,p[3]} end
    m.key("B",3)
    check(#m.marks==1 and near(m.marks[1].position[2],-5),"a mark on the map is placed on the floor 5 m below: "..tostring(m.marks[1] and m.marks[1].position[2]))
    m.host.removeMark(m.marks[1].id)
    m.host.surface=surface
    -- Q and E do not turn the map cursor: said once.
    local said=#m.spoken
    for _=1,5 do m.hold("Q") end
    m.unhold()
    local norths=0
    for i=said+1,#m.spoken do if m.spoken[i]=="On the map, up is north" then norths=norths+1 end end
    check(norths==1 and m.nav.status().facing==0,"Q on the map says up is north once and turns nothing")
    -- The map's edge holds the cursor and is said once.
    m.key("C")
    for _=1,400 do m.hold("D") end
    m.unhold()
    local edges=0
    for _,line in ipairs(m.spoken) do if line=="Edge of the map" then edges=edges+1 end end
    check(near(m.nav.status().cursor[1],40) and edges==1,"the map cursor stops at the map's edge and says it once: "..m.nav.status().cursor[1])
    -- In a fight: bearings from the map cursor, not the planned spot, and Delete is the fight's walk.
    m.key("C")
    local fighting={context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=true,map=true,keyboard=true}
    m.actor(fighting); m.tick()
    m.key("N")
    check((m.spoken[#m.spoken] or ""):find("east, 20.0 metres",1,true),"in a fight on the map, distances are from the map cursor: "..tostring(m.spoken[#m.spoken]))
    m.key("DELETE")
    check(calls[#calls]=="move","Delete on the map in a fight is the fight's own walk")
    -- The map cursor carries the character's height: the fight is handed the ground under it,
    -- 5 m below, and no ground there is refused as Enter refuses it.
    m.key("C"); for _=1,10 do m.hold("D") end
    m.unhold()
    local surfaceBefore=m.host.surface
    m.host.surface=function(p) return {p[1],-5,p[3]} end
    m.key("DELETE")
    check(calls[#calls]=="move" and handed and handed.cursor and near(handed.cursor[2],-5),
        "in a fight Delete on the map hands the ground under the map cursor: "..tostring(handed and handed.cursor and handed.cursor[2]))
    local asked=#calls
    m.host.surface=function() return nil end
    m.key("DELETE")
    check(#calls==asked and m.spoken[#m.spoken]=="No walkable ground there","in a fight Delete on the map over no ground is refused: "..tostring(m.spoken[#m.spoken]))
    m.host.surface=surfaceBefore
    -- The pad's centre read only after the map cursor started: the cursor goes there, and says so.
    local pad={context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=false,map=true,keyboard=false,mapLookat={-30,5}}
    m.actor(pad); m.tick()
    local cc=m.nav.status().cursor
    check(near(cc[1],-30) and near(cc[3],5) and (m.spoken[#m.spoken] or ""):find("^at the centre of the map"),
        "a centre read late is taken and said: "..tostring(m.spoken[#m.spoken]))
end
-- A map that did not close on Enter: the world cursor Enter put waits for Escape, however long.
do
    local m=fixture()
    m.host.mapScan=function() return {} end
    m.host.mapPlace=function() return "Riverside",true end
    m.host.mapClose=function() return false end
    local onMap={context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=false,map=true,keyboard=true}
    local world={context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=false,keyboard=true}
    m.actor(onMap); m.tick()
    for _=1,30 do m.hold("D") end
    m.unhold(); m.key("RETURN")
    local put=m.nav.status().cursor[1]
    check(put>1 and (m.spoken[#m.spoken] or ""):find("Escape closes it",1,true),"Enter whose close failed says Escape closes the map: "..tostring(m.spoken[#m.spoken]))
    m.tick(30)
    m.actor(nil); m.tick(); m.actor(world); m.tick()
    check(near(m.nav.status().cursor[1],put),"Escape half a minute later still puts the world cursor where Enter said: "..m.nav.status().cursor[1])
end
-- The journal opens and closes through blocked ticks (no context): the world cursor is the
-- same after the map as before it, on the same level and character; anything else recenters.
do
    local m=fixture()
    m.host.mapScan=function() return {} end
    m.host.mapPlace=function() return "Riverside",true end
    m.host.mapClose=function() return true end
    local function actorAt(context,position,map)
        return {context=context,position=position,entity="player",id=context,name="Player",combat=false,map=map or nil,keyboard=true}
    end
    local world=actorAt("A/player",{0,0,0})
    local function moveWorld()
        m.actor(world); m.tick()
        for _=1,30 do m.hold("D") end
        m.unhold()
        return m.nav.status().cursor[1]
    end
    local function through(...)
        local list={...}
        for i=1,select("#",...) do m.actor(list[i]); m.tick() end
        return m.nav.status().cursor
    end
    -- A dialogue or any other blocked stretch away from the map recenters, as before.
    local x=moveWorld()
    check(x>1,"the world cursor moved east: "..x)
    local c=through(nil,world)
    check(near(c[1],0),"a blocked stretch without the map recenters the world cursor: "..c[1])
    -- Opening and closing the map, each through a blocked tick: the world cursor comes back.
    x=moveWorld()
    c=through(nil,actorAt("A/player",{0,0,0},true),nil,world)
    check(near(c[1],x),"Escape gives the world cursor back where it was before the map: "..c[1].." for "..x)
    -- Another level while the map was open: recentered on the character there.
    x=moveWorld()
    c=through(nil,actorAt("A/player",{0,0,0},true),nil,actorAt("B/player",{5,0,5}))
    check(near(c[1],5) and near(c[3],5),"a level changed while the map was open recenters: "..c[1]..","..c[3])
    -- Another character taken over while the map was open: recentered on that character.
    world=actorAt("A/player",{0,0,0}); x=moveWorld()
    c=through(nil,actorAt("A/player",{0,0,0},true),nil,actorAt("A/other",{7,0,7}))
    check(near(c[1],7) and near(c[3],7),"a character switched while the map was open recenters: "..c[1]..","..c[3])
end
-- The map cursor on the pad (2026-12-20): the game's own centre cursor, which the left stick
-- pans (actor.mapLookat); the d-pad cycles, B + A walks, bare A is the game's.
do
    local m=fixture()
    local mapItems={
        {id="grat",name="Grat",kind="neutrals",typeWord="Trader",position={20,0,0},visible=true,mapMarker="Trader"},
        {id="questrow/q",questRow=true,name="Find the Grove",kind="quests",visible=true,position={0,0,40},
            targets={{id="quest/q",name="Grove",kind="quests",questMarker=true,position={0,0,40},visible=true}}},
    }
    m.host.mapScan=function() return mapItems end
    m.host.mapPlace=function() return "Riverside",true end
    m.host.mapClose=function() return true end
    local function published(button,modifier)
        for _,chord in ipairs(m.pad.chords) do if chord==Keys.padChord(button,modifier) then return true end end
    end
    -- The open world on the pad: the d-pad's categories pass Quest targets by; the keyboard keeps it.
    m.items[#m.items+1]={id="questrow/w",questRow=true,name="Save the Grove",kind="quests",visible=true,position={0,0,40},targets={}}
    local field={context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=false,plain=true,keyboard=false}
    m.actor(field); m.tick()
    m.button("DPAD_DOWN")
    check(not (m.spoken[#m.spoken] or ""):find("^Quest targets"),"on the pad's d-pad the open world skips Quest targets: "..tostring(m.spoken[#m.spoken]))
    local k=fixture(); k.items[#k.items+1]={id="questrow/w",questRow=true,name="Save the Grove",kind="quests",visible=true,position={0,0,40},targets={}}
    k.key("PAGEDOWN",2)
    check((k.spoken[#k.spoken] or ""):find("^Quest targets"),"the keyboard keeps Quest targets in its cycle: "..tostring(k.spoken[#k.spoken]))
    -- The journal's map, waypoint list shut: the map cursor is the game's centre cursor.
    local onMap={context="A/player",position={0,0,0},entity="player",id="player",name="Player",combat=false,keyboard=false,map=true,mapLookat={0,0}}
    m.actor(onMap); m.tick()
    check(m.nav.status().map,"the pad's journal map turns the map cursor on")
    check(published("DPAD_DOWN") and published("DPAD_RIGHT") and published("A","B") and not published("DPAD_UP","B") and not published("A"),
        "on the map the bare d-pad and B + A are ours, the game's Jump under B and bare A are not")
    m.button("DPAD_DOWN")
    check((m.spoken[#m.spoken] or ""):find("^Quest targets"),"on the map Quest targets are in the pad's cycle: "..tostring(m.spoken[#m.spoken]))
    -- B + A on a quest walks toward its target, as Delete does.
    local acted=#m.acted
    m.route({reached=true,cost=40,destination={0,0,39}})
    m.button("A","B")
    check(#m.acted==acted+1 and m.acted[#m.acted].move,"B + A on a quest of the map walks toward it")
    -- The left stick pans the game's map: the map cursor follows its centre and says the place.
    onMap.mapLookat={20,0}; m.tick()
    check(near(m.nav.status().cursor[1],20) and near(m.nav.status().cursor[3],0),"the map cursor follows the game's centre cursor")
    for _=1,40 do m.tick() end
    check((m.spoken[#m.spoken] or ""):find("^Grat, Trader"),"resting on a marker says it: "..tostring(m.spoken[#m.spoken]))
    -- A step (B + a flick) moves the map cursor alone, and it stays until the game's map moves.
    m.button("FLICK_UP","B")
    for _=1,5 do m.tick() end
    check(near(m.nav.status().cursor[3],5),"B and a flick steps the map cursor 5 m, and it stays: "..m.nav.status().cursor[3])
    onMap.mapLookat={30,0}; m.tick()
    check(near(m.nav.status().cursor[1],30) and near(m.nav.status().cursor[3],0),"the next pan of the game's map takes the map cursor back")
    -- The pad's key list on the map names the game's buttons there, Y's list first among them.
    m.button("TRIGGERS")
    check((m.spoken[#m.spoken] or ""):find("Y, the game's waypoint list"),"the pad's key list on the map names Y: "..tostring(m.spoken[#m.spoken]))
    -- The waypoint list opened (the game's Y): the map cursor stands down.
    m.actor(field); m.tick()
    check(not m.nav.status().map,"with the map left the map cursor is off")
end
-- C moves the cursor, so Enter after it means the character's own ground, not the scanner's
-- object of before; Home goes to that object, so Enter uses it (review of #17, 2026-12-22).
do
    local g=fixture()
    g.key("PAGEDOWN"); check(g.nav.touched=="scanner" and g.nav.selected=="door","the door is selected")
    g.key("C"); g.key("RETURN")
    check(g.nav.touched=="spot" and g.acted[1] and g.acted[1].target==nil,"Enter after C leaves the door alone")
    g=fixture()
    g.key("PAGEDOWN"); g.key("C"); g.key("HOME"); g.key("RETURN")
    check(g.nav.touched=="scanner" and g.acted[1] and g.acted[1].target=="door","Enter after Home uses the object")
end
-- Enter on a place says that it arrived, as Delete does.
for _,keyName in ipairs({"DELETE","RETURN"}) do
    local g=fixture()
    g.items[#g.items+1]={id="way",name="Way",kind="exits",marker=true,position={9,0,0},visible=true}
    g.tick(1); g.nav.selected="way"; g.nav.touched="scanner"; g.key(keyName)
    g.actor({context="A/player",position={9,0,0},entity="player",name="Player",combat=false}); g.tick(0.1)
    check(g.spoken[#g.spoken]=="Arrived; the target is near",keyName.." says the arrival: "..tostring(g.spoken[#g.spoken]))
end
-- One saved key that clashes goes back to its default and is said once; the others stay.
do
    local back,z=Keys.chord("BACKSPACE",1),Keys.chord("F9")
    local g=fixture(nil,{bindings={howFar={back},where={z}}})
    local function chord(id) for _,b in ipairs(g.nav.bindings) do if b.id==id then return b.chords[1] end end end
    check(chord("where")==z,"the key that clashes with nothing stays")
    check(chord("stopWalk")==back and chord("howFar")==Keys.chord("END"),"only the clashing one is back to its default")
    local said=0
    for _,s in ipairs(g.spoken) do if s:find('The key for "How far to the target" clashed',1,true) then said=said+1 end end
    check(said==1 and g.saved().bindings.howFar==nil and g.saved().bindings.where[1]==z,"said once and saved: "..said)
    -- Two keys the player swapped clash with each other's defaults only one at a time.
    local kept,dropped=Keys.restore({howFar={Keys.chord("K")},position={Keys.chord("END")}})
    check(#dropped==0 and kept.howFar and kept.position,"a swap is kept")
end
-- The landing stays under the cursor when the jump is the player's, though the cursor had come
-- along with the walk to the edge (review of #19, 2026-12-22).
for _,case in ipairs({"off","refused"}) do
    local used
    local g=fixture({action=function() return false end,review=function() end,
        useAtPoint=function(_,_,done) used=done; return true end})
    g.host.cameraTo=function() return true end
    g.nav.config.autoJump=case~="off"
    local far={id="trigger/gap",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",position={0,0,40},visible=true}
    g.items[#g.items+1]={id="questrow/gap",questRow=true,questId="G",name="Gap Quest",objective="Cross",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,40},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    g.host.path=function() return {reached=false} end
    g.host.jumpToward=function() return {takeoff={0,0,12},landing={0,0.5,17},gap=5,walk={reached=true,cost=12,nodes={{0,0,6},{0,0,12}},destination={0,0,12}}} end
    g.tick(1); g.key("PAGEDOWN",2); g.key("RETURN")
    for z=2,12,2 do g.actor({context="A/player",position={0,0,z},entity="player",name="Player",combat=false}); g.tick(0.1) end
    if case=="refused" then for _=1,3 do g.tick(0.1) end; used(false,"Target is too far!") end
    g.actor({context="A/player",position={0,0,12.1},entity="player",name="Player",combat=false}); g.tick(0.1); g.tick(0.1)
    check(math.abs(g.nav.cursor[3]-17)<0.01,case..": the cursor stays on the landing: "..g.nav.cursor[3])
end
-- A walk in stages toward someone out of sight by the end of a stage goes on to where they were,
-- not to the cursor that came along with the character (review of #19, 2026-12-22).
do
    local g=fixture()
    g.host.cameraTo=function() return true end
    local seen=true
    g.items[#g.items+1]={id="ann",entity="ann",name="Ann",kind="neutrals",position={0,0,100},visible=true}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id=="ann" then return {id="ann",entity="ann",name="Ann",position={0,0,100},visible=seen} end return resolve(id) end
    g.host.path=function(from,to)
        local d=math.sqrt((to[1]-from[1])^2+(to[3]-from[3])^2)
        if d>45 then return {reached=false} end
        return {reached=true,cost=d,destination={to[1],to[2],to[3]},nodes={{from[1],0,from[3]},{to[1],0,to[3]}}}
    end
    g.tick(1); g.nav.cursor={0,0,100}; g.key("DELETE")
    local first=g.acted[#g.acted]
    check(first and first.position[3]>10,"the first stage is walked: "..tostring(g.spoken[#g.spoken]))
    seen=false
    for z=5,first.position[3],5 do g.actor({context="A/player",position={0,0,z},entity="player",name="Player",combat=false}); g.tick(0.1) end
    g.actor({context="A/player",position={0,0,first.position[3]},entity="player",name="Player",combat=false}); g.tick(0.1); g.tick(0.1)
    check(g.acted[#g.acted].position[3]>first.position[3]+10,"the next stage goes on toward them: "..g.acted[#g.acted].position[3]..", "..tostring(g.spoken[#g.spoken]))
end
print("World navigation: "..checks.." cursor, floor, scanner, action, audio and binding checks passed")
