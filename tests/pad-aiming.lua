-- Aiming on the pad, where the world layer and the combat module meet: both real modules over one
-- small model of the game. The model's hover follows a11y-combat-host (setAim, aim, aimPoint,
-- aimArea, hover, click): who the game's own A would act on.
local root=assert(arg[1]); local function module(name) return assert(loadfile(root.."/lua/"..name..".lua"))() end
local Keys,Core,Audio,Field,Combat=module("a11y-world-keys"),module("a11y-world"),module("a11y-world-audio"),module("a11y-world-field"),module("a11y-combat")
local checks=0
local function check(ok,message) checks=checks+1; assert(ok,message) end
local function copy(t) local o={}; for k,v in pairs(t) do o[k]=v end; return o end

local function rig(options)
    options=options or {}
    local r={clock=0,pad=true,taps={},said={},area=options.area,ground=options.ground}
    local aim,isPoint,scannerAims,padArea=nil,false,false,nil
    local function set(target,point) aim,isPoint=target,target~=nil and point==true end
    function r.hover() if aim==nil then return "game" elseif isPoint then return "point" end; return aim end
    local function click(target,done)
        if r.pad and not scannerAims then return false,"On the pad, A uses the readied action" end
        r.taps[#r.taps+1]=target; if done then done(true) end; return true
    end
    local function speak(text) r.said[#r.said+1]=text end
    local function text(_,fallback) return fallback end
    local function format(_,fallback,...) return string.format(fallback,...) end
    local function time() return r.clock end
    -- What the game previews: whoever is hovered, else its selector's own spot (r.elsewhere).
    local good={canExecute=true,hit=85,info={},advantages={},disadvantages={},modifiers={}}
    r.elsewhere={canExecute=false,info={"Not reachable"},advantages={},disadvantages={},modifiers={}}
    local function preview() return (aim~=nil or r.armed) and good or r.elsewhere end
    local state={inCombat=false,acting={},actor={id="player",name="Tav",entity="player",health={hp=20,max=30}},
        resources={action=1,bonus=1,reaction=1,movement=9}}
    local combat=Combat.new({time=time,translate=text,format=format,speak=speak,state=function() return state end,
        order=function() return {} end,armed=function() return r.armed end,preview=preview,
        previewMatches=function(entity,spell) return aim==entity and not r.waits,spell,aim end,
        walkPreviewMatches=function(point) return true,"MoveTo",point end,
        aimReadings=function() return {preview=preview()} end,
        padAims=function(on) scannerAims=on==true end,
        aim=function(entity)
            if not r.pad or scannerAims then set(entity,false) elseif aim~=nil and not isPoint then set(nil) end
        end,
        aimArea=function(point)
            if r.pad then
                if point and not scannerAims then return false end
                if point then padArea=copy(point); set(padArea,true); return true end
                if padArea and aim==padArea then set(nil) end
                padArea=nil; return true
            end
            if point then set(copy(point),true) elseif isPoint then set(nil) end
            return true
        end,
        hover=function(entity) if entity and (not r.pad or scannerAims) then set(entity,false) end end,
        useOn=click,useAt=click,cancel=function() r.armed=nil; return true end,previewWalk=function() end,
        logSince=function() return 0,{},{} end,logLines=function() return {} end,worldActive=function() return true end,
        party=function() end,position=function() return {0,0,0} end,previewFrom=function() end,logAim=function() end,
        areaKind=function() return r.area end,groundOnly=function() return r.ground==true end,
        caught=function() return {} end,watchArea=function(want,done) if want and done then done({}) end; return want~=nil end})
    local items={{id="gale",entity="gale",name="Gale",kind=options.kind or "allies",position={0,0,6},visible=true},
        {id="chest",entity="chest",name="Chest",kind="containers",position={0,0,20},visible=true},
        {id="player",entity="player",name="Tav",kind="allies",party=true,position={0,0,0},visible=true},
        {id="imp",entity="imp",name="Imp",kind="enemies",position={0,0,10},visible=true}}
    r.items=items
    local queue,chords,context={},{},nil
    local serial,pressed=1,nil
    local actor={context="A/player",position={0,0,0},entity="player",id="player",name="Tav",combat=false,plain=true,
        keyboard=false,selectable=0,yaw=0,selector={0,1.6,0}}
    local host={time=time,context=function() return not r.screen and actor or nil end,diagnostic=function() end,translate=text,format=format,speak=speak,
        plural=function(count,_,word) return count.." "..word end,loadConfig=function() return {confirmBattle=false} end,saveConfig=function() end,
        publish=function() end,release=function() end,poll=function() end,held=function() return r.held or {} end,
        padPublish=function(c,list) context,chords=c,list end,padRelease=function() context=nil; queue={} end,
        padPoll=function() local e=table.remove(queue,1); if e then return e[1],e[2] end end,
        padEnabled=function() end,padTap=function() return true end,padNavPress=function() return serial,pressed end,
        scan=function() return items end,sightReady=function() return true end,
        surface=function(p) return {p[1],0,p[3]} end,heights=function() return {0} end,trace=function(_,b) return copy(b) end,
        path=function() return {reached=true,cost=4,straight=true} end,
        resolve=function(id) for _,i in ipairs(items) do if i.id==id then return i end end end,
        act=function() return true end,place=function() return "Place" end,description=function(i) return i.name end,
        cue=function() return true end,loop=function() return true end,audioActive=function() end,stopAudio=function() end,tone=function() end,
        keepNorth=function() end,
        aimPoint=function(point) if point or isPoint then set(point,point~=nil) end end}
    local nav=Core.new(host,Keys,Audio,combat,Field); r.nav,r.combat=nav,combat
    function r.run(count) for _=1,count or 1 do r.clock=r.clock+0.05; combat.tick(); nav.tick() end end
    function r.set(fields)
        actor=copy(actor); for k,v in pairs(fields) do if v==false then actor[k]=nil else actor[k]=v end end
        if fields.combat then state.inCombat=true; state.myTurn=true; state.acting={"Tav"} end
        if fields.armed~=nil then
            r.armed=fields.armed and {key=fields.armed,name=fields.armed,spell=fields.armed} or nil
            actor.plain=not fields.armed
        end
        r.run(10)
    end
    -- Set as it is, false too (set takes false for nil).
    function r.actor(fields) actor=copy(actor); for k,v in pairs(fields) do actor[k]=v end end
    function r.button(button,modifier) queue[#queue+1]={context,Keys.padChord(button,modifier)}; r.run(2) end
    function r.ours(button) for _,c in ipairs(chords) do if c==Keys.padChord(button) then return true end end; return false end
    -- The game's own d-pad: the press, and its new target a few frames later.
    function r.gamePress(button,target) serial,pressed=serial+1,button; r.run(2); r.set({target=target}) end
    function r.stick(z) actor=copy(actor); actor.stick=true; actor.selector={0,1.6,z}; r.run(3) end
    function r.rest(z) actor=copy(actor); actor.stick=nil; actor.selector={0,1.6,z}; r.run(20) end
    function r.glide(from,to) for z=from,to,from<to and 1 or -1 do r.stick(z) end; r.rest(to) end
    -- The scanner, on everything, stepped to this object.
    function r.scan(id) nav.category=1; for _=1,6 do r.button("DPAD_RIGHT"); if nav.selected==id then return end end; error("not scanned: "..id) end
    function r.mark() r.from=#r.said end
    function r.heard() return table.concat(r.said,"|",(r.from or 0)+1) end
    r.run(10); r.mark(); return r
end

-- The game's own A acts on what was said last, by the scanner or the stick.
do
    local r=rig(); r.set({armed="Guidance"}); r.scan("gale")
    check(r.hover()=="gale" and not r.ours("A"),"the scanner's object is the target, A the game's")
    r.glide(1,10); check(r.hover()=="imp","then whoever the stick rests on: "..r.hover())
    r.glide(9,0); check(r.heard():find("Tav",1,true) and r.hover()=="player","also the character itself, out of a fight: "..r.hover())
end
-- Stepped to first, the action readied after: one A aims and uses it.
do
    local r=rig(); r.scan("gale"); r.set({armed="Guidance"})
    check(r.hover()=="game" and r.ours("A"),"readied after the step, A is the layer's")
    r.mark(); r.button("A"); r.run(20)
    check(r.taps[1]=="gale" and #r.taps==1 and not r.heard():find("No target",1,true),"A uses it on the scanner's object, once: "..r.heard())
end
-- An attack with nothing readied is judged by the enemy's own preview, not the selector's spot.
do
    local r=rig({kind="enemies"}); r.set({combat=true}); r.scan("gale"); r.mark(); r.button("A"); r.run(30)
    check(r.taps[1]=="gale" and not r.heard():find("Not reachable",1,true),"the scanner's enemy is attacked: "..r.heard())
    r=rig({kind="enemies"}); r.set({combat=true}); r.glide(1,6); check(r.ours("A"),"at rest on an enemy A is the layer's")
    r.mark(); r.button("A"); r.run(30); check(r.taps[1]=="gale","and attacks: "..r.heard())
    -- Readied and cancelled between, with no target of the game's for it.
    r=rig({kind="enemies"}); r.set({combat=true}); r.scan("gale"); r.set({armed="Revivify"}); r.set({armed=false})
    r.mark(); r.button("A"); r.run(30); check(r.taps[1]=="gale","also after an action readied and cancelled: "..r.heard())
end
-- An area or a jump goes where the game's selector is, a scanner step before or not.
for _,kind in ipairs({"area","ground"}) do
    local r=rig(kind=="area" and {area="radius"} or {ground=true}); r.set({combat=true,armed="Fireball"}); r.scan("gale")
    r.glide(7,14); check(r.hover()=="game",kind..": at rest the game's selector aims: "..r.hover())
    r.stick(15); check(r.hover()=="game",kind..": and goes on with the stick")
end
-- A cone at the scanner's enemy outlasts the stepped cell given back.
do
    local r=rig({kind="enemies",area="zone"}); r.set({combat=true,armed="Thunderwave"}); r.button("FLICK_UP","B"); r.run(20)
    r.scan("gale"); r.stick(1); check(r.combat.scannerAims() and r.hover()=="point","the cone stays aimed: "..r.hover())
end
-- The game's target cycle: what it picks by itself beside the scanner's aim is not said, a press is.
do
    local r=rig({kind="enemies"}); r.nav.config.padLayout="chords"
    r.set({combat=true,armed="Fire Bolt",selectable=2,target="gale"}); r.button("DPAD_DOWN","B"); r.run(20)
    local held=r.hover(); check(held~="game","the scanner under B aims")
    r.mark(); r.set({target="imp"}); check(r.heard()=="" and r.hover()==held,"a target of the game's own choice changes nothing: "..r.heard())
    r.gamePress("DPadLeft","gale"); check(r.heard():find("Gale",1,true) and r.hover()=="game","one pressed for is said and aimed at by the game: "..r.heard())
end
-- Round to the game's targets, the scanner is back in the list it was in.
do
    local r=rig({kind="enemies"}); r.set({combat=true,armed="Fire Bolt",selectable=1,target="gale"}); r.nav.category=4
    r.button("DPAD_DOWN"); local first=r.nav.category
    for _=1,16 do if r.nav.padReview then r.button("DPAD_DOWN") end end
    check(r.nav.padReview==nil and r.nav.category==4,"the targets again, and the list from before: "..tostring(r.nav.category))
    r.button("DPAD_DOWN"); check(r.nav.padReview and r.nav.category<first,"and on from the first list: "..r.nav.category)
end
-- A refused A, then another scanner step: with the action gone, A is for that object.
do
    local r=rig(); r.set({armed="Guidance"}); r.scan("gale"); r.set({confirm=true}); r.set({confirm=false}); r.button("DPAD_RIGHT")
    r.set({armed=false}); check(r.nav.touched=="scanner" and r.ours("A"),"A goes to the scanner's object")
end
-- The cursor is where the game's own pick is, not under the camera's look-at point: read in the game
-- 2027-01-01, look-at 382.25/34.62/-33.25, the game's point 382.25/33.03/-31.25; over Wyll, Wyll.
do
    local r=rig(); r.set({armed="Guidance"})
    r.stick(3); r.set({stick=false,selector={0,1.6,3},pick={at={0,0,5}}}); r.run(20)
    check(r.nav.status().cursor[3]==5 and r.hover()=="game","on the floor, the point the game aims at: "..r.nav.status().cursor[3])
    r.set({stick=true,pick={at={0,0,6},entity="gale"}}); r.set({stick=false}); r.run(20)
    check(r.hover()=="gale" and r.nav.status().cursor[3]==6,"on someone, them: "..r.hover())
    -- No pick for a moment (the character walking): the cursor stays.
    r.set({stick=true,pick={at={0,0,5}}}); r.set({stick=false}); r.actor({pick=false}); r.run(20)
    check(r.nav.status().cursor[3]==5,"without a pick the cursor stays: "..r.nav.status().cursor[3])
    -- Two at one spot: the one the game has, not the nearer.
    r.items[4].position={0.1,0,8}; r.items[2].position={0,0,8}; r.nav.refresh()
    r.set({stick=true,pick={at={0,0,8},entity="imp"}}); r.set({stick=false}); r.run(20)
    check(r.hover()=="imp","of two at one place the game's: "..r.hover())
end
do
    local r=rig({area="zone",kind="enemies"}); r.set({combat=true,armed="Cleave"})
    r.set({stick=true,selector={0,1.6,6},pick={at={0,0,6},point={0,0,8},entity="gale"}}); r.set({stick=false}); r.run(20)
    check(r.nav.status().cursor[3]==8,"a cone goes to the floor the game aims at, past the one there: "..r.nav.status().cursor[3])
end
-- The radial opened after the scanner step: for that while there is no world at all.
do
    local r=rig(); r.scan("gale"); r.screen=true; r.run(10); r.screen=nil; r.set({armed="Guidance",radials=true}); r.set({radials=false})
    check(r.ours("A"),"back from the radial with an action readied, A is for the scanner's object"); r.button("A"); r.run(20)
    check(r.taps[1]=="gale" and #r.taps==1,"and uses it there: "..tostring(r.taps[1]))
    r=rig(); r.scan("gale"); r.screen=true; r.run(10); r.screen=nil; r.run(10)
    check(not r.ours("A"),"back with nothing readied, A is the game's")
end
-- To the keyboard: nothing of the pad's aim is left.
do
    local r=rig(); r.set({armed="Guidance"}); r.scan("gale"); r.pad=false; r.set({keyboard=true})
    check(r.hover()=="game" and not r.combat.scannerAims(),"the pad's aim ends with the pad: "..r.hover())
end
-- The stick off an enemy while its attack still waits for the preview: no attack, no wrong refusal.
do
    local r=rig({kind="enemies"}); r.set({combat=true}); r.glide(1,6); r.mark()
    r.waits=true; r.button("A"); check(r.combat.attackPending~=nil and r.hover()=="gale","the preview is waited for, on the enemy")
    r.stick(7); r.waits=nil; r.run(30)
    check(#r.taps==0 and r.hover()=="game" and not r.heard():find("On the pad",1,true),"the attack is let go with the stick: "..r.heard())
end
print("Pad aiming: "..checks.." checks of the world layer and the combat module together passed")
