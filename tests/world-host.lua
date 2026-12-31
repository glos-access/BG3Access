local root=assert(arg[1]); local checks=0
_P=function() end
local function check(ok,message) checks=checks+1; assert(ok,message) end
local function module(name) return assert(loadfile(root.."/lua/"..name..".lua"))() end
local now=1000; local keyboard=true
local function node(kind,props,children) return {Type=kind,props=props or {},children=children or {}} end
local popup=node("ls.ContextMenu",{IsOpen=false,HasItems=false})
local contextWidget=node("ls.UIWidget",{Name="WorldContextMenu",IsVisible=true},
    {node("ls.LSEntityObject",{Name="WorldContextEntity",ContextMenu=popup})})
local hud={}
for _,name in ipairs({"HudIndicator","OverheadInfo","Minimap","TurnModeInfo","TargetInfo","CombatLog",
    "CombatantsOverlay","WorldTooltips","HotBar","PlayerPortraits","AlwaysOnTopOverlay","CursorText",
    "PassiveRoll","Overlay","NotificationWidget","DragAndDropPreview","ScreenFade","ScreenFade","CrossplayOverlay"}) do
    hud[#hud+1]=node("ls.UIWidget",{Name=name,IsVisible=true})
end
hud[#hud+1]=contextWidget
local canvas=node("Canvas",{},hud)
local inputContext,inputChords,inputQueue,spoken=nil,{}, {},{}
local entities={}; local requests,reads,actions,files,reports={},{},{},{},{}
local function entity(id,p,components)
    local e={Uuid={EntityUuid=id},Transform={Transform={Translate=p}},Level={LevelName="A"},
        ClientCharacter={Flags="Active"},_components=components or {}}
    function e:GetAllComponentNames() local out={}; for k in pairs(self._components) do out[#out+1]=k end; return out end
    entities[id]=e; return e
end
local player=entity("player",{0,0,0},{["ecl::Character"]=true})
player.ServerCharacter={UserID=65537}; player.ActionResources={Resources={movement={{Amount=9}}}}
local item=entity("item",{0,0,2},{["ecl::Item"]=true,UseAction=true})
-- Set dressing: an item with no use action that cannot be moved, as a sighted player cannot act on it.
local scenery=entity("scenery",{0,0,3},{["ecl::Item"]=true})
local upper=entity("upper",{0,6,0},{["ecl::Character"]=true,["esv::Character"]=true})
local hidden=entity("hidden",{0,0,1},{["ecl::Item"]=true})
local door=entity("door",{1,0,0},{["ecl::Item"]=true,["eoc::item::DoorComponent"]=true,Door=true,["eoc::lock::LockComponent"]=true})
local openDoor=entity("openDoor",{2,0,0},{["ecl::Item"]=true,["eoc::item::DoorComponent"]=true,Door=true})
local chest=entity("chest",{1,0,1},{["ecl::Item"]=true,InventoryOwner=true})
local looted=entity("looted",{1,0,2},{["ecl::Item"]=true,InventoryOwner=true,HasOpened=true})
-- Bodies: one with no inventory at all (nothing to search), one never searched.
local bareBody=entity("bareBody",{2,0,2},{["ecl::Character"]=true}); bareBody.Death={}
local lootBody=entity("lootBody",{2,0,3},{["ecl::Character"]=true,["esv::Character"]=true,InventoryOwner=true}); lootBody.Death={}
player.SightData={SightUuid="player-sight",Sight=18.5}
player.ServerViewshedParticipant={CanSee={}}
player.SightEntityViewshed={Viewshed={"item-sight","scenery-sight","upper-sight","removed-sight","door-sight","openDoor-sight","chest-sight","looted-sight","bareBody-sight","lootBody-sight"}}
local aggregate={ServerSightAggregatedData={Entities={
    ["item-sight"]={Entity=item,EntityUuid="item",IsCharacter=false},
    ["scenery-sight"]={Entity=scenery,EntityUuid="scenery",IsCharacter=false},
    ["upper-sight"]={Entity=upper,EntityUuid="upper",IsCharacter=true},
    ["hidden-sight"]={Entity=hidden,EntityUuid="hidden",IsCharacter=false},
    ["door-sight"]={Entity=door,EntityUuid="door",IsCharacter=false},
    ["openDoor-sight"]={Entity=openDoor,EntityUuid="openDoor",IsCharacter=false},
    ["chest-sight"]={Entity=chest,EntityUuid="chest",IsCharacter=false},
    ["looted-sight"]={Entity=looted,EntityUuid="looted",IsCharacter=false},
    ["bareBody-sight"]={Entity=bareBody,EntityUuid="bareBody",IsCharacter=false},
    ["lootBody-sight"]={Entity=lootBody,EntityUuid="lootBody",IsCharacter=false}}}}
local path={InUse=true,DestinationReached=true,Nodes={{Position={0,0,2}}}}
local released=0; local throwPath=false; local failPath=false
local rayBlocked,rayFail,rayCalls=false,false,0
local rayTransparent,rayFloor,rayOpaqueBehind=false,false,false
local fire=false
-- What the layer remembers lives in the save, through the knowledge module (a11y-knowledge).
_G.Knowledge=module("a11y-knowledge")
local function savedLater(path)
    for _,entry in ipairs(_G.Knowledge.unsent()) do
        local same=#entry.path==#path
        for i=1,#path do same=same and entry.path[i]==path[i] end
        if same then return true end
    end
end
Ext={
    Utils={MonotonicTime=function() return now end,PrintWarning=function() end},
    Entity={Get=function(id) reads[#reads+1]=id; return entities[id] end,
        GetAllEntitiesWithComponent=function(kind)
            if kind=="Avatar" then return avatars or {} end
            return kind=="ServerSightAggregatedData" and {aggregate} or {}
        end},
    StaticData={GetAll=function() return {"movement"} end,Get=function() return {Name="Movement"} end},
    IO={LoadFile=function(name) files[#files+1]=name; if name:find(".wav",1,true) then return "wav" end end,
        SaveFile=function(name,data) reports[name]=data end},
    Json={Stringify=function(t) return t end,Parse=function(t) return t end},
    Net={PostMessageToServer=function(channel,request) requests[#requests+1]=request end},
    ClientUI={GetRoot=function() return canvas end},
    Navigation={CanOwnInput=function() return keyboard end,
        SetInputContext=function(context,chords) inputContext=context; inputChords=chords end,
        ResetInput=function() inputContext=nil; inputChords={}; inputQueue={} end,
        SetAudioActive=function() end,StopAudio=function() end,SetTone=function() end,PlayCue=function() return true end,
        SetLoopCue=function() return true end,GetAudioStatus=function() return true,0 end,
        PollInput=function() local event=table.remove(inputQueue,1); if event then return table.unpack(event) end end,
        GetHeldInput=function() return {} end,
        SampleSurface=function(p)
            local y=p[2]>3 and 6 or 0
            local key=math.abs(p[1])>30 and "3:100:100" or p[3]>2 and "3:0:99" or (y==6 and "4:0:0" or "3:0:0")
            return {p[1],y,p[3]},key,fire and "Fire" or "None","None"
        end,
        GetSurfaceTemplates=function() return {{SurfaceType="Fire",DisplayName={Handle="fire"},Description={Handle="burning"}}} end,
        ActAt=function(...) actions[#actions+1]={...}; return true end},
    Level={GetHeightsAt=function() return {0,6} end,BeginPathfindingImmediate=function()
            path.Target=nil; path.CanUseLadders=false; path.CloseEnoughMin=0.5; path.CloseEnoughMax=3.5; return path end,
        RaycastAll=function(from,to,physics,include,exclude)
            rayCalls=rayCalls+1
            check(physics==5 and include==0xC10 and exclude==0,"visibility rays retain all scenery, item and floor hits for classification")
            if rayFail then error("physics unavailable") end
            local hits={Positions={},Normals={},PhysicsGroup={}}
            if rayBlocked then
                hits.Positions[1]=to; hits.Normals[1]=rayFloor and {0,1,0} or {1,0,0}
                hits.PhysicsGroup[1]=rayTransparent and "PhysicsGroupFlags(Scenery,CanSeeThrough2)" or "PhysicsGroupFlags(Scenery)"
            end
            if rayOpaqueBehind then
                hits.Positions[2]=to; hits.Normals[2]={1,0,0}; hits.PhysicsGroup[2]="PhysicsGroupFlags(Scenery)"
            end
            return hits
        end,
        FindPath=function() if throwPath then error("path error") end; return not failPath end,
        ReleasePath=function(p) check(p==path,"release exact path allocation"); released=released+1 end},
    Loca={GetTranslatedString=function(handle) return "Localized "..handle end},
}
_G.Nav={me=function() return player end,positionOf=function(e) return e.Transform.Transform.Translate end,
    nameOf=function(e) return e.Uuid.EntityUuid end,
    -- Every entity the game has loaded carries its level; one still streaming in has none yet.
    compSet=function(e)
        local set={}; for k,v in pairs(e._components) do set[k]=v end
        if not e._loading then set["ls::LevelComponent"]=true end
        return set
    end,
    contentsOf=function(e) return e==looted and {} or {{name="loot"}} end,
    say=function(text) spoken[#spoken+1]=text end,placeOf=function() return "Localized place" end,levelName=function() return "Localized level" end}
_G.A11y=module("a11y-menu")
_G.A11y.props=function(object) return object.props end
_G.A11y.kids=function(object) return object.children,#object.children end
_G.A11y.realType=function(object) return object.Type end
_G.A11y.splitToString=function(kind) return kind,"" end
_G.A11y.unmarkup=function(t) return t end
_G.Lang={t=function(key, fallback) return fallback or key end,
    f=function(_, fallback, ...) return string.format(fallback, ...) end,lang="en"}
_G.Pad=module("a11y-pad")
_G.GraphUI={owns=function() return false end}
-- Shadowheart's rune in the Dead Thrall: a story item inside a body's inventory.
local rune=entity("rune",{2,0,3},{["ecl::Item"]=true})
lootBody.InventoryOwner={Inventories={{InventoryContainer={Items={[0]={Item=rune}}}}}}
Osi={IsEnemy=function(_,id) return id=="upper" and 1 or 0 end,IsAlly=function() return 0 end,
    IsOpened=function(id) return id=="openDoor" and 1 or 0 end,IsLocked=function(id) return id=="door" and 1 or 0 end,
    IsDead=function(id) return (id=="lootBody" or id=="bareBody") and 1 or 0 end,
    IsStoryItem=function(id) return id=="rune" and 1 or 0 end}
local Server=module("a11y-world-server")
-- Each check below changes the world between two answers in the same instant, so each asks a
-- fresh party sight; sharing one between askers is checked on its own further down.
local function snap(...) Server.forgetShared(); return Server.snapshot(...) end
local snapshot=snap(player,65536,1)
check(snapshot and snapshot.entities.upper=="enemies" and snapshot.entities.item=="visible","server maps observer sight GUIDs to actual visible entities and relations")
check(not snapshot.entities.hidden and snapshot.tiles==nil,"server sends visible entities only, no ground tiles")
-- Whom the game never shows (a11y-shown) the server does not send: the scanner must not give an
-- ambush away (2026-11-30).
_G.Shown=module("a11y-shown")
for state,value in pairs({StatusContainer={Statuses={SNEAKING_HANDLE="SNEAKING"}},Invisibility={},Ambushing=true,OffStage=true}) do
    upper[state]=value
    local without=snap(player,65536,1)
    check(without and not without.entities.upper and without.entities.item=="visible","an enemy the game hides ("..state..") is left out of sight")
    upper[state]=nil
end
check(snap(player,65536,1).entities.upper=="enemies","and is back once the game shows them")
-- What the party sees, not only the controlled character (2026-12-08): a companion's viewshed on
-- the same level adds to the snapshot, one on another level does not, and the hiding rules hold
-- for it all.
local companion=entity("companion",{60,0,0},{["ecl::Character"]=true})
companion.SightEntityViewshed={Viewshed={"companionSees-sight"}}
local wanderer=entity("wanderer",{90,0,0},{["ecl::Character"]=true}); wanderer.Level={LevelName="B"}
wanderer.SightEntityViewshed={Viewshed={"wandererSees-sight"}}
aggregate.ServerSightAggregatedData.Entities["companionSees-sight"]={Entity=entity("companionSees",{70,0,0},{["ecl::Item"]=true})}
aggregate.ServerSightAggregatedData.Entities["wandererSees-sight"]={Entity=entity("wandererSees",{95,0,0},{["ecl::Item"]=true})}
Osi.DB_PartyMembers={Get=function() return {{"player"},{"companion"},{"wanderer"}} end}
local shared=snap(player,65536,1)
check(shared and shared.entities.companionSees=="visible" and shared.entities.item=="visible",
    "a companion's sight on this level joins the controlled character's")
check(not shared.entities.wandererSees,"a party member on another level adds nothing")
-- No level to read (a level change): two unknown levels are not one, so no companion is merged.
local playerLevel,companionLevel=player.Level,companion.Level
player.Level=nil; companion.Level=nil
local unknown=snap(player,65536,1)
check(unknown and unknown.entities.item=="visible" and not unknown.entities.companionSees,
    "with no level to read, the controlled character's own sight stands alone")
player.Level,companion.Level=playerLevel,companionLevel
Osi.DB_PartyMembers=nil
check(snapshot.states.lootBody and snapshot.states.lootBody.storyInside and not snapshot.states.lootBody.story
    and snapshot.entities.lootBody=="corpses","server marks a body holding a story item with the game's own flag")
check(not snapshot.states.bareBody and not (snapshot.states.chest and snapshot.states.chest.storyInside),
    "bodies and containers without a story item carry no mark")
check(not snap(player,131072,1),"another peer's controlled character cannot be queried")
check(not snap(player,65538,1),"another explicit player slot cannot query this character")
check(snap(player,65537,1),"the owning player slot can query its character")
check(not snap(player,0xffff0000,1),"unassigned network user is rejected")
check(snapshot.sightRange==18.5,"the observer's sight range rides along for the client's bounded physics check")
-- One party, one answer (multiplayer, 2026-12-19): a second player asking within SHARE_MS gets
-- the party's sight without the server reading it again; who is an enemy is asked of each
-- asker; an object's reading goes to each player once.
-- The extender's objects live only for the call that fetched them (bg3se Docs/API.md, "Object
-- Scopes"): here the aggregate and the viewsheds die when each answer ends, as in the game,
-- so a shared sight that kept them would read dead objects (review of the multiplayer branch,
-- 2026-12-20).
do
    local generation=0
    local function scoped(t)
        local born=generation
        local function alive() if born~=generation then error("userdata expired") end end
        return setmetatable({},{__index=function(_,k) alive(); return t[k] end,
            __pairs=function() alive(); return next,t,nil end})
    end
    local function viewshedOf(list) return setmetatable({},{__index=function(_,k) if k=="Viewshed" then return scoped(list) end end}) end
    local function ask(...) local out,why=Server.snapshot(...); generation=generation+1; return out,why end
    local getAll=Ext.Entity.GetAllEntitiesWithComponent
    local aggregateReads=0
    Ext.Entity.GetAllEntitiesWithComponent=function(kind)
        if kind=="ServerSightAggregatedData" then
            aggregateReads=aggregateReads+1
            return {{ServerSightAggregatedData={Entities=scoped(aggregate.ServerSightAggregatedData.Entities)}}}
        end
        return getAll(kind)
    end
    local playerSight=player.SightEntityViewshed
    player.SightEntityViewshed=viewshedOf(playerSight.Viewshed)
    local guest=entity("guest",{0,0,0},{["ecl::Character"]=true})
    guest.ServerCharacter={UserID=131073}; guest.SightEntityViewshed=viewshedOf({"upper-sight","item-sight"})
    Osi.DB_PartyMembers={Get=function() return {{"player"},{"guest"}} end}
    local isEnemy=Osi.IsEnemy
    Osi.IsEnemy=function(asker,id) return asker=="player" and id=="upper" and 1 or 0 end
    Server.forgetShared()
    local first=ask(player,65536,1)
    local second=ask(guest,131072,1)
    check(aggregateReads==1,"a second player's question within the shared time reads the party's sight no second time")
    check(second and second.entities.upper and second.entities.item=="visible" and second.entities.door=="visible",
        "a second player within the shared time gets the party's sight, read from plain data, not from expired objects")
    check(first.entities.upper=="enemies" and second.entities.upper=="neutrals","who is an enemy is asked of each asker")
    -- Whom the game hides stays hidden from both. The harder way there: the first answer is cut at
    -- 4096 things and never reaches them, so the second asker is the first to need the entity,
    -- which the shared sight no longer holds.
    do
        local seenBy,sights=player.SightEntityViewshed,aggregate.ServerSightAggregatedData.Entities
        upper.StatusContainer={Statuses={SNEAKING_HANDLE="SNEAKING"}}
        Server.forgetShared()
        local one,two=ask(player,65536,1),ask(guest,131072,1)
        check(not one.entities.upper and not two.entities.upper and two.entities.item=="visible","one who sneaks is left out for every asker")
        local crowd={}
        for i=1,4096 do
            crowd[i]="crowd"..i.."-sight"
            sights[crowd[i]]={Entity=entity("crowd"..i,{1,0,1},{["ecl::Item"]=true})}
        end
        player.SightEntityViewshed=viewshedOf(crowd)
        Server.forgetShared()
        one,two=ask(player,65536,1),ask(guest,131072,1)
        check(one.cut and not two.entities.upper and two.entities.item=="visible","also for the asker after a list that was cut")
        for i=1,4096 do sights[crowd[i]]=nil; entities["crowd"..i]=nil end
        player.SightEntityViewshed,upper.StatusContainer=seenBy,nil
        aggregateReads=1; Server.forgetShared(); ask(player,65536,1); aggregateReads=1
    end
    local refused,why=ask(guest,65536,1)
    check(not refused and why=="not the sender's character","the shared sight still answers only the asker's own character, and says why not")
    local before=now
    now=now+Server.SHARE_MS
    ask(player,65536,2)
    check(aggregateReads==2,"after the shared time the party's sight is read again")
    item.ServerItem={Flags="ServerItemFlags(CanUse)"}
    Server.forgetShared()
    local mine=ask(player,65536,3)
    local theirs=ask(guest,131072,3)
    local again=ask(player,65536,4)
    check(mine.states.item.reading and theirs.states.item.reading and not again.states.item,
        "an object's reading goes to each player once, not only to the first who saw it")
    -- Kept per level: a level left and entered again sends the reading once more, and what was
    -- shared of a level no asker stands on any more is dropped once it is old.
    now=now+Server.SHARE_MS
    player.Level={LevelName="B"}; ask(player,65536,5); player.Level={LevelName="A"}
    check(not Server.shared.A and Server.shared.B,"an old shared sight of another level is dropped")
    now=now+Server.SHARE_MS
    check(ask(player,65536,6).states.item.reading,"a level entered again sends an object's reading again")
    -- No clock: no sharing, rather than a sight shared for ever.
    local utils=Ext.Utils
    Ext.Utils={PrintWarning=function() end}
    Server.forgetShared(); local reads=aggregateReads
    ask(player,65536,7); ask(guest,131072,7)
    check(aggregateReads==reads+2 and next(Server.shared)==nil,"without a clock every question reads the party's sight itself")
    Ext.Utils=utils
    item.ServerItem=nil; Server.forgetShared()
    player.SightEntityViewshed=playerSight; Osi.DB_PartyMembers=nil
    Osi.IsEnemy=isEnemy; Ext.Entity.GetAllEntitiesWithComponent=getAll; entities.guest=nil; now=before
end
-- Every sight question is answered (review of the multiplayer branch, 2026-12-20): a refusal and
-- a failure go back with the question's sequence and the reason, and no entities.
do
    local handler,posted=nil,{}
    local events,net=Ext.Events,Ext.Net
    Ext.Events={NetMessage={Subscribe=function(_,fn) handler=fn; return 7 end,Unsubscribe=function() end}}
    Ext.Net={PostMessageToUser=function(user,channel,body) posted[#posted+1]={user=user,body=body} end}
    Server.listen()
    handler({Channel=Server.channel,UserID=131072,Payload={actor="player",sequence=4}})
    local answer=posted[#posted]
    check(answer and answer.user==131072 and answer.body.sequence==4 and answer.body.actor=="player"
        and answer.body.refused=="not the sender's character" and answer.body.entities==nil,
        "a refused sight question is answered with its sequence and the reason")
    local snapshotFn=Server.snapshot
    Server.snapshot=function() error("boom") end
    local printError=Ext.Utils.PrintError; Ext.Utils.PrintError=function() end
    handler({Channel=Server.channel,UserID=65536,Payload={actor="player",sequence=5}})
    check(posted[#posted].body.sequence==5 and posted[#posted].body.refused=="error","a failed answer is still answered")
    Server.snapshot=snapshotFn; Ext.Utils.PrintError=printError
    Server.stop(); _G.A11Y_WORLD_SERVER=nil
    Ext.Events,Ext.Net=events,net
end
local Host=module("a11y-world-host"); local h=Host.new(); local actor=h.context()
do
    local graph=_G.GraphHost
    local ui={
        read=function(o,key) return o.props[key] end,
        class=function(o) return o.Type end,
        walk=function(widget,visit) for _,item in ipairs(widget.children) do visit(item) end end
    }
    _G.GraphHost={ui=function() return ui end}
    local owner={EntityUUID="player",OwnerPlayerId=1,PlayerCharacterProperties={}}
    local function summon(id)
        return {EntityUUID=id,CharacterType="Summon",Owner=owner,PlayerCharacterProperties={}}
    end
    local raven,hand,weapon=summon("raven"),summon("hand"),summon("weapon")
    local props=owner.PlayerCharacterProperties
    props.Followers={raven,{CharacterType="Follower"},hand}
    props.FollowersUnlinked={weapon}
    local current={PlayerId=1,SelectedCharacter=owner}
    local command={
        CanExecute=function(_,target) return target~=hand end,
        Execute=function(_,target) current.SelectedCharacter=target end
    }
    local portrait=node("ls.LSPortraitListItem",{OrderIndex=0,DataContext=node("ls.Character",owner)})
    local host=Host.new()
    host.portraits={DataContext={CurrentPlayer=current,SelectCharacter=command},children={portrait}}
    local function selected() return {id=current.SelectedCharacter.EntityUUID} end
    check(host.summonSlot(selected())==1 and host.cycleSummon(selected(),1)=="raven","F1 selects the first summon")
    check(host.cycleSummon(selected(),1)=="weapon","skip followers and unavailable summons, include unlinked summons")
    check(host.cycleSummon(selected(),1)=="player","the last summon returns to its owner")
    check(host.summonSlot(selected())==1,"the original portrait is first")
    portrait.props.OrderIndex=3
    check(not host.cycleSummon(selected(),1) and current.SelectedCharacter==owner,"a queued key cannot act on a reordered portrait")
    check(host.summonSlot(selected())==4,"the new order uses F4")
    props.Followers,props.FollowersUnlinked={},{}
    check(not host.cycleSummon(selected(),4) and not host.summonSlot(selected()),"dismissal gives the key back to the game")
    props.Followers={raven}
    current.PlayerId=2
    check(not host.cycleSummon(selected(),4),"another player's portrait cannot be selected")
    current.PlayerId=1
    props.IsCasting=true
    check(not host.cycleSummon(selected(),4),"a cast blocks switching")
    _G.GraphHost=graph
end
do
    local getResource=Ext.StaticData.Get
    Ext.StaticData.Get=function(id,kind)
        if id=="wolf" and kind=="Race" then return {DisplayName={Get=function() return "Loup" end}} end
    end
    local wolf={Race={Race="wolf"}}
    check(h.creatureRace(wolf)=="Loup" and h.creatureRace({})==nil,
        "scanner race uses the localized game resource when available")
    wolf.IdentityState={Disguised=true}
    check(h.creatureRace(wolf)==nil, "scanner race stays silent while the creature is disguised")
    wolf.OriginalIdentity={}
    wolf.IdentityState=nil
    check(h.creatureRace(wolf)==nil, "scanner race stays silent when the identity state is unknown")
    wolf.OriginalIdentity=nil
    wolf.ShapeshiftReplicatedChanges={VisualChanged=true}
    check(h.creatureRace(wolf)==nil, "scanner race stays silent after an unverified form change")
    Ext.StaticData.Get=getResource
end
check(_G.Pad.readerScope(_G.Pad.findWidgets())=="world","actual gameplay classifier recognizes the complete live keyboard HUD")
check(actor and actor.movement==9 and #requests==1,"adapter discovers controlled actor and game movement resource")
check(not _G.Pad.contextPopup(_G.Pad.findWidgets()),"visible context-menu container with closed popup remains world HUD")
popup.props.IsOpen=true
check(not h.context() and h.reason=="context menu open","open context popup blocks world navigation")
popup.props.IsOpen=false
check(not h.surface({0,0,0}),"terrain is unavailable before the game sight snapshot")
check(not h.sightReady() and h.scan({0,0,0},10,actor)==nil,"before the first answer there is no list")
-- Someone in the camera's picture alone is listed, but not kept as seen for good (review of #20).
local noted={}
local noteSeen=h.noteSeen
h.noteSeen=function(list) for id in pairs(list) do noted[id]=true end; return noteSeen(list) end
h.cameraPeople={scene=h.scene,at=h.time(),ids={onlyPicture="neutrals"}}
-- The room the party has not uncovered is known on the client alone, which drops whoever stands in it.
upper.SightHelper={InShroudedRoom=true}
snapshot.entities.upper="enemies"; snapshot.entities.lootBody=snapshot.entities.lootBody or "corpses"
check(h.accept(snapshot),"matching sight snapshot accepted")
check(h.visible.upper==nil and h.visible.lootBody,"someone in a room not yet uncovered is not listed, a body is")
check(h.visible.onlyPicture=="neutrals" and not noted.onlyPicture and next(noted),"the picture's people are listed, the party's sight alone is remembered")
h.noteSeen,h.cameraPeople,h.visible.onlyPicture,h.cameraOnly=noteSeen,nil,nil,{}
check(h.sightReady() and h.scan({0,0,0},10,actor)~=nil,"with it there is one, and a waiting key may run")
upper.SightHelper={InShroudedRoom=false}; h.visible.upper="enemies"
-- A side is the server's answer: for one the party sees, the last scan's; for anyone else asked
-- with the next request, and nobody's guess until then.
do
    check(h.side("upper")=="enemies","one the party sees has the side of the last answer")
    check(h.side("item")==nil and h.side("stranger")==nil,"an object, or one not answered for yet, has none")
    local ids=h.takeSideAsk(); table.sort(ids)
    check(table.concat(ids,",")=="item,stranger" and h.takeSideAsk()==nil,"those without one are asked about once")
    local isEnemy=Osi.IsEnemy
    Osi.IsEnemy=function(_,id) return id=="stranger" and 1 or 0 end
    local answer=Server.snapshot(player,65536,1,nil,nil,nil,{"stranger","friendless"})
    Osi.IsEnemy=isEnemy
    check(answer.sides.stranger=="enemies" and answer.sides.friendless=="neutrals","the server answers by the game's own relation")
    h.sides=answer.sides
    check(h.side("stranger")=="enemies" and h.takeSideAsk()[1]=="stranger","the answer stands, and is asked for again while it is used")
    h.sides={}
end
local scan=h.scan({0,0,0},10,actor)
local seen={}; for _,entry in ipairs(scan) do seen[entry.id]=true end
check(seen.item and seen.upper and not seen.hidden,"scan includes visible items and upper floor only")
check(not seen.scenery,"scan leaves out set dressing a sighted player cannot act on")
-- A fixed item an attack can target and that has health is breakable (a cage's weak bottom,
-- live 2026-11-30); one that can be picked up stays what it was.
do
    local plain=scenery._components
    scenery._components={["ecl::Item"]=true,Health=true,CanBeTargeted=true}; scenery.Health={Hp=5,MaxHp=5}
    h.forgetFacts("scenery") -- in the game a changed component drops the kept facts (an event, or the timeout)
    local found; for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="scenery" then found=entry end end
    check(found and found.kind=="objects" and found.breakable and found.health,"a breakable object is listed as one that can be broken")
    scenery.Health.Hp=0; found=nil
    for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="scenery" then found=entry end end
    check(not found,"a broken one is not")
    scenery._components={["ecl::Item"]=true,Health=true,CanBeTargeted=true,["eoc::item_template::CanMoveComponent"]=true}
    h.forgetFacts("scenery")
    scenery.Health.Hp=5; found=nil
    for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="scenery" then found=entry end end
    check(found and found.kind=="items" and not found.breakable,"an item one can pick up stays an item")
    scenery._components=plain; scenery.Health=nil
    h.forgetFacts("scenery")
end
-- An entity's components and name are kept between scans; the timeout reads them anew and logs
-- a change no event had dropped them for; before speaking an object is read anew (2026-12-07).
do
    local compSet=_G.Nav.compSet; local reads=0
    _G.Nav.compSet=function(e) reads=reads+1; return compSet(e) end
    h.scan({0,0,0},10,actor); local first=reads
    h.scan({0,0,0},10,actor)
    check(first>0 and reads==first,"a second scan reads no components again: "..first..", "..reads)
    local plain=scenery._components
    scenery._components={["ecl::Item"]=true,Health=true,CanBeTargeted=true,["eoc::item_template::CanMoveComponent"]=true}
    h.facts.scenery.due=0
    h.scan({0,0,0},10,actor)
    local note=h.diagnostics[#h.diagnostics]
    local added={}; for _,name in ipairs(note.data.added or {}) do added[name]=true end
    check(reads==first+1 and note.kind=="facts-changed-unseen" and added["eoc::item_template::CanMoveComponent"] and added.Health,
        "the timeout reads one entity anew and logs what no event reported")
    scenery._components=plain; h.forgetFacts("scenery")
    local listed; for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="item" then listed=entry end end
    listed.name="Old name"
    h.recheck(listed)
    note=h.diagnostics[#h.diagnostics]
    check(note.kind=="facts-stale-on-speech" and note.data.was.name=="Old name" and listed.name~="Old name",
        "an object said with a stale name is read anew, and the difference logged")
    -- One the game is still streaming in (no level component yet) is read anew on every scan.
    scenery._loading=true; h.forgetFacts("scenery"); h.loadingLogged=nil
    h.scan({0,0,0},10,actor); local before=reads
    h.scan({0,0,0},10,actor)
    local loadingNote; for _,d in ipairs(h.diagnostics) do if d.kind=="facts-loading" then loadingNote=d end end
    check(reads==before+1 and not h.facts.scenery.complete and loadingNote and loadingNote.data.notKept>=1,
        "an entity still loading is not kept")
    scenery._loading=nil; h.forgetFacts("scenery")
    _G.Nav.compSet=compSet
end
-- What an object shows (2026-12-08): where a lever stands, from the item scripts' variable or the
-- constellation blackboard; a spring-back lever (its script fires one Event) keeps no position.
do
    local S=module("a11y-world-server")
    local cnst="Cnst.AnimationState.CurrentState"
    Osi.GetVarInteger=function(id,var)
        if var=="CurrentState" then return ({twoState=1,twoStateOff=0,spring=0})[id] end
        if var==cnst then return ({cnstOn=2,cnstMoving=4})[id] end
    end
    Osi.GetVarString=function(id,var) if id=="spring" and var=="Event" then return "null" end end
    check(S.switchOf("twoState")=="on" and S.switchOf("twoStateOff")=="off","a two-position lever says where it stands")
    check(S.switchOf("spring")==nil,"a spring-back lever keeps no position")
    check(S.switchOf("cnstOn")=="on" and S.switchOf("cnstMoving")=="moving","a constellation lever is read from its blackboard")
    check(S.switchOf("plain")==nil and S.noSwitch.plain,"an object with neither variable is marked")
    Osi.GetVarInteger=function() error("asked again") end
    check(S.switchOf("plain")==nil,"and not asked again")
    -- The snapshot carries the position and whether the story moved the object; the raw
    -- reading only when it changed.
    Osi.GetVarInteger=function(id,var) if id=="item" and var=="CurrentState" then return 1 end end
    item.ServerItem={Flags="ServerItemFlags(CanUse,TransformChanged)"}
    local first=S.snapshot(player,65536,1)
    check(first.states.item and first.states.item.switch=="on" and first.states.item.moved and first.states.item.reading,
        "the server sends a lever's position, the moved flag and the reading")
    local again=S.snapshot(player,65536,1)
    check(again.states.item and again.states.item.switch=="on" and not again.states.item.reading,"an unchanged reading is sent once")
    Osi.GetVarInteger,Osi.GetVarString,item.ServerItem=nil,nil,nil
    -- The client: a flame is BURNING, a glow a visual status of the light group, a status the game
    -- names by its name, surface statuses nothing; facing only for a moved object.
    local stats={RUNE_GLOW={StatusEffect="fx",StatusGroups={"SG_Light"},StatusPropertyFlags={"DisablePortraitIndicator"}},
        SHIELD={StatusEffect="fx",DisplayName="hShield;1",StatusPropertyFlags={"DisableOverhead"}},
        WET={StatusEffect="fx",StatusGroups={"SG_Surface"},DisplayName="hWet;1"},
        PLAIN={StatusEffect="fx",StatusPropertyFlags={"DisablePortraitIndicator"}},
        SCRIPT_FLAG={}}
    Ext.Stats={Get=function(id) return stats[id] end}
    local translate=_G.Lang.t
    _G.Lang.t=function(key,fallback) if key=="hShield" then return "Force Curtain" end return translate(key,fallback) end
    _G.Nav.yawOf=function() return math.pi/2,0 end
    item.StatusContainer={Statuses={a="BURNING",b="RUNE_GLOW",c="SHIELD",d="WET",e="SCRIPT_FLAG"}}
    h.states={item={switch="off",moved=true}}
    local function find(id) for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id==id then return entry end end end
    local seenItem=find("item")
    check(seenItem and seenItem.lit and seenItem.glow and not seenItem.effect and seenItem.effects
        and seenItem.effects[1]=="Force Curtain" and #seenItem.effects==1,"a flame, a glow and a named effect are read, a surface status is not")
    check(seenItem.switch=="off" and seenItem.facing=="east","a moved object faces a compass direction, a lever says where it stands")
    -- Stealing is the game's own answer (Ext.Navigation.IllegalInteraction): Take says Steal,
    -- Use alone (a chest someone owns) says forbidden; without the extender's answer nothing.
    check(not seenItem.steal and not seenItem.forbidden and not h.stealing("item"),"without the game's answer nothing is said")
    local answers,asked={},{}
    local navigation=Ext.Navigation
    Ext.Navigation=setmetatable({IllegalInteraction=function(entity)
        local id=entity and entity.Uuid and entity.Uuid.EntityUuid
        asked[#asked+1]=id
        if answers[id] then return answers[id] end
        return nil,"not an item"
    end},{__index=navigation})
    answers.item={Take=true,Use=true,PickUp=true}
    check(find("item").steal==true and h.stealing("item"),"someone's thing that can be picked up says Steal")
    answers.item={Take=true,Use=true,PickUp=false}
    local chest=find("item")
    check(not chest.steal and chest.forbidden==true and not h.stealing("item"),"someone's chest that cannot be taken says forbidden")
    answers.item={Take=true,Use=false,PickUp=false}
    local bench=find("item")
    check(not bench.steal and not bench.forbidden,"someone's bench, free to sit on and not to be taken, says neither")
    answers.item={Take=false,Use=false,PickUp=true}
    check(not find("item").steal and not find("item").forbidden,"a thing nobody owns says neither")
    answers.item=nil
    Ext.Navigation.IllegalInteraction=function() return nil,"missing symbol ecl::IsItemLegal" end
    local unread,diagnostic=0,h.diagnostic
    h.diagnostic=function(kind,...) if kind=="illegal-interaction-unread" then unread=unread+1 end return diagnostic(kind,...) end
    find("item"); find("item")
    h.diagnostic=diagnostic
    check(unread==1,"a reason the extender cannot answer is logged once: "..unread)
    Ext.Navigation=navigation
    item.StatusContainer={Statuses={a="PLAIN"}}; h.states={item={}}
    seenItem=find("item")
    check(seenItem.effect and not seenItem.glow and not seenItem.lit and not seenItem.facing,
        "an unnamed visual status is a visible effect; an unmoved object says no facing")
    -- A light outside the light group, told by the status's own id (the nautiloid's stalk bulbs).
    stats.Lightsource_Quest_Bulb={StatusEffect="fx",StatusPropertyFlags={"DisablePortraitIndicator"}}
    item.StatusContainer={Statuses={a="Lightsource_Quest_Bulb"}}
    seenItem=find("item")
    check(seenItem.glow and not seenItem.effect,"a status the game calls a light source glows, with or without the light group")
    -- A lift's lever says where its platform stands, read from the moving platform's level
    -- instance (the lever "item" stands at height 0).
    do
        local platform={LevelInstanceState={MovingPlatform=true,LevelInstanceID="S_PLT_Test_platform-1",
            WorldBound={Min={-1,0,0},Max={1,0,4}}},Transform={Transform={Translate={0,6,2}}}}
        local query=Ext.Entity.GetAllEntitiesWithComponent
        Ext.Entity.GetAllEntitiesWithComponent=function(kind)
            if kind=="LevelInstanceState" then return {platform} end
            return query(kind)
        end
        -- Time moves on between samples; the sight answer is kept fresh, as the game's would be.
        local startNow,startSight=now,h.sightAt
        local function later() now=now+300; h.sightAt=h.time() end
        Host.LIFT_LEVERS.item={"platform-1","low"}
        item.StatusContainer=nil; h.states={item={}}
        check(find("item").lift=="above" and find("item").liftEnd=="low","a platform 6 m higher is above the lever, which says its own end")
        platform.Transform.Transform.Translate={0,0.2,2}
        later()
        check(find("item").lift=="moving","a platform whose height changed since the last sample is moving")
        -- A second lever of the same platform read in the same moment hears the same: the
        -- sample serves every lever (two levers in view used to compare with each other).
        check(find("item").lift=="moving","a second read in the same moment still says moving")
        later()
        check(find("item").lift=="here","a platform level with the lever and beside it is here")
        -- A platform that moves level (a raft, a hanging platform) is moving too.
        platform.Transform.Transform.Translate={3,0.2,2}
        later()
        check(find("item").lift=="moving","a platform that moved sideways is moving")
        platform.Transform.Transform.Translate={0,0.2,2}
        later(); find("item"); later()
        -- The grove's lift as logged (lift-state, 2026-12-20 699785.409): the platform 2.6 m east,
        -- 0.7 m up and 3.9 m south of the lower lever, the middle of its bound 137.3 and 102.8 m off
        -- with a reach of 137.4. Between two ends that is here; a lever without a place still
        -- tells across from here.
        local bound=platform.LevelInstanceState.WorldBound
        platform.LevelInstanceState.WorldBound={Min={-0.1,0,-32.5},Max={274.7,0,242.3}}
        platform.Transform.Transform.Translate={2.6,0.7,-1.9}
        later(); find("item"); later()
        check(find("item").lift=="here","level with the lower lever the platform is here, whatever its bound: "..tostring(find("item").lift))
        Host.LIFT_LEVERS.item={"platform-1","high"}
        check(find("item").lift=="here","and with the upper one")
        Host.LIFT_LEVERS.item={"platform-1"}
        check(find("item").lift=="across","a lever without a place still says across")
        platform.LevelInstanceState.WorldBound=bound; platform.Transform.Transform.Translate={0,0.2,2}
        later(); find("item"); later()
        check(find("item").lift=="here","and here beside it")
        Host.LIFT_LEVERS.item={"platform-1","on"}
        check(find("item").liftEnd=="on" and not find("item").lift,"the lever on the platform says its place and no state")
        -- A platform not loaded yet is asked for again after a few seconds, not given up on.
        local second={LevelInstanceState={MovingPlatform=true,LevelInstanceID="S_PLT_Test_platform-2",
            WorldBound={Min={-1,0,0},Max={1,0,4}}},Transform={Transform={Translate={0,0,2}}}}
        local loaded=false
        Ext.Entity.GetAllEntitiesWithComponent=function(kind)
            if kind=="LevelInstanceState" then return loaded and {second} or {} end
            return query(kind)
        end
        Host.LIFT_LEVERS.item={"platform-2","low"}
        check(find("item").lift==nil,"a platform not found says no state")
        loaded=true; later()
        check(find("item").lift==nil,"it is not asked again at once")
        now=now+5000; h.sightAt=h.time()
        check(find("item").lift=="here","but after a few seconds, and then found")
        Host.LIFT_LEVERS.item=nil; Ext.Entity.GetAllEntitiesWithComponent=query
        now,h.sightAt=startNow,startSight
    end
    -- The game's placeholder name is no name: "%%% EMPTY", or its text in the player's language
    -- ("LEER"), read from the placeholder's handle.
    stats.EMPTY_EN={StatusEffect="fx",DisplayName="hEmptyEn;1"}
    stats.EMPTY_DE={StatusEffect="fx",DisplayName="hEmptyDe;1"}
    _G.Lang.t=function(key,fallback)
        if key=="hEmptyEn" then return "%%% EMPTY" end
        if key=="hEmptyDe" or key=="h03105996g97e4g4308gad08g8676288b9879" then return "LEER" end
        return translate(key,fallback)
    end
    item.StatusContainer={Statuses={a="EMPTY_EN",b="EMPTY_DE"}}
    seenItem=find("item")
    check(seenItem.effect and not seenItem.effects,"the game's placeholder name is not said: "..tostring(seenItem.effects and seenItem.effects[1]))
    item.StatusContainer=nil; h.states={}; Ext.Stats=nil; _G.Lang.t=translate; _G.Nav.yawOf=nil
end
-- A number key (the action bar's Backslash, then a digit): the request goes into the hotbar
-- system's queues and the answer waits until the Custom bar (5) shows the action on that key's
-- slot. Every value from the client is checked before it reaches the game.
do
    local S=module("a11y-world-server")
    local saved={Ext.System,Ext.Types,Ext.Events}
    local jumpEl={Slot=0,SpellId={Prototype="Projectile_Jump"},Passive=""}
    local boltEl={Slot=1,SpellId={Prototype="Projectile_FireBolt"},Passive=""}
    local common={Index=0,Controller=0,Elements={jumpEl,boltEl}}
    local custom={Index=5,Controller=0,Width=16,Height=2,Elements={}}
    local system={AddSlot={},RemoveSlot={}}
    local actor={Uuid={EntityUuid="hotkey-actor"},ServerCharacter={UserID=65537},HotbarContainer={ActiveContainer="Default",Containers={Default={common,custom}}}}
    local ticks,answers={},{}
    local function copy(t) local o={}; for k,v in pairs(t) do o[k]=type(v)=="table" and copy(v) or v end; return o end
    Ext.System={ServerHotbar=system}; Ext.Types={Serialize=copy}
    Ext.Events={Tick={Subscribe=function(_,fn) ticks[#ticks+1]=fn; return #ticks end,Unsubscribe=function(_,i) ticks[i]=false end}}
    local function reply(ok,why,action) answers[#answers+1]={ok=ok,why=why,action=action} end
    local function run(n) for _=1,n or 12 do for _,fn in ipairs(ticks) do if fn then fn() end end end end
    local function ask(request) system.AddSlot,system.RemoveSlot,ticks={},{},{}; S.hotkey(actor,65537,request,reply); return answers[#answers] end
    ask({bar=0,slot=0,number=3,action="Projectile_Jump"})
    local asked=system.AddSlot[actor] and system.AddSlot[actor][1]
    check(asked and asked.HotbarIndex==5 and asked.SlotIndex==4 and asked.Slot.Slot==4
        and asked.Slot.SpellId.Prototype=="Projectile_Jump","the action is asked onto key 3's slot, 4 on a bar of two rows")
    local before=#answers
    run(5)
    check(#answers==before,"no answer before the game has had time to show it")
    custom.Elements={{Slot=4,SpellId={Prototype="Projectile_Jump"},Passive=""}}
    run()
    check(answers[#answers].ok==true and answers[#answers].action=="Projectile_Jump",
        "the answer comes once the key holds the action, and names the action placed")
    -- Already there: nothing is asked, and it is said done.
    local said=ask({bar=0,slot=0,number=3,action="Projectile_Jump"})
    check(said and said.ok==true and not system.AddSlot[actor] and not system.RemoveSlot[actor],"an action already on the key is not asked again")
    -- Onto another key: the one holding it there is cleared, and the action moves, as a drag moves
    -- it; but only once the key holds it (review of #5: removed first, a refused add left the key
    -- empty).
    custom.Elements={{Slot=4,SpellId={Prototype="Projectile_Jump"},Passive=""},{Slot=2,SpellId={Prototype="Projectile_FireBolt"},Passive=""}}
    ask({bar=0,slot=0,number=2,action="Projectile_Jump"})
    check(system.AddSlot[actor] and system.AddSlot[actor][1].SlotIndex==2 and not system.RemoveSlot[actor],
        "placing onto a taken key asks the add first, and removes nothing yet")
    before=#answers
    run()
    check(not system.RemoveSlot[actor] and #answers==before,"while the key does not hold it, nothing is removed")
    custom.Elements={{Slot=4,SpellId={Prototype="Projectile_Jump"},Passive=""},{Slot=2,SpellId={Prototype="Projectile_FireBolt"},Passive=""},
        {Slot=2,SpellId={Prototype="Projectile_Jump"},Passive=""}}
    run()
    local removed={}
    for _,r in ipairs(system.RemoveSlot[actor] or {}) do removed[r.SlotIndex]=r.Slot.SpellId.Prototype end
    check(removed[2]=="Projectile_FireBolt" and removed[4]=="Projectile_Jump" and #system.RemoveSlot[actor]==2,
        "once the key holds it, what held the key goes, and the action leaves its old key")
    custom.Elements={{Slot=2,SpellId={Prototype="Projectile_Jump"},Passive=""}}
    run(); check(answers[#answers].ok==true,"and it is done once only the new key holds it")
    -- A quick correction: on key 2, and at once on key 3. The first request's watch ends, so its
    -- removals do not take the action off key 3 (review of #5, 2026-12-20: it ended on the first).
    custom.Elements={}
    system.AddSlot,system.RemoveSlot,ticks={},{},{}
    before=#answers
    S.hotkey(actor,65537,{bar=0,slot=0,number=2,action="Projectile_Jump"},reply)
    S.hotkey(actor,65537,{bar=0,slot=0,number=3,action="Projectile_Jump"},reply)
    custom.Elements={{Slot=2,SpellId={Prototype="Projectile_Jump"},Passive=""},{Slot=4,SpellId={Prototype="Projectile_Jump"},Passive=""}}
    run()
    removed={}
    for _,r in ipairs(system.RemoveSlot[actor] or {}) do removed[r.SlotIndex]=true end
    check(removed[2] and not removed[4],"a quick correction keeps the later key and clears the earlier one")
    custom.Elements={{Slot=4,SpellId={Prototype="Projectile_Jump"},Passive=""}}
    run()
    check(#answers==before+1 and answers[#answers].ok==true,"and only the later request is answered, done")
    -- An add the game never takes leaves every key as it was.
    custom.Elements={{Slot=2,SpellId={Prototype="Projectile_FireBolt"},Passive=""}}
    ask({bar=0,slot=0,number=2,action="Projectile_Jump"})
    before=#answers; run(120)
    check(#answers==before+1 and answers[#answers].ok==false and not system.RemoveSlot[actor],
        "a refused add removes nothing, and the key keeps what it held")
    -- The bar repacked: the slot asked for now holds another action, the named one is taken.
    ask({bar=0,slot=1,number=5,action="Projectile_Jump"})
    check(system.AddSlot[actor] and system.AddSlot[actor][1].Slot.SpellId.Prototype=="Projectile_Jump",
        "the action the client named is placed, not whatever sits in its old slot")
    -- An action named nowhere on the bar, or not named at all, is refused: the slot asked for
    -- once took Fire Bolt for it, and the client said the name it had asked for (review of #5).
    local lost=ask({bar=0,slot=1,number=5,action="Shout_Rage"})
    check(lost and lost.ok==false and lost.why=="action not found" and not system.AddSlot[actor] and not system.RemoveSlot[actor],
        "a name found nowhere on the bar is refused, and nothing else goes on the key")
    lost=ask({bar=0,slot=1,number=5})
    check(lost and lost.ok==false and lost.why=="action not found" and not system.AddSlot[actor],"an action not named is refused")
    -- A passive is found by its name, as the client sends it (PassiveName).
    common.Elements[3]={Slot=2,SpellId={Prototype=""},Passive="NonLethal"}
    ask({bar=0,slot=2,number=5,action="NonLethal"})
    check(system.AddSlot[actor] and system.AddSlot[actor][1].Slot.Passive=="NonLethal","a passive is found by its name")
    common.Elements[3]=nil
    -- Taking off: every key that holds it, and not said done while one still does.
    custom.Elements={{Slot=2,SpellId={Prototype="Projectile_Jump"},Passive=""}}
    ask({bar=0,slot=0,number=0,action="Projectile_Jump"})
    removed=system.RemoveSlot[actor] and system.RemoveSlot[actor][1]
    check(removed and removed.SlotIndex==2 and not system.AddSlot[actor],"taking it off asks the removal of its custom slot")
    before=#answers; run(119)
    check(#answers==before,"the answer waits while the game may still be busy")
    run(1)
    check(answers[#answers].ok==false,"but not for ever: after about two seconds it says the game did not do it")
    -- Refusals: nothing reaches the queue.
    local function refused(request,what)
        local a=ask(request)
        check(a and a.ok==false and not system.AddSlot[actor] and not system.RemoveSlot[actor],what)
    end
    refused({bar=0,slot=0,number=2.5,action="Projectile_Jump"},"a key number that is not whole is refused")
    refused({bar=0,slot=0,number=13,action="Projectile_Jump"},"a key past 12 is refused")
    refused({bar=0,slot=-1,number=2,action="Projectile_Jump"},"a negative slot is refused")
    refused({bar=0,slot=7,number=2},"a slot that holds nothing is refused")
    refused({bar=9,slot=0,number=2,action="Projectile_Jump"},"a bar the character does not have is refused")
    common.Elements[3]={Slot=2,SpellId={Prototype=""},Passive=""}
    refused({bar=0,slot=2,number=2,action="|"},"an empty element is refused")
    common.Elements[3]=nil
    custom.Width=4
    refused({bar=0,slot=0,number=5,action="Projectile_Jump"},"a key past the Custom bar's columns is refused")
    custom.Width=16
    before=#answers; S.hotkey(actor,99,{bar=0,slot=0,number=3},reply)
    check(answers[#answers].ok==false and #answers==before+1,"another player's character is refused")
    Ext.System,Ext.Types,Ext.Events=saved[1],saved[2],saved[3]
end
-- A body tells no hit points (always 0); a character at 0 who is not dead is downed, and its
-- 0 is not said either (2026-12-05: Gale dying heard as "0 of 14 health", as a body is).
do
    local function find(id) for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id==id then return entry end end end
    lootBody.Health={Hp=0,MaxHp=12}
    local body=find("lootBody")
    check(body and body.kind=="corpses" and body.health==nil and not body.downed,"a body has no hit points to tell")
    upper.Health={Hp=0,MaxHp=14}
    local down=find("upper")
    check(down and down.downed==true and down.health==nil,"a living character at 0 is downed, without its 0")
    upper.Health.Hp=5
    local up=find("upper")
    check(up and not up.downed and up.health=="5 of 14","one with hit points says them: "..tostring(up and up.health))
    -- Temporary ones as the target panel adds them (6/27 + 3/3). The four numbers are the extender's
    -- eoc::HealthComponent (Data.h), the case MAG_TEMPORARY_HP_3 at 6 of 27 (2026-12-26 16-07-30).
    local game=assert(loadfile(root.."/tests/game-fixture.lua"))().new()
    local function health(hp,most,extra,extraMost)
        return game.hand(game.struct("eoc::HealthComponent",{Hp=hp,MaxHp=most,TemporaryHp=extra,MaxTemporaryHp=extraMost,IsInvulnerable=false}))
    end
    upper.Health=health(6,27,3,3)
    check(find("upper").health=="6 of 27, plus 3 temporary","temporary hit points are added: "..tostring(find("upper").health))
    upper.Health=health(6,27,0,3)
    check(find("upper").health=="6 of 27","used up, they are not said")
    upper.Health=health(0,27,3,3)
    check(find("upper").health==nil,"nor at 0, where no hit points are said")
    lootBody.Health=nil; upper.Health=nil
end
check(snapshot.states.door.open==false and snapshot.states.door.locked and snapshot.states.openDoor.open
    and not snapshot.states.openDoor.locked and not snapshot.states.chest and not snapshot.states.item,
    "server reports door open/locked state from the game's own queries, for doors and locks only")
local byId={}; for _,entry in ipairs(scan) do byId[entry.id]=entry end
check(byId.door.kind=="doors" and byId.door.closed and byId.door.locked and not byId.door.open,"closed locked door keeps both states")
check(byId.openDoor.open and not byId.openDoor.closed and not byId.openDoor.locked,"open door is open and nothing else")
check(byId.chest.kind=="containers" and byId.chest.contents=="unsearched","never-opened container carries the game's not-explored mark")
check(byId.looted.contents=="empty","opened container with nothing left is empty, as the game's tooltip says")
check(byId.bareBody and byId.bareBody.kind=="corpses" and byId.bareBody.contents=="none",
    "a body with no inventory has nothing to search and is not called unsearched")
check(byId.lootBody and byId.lootBody.contents=="unsearched",
    "a body with an inventory that was never opened stays unsearched")
check(byId.lootBody.storyInside and not byId.chest.storyInside,"the scanner row carries the story-item mark")
-- A body never gets HasOpened; the game's Loot flag 0x2 says it was opened.
do
    local nav=_G.Nav
    _G.Nav=setmetatable({lootOpened=function(e) return e.Loot and (e.Loot.Flags//2)%2==1 end,
        bodyContentsOf=function(e) return e.bodyItems or {} end},{__index=nav})
    lootBody.Loot={Flags=3}; lootBody.bodyItems={}
    local row; for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="lootBody" then row=entry end end
    check(row and row.contents=="empty","an opened body with nothing left in any inventory is empty")
    lootBody.bodyItems={{name="crossbow"}}
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="lootBody" then row=entry end end
    check(row and row.contents==nil,"an opened body still wielding a weapon is neither empty nor unsearched")
    lootBody.Loot={Flags=1}
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="lootBody" then row=entry end end
    check(row and row.contents=="unsearched","a body without the opened flag stays unsearched")
    lootBody.Loot=nil; lootBody.bodyItems=nil; _G.Nav=nav
end
local queriedHidden=false; for _,id in ipairs(reads) do if id=="hidden" then queriedHidden=true end end
check(not queriedHidden,"scanner never resolves a hidden entity")
-- One question at a time (multiplayer, 2026-12-19): while an answer is owed the next waits until
-- the owed one would be given up; an answer, of use or not, lets the next go at the usual pace.
do
    local before,sent=now,#requests
    h.requestedAt=-math.huge; h.context()
    local asked=requests[#requests]
    check(#requests==sent+1 and h.awaiting==asked.sequence,"a sight question is owed its answer")
    now=now+500; h.context()
    check(#requests==sent+1,"no second question while the first is owed")
    h.accept(snap(player,65536,asked.sequence))
    check(h.awaiting==nil,"the answer settles what was owed")
    h.context()
    check(#requests==sent+2,"then the next question goes at the usual pace")
    now=now+900; h.context()
    check(#requests==sent+3,"an answer never given is given up after 0.8 s, before the sight it would renew runs out")
    -- A refusal is an answer with nothing new: the next question may go, and the sight held stays.
    local held,heldAt=h.visible,h.sightAt
    local owed=requests[#requests]
    check(h.accept({actor=owed.actor,sequence=owed.sequence,refused="no sight"})==false and h.awaiting==nil
        and h.visible==held and h.sightAt==heldAt,"a refused answer settles what was owed and keeps the sight held")
    now=before
end
do
    local sent=#requests
    h.storyWanted=true; h.storyRequestedAt=nil; h.requestedAt=-math.huge; h.context()
    local request=requests[#requests]
    check(#requests==sent+1 and request.story==true,"the helper's story request rides on the sight request")
    h.requestedAt=-math.huge; h.context()
    check(requests[#requests].story==nil,"the story list is asked for at most every 3 s")
    local reply=snap(player,65536,request.sequence,true)
    check(reply and type(reply.storyItems)=="table","the server answers a story request with the level's list")
    local unlocked=Osi.QuestUpdateIsUnlocked
    Osi.QuestUpdateIsUnlocked=function(_,q,s) return (q=="RES" and s=="FoundRune") and 1 or 0 end
    local steps=snap(player,65536,request.sequence,false,{{id="RES",steps={"FindCaptive","FoundRune"}}})
    check(steps and #steps.questSteps==1 and steps.questSteps[1]=="RES/FoundRune","the server answers which asked steps are reached")
    -- A sub quest is known by one of two names (its parent's or its own); once one has answered,
    -- only that one is asked.
    local names={}
    Osi.QuestUpdateIsUnlocked=function(_,q,s) names[q]=(names[q] or 0)+1; return q=="DEN" and s=="LearnedBear" and 1 or 0 end
    steps=Server.questSteps(player,{{id="DEN_SUB",parent="DEN",steps={"LearnedPit","LearnedBear","Freed"}}})
    check(#steps==1 and steps[1]=="DEN_SUB/LearnedBear","a sub quest's step is answered under its own name, though the story knows its parent's")
    check(names.DEN==3 and names.DEN_SUB==1,"and the name that answered is the one asked from then on")
    -- With the sub quests, an Act 1 journal asks some 900 steps: the last quest is answered too.
    local many={}
    for i=1,899 do many[i]="Step"..i end
    many[900]="LearnedBear"
    check(#Server.questSteps(player,{{id="DEN",steps=many}})==1,"a long journal is asked to its end")
    Osi.QuestUpdateIsUnlocked=unlocked
    reply.storyItems={{id="rune",position={1,0,1}}}
    check(h.accept(reply) and h.storyItems and h.storyItems.level==h.level and h.storyItems.list[1].id=="rune",
        "the client keeps the story list for its scene")
    h.storyWanted=nil; h.storyItems=nil
end
-- A move in a fight is the game's own click on the ground (the combat host's moveTo); nothing
-- goes to the server, which walks no fight move and casts nothing.
do
    local sent=#requests
    local savedUI=_G.WorldUI
    local clicked
    _G.WorldUI={combatHost={moveTo=function(point) clicked=point; return true end}}
    check(h.combatMove(actor,{1,0,1}) and clicked and clicked[3]==1 and #requests==sent,
        "a combat move is the combat host's click, not a server request")
    _G.WorldUI=nil
    check(not h.combatMove(actor,{1,0,1}),"without the combat host there is no move")
    _G.WorldUI=savedUI
    check(Server.combatMove==nil and Server.combatUse==nil,"the server has no fight move and no cast")
    -- The walk leg below is walked by the story's own command out of a fight.
    local moved,purged
    Osi.GetPosition=function() return 0,0,0 end
    Osi.PurgeOsirisQueue=function(id) purged=id end
    Osi.CharacterMoveToPosition=function(id,x,y,z,kind,event,move) moved={id=id,x=x,z=z,kind=kind,event=event,move=move,purged=purged} end
    player.TurnBased={IsActiveCombatTurn=false}
    -- A walk leg out of a fight (live 2026-11-30: the controller refused every point): only a
    -- short complete route the server finds again itself, and a stop by PurgeOsirisQueue.
    local ticks={}
    Ext.Events={Tick={Subscribe=function(_,fn) ticks[#ticks+1]=fn; return #ticks end,Unsubscribe=function(_,i) ticks[i]=false end}}
    moved=nil
    check(h.walkMove(actor,{0,0,2}) and requests[#requests].walk[3]==2,"a walk leg is sent to the server")
    check(not Server.walkMove(player,131072,{0,0,2}) and not moved,"a walk leg only for the sender's character")
    player.CombatParticipant={CombatHandle={}}
    check(not Server.walkMove(player,65536,{0,0,2}) and not moved,"no walk leg in a fight")
    player.CombatParticipant=nil
    path.DestinationReached=false
    check(not Server.walkMove(player,65536,{0,0,2}) and not moved,"no walk leg without a complete route")
    path.DestinationReached=true
    check(not Server.walkMove(player,65536,{0,0,9}) and not moved,"no walk leg when the route ends away from the point")
    local nodes=path.Nodes
    path.Nodes={{Position={0,0,30}},{Position={0,0,0}},{Position={0,0,30}},{Position={0,0,2}}}
    check(not Server.walkMove(player,65536,{0,0,2}) and not moved,"no walk leg longer than 45 m of walking")
    path.Nodes=nodes
    check(purged==nil,"a refused leg leaves the walk under way alone")
    check(Server.walkMove(player,65536,{0,0,2},11) and moved and moved.z==2 and moved.kind=="Run","a short checked leg is walked")
    check(moved.purged=="player" and moved.event=="A11yGuideMove11" and moved.move==11,"in place of the one before, under its own name and number")
    -- The end of a leg, from the story's events: EntityEvent(object, event), CharacterMoveToCancelled
    -- (character, id). The character comes as name and uuid in one, as the Osiris log writes it.
    do
        local sent={}
        local post=Ext.Net.PostMessageToUser
        Ext.Net.PostMessageToUser=function(user,_,text) local m=Ext.Json.Parse(text); m.user=user; sent[#sent+1]=m end
        local id="2032b5e9-0000-4000-8000-000000000001"
        local named="Elves_Female_Drow_Seldarine_Player_"..id
        local uuid=player.Uuid; player.Uuid={EntityUuid=id}
        Osi.GetPosition=function() return 0,0,-15 end
        check(Server.walkMove(player,65536,{0,0,2},12),"a leg of the logged character")
        Server.onEvent(named,"A11yGuideMove11"); Server.onEvent("Someone_"..id:gsub("1$","2"),"A11yGuideMove12"); Server.onEvent(named,"SHA_GolemSummoned")
        Server.onMoveCancelled(named,10)
        check(#sent==0,"an older leg's event, another's and the game's own end nothing")
        Server.onEvent(named,"A11yGuideMove12")
        check(#sent==1 and sent[1].legEnded and sent[1].number==12 and sent[1].how=="over" and sent[1].position[3]==-15 and sent[1].user==65536,
            "the leg's event goes to the player who asked, with where the character is")
        Server.onEvent(named,"A11yGuideMove12"); check(#sent==1,"once")
        Server.walkMove(player,65536,{0,0,2},13); Server.onMoveCancelled(named,13)
        check(#sent==2 and sent[2].how=="cancelled" and sent[2].number==13,"a leg taken away says that")
        h.accept(sent[1]); check(h.legEnded(12) and h.legEnded(12).position[3]==-15 and h.legEnded(13)==nil,"the client keeps the end by its number")
        -- Answers find their own question.
        local got={}
        h.walkMove(actor,{0,0,2},function(ok,number) got[#got+1]={ok,number} end); local first=requests[#requests].number
        h.walkMove(actor,{0,0,3},function(ok,number) got[#got+1]={ok,number} end); local second=requests[#requests].number
        h.accept({moveResult=true,ok=false,why="route ends away from the point",number=first}); check(#got==0,"an older request's answer is dropped")
        h.accept({moveResult=true,ok=true,number=second}); check(#got==1 and got[1][1]==true and got[1][2]==second,"the newest one's is handed on")
        player.Uuid=uuid; Ext.Net.PostMessageToUser=post; Osi.GetPosition=function() return 0,0,0 end
        Server.walkMove(player,65536,{0,0,2},14); purged=nil
    end
    Osi.GetPosition=function() return 0,0,1 end
    player.CombatParticipant={CombatHandle={}}
    for _,fn in ipairs(ticks) do if fn then fn() end end
    check(purged=="player" and Server.legCombat,"a fight starting during a leg stops it on the server")
    player.CombatParticipant=nil; purged=nil; Osi.GetPosition=function() return 0,0,0 end
    check(h.walkStop(actor) and requests[#requests].stop==true,"a stop is sent to the server")
    check(Server.walkStop(player,65536) and purged=="player","the server stops the walk as the game's scripts do")
    -- One leg per character: in a multiplayer game a stop of one does not end another's.
    Server.watchLeg("player",{0,0,0},player); Server.watchLeg("guest",{0,0,0},nil)
    check(Server.walkStop(player,65536) and Server.legs.guest and not Server.legs.player,
        "stopping one character's leg leaves another character's running")
    Server.endLeg("guest")
    Osi.PurgeOsirisQueue=nil; Ext.Events=nil
    Osi.GetPosition=nil; Osi.CharacterMoveToPosition=nil; player.TurnBased=nil
end
-- A number key asked from the action bar: each request carries its own count, and each answer
-- is said with the name of the action it was asked for, also when two cross.
do
    local was=h.actor; h.actor={id="player"}
    check(h.hotkey(0,0,3,"Jump","Projectile_Jump","player") and requests[#requests].hotkey.action=="Projectile_Jump",
        "the request names the action, for the server to find it")
    local first=requests[#requests].hotkey.request
    -- The character whose bar it is, not the world host's own: after F2 with the bar open
    -- h.actor still names the one selected before (review of #5, 2026-12-19).
    h.actor={id="former"}
    h.hotkey(2,1,4,"Healing Potion","item-uuid","player")
    check(requests[#requests].actor=="player","the request goes to the character whose bar is shown: "..tostring(requests[#requests].actor))
    local count=#requests
    check(not h.hotkey(2,1,4,"Healing Potion","item-uuid") and #requests==count,"a bar of no known character sends nothing")
    local second=requests[#requests].hotkey.request
    check(first and second and first~=second,"each request has its own count")
    check(h.accept({hotkeyResult=true,ok=true,number=4,action="item-uuid",request=second})==false and spoken[#spoken]:find("Healing Potion",1,true)
        and spoken[#spoken]:find("4",1,true),"the later answer is said with its own action: "..tostring(spoken[#spoken]))
    h.accept({hotkeyResult=true,ok=true,number=3,action="Projectile_Jump",request=first})
    check(spoken[#spoken]:find("Jump",1,true) and spoken[#spoken]:find("3",1,true),"and the earlier with its own: "..tostring(spoken[#spoken]))
    h.accept({hotkeyResult=true,ok=true,number=0,request=first})
    check(not spoken[#spoken]:find("Jump",1,true),"an answer already given does not lend its name again: "..tostring(spoken[#spoken]))
    -- What the server reports is said: the asked name only for the action it placed, and an
    -- action it did not find by name as not found, with nothing changed (review of #5).
    h.hotkey(0,1,3,"Cure Wounds","Target_CureWounds","player")
    h.accept({hotkeyResult=true,ok=true,number=3,action="Shout_Rage",request=requests[#requests].hotkey.request})
    check(not spoken[#spoken]:find("Cure Wounds",1,true),"another action placed is not said by the asked name: "..tostring(spoken[#spoken]))
    h.hotkey(0,1,3,"Cure Wounds","Target_CureWounds","player")
    h.accept({hotkeyResult=true,ok=false,why="action not found",number=3,action=nil,request=requests[#requests].hotkey.request})
    check(spoken[#spoken]:find("Cure Wounds",1,true) and spoken[#spoken]:find("not found",1,true),
        "an action the server did not find is said not found: "..tostring(spoken[#spoken]))
    -- A key past the Custom bar's columns is refused with its reason (review of #5).
    h.accept({hotkeyResult=true,ok=false,why="no slot for that key",number=8,request=99})
    check(spoken[#spoken]:find("no slot for key 8",1,true),"a key past the bar says why: "..tostring(spoken[#spoken]))
    local said=#spoken
    h.accept({hotkeyResult=true,ok=false,number=5,request=99})
    check(#spoken==said+1 and spoken[#spoken]:find("not take",1,true),"a refusal is said: "..tostring(spoken[#spoken]))
    check(h.numberKeyName(3)=="3" and h.numberKeyName(10)=="0" and h.numberKeyName(11)~="11" and h.numberKeyName(12)~="12",
        "the number keys are named 1 to 0, then Minus and Equals by their words")
    h.actor=was
end
check(not h.accept({actor="other",sequence=1,entities={},tiles={}}),"sight snapshot cannot cross actors")
check(not h.accept({actor="player",sequence=0,entities={},tiles={}}),"old snapshot cannot overwrite newer sight")
-- The minigame rides on the snapshot: told, gone with the next one, unknown once none comes.
do
    local was,seq,last,at,seen,game=h.actor,h.sequence,h.lastSequence,h.sightAt,h.visible,h.game
    h.actor={id="player",entity=player}; h.sequence=h.sequence+2
    for q=h.sequence-1,h.sequence do h.pending[q]={scene=h.scene,at=h.time()} end
    check(h.accept({actor="player",sequence=h.sequence-1,entities={},tiles={},minigame={id="chickenChase",phase="wait"}})
        and h.minigame().phase=="wait","the server's minigame is told")
    local clock=h.time; local now=clock()
    h.time=function() return now+4 end; check(h.minigame()==nil,"four seconds without a snapshot: not known"); h.time=clock
    check(h.accept({actor="player",sequence=h.sequence,entities={},tiles={}}) and h.minigame()==false,"a snapshot without one: there is none")
    h.actor,h.sequence,h.lastSequence,h.sightAt,h.visible,h.game=was,seq,last,at,seen,game
end
check(h.path({0,0,0},{0,0,2},player).reached,"complete 3D path accepted")
check(path.CloseEnoughMin==0 and path.CloseEnoughMax==0.25,
    "coordinate path requests disable the entity interaction stand-off before searching")
check(path.CanUseLadders==true,"coordinate route queries climb ladders")
check(not h.path({0,0,0},{0,6,2},player).reached,"horizontal overlap never promotes a failed floor endpoint")
check(h.lastPath.destinationReached and h.lastPath.gap==6 and not h.lastPath.reached,
    "path diagnostics distinguish a found route from an endpoint on the wrong floor")
path.DestinationReached=false; check(not h.path({0,0,0},{0,0,2},player).reached,"partial destination rejected")
local releasedBefore=released; throwPath=true; check(not h.path({0,0,0},{0,0,2},player) and released==releasedBefore+1,"exception still releases path allocation")
check(h.lastPath.reason:find("path error",1,true),"path query exceptions retain their actual rejection reason")
throwPath=false; path.DestinationReached=true
local approach=h.path({0,0,0},{0,0,4},player,item)
check(approach.reached and approach.destination[3]==2 and path.Target==item,
    "entity approach accepts the game's complete route to its stand-off point")
check(path.CloseEnoughMin==0.5 and path.CloseEnoughMax==3.5,
    "entity approach preserves the game's interaction distance")
check(not h.path({0,0,0},{0,6,4},player,item).reached,
    "entity approach does not accept an endpoint on another floor")
check(path.CanUseLadders==true,"route queries climb ladders like the player's own walk")
check(h.path({0,0,0},{0,2.3,2.7},player,item).reached,
    "entity approach accepts a target raised above its floor within interaction range")
check(not h.path({0,0,0},{0,2.3,2.7},player).reached,"a bare coordinate still needs walkable ground at the point")
local near=h.path({0,0,0},{0,2.3,2.7},player,nil,3)
check(near.reached and near.destination[3]==2 and path.CloseEnoughMax==3,
    "a quest point above the floor is reached at the walkable ground within its radius")
check(not h.path({0,0,0},{0,6,4},player,nil,3).reached,"a quest point on another deck is not reached from this one")
local flatNodes=path.Nodes
local function portalEntity(text,fields)
    return setmetatable(fields or {},{__tostring=function() return text end})
end
local ladderEntity=portalEntity("Entity (01c0000100002bfa)",{Ladder={}})
path.Nodes={{Position={0,0,1},Portal=ladderEntity},{Position={0,3,1},Portal=ladderEntity},
    {Position={0,0,2},Portal="Entity (0000000000000000)"}}
check(h.path({0,0,0},{0,0,2},player).ladders==1,"a route counts each ladder it climbs once and ignores empty portals")
check(path.CanUsePortals==true,"out of a fight route queries go through passages like the game's move order")
player.CombatParticipant={CombatHandle={}}
h.path({0,0,0},{0,0,2},player)
check(path.CanUsePortals==false,"in a fight route queries keep passages out, even from a pooled request")
do  -- The way to the phase spider's ledge (live 2026-12-23), with the game's own distances: the climb
    -- up the ladder counts nothing, a web doubles the whole way, encumbrance multiplies on top.
    local before,static=path.Nodes,Ext.StaticData
    path.Nodes={{Position={0,0,1},Distance=0},{Position={0,0,1.7},Distance=0.7,Portal=ladderEntity},{Position={0,8.5,1.7},Distance=0.7},{Position={0,8.5,2},Distance=1}}
    path.Nodes[4].Position={0,0,2}
    local r=h.path({0,0,0},{0,0,2},player)
    check(math.abs(r.cost-1)<0.001 and math.abs(r.marks[3]-0.7)<0.001,"a climb up a ladder costs no movement, as the game counts it")
    Ext.StaticData={Get=function(id) return {Name=id=="move" and "Movement" or "ActionPoint"} end}
    local function boost(id,by,level) return {ActionResourceConsumeMultiplierBoost={ResourceUUID=id,Level=level or 0,Multiplier=by}} end
    player.BoostsContainer={Boosts={{Type="ActionResource",Boosts={{}}},{Type="ActionResourceConsumeMultiplier",Boosts={boost("action",0),boost("move",2),boost("move",1.5),boost("move",9,1)}}}}
    r=h.path({0,0,0},{0,0,2},player)
    check(math.abs(r.cost-3)<0.001 and math.abs(r.length-1)<0.001 and math.abs(r.marks[2]-2.1)<0.001,
        "every factor on movement counts, no other resource's and no other level's: "..tostring(r.cost))
    player.CombatParticipant=nil
    check(h.path({0,0,0},{0,0,2},player).length==nil,"out of a fight a route keeps its plain length")
    player.CombatParticipant={CombatHandle={}}; player.BoostsContainer=nil; path.Nodes=before; Ext.StaticData=static
end
player.CombatParticipant=nil
-- A passage (live 2026-12-13, the wooden hatch: its node at the hatch, the next one on the far
-- side 1045 m off in the level's coordinates): no ladder, not walked, and the legs stop at it.
local hatch=portalEntity("Entity (01c0000100003c01)",{Uuid={EntityUuid="hatch-1"}})
path.Nodes={{Position={0,0,1}},{Position={0,0,2},Portal=hatch},{Position={500,0,500}},{Position={500,0,501}}}
local through=h.path({0,0,0},{500,0,501},player)
check(through.reached and through.ladders==0 and through.passages and through.passages[1].id=="hatch-1",
    "a route through a passage names the passage and counts no ladder")
check(math.abs(through.cost-3)<0.01,"the step through a passage is not counted as walked")
check(#through.nodes==2 and through.nodes[2][3]==2 and through.destination[1]==500,
    "a route's nodes stop at the passage and its destination is on the far side")
check(through.passages[1].landing[1]==500,"a passage keeps where the route comes out")
path.Nodes=flatNodes
-- A target on a rock above the ground (live 2026-11-30: heights 26.7 and 22.8 under a quest
-- character, no route to her): the guide goes to the ground under her that the game routes to.
do
    local realPath=h.path; local asked={}
    -- The game's own "close enough" ends the route on the ground within 6 m, in one search
    -- (2026-12-13; it replaced 25 searches of heights and rings).
    h.path=function(_,to,_,target,near)
        asked[#asked+1]={to=to,target=target,near=near}
        h.lastPath={durationMs=80}
        if (near or 0)>=6 and not target then return {reached=true,cost=9,destination={to[1],0,to[3]}} end
        return {reached=false}
    end
    local r=h.reach({0,0,0},{3,6,4},player,item,3)
    check(r and r.reached and r.approach and r.destination[2]==0 and r.destination[1]==3 and r.destination[3]==4
        and asked[1].target==item and #asked==2 and asked[2].near==6,
        "a target standing where nobody walks is reached at the ground near it, in one wide search")
    -- A wide search that searched and failed: the ground around is no closer, no rings.
    h.path=function() h.lastPath={durationMs=80}; return {reached=false} end
    local none=h.reach({0,0,0},{3,6,4},player)
    check(none and not none.reached and h.lastReach.tried==1,"a wide search that fails ends the fallback, the failed route is kept")
    -- A wide search that did not run (the target off the grid fails at once): heights and rings.
    h.path=function() h.lastPath={durationMs=0}; return {reached=false} end
    local off=h.reach({0,0,0},{3,6,4},player)
    check(off and not off.reached and h.lastReach.tried==26,"a target off the grid still tries the ground under and around it")
    h.path=function() return {reached=true,cost=2,destination={0,0,2}} end
    check(not h.reach({0,0,0},{0,0,2},player).approach,"a route to the target itself is not an approach")
    -- A far target the default search horizon cannot reach (GO Mods' measurement, the
    -- Blighted Village teahouse) is asked once more with the larger horizon.
    local horizons={}
    h.path=function(_,_,_,_,_,horizon)
        horizons[#horizons+1]=horizon or "default"
        if horizon then return {reached=true,cost=270,destination={0,0,2}} end
        return {reached=false,errorCause=1}
    end
    local far=h.reach({0,0,0},{0,0,2},player)
    check(far and far.reached and far.cost==270 and #horizons==2 and horizons[1]=="default" and horizons[2]==256000,
        "a route whose search ran out is asked again with the larger horizon")
    horizons={}
    h.path=function(_,_,_,_,_,horizon) horizons[#horizons+1]=horizon or "default"; return {reached=false,errorCause=3} end
    h.reach({0,0,0},{3,6,4},player)
    local onlyDefault=true; for _,v in ipairs(horizons) do if v~="default" then onlyDefault=false end end
    check(onlyDefault,"a route that failed for another cause is not asked again with the larger horizon")
    horizons={}
    h.path=function(_,_,_,_,_,horizon) horizons[#horizons+1]=horizon or "default"; return {reached=false,errorCause=1} end
    h.reach({0,0,0},{3,6,4},player)
    local ringsLong=#horizons>2; for i=2,#horizons do if horizons[i]~=256000 then ringsLong=false end end
    check(ringsLong,"after the larger horizon the ground around the target is searched with it too")
    h.path=realPath
end
-- A shut door on the only way (GO Mods' finding): the search is asked once more through doors
-- the character cannot open, and the first door the route crosses is said, by name and lock
-- once seen.
do
    path.CheckLockedDoors=nil
    h.path({0,0,0},{0,0,2},player,nil,nil,nil,true)
    check(path.CheckLockedDoors==false,"a door search lets the game's route through doors it cannot open")
    -- Out of a fight the route asks for the player's weighting (off dangerous surfaces), in one
    -- the plain route stays.
    local weighed=0
    path.UsePlayerWeighting=function(self) check(self==path,"the weighting is asked of the route's own request"); weighed=weighed+1 end
    check(h.path({0,0,0},{0,0,2},player).reached and weighed==1 and h.lastPath.weighted,"a calm route keeps off dangerous surfaces")
    local participant=player.CombatParticipant
    player.CombatParticipant={CombatHandle={}}
    h.path({0,0,0},{0,0,2},player)
    check(weighed==1,"a route in a fight is the game's plain one")
    player.CombatParticipant=participant
    path.UsePlayerWeighting=function() error("no weighting here") end
    check(h.path({0,0,0},{0,0,2},player).reached,"an extender without the weighting still routes")
    path.UsePlayerWeighting=nil
    local realPath,all=h.path,Ext.Entity.GetAllEntitiesWithComponent
    local gate={Uuid={EntityUuid="gate"},Transform={Transform={Translate={0.5,0,10}}}}
    local far={Uuid={EntityUuid="far door"},Transform={Transform={Translate={0,0,30}}}}
    Ext.Entity.GetAllEntitiesWithComponent=function(name)
        if name=="IsDoor" then return {far,gate} end
        return all and all(name) or {}
    end
    h.doorCells=nil; h.doorRoutes={}
    local calls={}
    h.path=function(_,_,_,_,_,horizon,doors)
        calls[#calls+1]={horizon=horizon,doors=doors}
        if not doors then return {reached=false,errorCause=3} end
        return {reached=true,cost=40,nodes={{0,0,5},{0,0,10},{0,0,20},{0,0,30},{0,0,40}},destination={0,0,40}}
    end
    local door=h.doorOnWay({0,0,0},{0,0,40},player)
    check(door and door.id=="gate" and math.abs(door.along-10)<0.01 and calls[1].doors,
        "the first door along the route is the one in the way, with how far along it stands")
    check(not door.name and not door.seen,"a door the party has not seen is not named")
    h.doorOnWay({0,0,0},{0,0,40},player)
    check(#calls==1,"the door answer is kept while the party stands")
    -- Two route points 21 m apart (2026-12-20, 718828) with the shut gate between them, and an open
    -- door nearer the way's first point. A tile is what the fork's SampleTile makes: a plain table with
    -- the flags' names; a shut door's own tile has DoorItemBlock, an open one's only Door.
    do
        local wide,sample=h.path,Ext.Navigation.SampleTile
        local open={Uuid={EntityUuid="open door"},Transform={Transform={Translate={1,0,0.5}}}}
        local get=Ext.Entity.GetAllEntitiesWithComponent
        Ext.Entity.GetAllEntitiesWithComponent=function(name) return name=="IsDoor" and {open,far,gate} or {} end
        h.path=function() return {reached=true,cost=21,nodes={{0,0,1},{0,0,22}},destination={0,0,22}} end
        local shut=true
        Ext.Navigation.SampleTile=function(p)
            local z=p[3]
            return {Flags=z<1 and {"Door"} or shut and math.abs(z-10)<0.5 and {"Door","DoorItemBlock"} or {},MaxHeight=0,MinHeight=0}
        end
        h.doorCells=nil; h.doorRoutes={}
        local between=h.doorOnWay({0,0,0},{0,0,22},player)
        check(between and between.id=="gate" and math.abs(between.along-10)<=0.5,
            "a shut door between two far points is found, and the open one beside the way is not it: "..tostring(between and between.id))
        shut=false; h.doorRoutes={}; between=h.doorOnWay({0,0,0},{0,0,22},player)
        check(between and between.id=="open door","with no tile marked shut, the first door near a point of the route, as before")
        Ext.Navigation.SampleTile,Ext.Entity.GetAllEntitiesWithComponent,h.path=sample,get,wide
        h.doorCells=nil
    end
    h.doorRoutes={}; h.visible.gate="visible"; h.states.gate={locked=true}
    door=h.doorOnWay({0,0,0},{0,0,40},player)
    check(door.name=="gate" and door.locked,"a door in sight is named, and said locked when it is")
    h.visible.gate=nil; h.states.gate=nil
    h.doorRoutes={}; calls={}
    h.path=function(_,_,_,_,_,horizon,doors)
        calls[#calls+1]={horizon=horizon,doors=doors}
        if horizon then return {reached=true,cost=40,nodes={{0,0,10}},destination={0,0,40}} end
        return {reached=false,errorCause=1}
    end
    check(h.doorOnWay({0,0,0},{0,0,40},player) and #calls==2 and calls[2].horizon==256000 and calls[2].doors,
        "a door search whose horizon ran out is asked with the larger one")
    h.doorRoutes={}
    h.path=function() return {reached=false,errorCause=3} end
    check(h.doorOnWay({0,0,0},{0,0,40},player)==nil,"with no way even through doors there is no door to say")
    h.path,Ext.Entity.GetAllEntitiesWithComponent=realPath,all
    h.doorCells=nil; h.doorRoutes={}
end
-- A landing behind a rock face, for the walk's jumps and the radar's breath alike: the game's
-- physics ray between them strikes an upright face; with nothing struck, or a floor, it is free.
do
    local jumps=_G.WorldJumps
    _G.WorldJumps=assert(loadfile(root.."/lua/a11y-world-jumps.lua"))()
    local saved={rayBlocked,rayFloor,rayFail}
    rayFail=false; rayBlocked=true; rayFloor=false
    check(h.jumpWalled({0,0,0},{0,0,4})==true,"an upright face between takeoff and landing is a wall")
    rayFloor=true
    check(h.jumpWalled({0,0,0},{0,0,4})==false,"a floor under the ray is none")
    rayBlocked=false
    check(h.jumpWalled({0,0,0},{0,0,4})==false,"nothing struck is no wall")
    -- The ray runs level, 1.5 m above the higher end: down to a landing 3 m lower it does not
    -- slope into the takeoff ledge's own face.
    local cast=Ext.Level.RaycastAll
    local asked
    Ext.Level.RaycastAll=function(from,to,...) asked={from,to}; return cast(from,to,...) end
    h.jumpWalled({0,0,0},{0,-3,4})
    check(asked and asked[1][2]==1.5 and asked[2][2]==1.5,"the wall ray is level at the higher end: "..tostring(asked and asked[2][2]))
    h.jumpWalled({0,-3,0},{0,0,4})
    check(asked[1][2]==1.5 and asked[2][2]==1.5,"and the same up to a higher landing")
    Ext.Level.RaycastAll=cast
    rayFail=true
    check(h.jumpWalled({0,0,0},{0,0,4})==false,"no physics answer is no wall")
    h.jumpWalled({0,0,0},{0,0,4})
    local failed=0
    for _,d in ipairs(h.diagnostics or {}) do if d.kind=="jump-wall-ray-failed" then failed=failed+1 end end
    check(failed==1,"a failed wall ray is logged once: "..failed)
    rayBlocked,rayFloor,rayFail=saved[1],saved[2],saved[3]
    _G.WorldJumps=jumps
end

-- A walk's searches are spread over the frames (live 2026-12-26: a target with no way there held
-- the game 0.6 to 1.2 s): each frame ends once its searches took 20 ms, none is cut, and the
-- searches' own limits do not count the pauses.
do
    local find,begin,micro,before=Ext.Level.FindPath,Ext.Level.BeginPathfindingImmediate,Ext.Utils.MicrosecTime,now
    local searches,cost=0,80
    Ext.Utils.MicrosecTime=nil
    Ext.Level.FindPath=function() searches=searches+1; now=now+cost; return false end
    path.ErrorCause=1
    local route
    local function search() route=h.reach({0,0,0},{0,0,40},player) end
    local step=h.inSteps(search)
    local frames,most,ended=0,0
    repeat local had=searches; ended=step(); frames=frames+1; most=math.max(most,searches-had); now=now+16 until ended
    check(route and not route.reached and searches==3 and most==1 and frames==3,
        "a target with no way there is one search a frame: "..searches.." in "..frames)
    searches=0; step=h.inSteps(search); step()
    check(step(true) and searches==3,"run to its end, the rest is searched at once")
    searches=0; search(); check(searches==3,"outside of it nothing pauses")
    Ext.Level.FindPath=function() searches=searches+1; now=now+cost; return true end
    path.ErrorCause=0; searches=0
    step=h.inSteps(function() route=h.reach({0,0,0},{0,0,2},player) end)
    check(step() and route.reached and searches==1,"a way found at once is never put off")
    local began=h.searchTime()
    step=h.inSteps(function() h.path({0,0,0},{0,0,2},player); h.path({0,0,0},{0,0,2},player) end)
    step(); now=now+5000; step()
    check(math.abs(h.searchTime()-began-0.16)<0.001,"the pause does not count for the searches' limits: "..h.searchTime()-began)
    step=h.inSteps(function() error("search fault") end)
    local ok,err=pcall(step)
    check(not ok and tostring(err):find("search fault",1,true) and h.searching==nil,"a fault is the caller's, as before")
    Ext.Level.FindPath,Ext.Level.BeginPathfindingImmediate,Ext.Utils.MicrosecTime=find,begin,micro
    path.ErrorCause=nil; now=before
end
-- A jump across a gap (GO Mods' idea): a route can start from another point (the landing), and
-- the search takes the game's Jump stats and keeps its answer while the party stands.
do
    path.SourceAdjusted=nil
    h.path({0,0,0},{0,0,2},player,nil,1,nil,nil,{5,0,5})
    check(path.SourceAdjusted and path.SourceAdjusted[1]==5 and path.SourceOriginal[3]==5,"a route asked from the landing starts there")
    local realPath,stats=h.path,Ext.Stats
    Ext.Stats={Get=function(id) return id=="Projectile_Jump" and {TargetRadius=6.5,TargetCeiling=1.2} or nil end}
    local seen
    local tile=Ext.Navigation.SampleTile
    Ext.Navigation.SampleTile=function(p) return {Flags=p[1]==0 and {"WalkBlock2"} or {}} end
    _G.WorldJumps=module("a11y-world-jumps")
    _G.WorldJumps.find=function(grid,nav,from,goal,o)
        seen={o=o,goal=goal,blocked=grid.blocked(0,0,0),open=not grid.blocked(1,0,0)}
        nav.from({0,0,9},goal); nav.to({0,0,3}); nav.to({0,0,12},{0,0,9})
        return {takeoff={0,0,3},landing={0,0,9},gap=6,tried=1},4
    end
    local froms={}
    h.path=function(from,to,_,_,_,horizon,_,source) froms[#froms+1]={source=source,horizon=horizon}; return {reached=false,errorCause=1} end
    local jump=h.jumpToward({0,0,0},{0,0,30},player,3)
    check(seen.blocked and seen.open,"the jump search rejects WalkBlock2 tiles under the dock and accepts clear ground")
    check(jump and jump.gap==6 and seen.o.gapMax==8 and seen.o.up==1.2,"the reach and ceiling are the game's Jump's: "..tostring(seen.o.gapMax))
    check(froms[1].source and froms[1].source[3]==9 and froms[2].horizon==256000 and not froms[3].source,
        "the landing is asked from itself, with the larger horizon when the default runs out")
    local before=#froms
    check(froms[4].source and froms[4].source[3]==9,"the next takeoff is checked from the previous landing")
    check(h.jumpToward({0,0,0},{0,0,30},player,3)==jump and #froms==before,"the jump answer is kept while the party stands")
    h.jumpToward({0,0,0},{0,0,30},player,3,2)
    check(seen.o.maxJumps==2 and #froms>before,"a different jump allowance needs a new search")
    h.jumpToward({0,0,0},{0,0,30},{Stats={Abilities={0,8}}},3,4)
    check(seen.o.gapMax==6,"without a Strength bonus, use the base range in whole metres")
    local surface=h.surface
    h.surface=function(p) return p end
    local start=#froms
    local far=h.jumpToward({0,0,0},{0,0,300},player,3,4)
    check(far.via and far.via[3]==50 and seen.goal==far.via and seen.o.expand,
        "the jump search uses the local point for a distant target and permits a wider search")
    check(#froms==start+4 and froms[start+2].source[3]==9 and not froms[start+2].horizon,
        "the landing gets one local route check without a long horizon retry")
    local probes=0
    h.surface=function(p)
        probes=probes+1
        if probes==8 then return p end
    end
    local detour=h.jumpToward({0,0,0},{0,0,301},player,3,4)
    check(probes==8 and detour.via and math.abs(detour.via[1]+50*math.sin(math.rad(40)))<0.01,
        "the first walkable point can be 40 degrees left")
    probes=0
    local bearings={}
    h.surface=function(p)
        probes=probes+1
        bearings[math.floor(math.deg(math.atan(p[1],p[3]))+0.5)%360]=true
    end
    local blocked=h.jumpToward({0,0,0},{0,0,302},player,3,4)
    local fullCircle=true
    for angle=0,350,10 do if not bearings[angle] then fullCircle=false end end
    check(probes==36 and fullCircle and not blocked.via and seen.goal[3]==302,
        "when all points are blocked, the search checks every direction once and keeps the original goal")
    h.surface=surface
    Ext.Navigation.SampleTile=tile
    h.path,Ext.Stats,_G.WorldJumps=realPath,stats,nil; h.jumpRoutes={}
end
-- The actual landing can be off the original grid. Recheck the crossing from there.
do
    local oldPath,oldSurface,oldWall,oldHazard=h.path,h.surface,h.jumpWalled,h.hazardAt
    local plan={takeoff={0,0,12},landing={0,0,16},gap=4}
    local from,goal={0.5,0,4.5},{0,0,30}
    local blocked=false
    h.surface=function(p) return p end
    h.hazardAt=function() return nil end
    h.jumpWalled=function() return blocked end
    h.path=function(a,b,_,_,_,_,_,source)
        if a==from and b==plan.takeoff then return {reached=true,destination=b,cost=8} end
        if a==plan.landing and source==a and b==goal then return {reached=true,destination=b} end
    end
    local nextJump=h.resumeJump(from,player,plan,goal,3)
    check(nextJump and nextJump.walk.cost==8,"the next takeoff gets a fresh walk from the actual landing")
    blocked=true
    check(not h.resumeJump(from,player,plan,goal,3),"a new obstruction invalidates the plan")
    blocked=false
    check(not h.resumeJump(from,player,plan,{0,0,31},3),"the walk beyond the last jump must still reach the goal")
    h.path,h.surface,h.jumpWalled,h.hazardAt=oldPath,oldSurface,oldWall,oldHazard
end
-- A spoken route is kept while the party stands (2026-12-07: a quest target with no way
-- there searched 470 to 700 ms on every switch back to it); one with no way there stays so
-- within 10 m; the game's events and the layer acting drop them, and a kept answer the next
-- search contradicts is logged.
do
    local realReach=h.reach; local calls=0; local answer=true
    h.reach=function() calls=calls+1; return {reached=answer,cost=5} end
    h.forgetFacts(); h.routesFreshUntil=nil
    h.keptRoute("reach",{0,0,0},{50,0,0},player)
    h.keptRoute("reach",{0.5,0,0},{50,0,0},player)
    check(calls==1,"a route asked again from where the party stands is kept")
    h.keptRoute("reach",{3,0,0},{50,0,0},player)
    check(calls==2,"a route asked after a walk is searched again")
    answer=false; h.forgetFacts()
    h.keptRoute("reach",{3,0,0},{50,0,0},player); h.keptRoute("reach",{9,0,0},{50,0,0},player)
    check(calls==3,"no way there stays so while the party walks within 10 m")
    now=now+11000; answer=true
    h.keptRoute("reach",{3,0,0},{50,0,0},player)
    local note=h.diagnostics[#h.diagnostics]
    check(calls==4 and note.kind=="route-changed" and note.data.was==false and note.data.now==true,
        "a kept answer runs out, and one the next search contradicts is logged")
    h.act(actor,{1,0,0}); actions[#actions]=nil; table.remove(h.diagnostics)
    h.keptRoute("reach",{3,0,0},{50,0,0},player); h.keptRoute("reach",{3,0,0},{50,0,0},player)
    check(calls==6,"right after the layer acts, routes are searched every time")
    now=now-11000; h.reach=realReach; h.forgetFacts(); h.routesFreshUntil=nil
end
-- A death or a pickup drops that entity's facts and the routes to it, nothing else; an item
-- destroyed (an obstacle, a door broken down) can open a way and drops every route and verdict.
do
    local handlers={}
    Ext.Entity.OnCreate=function(name,fn) handlers[name]=fn; return name end
    Ext.Entity.OnDestroy=function() return "destroy" end
    local wh=Host.new()
    local calls=0
    wh.reach=function() calls=calls+1; return {reached=true,cost=5} end
    wh.keptRoute("reach",{0,0,0},{50,0,0},player)
    wh.keptRoute("reach",{0,0,0},{2,0,3},player,lootBody)
    wh.reachable={far={yes=true,at=0}}; wh.facts.lootBody={}
    handlers.Death(lootBody)
    check(wh.facts.lootBody==nil and wh.reachable.far and calls==2,"a death keeps the openings' verdicts")
    wh.keptRoute("reach",{0,0,0},{50,0,0},player); wh.keptRoute("reach",{0,0,0},{2,0,3},player,lootBody)
    check(calls==3,"and the other routes, dropping only the route to the one who died: "..calls)
    handlers.InventoryMember(item)
    check(wh.reachable.far,"a pickup keeps them too")
    handlers.ItemDestroyed(item)
    wh.keptRoute("reach",{0,0,0},{50,0,0},player)
    check(not wh.reachable.far and calls==4,"an item destroyed drops every route and verdict")
    Ext.Entity.OnCreate,Ext.Entity.OnDestroy=nil,nil
end
-- The game's map markers (HUD data context, CurrentPlayer.WorldMap.Markers).
local function uiObject(values) return {GetAllProperties=function() return values end,GetProperty=function(_,key) return values[key] end} end
local function collection(list) return list end
local mapNode=uiObject({DataContext=uiObject({CurrentPlayer=uiObject({
    WorldMap=uiObject({Markers={
        uiObject({Type="CharacterParty",Name="hparty",WorldPos={1,2},Height=0}),
        uiObject({Type="QuestMarker",Name="hhelm",WorldPos={0,2.7},Height=2.3,
            JournalItemView=uiObject({Quest=uiObject({Title="hquest"})})})}}),
    -- The journal as the HUD holds it: one section, two open quests, one finished objective.
    JournalItemContainers=collection({uiObject({QuestViews=collection({
        uiObject({QuestIsInProgress=true,Quest=uiObject({Title="hquest",IsMainQuest=true,Objectives=collection({
            uiObject({Description="hreach",IsCompleted=false,ObjectivePriority=1100}),
            uiObject({Description="hfind",IsCompleted=true,ObjectivePriority=1000})})})}),
        uiObject({QuestIsInProgress=true,Quest=uiObject({Title="hrescue",IsMainQuest=true,Objectives=collection({
            uiObject({Description="hfree",IsCompleted=false,ObjectivePriority=1000})})})}),
        uiObject({QuestIsInProgress=false,Quest=uiObject({Title="hdone",Objectives=collection({})})})})})})})})})
local quests=h.readQuestMarkers(mapNode)
check(#quests==1 and quests[1].name=="Localized hhelm" and quests[1].quest=="Localized hquest" and quests[1].title=="hquest"
    and quests[1].position[1]==0 and quests[1].position[2]==2.3 and quests[1].position[3]==2.7,
    "only quest markers are taken from the map, named in the game's words, WorldPos as x,z and Height as y")
check(h.readQuestMarkers(uiObject({}))==nil,"a widget without the map's markers gives no list")
local journal=h.readJournal(mapNode)
check(#journal==2 and journal[1].title=="hquest" and journal[1].main and journal[1].objectives[1].handle=="hfind"
    and journal[1].objectives[1].done and not journal[1].objectives[2].done,
    "the HUD's journal gives the open quests with their objectives, earliest first; finished quests are left out")
-- Sub quests hang in their parent's view (JournalQuests.xaml, the template of ls:QuestView binds
-- SubQuestViews), in views of the same kind. GetAllProperties hands out a plain table of the
-- view's fields (the extender's NsHelpers.inl); a title is its handle.
local game=assert(loadfile(root.."/tests/game-fixture.lua"))().new()
local function vm(name,props)
    local d=game.view(name,props)
    d.GetAllProperties=function(object)
        local out={}
        for key,value in pairs(game.behind(object).props) do out[key]=game.hand(value) end
        return out
    end
    return d
end
local function vmList(...) return game.list("Noesis::BaseCollection",{...}) end
do
    local function view(title,objective,running,...)
        return vm("ls.QuestView",{QuestIsInProgress=running,SubQuestViews=vmList(...),
            Quest=vm("ls.Quest",{Title=title,IsMainQuest=true,Objectives=vmList(vm("ls.QuestObjective",
                {Description=objective,IsCompleted=false,ObjectivePriority=1000,Steps=vmList()}))})})
    end
    local page=vm("ls.Minimap",{DataContext=vm("ls.DCMinimap",{CurrentPlayer=vm("ls.Player",{JournalItemContainers=vmList(
        vm("ls.QuestCategoryContainer",{QuestViews=vmList(
            view("hrefugees","hkagha",true,view("hgoblins","hleaders",true),view("hritual","hidol",false)),
            view("hover","hnothing",false,view("hoversub","hnothing",true)))}))})})})
    local titles={}
    for _,q in ipairs(h.readJournal(game.hand(page))) do titles[#titles+1]=q.title.."/"..q.objectives[1].handle end
    check(table.concat(titles," ")=="hrefugees/hkagha hgoblins/hleaders",
        "a quest's open sub quests are read with it, finished ones and those of a finished quest are not: "..table.concat(titles," "))
end
-- Quest marks standing close together are drawn as one (map-markers record, log of 2026-12-21
-- 08-10-30: Name s_HandleUnknown, no JournalItemView, one or two marks inside). What the inner
-- ones hold is from the tooltip that lists them (Tooltips.xaml, the ls:MapMarker template: Name,
-- QuestViews with Quest.Title), not from a log.
do
    local UNKNOWN="ls::TranslatedStringRepository::s_HandleUnknown"
    local translated=Ext.Loca.GetTranslatedString
    Ext.Loca.GetTranslatedString=function(handle) return handle==UNKNOWN and "" or translated(handle) end
    local function questView(title) return vm("ls.QuestView",{Quest=vm("ls.Quest",{Title=title})}) end
    local function mark(name,quest,views,inner)
        local list={}
        for i,title in ipairs(views or {}) do list[i]=questView(title) end
        return vm("ls.MapMarker",{Type="QuestMarker",Name=name or UNKNOWN,Height=43.6,WorldPos=game.raw({343.4,-62.9}),
            JournalItemView=quest and questView(quest) or game.none,QuestViews=game.list("Noesis::BaseCollection",list),
            CombinedMapMarkers=game.list("Noesis::BaseCollection",inner or {})})
    end
    local function noted()
        local found={}
        for _,note in ipairs(h.diagnostics) do if note.kind=="merged-quest-mark" then found[#found+1]=note end end
        return found
    end
    local function read(...)
        local page=vm("ls.Minimap",{DataContext=vm("ls.DCMinimap",{CurrentPlayer=vm("ls.Player",
            {WorldMap=vm("ls.WorldMap",{Markers=vmList(...)})})})})
        local out,ids={},{}
        for _,q in ipairs(h.readQuestMarkers(game.hand(page))) do
            out[#out+1]=q.name:gsub("^Localized ","").."="..tostring(q.title)
            check(not ids[q.handle] and q.position[2]==43.6 and q.position[1]==343.4,"each part has the mark's place and a name of its own")
            ids[q.handle]=true
        end
        return table.concat(out," ")
    end
    local plain=read(mark("hgut","hpriestess",{"hpriestess"}))
    check(plain=="hgut=hpriestess" and #noted()==0,"a mark of one quest is itself: "..plain)
    local both=read(mark(nil,nil,{"hgoblins","hdruid"},{mark("hminthara","hgoblins"),mark("hhalsin","hdruid")}))
    check(both=="hminthara=hgoblins hhalsin=hdruid","a merged mark gives each quest its own target: "..both)
    local note=noted()[1]
    check(note and #note.data.marks==2 and note.data.marks[1].quest=="Localized hgoblins","the first one met is logged with what lies in it")
    local bare=read(mark(nil,nil,{"hgoblins","hdruid"},{mark("hminthara"),mark("hhalsin")}))
    check(bare=="quest target=hgoblins quest target=hdruid","inner marks that name no quest leave the quests the tooltip lists: "..bare)
    check(#noted()==1,"and only the first is logged")
    check(read(mark("hhalsin","hdruid",{"hdruid","hcure"}))=="hhalsin=hdruid hhalsin=hcure","one target of two quests is given to both")
    local none=read(mark())
    check(none=="quest target=nil","a mark that says nothing is still a target")
    -- Its row says what it is, not "?".
    local markers=h.questMarkers
    h.questMarkers=function() return h.readQuestMarkers(game.hand(vm("ls.Minimap",{DataContext=vm("ls.DCMinimap",{CurrentPlayer=vm("ls.Player",
        {WorldMap=vm("ls.WorldMap",{Markers=vmList(mark(nil,nil,{"hgoblins","hdruid"}),mark())})})})}))) end
    local rows={}
    h.questRows(rows,nil,nil)
    local names={}
    for i,row in ipairs(rows) do names[i]=row.name.." "..#row.targets end
    check(table.concat(names,", ")=="Localized hgoblins 1, Localized hdruid 1, quest target 1","each quest has its row, and a nameless one is not called \"?\": "..table.concat(names,", "))
    h.questMarkers=markers; Ext.Loca.GetTranslatedString=translated
end
-- The people on the minimap, by entity (2026-12-08): a character marker with its GameObject's
-- EntityUUID joins the sight snapshot with the marker's side; a trader at any distance, as its
-- marker shows, for the scan to keep within its range (2026-12-20); what the server already
-- sided keeps its side.
local peopleNode=uiObject({DataContext=uiObject({CurrentPlayer=uiObject({WorldMap=uiObject({Markers={
    uiObject({Type="CharacterNeutral",GameObject=uiObject({EntityUUID="aaaaaaaa-0000-0000-0000-000000000001"})}),
    uiObject({Type="CharacterEnemy",GameObject=uiObject({EntityUUID="aaaaaaaa-0000-0000-0000-000000000002"})}),
    uiObject({Type="Trader",GameObject=uiObject({EntityUUID="aaaaaaaa-0000-0000-0000-000000000003"})}),
    uiObject({Type="Trader",GameObject=uiObject({EntityUUID="aaaaaaaa-0000-0000-0000-000000000004"})}),
    uiObject({Type="CharacterParty",GameObject=uiObject({EntityUUID="aaaaaaaa-0000-0000-0000-000000000005"})}),
    uiObject({Type="CharacterNeutral"})}})})})})
local people=h.readMinimapPeople(peopleNode)
check(#people==5 and people[1].kind=="neutrals" and people[2].kind=="enemies" and people[3].trader and people[5].kind=="allies",
    "the minimap's people are read by entity with the marker's side, the party's own members as allies; markers without an entity are left out")
-- A trader's icon names no character (2026-12-20: four went without an id in every session); the
-- mark it is drawn from, an entity of its own at the same place, holds the trader's GUID. Review
-- of #18: a passer-by nearer the mark than the trader was taken for them and kept, and two marks
-- close together gave one character twice.
do
    local GRAT,OLLY,PASSER="bbbbbbbb-0000-0000-0000-000000000001","bbbbbbbb-0000-0000-0000-000000000002","bbbbbbbb-0000-0000-0000-000000000003"
    entity(GRAT,{41.5,1,10},{["ecl::Character"]=true}); entity(PASSER,{40,1,10},{["ecl::Character"]=true})
    local function mark(id,at) return {ShownTraderMapMarkerGuid={Trader=id},ShownTraderMapMarkerTranslate={Translate=at}} end
    local marks={mark(OLLY,{41,1,10}),mark(GRAT,{40,1,10})}
    local getAll=Ext.Entity.GetAllEntitiesWithComponent
    Ext.Entity.GetAllEntitiesWithComponent=function(kind)
        -- As the game's client answered on 2026-12-23: no list for the GUID, all marks for the place.
        if kind=="ShownTraderMapMarkerGuid" then return {} end
        if kind=="ShownTraderMapMarkerTranslate" then
            if not marks then error("no such component: "..kind) end
            return marks
        end
        return getAll(kind)
    end
    local function read(icons)
        local markers={}
        for _,m in ipairs(icons) do markers[#markers+1]=uiObject({Type="Trader",WorldPos={m[1],m[3]},Height=m[2],Name=m[4],GameObject=uiObject({})}) end
        local found={}
        for _,p in ipairs(h.readMinimapPeople(uiObject({DataContext=uiObject({CurrentPlayer=uiObject({WorldMap=uiObject({
            Markers=markers})})})})) or {}) do found[#found+1]=p.id..(p.trader and p.kind=="neutrals" and "" or "?")..(p.name and "="..p.name or "") end
        return table.concat(found,",")
    end
    local one=read({{40,1,10,"hgrat"}})
    check(one==GRAT.."=Localized hgrat","the icon gives the trader its mark names, not the passer-by standing on it: "..one)
    local both=read({{40,1,10},{41,1,10}})
    check(both==GRAT,"a trader the client does not hold yet gives no one, not their neighbour a second time: "..both)
    entity(OLLY,{41,1,10},{["ecl::Character"]=true})
    both=read({{40,1,10},{41,1,10}})
    check(both==GRAT..","..OLLY,"and two icons side by side each give their own once both are held: "..both)
    local hidden=read({{41,1,10}})
    check(hidden==OLLY,"a mark without an icon, kept from this player by the game, gives no one: "..hidden)
    check(read({{200,0,200}})=="","an icon with no mark at its place gives no one")
    marks=nil
    check(read({{40,1,10}})=="","an extender without the marks' components gives no one")
    Ext.Entity.GetAllEntitiesWithComponent=getAll
    entities[GRAT]=nil; entities[OLLY]=nil; entities[PASSER]=nil
end
entity("aaaaaaaa-0000-0000-0000-000000000003",{3,0,0},{["ecl::Character"]=true})
entity("aaaaaaaa-0000-0000-0000-000000000004",{80,0,0},{["ecl::Character"]=true})
local realMarkers=h.questMarkers
h.questMarkers=function() end
h.questCache={at=h.time(),scene=h.scene,list={},people=people}
local merged={entities={["aaaaaaaa-0000-0000-0000-000000000001"]="allies"},sightRange=18.5}
h.addMinimapPeople(merged)
check(merged.entities["aaaaaaaa-0000-0000-0000-000000000001"]=="allies"
    and merged.entities["aaaaaaaa-0000-0000-0000-000000000002"]=="enemies",
    "minimap people join the sight snapshot, and what the server sided keeps its side")
check(merged.entities["aaaaaaaa-0000-0000-0000-000000000003"]=="neutrals" and merged.entities["aaaaaaaa-0000-0000-0000-000000000004"]=="neutrals"
    and h.traders["aaaaaaaa-0000-0000-0000-000000000004"] and not h.traders["aaaaaaaa-0000-0000-0000-000000000001"],
    "a trader's marker counts beyond sight range, and only traders' names are kept from their marks")
check(merged.entities["aaaaaaaa-0000-0000-0000-000000000005"]=="allies",
    "a party member no one of the party sees is still listed, as the minimap draws the party everywhere")
-- The minimap is read by the scan, not by each answer; a reading older than two seconds is not
-- used, so people the minimap no longer holds (a dialogue hides it) are not kept as seen.
h.questCache.at=h.time()-3
local stale={entities={},sightRange=18.5}
h.addMinimapPeople(stale)
check(next(stale.entities)==nil and h.traders==nil,"an old reading of the minimap adds no one, and keeps no trader's name")
-- The people in the camera's picture join the sight answer while the cursor is the camera
-- (run 3 of the visibility study, 2026-12-20): in the picture and within the camera's reach of
-- the character, no wall asked; not the party, a body, the nameless, the unseen-by-the-client
-- or the sneaking. The view here: identity view, projection scaled by a tenth, so the picture
-- is the box -10..10 in x and y (feet, chest or head), -10..10 in z.
do
    local scaled={0.1,0,0,0, 0,0.1,0,0, 0,0,0.1,0, 0,0,0,1}
    local identity={1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1}
    local cameraView,query,actorBefore,nameOf=h.cameraView,Ext.Entity.GetAllEntitiesWithComponent,h.actor,_G.Nav.nameOf
    h.cameraView=function() return {view=identity,projection=scaled,layout="columns"} end
    local function person(id,p,extra)
        local e=entity(id,p,{["ecl::Character"]=true}); e.Visual={}
        for k,v in pairs(extra or {}) do e[k]=v end
        return e
    end
    local shown=person("camIn",{5,0,5})
    local beyond=person("camOut",{15,0,0})
    local farAway=person("camFar",{9,0,9}); local farEdge=person("camEdge",{9,9.5,0})
    local mate=person("camMate",{1,0,1},{ClientCharacter={Flags="Active|IsPlayer"}})
    local body=person("camBody",{2,0,2},{Death={}})
    local nameless=person("camNameless",{3,0,3})
    local undrawn=person("camUndrawn",{4,0,4}); undrawn.Visual=nil
    local sneaking=person("camSneak",{6,0,6},{StatusContainer={Statuses={[{}]="SNEAKING"}}})
    local unseen=person("camUnseen",{6,0,5},{Invisibility={}})
    local shroudedRoom=person("camShrouded",{7,0,5},{SightHelper={InShroudedRoom=true}})
    _G.Nav.nameOf=function(e) if e==nameless then return nil end return nameOf(e) end
    Ext.Entity.GetAllEntitiesWithComponent=function(kind)
        if kind=="ClientCharacter" then return {shown,beyond,farAway,farEdge,mate,body,nameless,undrawn,sneaking,unseen,shroudedRoom} end
        return query(kind)
    end
    h.actor={entity=player,id="player",position={0,0,0}}
    h.cameraReach=12; h.cameraPeople=nil
    h.readCameraPeople(h.time())
    local answer={entities={camEdge="enemies"}}
    h.addCameraPeople(answer)
    check(answer.entities.camIn=="neutrals" and not answer.entities.camOut,
        "a creature in the camera's picture joins the sight answer, one outside the picture does not")
    check(answer.entities.camEdge=="enemies","what the server sided keeps its side")
    check(not answer.entities.camMate and not answer.entities.camBody and not answer.entities.camNameless
        and not answer.entities.camUndrawn and not answer.entities.camSneak
        and not answer.entities.camUnseen and not answer.entities.camShrouded,
        "the party, a body, the nameless, one the client draws nothing for and whoever the game hides are not added")
    h.cameraReach=10; h.cameraPeople=nil
    h.readCameraPeople(h.time())
    local near={entities={}}
    h.addCameraPeople(near)
    check(near.entities.camIn and not near.entities.camFar,"only within the camera's reach of the character")
    h.cameraPeople.at=h.time()-3
    local stale={entities={}}
    h.addCameraPeople(stale)
    check(next(stale.entities)==nil,"an old reading of the picture adds no one")
    h.cameraReach=nil
    h.readCameraPeople(h.time())
    local own={entities={}}
    h.addCameraPeople(own)
    check(next(own.entities)==nil,"with the game's own camera the picture adds no one")
    -- The reach is measured across the ground, as the cursor's leash: one 49 m out and 12 m
    -- below is within 50 (a picture a hundred wide here).
    local wide={0.01,0,0,0, 0,0.01,0,0, 0,0,0.01,0, 0,0,0,1}
    h.cameraView=function() return {view=identity,projection=wide,layout="columns"} end
    local below=person("camBelow",{0,-12,49})
    Ext.Entity.GetAllEntitiesWithComponent=function(kind)
        if kind=="ClientCharacter" then return {shown,below} end
        return query(kind)
    end
    -- The tints are read once for the whole picture and handed to the fight's rule; one the
    -- server sided in its last answer keeps that side without asking the fight again.
    local worldUI,visibleShown=_G.WorldUI,h.visible.camIn
    local tints,asked=0,{}
    _G.WorldUI={combatHost={turnSides=function() tints=tints+1; return {camBelow="Enemy"} end,
        relation=function(e,sides)
            asked[#asked+1]=e
            return sides and sides[e.Uuid.EntityUuid]=="Enemy" and "enemies" or "neutrals"
        end}}
    h.visible.camIn="allies"
    h.cameraReach=50; h.cameraPeople=nil
    h.readCameraPeople(h.time())
    local low={entities={}}
    h.addCameraPeople(low)
    check(low.entities.camBelow=="enemies","one 49 m out and 12 m below is in the camera's reach of 50, sided by the fight: "..tostring(low.entities.camBelow))
    check(tints==1 and #asked==1 and asked[1]==below,
        "the turn order is read once a picture and the fight asked only for one the server has not sided: "..tints.." "..#asked)
    check(low.entities.camIn=="allies","one the server sided keeps the side of its last answer")
    -- One in the answer by the picture alone has no side to keep: neutral at first, an enemy as
    -- soon as the turn order says so (review of #20, 2026-12-22).
    local visibleAll=h.visible
    local side="Neutral"
    _G.WorldUI.combatHost.turnSides=function() return {camBelow=side} end
    local function scan()
        h.cameraPeople=nil; h.readCameraPeople(h.time())
        local s={entities={}}; h.visible=s.entities; h.addCameraPeople(s); return s.entities.camBelow
    end
    check(scan()=="neutrals" and h.cameraOnly.camBelow,"first seen by the camera, neutral")
    side="Enemy"
    check(scan()=="enemies","a fight begun makes them the enemy at the next reading")
    h.visible=visibleAll; h.cameraOnly={}
    _G.WorldUI,h.visible.camIn=worldUI,visibleShown
    entities.camBelow=nil
    for _,e in ipairs({shown,beyond,farAway,farEdge,mate,body,nameless,undrawn,sneaking,unseen,shroudedRoom}) do entities[e.Uuid.EntityUuid]=nil end
    h.cameraView,h.actor,_G.Nav.nameOf=cameraView,actorBefore,nameOf
    Ext.Entity.GetAllEntitiesWithComponent=query
end
-- The party on the controlled character's level, wherever it stands (U): not a companion in
-- camp, nor a dead one; a member at 0 is marked downed.
do
    local near=entity("partyNear",{5,0,0},{["ecl::Character"]=true}); near.Health={Hp=0}
    local far=entity("partyFar",{300,0,0},{["ecl::Character"]=true})
    local camp=entity("partyCamp",{1,0,0},{["ecl::Character"]=true}); camp.Level={LevelName="CAMP"}
    local dead=entity("partyDead",{2,0,0},{["ecl::Character"]=true}); dead.Death={}
    local query=Ext.Entity.GetAllEntitiesWithComponent
    Ext.Entity.GetAllEntitiesWithComponent=function(kind)
        if kind=="PartyMember" then return {player,near,far,camp,dead} end
        return query(kind)
    end
    local actorBefore=h.actor
    h.actor={entity=player,id="player",position={0,0,0}}
    local party=h.party() or {}
    local ids={}
    for _,m in ipairs(party) do ids[m.id]=m end
    check(ids.player and ids.partyNear and ids.partyFar and not ids.partyCamp and not ids.partyDead,
        "the party is every living member on this level, however far")
    check(ids.partyNear.downed and not ids.partyFar.downed and ids.partyFar.position[1]==300,"with its place, and a member at 0 marked downed")
    h.actor=actorBefore; Ext.Entity.GetAllEntitiesWithComponent=query
end
h.questMarkers=realMarkers
h.questCache={at=h.time(),scene=h.scene,list=quests,journal=journal}
_G.QuestData={oh={hreach="ESC_Reach",hfree="RES_Free"},obj={ESC_Reach={"ESC"},RES_Free={"RES"}},
    q={ESC={"hquest","MainQuest"},RES={"hrescue","MainQuest"}},cat={MainQuest={10}}}
local function questRows(options)
    local found={}
    for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.kind=="quests" then found[entry.id]=entry end end
    return found
end
local rows=questRows()
local escape,rescue=rows["questrow/hquest"],rows["questrow/hrescue"]
check(escape and escape.questRow and escape.name=="Localized hquest" and escape.objective=="Localized hreach"
    and escape.questId=="ESC" and escape.main and escape.rank==10,
    "one row per open quest, named and with its current objective in the game's words")
check(#escape.targets==1 and escape.targets[1].questMarker and escape.targets[1].near==3
    and escape.targets[1].name=="Localized hhelm" and escape.position[2]==2.3,
    "the map's own marker is the quest's target and the row stands where it is")
check(h.resolve(escape.targets[1].id,actor)==escape.targets[1],"a quest target resolves without sight of the point")
check(rescue and #rescue.targets==0 and rescue.position[1]==0,"a quest with no marker still has its row, at the party")
-- The quest helper: journal objective targets and the objects the story scripts name.
do
    local nav=_G.Nav
    local captive=entity("captive",{9,0,9},{["ecl::Character"]=true})
    local book=entity("book",{4,0,4},{["ecl::Item"]=true})
    _G.Nav=setmetatable({questMarks=function(t)
            if t.handle=="hreach" then return {{entity=item,pos={0,2.5,2.7},name="Helm",marker="HelmMk"}} end
            return {{entity=captive,pos={9,0,9},name="Captive",marker="CaptiveMk"}}
        end},{__index=nav})
    -- The quest's steps with the objective each belongs to: script targets count only for the
    -- objective open now (RES_Free); "later" moves a step of the next one (RES_Talk).
    local resSteps={RES={{"FindCaptive","hfc","RES_Free"},{"FoundRune","hfr","RES_Free"},{"ReadBook","hrb","RES_Free"},
        {"TakeBook","htb","RES_Free"},{"UsedRune","hur","RES_Talk"},{"Freed","hfd","RES_COMPLETION"}}}
    _G.QuestData.steps=resSteps
    _G.QuestTriggers={t={rune={{"RES","FoundRune","take"}},book={{"RES","ReadBook","read"}},other={{"OTHER","X","take"}},
        later={{"RES","UsedRune","use"}},guard={{"RES","FindCaptive","defeat"}},stranger={{"RES","FindCaptive","talk"}},
        lockbox={{"RES","FindCaptive","open"}}},
        byQuest={RES={"rune","book","later","guard","stranger","lockbox"},OTHER={"other"}}}
    -- A chest whose opening sets the flag the journal moves a step on (goal 3, 2026-11-30).
    local lockbox=entity("lockbox",{0,0,-12},{["ecl::Item"]=true})
    local guard=entity("guard",{0,0,12},{["ecl::Character"]=true})
    local stranger=entity("stranger",{12,0,0},{["ecl::Character"]=true})
    local later=entity("later",{3,0,3},{["ecl::Item"]=true})
    h.storyItems={level=h.level,list={{id="rune",name="hrune",holder="thrall",holderName="hthrall",body=true,position={20,0,20}},
        {id="loose",name="hloose",position={6,0,6}},{id="unseen",name="hunseen",position={6,0,7}},
        {id="chestrune",name="hchestrune",holder="chest2",holderName="hchest",position={6,0,8}}}}
    -- Seen by the party at some time: the thrall's body, the book, the loose item (no-spoilers
    -- rule, 2026-11-30: the helper names only what was seen).
    h.noteSeen({thrall="corpses",book="visible",loose="visible"})
    check(h.seen("thrall") and savedLater({"seen","thrall"}),"what the party sees is remembered, and goes to the save")
    -- Another save (another game, or an earlier one): its own memory, so this one's names are not given.
    local keepData=_G.Knowledge.data
    _G.Knowledge.data={}
    check(not h.seen("thrall"),"another save starts with its own seen list")
    _G.Knowledge.data=keepData
    local guide=questRows({questHelp="guide"})
    check(h.storyWanted==true,"guide asks the server for the level's story items")
    local function ids(r) local s={} for _,t in ipairs(r.targets) do s[t.id]=t end return s end
    local e,r=ids(guide["questrow/hquest"]),ids(guide["questrow/hrescue"])
    check(not e["objective/HelmMk/item"],"an objective already under a map marker is not listed twice")
    check(r["objective/CaptiveMk/captive"] and r["objective/CaptiveMk/captive"].journal,
        "an objective's object without a map marker becomes a target of its quest")
    local rune=r["trigger/rune"]
    check(rune and not rune.storyTarget and rune.act=="search" and rune.body and rune.name=="Localized hthrall"
        and not rune.holder,"a story item on a seen body is that body to search, never the item's name")
    check(not r["trigger/guard"],"a step won by defeating someone is never a target: it tells of a fight to come")
    check(r["trigger/stranger"] and r["trigger/stranger"].act=="talk" and r["trigger/stranger"].name=="someone",
        "someone not met yet is a person to talk to, not a name")
    check(r["trigger/lockbox"] and r["trigger/lockbox"].act=="open" and r["trigger/lockbox"].name=="item",
        "an object the journal's flag rules name is a target to open, an unseen one called by what to do")
    check(r["trigger/book"] and r["trigger/book"].act=="read" and not r["trigger/book"].storyTarget,
        "an object the scripts name is a target too, with what the story wants done")
    -- Done with: a step heard from the story, a step in the journal, an item the party took.
    _G.Nav.stepsHeard={["RES/FoundRune"]=true}
    check(not ids(questRows({questHelp="guide"})["questrow/hrescue"])["trigger/rune"],
        "an object whose quest step the story already reached is no longer a target")
    _G.Nav.stepsHeard=nil
    -- The server's answer on reached steps, and the newest heard step naming the objective.
    _G.QuestData.obj.RES_Talk={"RES","htalk"}
    h.questSteps={["RES/FoundRune"]=true}
    local asked=questRows({questHelp="guide"})
    check(not ids(asked["questrow/hrescue"])["trigger/rune"],"a step the server says is reached ends its target")
    local ask; for _,a in ipairs(h.questAsk) do if a.id=="RES" then ask=a end end
    check(ask and #ask.steps==6 and ask.steps[5]=="UsedRune","the client asks the server about every step of an open quest")
    h.questSteps=nil
    _G.Nav.stepsHeard={["RES/FindCaptive"]=1,["RES/UsedRune"]=2}
    check(questRows({questHelp="guide"})["questrow/hrescue"].objective=="Localized htalk",
        "the newest step heard this session gives the row its objective, ahead of the HUD's journal copy")
    _G.Nav.stepsHeard=nil
    check(not ids(guide["questrow/hrescue"])["trigger/later"],"what moves a later objective of the quest is not offered")
    h.questSteps={["RES/Freed"]=true}
    check(not questRows({questHelp="guide"})["questrow/hrescue"],"a quest whose completing step is reached has no row")
    h.questSteps={["RES/#closed"]=true}
    check(not questRows({questHelp="guide"})["questrow/hrescue"],"nor one the story closed")
    h.questSteps=nil
    _G.QuestData.sh={hread={"RES","ReadBook"}}
    journal[2].objectives[1].steps={"hread"}
    check(not ids(questRows({questHelp="guide"})["questrow/hrescue"])["trigger/book"],
        "an object whose step is written in the journal is no longer a target")
    journal[2].objectives[1].steps=nil; _G.QuestData.sh=nil
    _G.QuestTriggers.t.book={{"RES","TakeBook","take"}}
    local tav=entity("tav",{0,0,0},{["ecl::Character"]=true}); tav.PartyMember={}
    book.InventoryMember={Inventory={InventoryIsOwned={Owner=tav}}}
    check(not ids(questRows({questHelp="guide"})["questrow/hrescue"])["trigger/book"],
        "an item the party carries is no longer a target to take")
    book.InventoryMember=nil; entities.tav=nil
    local loose=guide["questrow/story"]
    check(loose and loose.storyRow and #loose.targets==1 and loose.targets[1].id=="story/loose",
        "story items no open quest names have a row of their own, only the ones lying where they were seen")
    local seen=_G.Knowledge.data.seen; _G.Knowledge.data.seen={}
    local unseenBody=ids(questRows({questHelp="guide"})["questrow/hrescue"])["trigger/rune"]
    check(unseenBody and unseenBody.name=="body","a body not seen yet is not named")
    _G.Knowledge.data.seen=seen
    local fogAt=h.fogAt; h.fogAt=function(p) return p[1]<15 end
    check(not ids(questRows({questHelp="guide"})["questrow/hrescue"])["trigger/rune"],"guide leaves out targets on unexplored ground")
    check(ids(questRows({questHelp="lead"})["questrow/hrescue"])["trigger/rune"],"the guide level lists them anywhere on the level")
    h.fogAt=fogAt
    local hints=questRows({questHelp="hints"})
    check(#hints["questrow/hrescue"].targets==0 and not hints["questrow/story"] and h.storyWanted==false,
        "hints keep the map's markers only and stop asking the server")
    h.setFollowed("RES",true)
    check(questRows()["questrow/hrescue"].followed and savedLater({"follow","RES"}),"a followed quest is marked and saved")
    h.setFollowed("RES",false)
    check(not questRows()["questrow/hrescue"].followed,"and can be unfollowed")
    check(not questRows({questHelp="lead",range=5})["questrow/story"],"loose story items stay within the scanner range")
    h.storyItems=nil; _G.Nav=nav; _G.QuestTriggers=nil; _G.QuestData.steps=nil; entities.captive=nil; entities.book=nil; entities.later=nil
    entities.guard=nil; entities.stranger=nil; entities.lockbox=nil
end
-- Goal 4 (2026-11-30): a quest whose target stands on another level. The journal's marker names
-- the level; a found shrine there is the way, else the nearest unexplored opening here, and
-- the area is named only once the party has been there.
do
    _G.QuestData.obj.RES_Free={"RES","hfree","FarMk"}
    _G.QuestData.mk={FarMk={{"SCL_Main_A","Item","far","hfar"}}}
    _G.PlaceData={wp={SCL_Main_A={{"wpScl","hwp","wpuuid",1,2,3}}},lvl={SCL_Main_A="hscl"}}
    _G.Nav.wpUnlocked={wpScl=true}; _G.Nav.wpName=function() return "Shrine" end
    local rescue=questRows({questHelp="guide"})["questrow/hrescue"]
    local travel=rescue and rescue.targets[1]
    check(travel and travel.travel and travel.name=="fast travel: Shrine" and rescue.otherArea==true and not travel.area,
        "a target on another level leads to a found shrine there; an area not visited is not named")
    h.noteLevel("SCL_Main_A")
    travel=questRows({questHelp="guide"})["questrow/hrescue"].targets[1]
    check(travel and travel.area=="Localized hscl","a visited area is named")
    _G.Nav.wpUnlocked={}
    local frontier=h.frontier
    h.frontier=function() return {{id="frontier/9",position={30,0,0},cells=1}} end
    local toward=questRows({questHelp="guide"})["questrow/hrescue"].targets[1]
    check(toward and toward.name=="passage toward the target" and toward.position[1]==30,
        "with no shrine found there, the nearest unexplored opening is the way toward the target")
    local hinted=questRows({questHelp="hints"})["questrow/hrescue"].targets[1]
    check(not (hinted and hinted.otherLevel), "the hints level does not lead off the level")
    h.frontier=frontier
    _G.QuestData.obj.RES_Free={"RES"}; _G.QuestData.mk=nil; _G.PlaceData=nil; _G.Nav.wpUnlocked=nil; _G.Nav.wpName=nil
end
-- Goal 5 (2026-11-30): a quest with no target at all says so, with something to do now.
do
    local frontier=h.frontier
    h.frontier=function() return {{id="frontier/7",position={0,0,20},cells=1}} end
    local rescue=questRows({questHelp="hints"})["questrow/hrescue"]
    check(rescue and rescue.noTarget=="map" and rescue.targets[1] and rescue.targets[1].explore
        and rescue.targets[1].name=="unexplored place" and rescue.targets[1].position[3]==20,
        "no target: the nearest unexplored place is offered to go to now")
    actor.combat=true
    rescue=questRows({questHelp="hints"})["questrow/hrescue"]
    check(rescue.noTarget=="combat" and #rescue.targets==0, "in a fight the row says to fight, and offers nothing to walk to")
    actor.combat=false
    h.frontier=function() return {} end
    rescue=questRows({questHelp="hints"})["questrow/hrescue"]
    check(rescue.noTarget=="explored" and #rescue.targets==0, "with nothing left unexplored the row says so")
    check(not questRows({questHelp="off"})["questrow/hrescue"].noTarget, "with the helper off nothing is added")
    h.frontier=frontier
end
_G.QuestData=nil
h.questCache=nil
-- Remembered objects: what was in sight stays listed, where it was last seen, once out of sight.
local options={rememberSeen=true,marks=true}
h.scan({0,0,0},10,actor,options)
local wasVisible=h.visible.chest; h.visible.chest=nil
local remembered
for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then remembered=entry end end
check(remembered and remembered.remembered and remembered.marker and remembered.kind=="containers",
    "a container seen before is listed as remembered once out of sight")
check(h.resolve("chest",actor)==remembered,"a remembered object resolves for walking without sight")
local noMemory=true
for _,entry in ipairs(h.scan({0,0,0},10,actor,{})) do if entry.id=="chest" then noMemory=false end end
check(noMemory,"with the setting off nothing out of sight is remembered")
-- Traps, from the server's answer to the list. The things are the game's own: component names from
-- the object census of WLD_Main_A (2026-12-09, S_CHA_TrapRoom_Gaspit1 and the tripwire of the bandit
-- cave, "ecl::Item" for the server's "esv::Item"), the story's answers from the Osiris logs
-- (2026-12-14 09-47-06 and 2026-12-19: DB_PerceptionSkillCheck(character, item, 1 or 0) with the
-- names in front of the ids; IsTrapArmed 1 for the tripwire, the vent, the cage door and the
-- chest of the tunnel, no value for a buried mound).
do
    local game=assert(loadfile(root.."/tests/game-fixture.lua"))().new()
    local function id(n) return "00000000-0000-4000-8000-00000000000"..n end
    local ids={wire=id(1),vent=id(2),mound=id(3),cage=id(4),chest=id(5),portrait=id(6)}
    local function thing(key,x,names,components)
        names[#names+1]="ecl::Item"; names[#names+1]="ls::LevelComponent"
        components=components or {}
        components.GetAllComponentNames=function() return names end
        components.Uuid=game.struct("ls::uuid::Component",{EntityUuid=ids[key]})
        components.Transform=game.struct("ls::TransformComponent",{Transform=game.struct("ls::Transform",{Translate=game.raw({x,0,1})})})
        entities[ids[key]]=game.hand(game.entity(components))
        aggregate.ServerSightAggregatedData.Entities[key.."-sight"]={Entity=entities[ids[key]]}
    end
    local disarm={"eoc::CanBeDisarmedComponent","eoc::DisarmableComponent","eoc::spell_cast::CanBeTargetedComponent"}
    local function with(...) local out={table.unpack(disarm)}; for _,name in ipairs({...}) do out[#out+1]=name end; return out end
    local use="eoc::item_template::UseActionComponent"
    thing("wire",1,with(use)); thing("vent",2,with()); thing("mound",3,{use})
    thing("cage",4,with(use,"eoc::item::DoorComponent")); thing("chest",5,with(use,"eoc::inventory::OwnerComponent"))
    thing("portrait",6,with(use))
    local keep={compSet=_G.Nav.compSet,nameOf=_G.Nav.nameOf,viewshed=player.SightEntityViewshed,visible=h.visible,states=h.states,
        load=Ext.IO.LoadFile}
    local plain=keep.compSet
    _G.Nav.compSet=function(e)
        if type(e)=="table" then return plain(e) end
        local set={}
        for _,full in ipairs(e:GetAllComponentNames()) do
            set[full]=true; set[(full:match("([^:]+)$"):gsub("Component$",""))]=true
        end
        return set
    end
    player.SightEntityViewshed={Viewshed={"wire-sight","vent-sight","mound-sight","cage-sight","chest-sight","portrait-sight"}}
    local armed={[ids.wire]=1,[ids.vent]=1,[ids.cage]=1,[ids.chest]=1,[ids.portrait]=1}
    local checked={}
    Osi.IsTrapArmed=function(thing) return armed[thing] end
    Osi.DB_PerceptionSkillCheck={Get=function(_,who,what,result)
        check(who==nil and what==nil and result==1,"only checks that succeeded are asked for, whoever made them")
        local rows={}
        for _,row in ipairs(checked) do if row[3]==result then rows[#rows+1]=row end end
        return rows
    end}
    local function noticed(name,key,result) checked[#checked+1]={"S_Player_Wyll_c774d764-4a17-48dc-b470-32ace9ce447d",name.."_"..ids[key],result} end
    local function look()
        local answer=Server.snapshot(player,65536,h.sequence)
        h.pending[h.sequence]={scene=h.scene,at=h.time()}
        check(h.accept(answer),"the answer is taken")
        local byKey,rows={},{}
        for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do rows[entry.id]=entry end
        for key,thingId in pairs(ids) do byKey[key]=rows[thingId] end
        return byKey,answer
    end
    local function untold(row) return not row or row.kind~="traps" and not row.trap end
    -- Armed, in plain sight, and nobody has noticed: not a word, whatever the game would answer.
    noticed("S_GOB_GoblinHeretic_CageDoor","cage",0)
    local seenNow,answer=look()
    check(next(answer.traps)==nil,"a trap nobody has noticed never leaves the server")
    for _,state in pairs(answer.states) do check(state.trap==nil,"nor as a state") end
    check(seenNow.cage and seenNow.cage.kind=="doors" and untold(seenNow.cage),"an unnoticed trap on a door is not told")
    check(seenNow.chest and seenNow.chest.kind=="containers" and untold(seenNow.chest),"nor one on a chest")
    check(seenNow.portrait and seenNow.portrait.kind=="objects" and untold(seenNow.portrait),"nor one on a thing in plain sight")
    check(untold(seenNow.wire) and untold(seenNow.vent),"nor a trap that is nothing else")
    -- Noticed: each is told as what it is.
    noticed("S_GOB_Checkpoint__Tripwire_A_000","wire",1); noticed("S_CHA_TrapRoom_Gaspit1","vent",1)
    noticed("S_GOB_BuriedMound_05","mound",1); noticed("S_GOB_GoblinHeretic_CageDoor","cage",1); noticed("S_DEN_TunnelChest","chest",1)
    seenNow=look()
    check(seenNow.wire and seenNow.wire.kind=="traps","a found tripwire is a trap")
    check(seenNow.vent and seenNow.vent.kind=="traps","a found vent is listed, though it offers nothing to use")
    check(seenNow.cage.kind=="doors" and seenNow.cage.trap,"a found trap on a door is a state of the door")
    check(seenNow.chest.kind=="containers" and seenNow.chest.trap,"and on a chest one of the chest")
    check(seenNow.mound and untold(seenNow.mound),"a buried mound found by the same check is no trap")
    check(untold(seenNow.portrait),"what was not noticed stays untold beside those that were")
    check(h.recheck(seenNow.chest).trap,"read anew before it is said, the state is still there")
    -- Out of sight the row stays a trap; one disarmed is none.
    player.SightEntityViewshed={Viewshed={}}
    seenNow=look()
    check(seenNow.vent and seenNow.vent.remembered and seenNow.vent.kind=="traps","a found trap out of sight is remembered as one")
    armed[ids.chest]=0
    check(untold(look().chest),"a disarmed one is no trap any more")
    -- The memory's file outlives the save: in one from before the find the row must tell nothing.
    checked={}
    seenNow=look()
    check(untold(seenNow.wire) and untold(seenNow.vent) and untold(seenNow.cage),"an earlier save does not know the trap")
    noticed("S_GOB_Checkpoint__Tripwire_A_000","wire",1)
    player.SightEntityViewshed={Viewshed={"wire-sight"}}; look()
    player.SightEntityViewshed={Viewshed={}}; entities[ids.wire]=nil
    check(look().wire,"a found one the client no longer holds is still remembered")
    checked={}
    check(look().wire==nil,"and in the earlier save it is not listed at all")
    for _,thingId in pairs(ids) do entities[thingId]=nil; h.forgetFacts(thingId) end
    Osi.IsTrapArmed,Osi.DB_PerceptionSkillCheck=nil,nil
    _G.Nav.compSet=keep.compSet; player.SightEntityViewshed=keep.viewshed
    h.visible,h.states,h.traps=keep.visible,keep.states,{}
end
-- One the game takes out of the world is not listed (2026-12-08: the windmill's rope, taken off
-- stage once used, stayed "seen earlier"): the game holds it invisible. It is kept in memory: a
-- save from before puts it back, and it is "seen earlier" again.
do
    local chestEntity=entities.chest
    chestEntity.Invisibility={field_0=4}
    local row; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then row=entry end end
    check(row==nil,"a remembered object the game holds invisible is not listed")
    chestEntity.Invisibility=nil
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then row=entry end end
    check(row and row.remembered,"back in the world (an older save loaded), it is listed as seen earlier again")
    -- Picked up the same way: in an inventory it is not listed, and kept for a save from before.
    chestEntity.InventoryMember={Inventory={}}
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then row=entry end end
    check(row==nil,"a remembered object someone picked up is not listed")
    chestEntity.InventoryMember=nil
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then row=entry end end
    check(row and row.remembered,"lying where it was again (an older save loaded), it is listed as seen earlier again")
end
-- The server knows of what is gone where the client was not told (2026-12-27: the owlbear cub, off
-- stage on its way to the camp, still stood on the client).
do
    local Server=module("a11y-world-server")
    local cub=entity("cub",{0,0,5},{["ecl::Character"]=true})
    h.forgetGone(); h.visible.cub="neutrals"; h.scan({0,0,0},10,actor,options); h.visible.cub=nil
    local function find(id) for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id==id then return entry end end end
    local function asks(id) for _,asked in ipairs(h.takeGoneAsk() or {}) do if asked==id then return true end end return false end
    check(find("cub") and find("cub").remembered,"unanswered, a remembered person stays listed")
    check(asks("cub") and not asks("cub"),"the server is asked about them once")
    find("cub"); check(not asks("cub"),"and not again at the next scan")
    h.gone=Server.gone({"cub","chest"})
    check(find("cub") and find("chest"),"still in the world: both stay")
    cub.OffStage={}; local answer=Server.gone({"cub","chest"}); cub.OffStage=nil
    check(answer.cub==true and answer.chest==false,"off stage on the server is gone, the chest is not")
    h.gone=answer
    check(find("cub")==nil and find("chest"),"the one gone is not listed, though the client holds it; the other is")
    local clock,sightAt=h.time,h.sightAt; local later=clock()+6; h.time=function() return later end; h.sightAt=later
    find("cub"); check(asks("cub"),"asked again after a while"); h.time,h.sightAt=clock,sightAt
    h.gone=Server.gone({"cub"}); check(find("cub"),"back in the world, they are seen earlier again")
    h.gone={cub=true}; h.visible.cub="neutrals"; check(find("cub") and not find("cub").remembered,"in sight they are listed whatever was answered")
    h.visible.cub=nil; check(find("cub"),"and an old answer does not hide them afterwards")
    cub.InventoryMember={Inventory={}}; check(Server.gone({"cub"}).cub,"in an inventory is gone"); cub.InventoryMember=nil
    entities.cub=nil
    local osi=Osi; Osi={}
    Osi.Exists=function() return 0 end; check(Server.gone({"cub"}).cub==true,"what does not exist is gone")
    Osi.Exists=function() return 1 end; check(Server.gone({"cub"}).cub==false,"what exists but cannot be read is not")
    Osi.Exists=function() error("no story") end; check(Server.gone({"cub"}).cub==false,"nor when nobody can say")
    Osi=osi; h.forgetGone()
end
-- One the client is unloading (2026-12-27, 473956.819: "Objekte, früher gesehen, Südosten, 48.3
-- Meter"): the "facts-changed-unseen" lines of that day show the name gone, and CanBeTargeted,
-- Health, CanMove and the inventory's OwnerComponent removed, the use action left. The memory
-- keeps what was read whole and says that.
do
    local function find(id) for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id==id then return entry end end end
    local whole={["ecl::Item"]=true,UseAction=true,CanBeTargeted=true,Health=true,InventoryOwner=true,
        ["eoc::inventory::OwnerComponent"]=true,["eoc::item_template::CanMoveComponent"]=true,HasOpened=true}
    local crate=entity("crate",{0,0,4},whole)
    local husk=entity("husk",{0,0,5},{["ecl::Item"]=true,["eoc::item_template::CanMoveComponent"]=true})
    local nameOf,contentsOf=_G.Nav.nameOf,_G.Nav.contentsOf
    _G.Nav.nameOf=function(e) if e._loading then return nil end return e==crate and "Wooden crate" or nameOf(e) end
    _G.Nav.contentsOf=function(e) return e==crate and {} or contentsOf(e) end
    local function unload(e,left) e._loading=true; e._components=left; h.forgetFacts(e.Uuid.EntityUuid) end
    h.visible.crate="visible"; h.visible.husk="visible"
    check(find("crate").name=="Wooden crate" and find("crate").kind=="containers" and find("crate").contents=="empty","in sight and whole, it is itself")
    unload(crate,{["ecl::Item"]=true,UseAction=true}); find("crate")
    h.visible.crate=nil; h.visible.husk=nil
    local row=find("crate")
    check(row and row.remembered and row.name=="Wooden crate" and row.kind=="containers",
        "unloaded, still in the last sight list, it does not spoil its row: "..tostring(row and row.name))
    check(row.contents=="empty","and an emptied one is still known as empty")
    unload(husk,{["ecl::Item"]=true})
    row=find("husk")
    check(row and row.remembered and row.name=="husk" and row.kind=="items","one with nothing left to use is not forgotten for it")
    -- Whole again, it is read live as before.
    crate._loading=nil; crate._components={["ecl::Item"]=true,InventoryOwner=true,Health=true,CanBeTargeted=true}; crate.Health={Hp=3,MaxHp=5}
    h.forgetFacts("crate"); row=find("crate")
    check(row and row.remembered and row.health=="3 of 5" and row.contents=="unsearched","one the client holds whole is read live")
    -- One never seen whole has nothing to remember.
    local ghost=entity("ghost",{0,0,6},{["ecl::Item"]=true,UseAction=true}); ghost._loading=true
    h.visible.ghost="visible"; check(find("ghost"),"in sight it is listed")
    h.visible.ghost=nil; check(find("ghost")==nil,"out of sight nothing of it is remembered")
    _G.Nav.nameOf,_G.Nav.contentsOf=nameOf,contentsOf
    for _,id in ipairs({"crate","husk","ghost"}) do entities[id]=nil; h.forgetFacts(id); _G.Knowledge.set({"objects","A","rows",id},nil) end
end
-- A trader the minimap marks keeps the scan's range like anyone (2026-12-20: one 300 m off among
-- the neutrals nearby was wrong); within it, one the client holds nameless is named by his mark.
do
    entity("stall",{0,0,5},{["ecl::Character"]=true}); entity("farstall",{0,0,30},{["ecl::Character"]=true})
    h.visible.stall="neutrals"; h.visible.farstall="neutrals"; h.traders={stall="Grat",farstall="Olly"}
    local nameOf=_G.Nav.nameOf
    _G.Nav.nameOf=function(e) if e==entities.stall then return nil end return nameOf(e) end
    local listed={}
    for _,entry in ipairs(h.scan({0,0,0},10,actor,{})) do listed[entry.id]=entry end
    _G.Nav.nameOf=nameOf
    check(listed.stall and not listed.farstall,"a trader beyond the scan's range is not listed, as no one there is")
    check(listed.stall and listed.stall.name=="Grat","a trader the client holds without a name is named by his mark: "..tostring(listed.stall and listed.stall.name))
    _G.Nav.nameOf=function(e) if e==entities.stall then return nil end return nameOf(e) end
    h.scan({0,0,0},10,actor,options); h.visible.stall=nil; local met
    for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="stall" then met=entry end end
    _G.Nav.nameOf=nameOf
    check(met and met.remembered and met.name=="Grat","and remembered by it")
    h.visible.stall=nil; h.visible.farstall=nil; h.traders=nil; entities.stall=nil; entities.farstall=nil
end
-- The game's own target that the acting character does not see (another of the party does,
-- 2026-12-04: far enemies said by name alone): read from the creature, its side from the fight.
do
    local far=entity("far",{0,0,20},{["ecl::Character"]=true})
    _G.WorldUI={combatHost={relation=function(e) return e==far and "enemies" or "neutrals" end}}
    local row=h.targetItem(far)
    check(row and row.id=="far" and row.kind=="enemies" and row.position[3]==20,"a target outside sight is an enemy item: "..tostring(row and row.kind))
    _G.WorldUI=nil
    row=h.targetItem(far)
    check(row and row.kind=="neutrals","without the fight's side it is a stranger")
    check(h.targetItem(nil)==nil,"no entity, no item")
    entities.far=nil
end
-- A person seen before stays "seen earlier" while they stand where they were seen, never
-- forgotten after a time (the player's rule, 2026-12-19); one who moved or died is forgotten until
-- seen again. Said from the memory: the side they had when seen, no health read out of sight.
do
    local goblin=entity("goblin",{0,0,6},{["ecl::Character"]=true})
    h.visible.goblin="enemies"
    h.scan({0,0,0},10,actor,options)
    h.visible.goblin=nil
    local function find() for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="goblin" then return entry end end end
    local row=find()
    check(row and row.remembered and row.kind=="enemies" and row.health==nil,
        "a person seen before, out of sight on the spot, is listed as seen earlier with the side last seen: "..tostring(row and row.kind))
    -- Not as the live creature: out of sight it is no target to aim at or attack, and the
    -- game's target is not found as the memory.
    check(row and row.entity==nil,"a remembered person is listed without the live creature, though the client holds it")
    -- One the client no longer holds (a summon that expired) is not listed, and not forgotten:
    -- once the client holds them again on the spot they are seen earlier again.
    entities.goblin=nil
    check(find()==nil,"a remembered person the client does not hold is not listed")
    entities.goblin=goblin
    check(find(),"and is listed again once the client holds them on the spot")
    goblin.Transform.Transform.Translate={1,0,6}
    check(find(),"shifting a metre on the spot keeps them in mind")
    -- The goblin camp's trader walks between points beside his stall up to 6.8 m apart.
    goblin.Transform.Transform.Translate={6.8,0,6}
    check(find(),"going about their spot, 6.8 m off, keeps them in mind")
    goblin.Transform.Transform.Translate={0,0,-2}
    check(find()==nil,"one who walked away out of sight is forgotten")
    goblin.Transform.Transform.Translate={0,0,6}
    check(find()==nil,"and stays forgotten when back on the spot unseen")
    h.visible.goblin="enemies"; h.scan({0,0,0},10,actor,options); h.visible.goblin=nil
    goblin.Death={}; goblin._components.Death=true
    check(find()==nil,"one who died out of sight is forgotten, not listed as a body unseen")
    entities.goblin=nil
    -- The party is never remembered: the game shows every member's portrait.
    local friend=entity("friend",{0,0,4},{["ecl::Character"]=true})
    friend.PartyMember={}; friend._components.PartyMember=true
    h.visible.friend="allies"; h.scan({0,0,0},10,actor,options); h.visible.friend=nil
    local kept=false
    for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="friend" then kept=true end end
    check(not kept,"a party member out of sight is not remembered")
    entities.friend=nil
    -- With the camera's reach, what is kept is measured from the character, not the cursor.
    local far=entity("faraway",{0,0,30},{["ecl::Character"]=true})
    h.visible.faraway="enemies"
    local seen=false
    for _,entry in ipairs(h.scan({0,0,60},10,actor,options,50)) do if entry.id=="faraway" then seen=true end end
    check(seen,"within the camera's reach of the character it is listed wherever the cursor is")
    seen=false
    for _,entry in ipairs(h.scan({0,0,60},10,actor,options)) do if entry.id=="faraway" then seen=true end end
    check(not seen,"without the reach the scanner range around the cursor still decides")
    h.visible.faraway=nil; entities.faraway=nil
    -- The reach is across the ground, as the cursor's leash: a chest 49 m out and 12 m below,
    -- where the cursor goes, is listed in sight and remembered; without the reach the range
    -- is measured as before.
    local low=entity("lowChest",{0,-12,49},{["ecl::Item"]=true,InventoryOwner=true})
    local function lowListed(reach)
        for _,entry in ipairs(h.scan({0,0,0},50,actor,options,reach)) do if entry.id=="lowChest" then return entry end end
    end
    h.visible.lowChest="visible"
    check(lowListed(50),"a chest 49 m out and 12 m below is within the camera's reach of 50")
    check(lowListed()==nil,"without the reach a range of 50 still measures the height")
    h.visible.lowChest=nil
    local remembered=lowListed(50)
    check(remembered and remembered.remembered,"and remembered within that reach once out of sight")
    entities.lowChest=nil
    -- An object the client does not hold stays seen earlier, as before.
    remembered=lowListed(50)
    check(remembered and remembered.remembered,"a remembered object the client does not hold is still listed")
end
-- A body is remembered as a body. One that lives again (a save loaded from before
-- the fight, 2026-12-05: five bandits remembered as bodies were listed with their live place and
-- health, "seen earlier", out of sight; the 2026-12-04 gallery bandits were the same) is a
-- memory of a time that is gone: forgotten, not listed from its live data.
do
    local bandit=entity("bandit",{0,0,5},{["ecl::Character"]=true})
    h.visible.bandit="corpses"
    h.scan({0,0,0},10,actor,options)
    h.visible.bandit=nil
    _G.WorldUI={combatHost={relation=function(e) return e==bandit and "enemies" or "neutrals" end}}
    local row; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="bandit" then row=entry end end
    check(row==nil,"a remembered body that lives again, out of sight, is not listed: "..tostring(row and row.kind))
    _G.WorldUI=nil
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="bandit" then row=entry end end
    check(row==nil,"and it stays forgotten")
    entities.bandit=nil
end
-- A body seen before is still a body once out of sight, and one searched and emptied stays
-- done with (live 2026-12-03: the looted fisher came back as an unsearched container).
do
    local nav=_G.Nav
    _G.Nav=setmetatable({lootOpened=function(e) return e.Loot and (e.Loot.Flags//2)%2==1 end,
        bodyContentsOf=function(e) return e.bodyItems or {} end},{__index=nav})
    lootBody.Loot={Flags=3}; lootBody.bodyItems={}
    h.scan({0,0,0},10,actor,options)
    local wasSeen=h.visible.lootBody; h.visible.lootBody=nil
    local body; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="lootBody" then body=entry end end
    check(body and body.remembered and body.kind=="corpses" and body.contents=="empty",
        "a searched empty body out of sight stays an empty body, not an unsearched container")
    h.visible.lootBody=wasSeen; lootBody.Loot=nil; lootBody.bodyItems=nil; _G.Nav=nav
end
-- Doors and ways out are kept even with the setting off (2026-12-01: the door out of a cave).
h.scan({0,0,0},10,actor,{})
local doorVisible=h.visible.door; h.visible.door=nil
local keptDoor
for _,entry in ipairs(h.scan({0,0,0},10,actor,{})) do if entry.id=="door" then keptDoor=entry end end
check(keptDoor and keptDoor.remembered,"a door seen before stays listed with the setting off")
h.visible.door=doorVisible
-- A door that carried the party (a portal jump) is the way back, listed among the exits
-- wherever the cursor is; a portal whose door was never seen is not given away.
do
    local nav=_G.Nav
    _G.Nav=setmetatable({
        portalTables=function() return {{100,0,100,0,0,0,1,2},{1,0,0,100,0,100,2,1},{5,0,5,200,0,200,2,3}} end,
        regionOf=function(p) return p[1]<50 and 2 or 1 end,
        levelIndex=function() return {door={x=1,y=0,z=0},hatch={x=5,y=0,z=5}} end},{__index=nav})
    h.noteJump({100,0,101},{0,0,1})
    local saved=_G.Knowledge.get("wayBack")
    check(savedLater({"wayBack","A","2"}) and saved.A and saved.A["2"] and saved.A["2"].row==2,"the way back is saved in the save, for the island arrived on")
    local function wayBackRow()
        local back,hatch
        for _,entry in ipairs(h.scan({40,0,40},10,actor,{})) do
            if entry.id=="door" and entry.leads=="the way you came in" then back=entry end
            if entry.id=="hatch" then hatch=entry end
        end
        return back,hatch
    end
    local back,hatch=wayBackRow()
    check(back and back.roomExit,"the way back is an exit wherever the cursor is")
    check(not hatch,"an unseen portal door is not listed")
    -- Out of the cave through its entrance: the island outside has its own way back now, and
    -- the cave keeps its own (2026-12-13: one per level, and a save loaded in the cave had none).
    h.noteJump({1,0,1},{100,0,99})
    check(saved.A["1"] and saved.A["1"].row==1 and saved.A["2"].row==2,"leaving the cave leaves the cave's way back alone")
    check(wayBackRow(),"a save loaded in the cave lists its way back")
    -- Another save (another game, or one from before the cave) has none of this one's.
    local keepData=_G.Knowledge.data; _G.Knowledge.data={}
    check(not wayBackRow(),"another save has no way back of this one's")
    _G.Knowledge.data=keepData
    -- An arrival on no known island keeps none.
    local regionless=_G.Nav
    _G.Nav=setmetatable({portalTables=function() return {{100,0,100,0,0,0,1,nil},{1,0,0,100,0,100,nil,1}} end},{__index=regionless})
    h.noteJump({100,0,101},{0,0,1})
    check(saved.A["nil"]==nil,"an arrival on no island keeps no way back")
    _G.Nav=regionless
    _G.Nav=nav
end
entities.chest=nil
local kept
for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then kept=entry end end
check(kept and kept.remembered and kept.name=="chest","an object the client no longer holds is kept as last seen")
entities.chest=chest
chest._components["eoc::inventory::MemberComponent"]=true; chest.InventoryMember={Inventory="bag"}
h.forgetFacts("chest") -- the game's InventoryMember event
local gone=true
for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then gone=false end end
check(gone,"an object picked up is forgotten")
chest._components["eoc::inventory::MemberComponent"]=nil; chest.InventoryMember=nil; h.visible.chest=wasVisible
-- The player's own marks, per level, saved at once.
local mark=h.addMark({1,0,1},"chest")
check(mark.name=="Mark 1, chest" and savedLater({"marks","A","rows",mark.id}),"a mark is numbered, named and saved for the level")
-- Filed under its own id, never the level's whole list (review of the multiplayer branch,
-- 2026-12-20): a mark set before the save's store came replaced the save's marks, numbered 1.
check(not savedLater({"marks","A"}),"a mark never files the level's whole list")
do
    -- The save's store arrives with a mark 1 already in it, after this player set one.
    local saved={id="mark/1",name="Mark 1, door",position={5,0,5}}
    _G.Knowledge.onMessage({cmd="piece",path={"marks","A","rows"},values={["mark/1"]=saved}})
    check(#h.marks()==2 and h.marks()[1].id~=h.marks()[2].id,"a mark set before the store came keeps beside the save's own")
    local second=h.addMark({2,0,2})
    check(second.name=="Mark 2" and second.id~=mark.id and second.id~="mark/1","the next mark is numbered after the highest held, under a new id")
    check(h.removeMark("mark/1") and savedLater({"marks","A","rows","mark/1"}) and #h.marks()==2,"a save's mark is removed by its own key")
    check(h.removeMark(second.id) and #h.marks()==1,"and a new one by its id")
end
local markRow
for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.mark then markRow=entry end end
check(markRow and markRow.kind=="marks" and markRow.id==mark.id and h.resolve(mark.id,actor)==markRow,
    "a mark is listed and resolves for walking")
local hiddenMark=true
for _,entry in ipairs(h.scan({0,0,0},10,actor,{})) do if entry.mark then hiddenMark=false end end
check(hiddenMark,"with marks off no mark is listed")
check(h.removeMark(mark.id) and #h.marks()==0,"a mark can be removed")
path.DestinationReached=false
check(not h.path({0,0,0},{0,0,4},player,item).reached,"partial object approaches are rejected")
path.DestinationReached=true
-- Every record goes to the layer's log, channel world-nav, whole; the log writes a value JSON
-- cannot take as text (tests/log.lua), so nothing is cut here (2026-12-04: every "command"
-- record was lost in silence).
local logged={}
_G.Log={channel=function(name,options) return {record=function(kind,data) logged[#logged+1]={channel=name,console=options.console,kind=kind,data=data} end} end}
check(h.act(actor,{0,0,2},item,false) and #actions==1,"action uses native controller adapter")
do
    local before=#actions
    h.reachable={far={yes=true,at=0}}
    check(h.act(actor,{0,0,2},nil,true) and h.reachable.far,"a walk alone keeps which openings the party can reach")
    check(h.act(actor,{0,0,2},item,false) and h.reachable.far and h.reachDue,"a use, which may open a way, asks again")
    now=now+5000; h.checkReach(); check(h.reachable.far,"but not while the character is still on its way there")
    now=now+1000; h.checkReach(); check(not h.reachable.far and not h.reachDue,"once it had the time to get there and the door to open")
    now=now-6000
    while #actions>before do table.remove(actions) end
end
local actionReport=h.diagnostics[#h.diagnostics]
check(actionReport.kind=="controller-action" and actionReport.data.accepted and actionReport.data.target=="item"
    and logged[#logged] and logged[#logged].channel=="world-nav" and logged[#logged].kind=="controller-action"
    and logged[#logged].data==actionReport.data and logged[#logged].console,
    "controller outcomes reach the log with the freshly resolved target, and the extender log")
h.diagnostic("command",{detail={action="next"},state={entity=print}})
check(logged[#logged].kind=="command" and logged[#logged].data.state.entity==print,"a record with an odd value reaches the log whole")
_G.Log=nil
item.ClientItem={Template={Description={Handle={Handle="description"}}}}
check(h.description({id="item"})=="Localized description","description uses game template localization")
check(h.place({0,0,0})=="Localized place","place adapter returns localized text, not the authored row")
fire=true; scan=h.scan({0,0,0},5,actor)
local hazard; for _,entry in ipairs(scan) do if entry.kind=="hazards" then hazard=entry end end
check(hazard and hazard.name=="Localized fire" and h.description(hazard)=="Localized burning","known hazardous surface uses game template text")
fire=false; check(not h.resolve(hazard.id,actor),"expired hazardous surface rechecked before action")
-- A route's hazard (WH40KRTAccess's path preview): one it ends in outranks one it crosses, and
-- the hazard the walker stands in is skipped until the route has left it.
do
    local hazardAt=h.hazardAt
    local burning
    h.hazardAt=function(p) return burning(p) end
    local nodes={{0,0,4},{0,0,10}}
    burning=function(p) return p[3]>=9 and "Fire" or p[3]>=3 and p[3]<=5 and "Acid" or nil end
    local r=h.hazardOnRoute(nodes,{0,0,0})
    check(r and r.ends and r.name=="Fire" and math.abs(r.at-10)<0.01,"a route ending in fire says so over the acid it crosses")
    burning=function(p) return p[3]>=3 and p[3]<=5 and "Acid" or nil end
    r=h.hazardOnRoute(nodes,{0,0,0})
    check(r and not r.ends and r.name=="Acid" and r.at>=3 and r.at<=4,"else the first hazard crossed, with how far on")
    burning=function(p) return p[3]<=2 and "Fire" or nil end
    check(h.hazardOnRoute(nodes,{0,0,0})==nil,"the fire the walker stands in is no news")
    burning=function(p) return (p[3]<=2 or p[3]>=6 and p[3]<=7) and "Fire" or nil end
    r=h.hazardOnRoute(nodes,{0,0,0})
    check(r and r.name=="Fire" and r.at>=6,"fire again after leaving it is said")
    h.hazardAt=hazardAt
end
h.cue("door",0.5,0,1); check(files[#files]:find("interactables/door.wav",1,true),"original category sound path loaded")
now=2400; h.context(); check(not h.resolve("item",actor),"expired sight does not expose old entities")
_G.Pad.editing=true; check(not h.context(),"text editing yields input"); _G.Pad.editing=false
check(h.context(),"persistent context-menu widget with no open popup does not block navigation")
popup.props.IsOpen=true; check(not h.context() and h.status().reason=="context menu open","actual open context-menu popup yields input")
popup.props.IsOpen=false; check(h.context(),"closing the popup restores world input while its container stays visible")
local unknown=node("ls.UIWidget",{Name="UnrelatedMenu",IsVisible=true})
canvas.children={table.unpack(hud)}; canvas.children[#canvas.children+1]=unknown
check(not h.context(),"unrecognized screen still blocks navigation behind the HUD")
unknown.props.IsVisible=false; check(h.context(),"hidden unsupported screen does not block the HUD")
-- The pad's party line: at rest (PartyLine_c) it is the HUD and the world stays; opened with LT
-- (PartyLineActive_c) it is a page the graph reads, and the world stands aside until it closes.
local restingLine=node("ls.UIWidget",{Name="PartyLine_c",IsVisible=true})
local activeLine=node("ls.UIWidget",{Name="PartyLineActive_c",IsVisible=true})
canvas.children={table.unpack(hud)}; canvas.children[#canvas.children+1]=restingLine
check(h.context() and _G.Pad.readerScope(_G.Pad.findWidgets())=="world","the resting party line is the world HUD")
canvas.children[#canvas.children+1]=activeLine
check(not h.context() and h.status().reason=="screen is not world HUD"
    and _G.Pad.readerScope(_G.Pad.findWidgets())~="world","the open party line stops the world and its reader")
table.remove(canvas.children)
check(h.context(),"closing the party line gives the world back")
canvas.children=hud
player.ClientCharacter.Flags="InDialog"; check(not h.context(),"dialog flag yields even with HUD widgets")
player.ClientCharacter.Flags="Active"
-- The opening film plays in PrepareRunning over a loaded level with the character and the HUD
-- widgets in it (logged live 2026-12-10).
local saidBefore,gameState=#spoken,"PrepareRunning"
Ext.Utils.GetGameState=function() return gameState end
check(not h.context() and h.status().reason=="game not running yet","no world before the game runs, its level and HUD up")
check(#spoken==saidBefore,"a moment in PrepareRunning is not called a film")
gameState="Running"; check(h.context(),"a level load that reaches Running gives the world at once")
gameState="PrepareRunning"; h.context(); h.gameStateAt=h.gameStateAt-2
check(not h.context() and #spoken==saidBefore+1 and spoken[#spoken]=="A film is playing; Escape skips it",
    "PrepareRunning held with only the HUD up is said once as a film, with the way out")
h.gameStateAt=h.gameStateAt-2; check(not h.context() and #spoken==saidBefore+1,"a film still playing is not said again")
canvas.children={table.unpack(hud)}; canvas.children[#canvas.children+1]=node("ls.UIWidget",{Name="LoadingScreen",IsVisible=true})
gameState="LoadLevel"; h.context(); gameState="PrepareRunning"; h.context(); h.gameStateAt=h.gameStateAt-2
check(not h.context() and #spoken==saidBefore+1,"PrepareRunning behind a loading screen is not a film")
canvas.children=hud
gameState="Running"; check(h.context(),"the world comes back when the game runs")
Ext.Utils.GetGameState=nil
player.ClientCharacter.Flags="Active"; keyboard=false; check(not h.context(),"controller and background mode yield input")
check(not h.padPublish,"no pad chords on an extender without PadInput")
-- With the extender's PadInput the world stays readable on the pad, without the keyboard.
local padOwned,padContext,padQueue,padSwitch=true,nil,{},nil
Ext.Graph={CanOwnPad=function() return padOwned end,SetPadContext=function(context) padContext=context; return true end,
    ResetPad=function() padContext=nil; padQueue={} end,PollPad=function() local e=table.remove(padQueue,1); if e then return table.unpack(e) end end,
    SetPadEnabled=function(on) padSwitch=on end}
local padHost=Host.new(); local padActor=padHost.context()
check(padActor and padActor.keyboard==false,"the pad reads the world and says the keyboard does not own it")
check(padHost.padPublish("pad/x",{33}) and padContext=="pad/x","pad context goes to the extender")
padQueue={{"pad/x",44}}; local polledContext,polledChord=padHost.padPoll()
check(polledContext=="pad/x" and polledChord==44,"pad chords come back from the extender")
padHost.padEnabled(false); padHost.padRelease(); check(padSwitch==false and padContext==nil,"off switch and release reach the extender")
padContext="graph/pad/x"; _G.GraphUI.speaks=function() return true end
check(not padHost.padPublish("pad/y",{33}) and padContext=="graph/pad/x","while a graph screen speaks the world does not publish on the pad")
padHost.padRelease(); check(padContext=="graph/pad/x","nor does it reset the graph's pad context")
_G.GraphUI.speaks=nil; padContext=nil
-- The plain HUD for the pad's bare buttons: the player from a HUD widget, no readied action, no radial.
local function vm(t) return setmetatable(t,{__index={GetProperty=function(self,name) return rawget(self,name) end}}) end
local minimap
for _,widget in ipairs(hud) do if widget.props.Name=="Minimap" then minimap=widget end end
check(padHost.context().plain==false and padHost.status().hud.reason=="player state unreadable","no player state: not plain")
local uiData=vm({AreRadialsOpen=false,ActiveState="Default"})
minimap.GetProperty=function(self,name) return self.props[name] end
minimap.props.DataContext=vm({CurrentPlayer=vm({UIData=uiData})})
check(padHost.context().plain==false and padHost.status().hud.reason=="no combat host","no combat host: not plain")
_G.WorldUI={combatHost=module("a11y-combat-host").new()}
check(padHost.context().plain==true,"the plain world HUD, read from the Minimap's player")
uiData.ActiveSlot=vm({SlotIndex=-1,Content=vm({Name="Attack"})})
check(padHost.context().plain==true,"the game's hover preview (slot -1) is not a readied action")
-- The pad's radial readies the main-hand attack into slot -1 too (live 2026-12-04).
local combatHost=_G.WorldUI.combatHost
uiData.ActiveSlot=vm({SlotIndex=-1,Content=vm({Name="Main Hand Attack",PrototypeID="Target_MainHandAttack"})})
combatHost.radialPointed("Target_MainHandAttack","Main Hand Attack")
check(padHost.context().plain==false and padHost.status().hud.armed=="Main Hand Attack","slot -1 holding what the radial pointed at is readied")
local hudPlayer=minimap.props.DataContext:GetProperty("CurrentPlayer")
now=now+5000; local kept=combatHost.armed(hudPlayer); now=now-5000
check(kept and kept.name=="Main Hand Attack","and stays readied while the game keeps it, long after the radial")
uiData.ActiveSlot=nil; check(padHost.context().plain==true,"gone once the game drops it")
uiData.ActiveSlot=vm({SlotIndex=-1,Content=vm({Name="Main Hand Attack",PrototypeID="Target_MainHandAttack"})})
now=now+5000; local later=combatHost.armed(hudPlayer); now=now-5000
check(later==nil,"the same attack later in slot -1, with no radial pick, is the hover preview again")
combatHost.radialPointed("Target_RangedAttack","Ranged Attack")
check(padHost.context().plain==true,"a radial pick of another action does not ready the hovered attack")
uiData.ActiveSlot=nil; padHost.context()
-- Pointed at on the radial, then the radial shut with B: the game's hover preview a second later
-- on a creature is not the attack readied.
combatHost.radialPointed("Target_MainHandAttack","Main Hand Attack"); now=now+1000
uiData.ActiveSlot=vm({SlotIndex=-1,Content=vm({Name="Main Hand Attack",PrototypeID="Target_MainHandAttack"})})
local unpicked=combatHost.armed(hudPlayer); now=now-1000
check(unpicked==nil,"a radial closed without a choice readies nothing")
uiData.ActiveSlot=nil
uiData.ActiveSlot=vm({SlotIndex=2,Content=vm({Name="Fire Bolt",PrototypeID="Projectile_FireBolt"})})
local aiming=padHost.context()
check(aiming.plain==false and padHost.status().hud.reason=="action readied" and padHost.status().hud.armed=="Fire Bolt","a readied action: not plain")
-- The game's A with an action readied: counted once, and only when pressed while the world is read.
_G.Pad.confirmSerial=_G.Pad.confirmSerial or 0; padHost.context()
_G.Pad.confirmSerial=_G.Pad.confirmSerial+1
check(padHost.context().confirm==true,"an A with an action readied is the game's A")
check(padHost.context().confirm==nil,"and is taken once")
_G.Pad.editing=true; _G.Pad.confirmSerial=_G.Pad.confirmSerial+1; padHost.context(); _G.Pad.editing=nil
check(padHost.context().confirm==nil,"an A pressed while something else had the pad is not taken later")
-- The game's hover counts as the cycle's target only when the cycle holds it: an action just
-- readied rests the hover on the character itself, and that was said with "Target cannot be
-- self" before every Sneak Attack (2026-12-05).
do
    local ph={Inner={Inner={{Character=player}}},SelectableObjects={{field_0_Entity=upper}}}
    Ext.ClientUI.GetPickingHelper=function() return ph end
    local resting=padHost.context()
    check(resting.hovered==nil,"the hover resting on the character, outside the cycle, is no target")
    ph.Inner.Inner[1]={Character=upper}
    check(padHost.context().hovered==upper,"a hover the cycle holds is its target")
    ph.Inner.Inner[1]={Character=player}; ph.SelectableObjects={{field_0_Entity=player}}
    check(padHost.context().hovered==player,"the character itself, when the cycle holds it (Mage Armour), is too")
    Ext.ClientUI.GetPickingHelper=nil
end
uiData.ActiveSlot=nil; uiData.AreRadialsOpen=true
check(padHost.context().plain==false and padHost.status().hud.reason=="radial open","the radial open: not plain")
uiData.AreRadialsOpen=false; check(padHost.context().plain==true,"closing the radial makes it plain again")
minimap.props.DataContext=nil; minimap.GetProperty=nil; _G.WorldUI=nil
padOwned=false; check(not padHost.context(),"unfocused, or chords switched off: the world yields as before")
-- The game's camera on the pad: its yaw is the listener's, and its pan mode (left stick
-- click) puts the cursor at its look-at point. Read from the camera entity, never the picking helper.
local look,eye={0,0,10},{0,5,0}
local camera={GameCameraBehavior={TargetCurrent={0,0,9},PlayerInControl=true,CameraMode=0},
    Camera={Controller={WorldTransform={Translate=eye},LookAt=look}}}
local entitiesWith=Ext.Entity.GetAllEntitiesWithComponent
Ext.Entity.GetAllEntitiesWithComponent=function(kind) if kind=="GameCameraBehavior" then return {camera} end return entitiesWith(kind) end
local clockBefore=now
keyboard=false; padOwned=true; now=now+1000
local panned=padHost.context()
check(panned.aim and panned.aim[3]==10 and padHost.status().pan==true,"the look-at point far off the character is the pan cursor")
check(math.abs(panned.yaw)<0.001,"the listener faces where the camera looks: north")
local function lastPan() for i=#padHost.diagnostics,1,-1 do local row=padHost.diagnostics[i]; if row.kind=="pan-mode" then return row end end end
local logged=lastPan()
check(logged and logged.kind=="pan-mode" and logged.data.pan==true and type(logged.data.distance)=="number","the pan is logged with how far it went")
camera.Camera.Controller.LookAt={10,0,0}; now=now+50
check(padHost.context().aim[3]==10,"the camera is read at most five times a second")
now=now+300; local turned=padHost.context()
check(math.abs(turned.yaw-90)<0.001 and turned.aim[1]==10,"the yaw follows the camera turning east")
camera.Camera.Controller.LookAt={2,0,0}; now=now+300
check(padHost.context().aim,"a pan only ends close to the character (hysteresis)")
camera.Camera.Controller.LookAt={1,0,0}; now=now+300
local back=padHost.context()
check(back.aim==nil and padHost.status().pan==false and lastPan().data.pan==false,"back on the character ends the pan")
-- How the character stands, logged when it changes: the camera's select mode turning on shows.
local function movementRows() local rows={}; for _,row in ipairs(padHost.diagnostics) do if row.kind=="movement-state" then rows[#rows+1]=row end end; return rows end
now=now+1100; padHost.context()
local before=#movementRows()
check(before>=1 and movementRows()[before].data.running=="none","the pad's movement state is logged")
now=now+1100; padHost.context()
check(#movementRows()==before,"an unchanged state is not logged again")
camera.GameCameraBehavior.SelectMode=true; now=now+1100; padHost.context()
local rows=movementRows()
check(#rows==before+1 and rows[#rows].data.selectMode=="true","a change of the camera's select mode is logged")
-- North up: the active camera is held facing north with its turning stopped, and gets its
-- turning speeds back when the setting is turned off.
local b=camera.GameCameraBehavior
camera.Camera.Active,camera.Camera.AcceptsInput=true,true
b.RotationY,b.XRotationSpeed,b.XRotationSpeedMouse=10,3,2
padHost.keepNorth(true)
check(b.RotationY==45 and b.XRotationSpeed==0 and b.XRotationSpeedMouse==0,"north up holds the camera north and stops its turning")
b.RotationY=80; padHost.keepNorth(true)
check(b.RotationY==45,"and puts it back each frame it is turned")
padHost.keepNorth(false)
check(b.XRotationSpeed==3 and b.XRotationSpeedMouse==2,"turned off, the camera turns again at its own speeds")
b.RotationY=80; padHost.keepNorth(false)
check(b.RotationY==80,"and is left where the player turns it")
Ext.Entity.GetAllEntitiesWithComponent=entitiesWith; now=clockBefore
keyboard=true; check(padHost.context().keyboard==true and padHost.context().aim==nil,"the keyboard still owns when it is in use, with no camera read")
Ext.Graph=nil
keyboard=true; player.Level.LevelName="B"; h.context(); check(not h.surface({0,0,0}),"scene change forgets old terrain")
check(not h.accept(snapshot),"delayed reply cannot cross a scene even for the same actor")
check(h.status().audio.running==true,"native audio status is exposed for diagnosis")
local fallback=Host.new(); fallback.context()
local fresh=snap(player,65536,1)
check(not fallback.surface({0,0,0}),"physics fallback does not probe ground before a fresh sight reply")
check(fallback.accept(fresh),"fresh entity sight can authorize bounded physics terrain without ground viewshed")
local priorRays=rayCalls
check(fallback.surface({0,0,1}) and rayCalls>priorRays,"unobstructed nearby ground enables continuous cursor exploration")
local cached=rayCalls; check(fallback.surface({0,0,1}) and rayCalls==cached,"previously seen terrain does not repeat visibility rays")
rayBlocked=true; check(not fallback.surface({0,6,0}),"floor above the character is rejected when geometry occludes it")
check(fallback.lastSurface.reason=="visibility ray is occluded" and fallback.lastSurface.hit[2]==7,
    "terrain diagnostics preserve the blocking ray and full height")
rayTransparent=true; rayFloor=true
check(not fallback.surface({0,6,0}),"sight-through floor flags cannot expose the floor above through its ceiling")
rayFloor=false; rayOpaqueBehind=true
check(not fallback.surface({0,6,0}),"opaque geometry behind see-through scenery still blocks discovery")
rayOpaqueBehind=false
check(fallback.surface({0,0,4}),"scenery marked as sight-through does not create a false cursor boundary")
rayTransparent=false
rayBlocked=false; rayFail=true; check(not fallback.surface({0,6,0}),"failed physics query never reveals unknown ground")
rayFail=false; priorRays=rayCalls
check(not fallback.surface({100,0,100}) and rayCalls==priorRays,"ground outside actual sight range is rejected before tracing")
check(not fallback.wallTrace({0,0,0},{100,0,100}),"visibility range boundaries do not generate wall tones")
now=4000; check(not fallback.surface({0,6,0}),"stale sight cannot discover terrain through the physics fallback")
check(fallback.surface({0,0,1}),"previously seen ground remains explored after sight expires")
fallback.context(); fresh.sequence=2; check(fallback.accept(fresh),"next fresh sight reply restores ground discovery")
check(fallback.surface({0,6,0}),"a visible upper floor remains a separate known subgrid")
local originalSample=Ext.Navigation.SampleSurface
player.ClientCharacter.Template={MovementStepUpHeight=0.5}
fallback.context()
Ext.Navigation.SampleSurface=function(p) return {p[1],p[1]>0.25 and 0.48 or 0,p[3]},"3:0:0" end
check(fallback.trace({0,0,0},{1,0,0})[1]==1,
    "continuous cursor accepts a step within the controlled character's game-owned step height")
-- The cursor climbs and drops what the character does by walking: its template's climbing
-- height, here 1.8 m; a 2 m ledge stops it.
player.ClientCharacter.Template={MovementStepUpHeight=0.5,IsWorldClimbingEnabled=true,WorldClimbingHeight=1.8}
fallback.context()
check(fallback.actor.climbHeight==1.8,"the climb height is the template's climbing height: "..tostring(fallback.actor.climbHeight))
Ext.Navigation.SampleSurface=function(p) return {p[1],p[1]>0.25 and 1.7 or 0,p[3]},"3:0:0" end
check(fallback.trace({0,0,0},{1,0,0})[1]==1,"the cursor climbs a 1.7 m ledge the character climbs")
Ext.Navigation.SampleSurface=function(p) return {p[1],p[1]>0.25 and -1.7 or 0,p[3]},"3:0:0" end
check(fallback.trace({0,0,0},{1,0,0})[1]==1,"and drops down one")
Ext.Navigation.SampleSurface=function(p) return {p[1],p[1]>0.25 and 2 or 0,p[3]},"3:0:0" end
check(fallback.trace({0,0,0},{1,0,0})[1]<0.5 and fallback.lastTrace.reason=="surface height discontinuity","a 2 m ledge stops the cursor")
player.ClientCharacter.Template={MovementStepUpHeight=0.5,IsWorldClimbingEnabled=false,WorldClimbingHeight=1.8}
fallback.context()
check(fallback.actor.climbHeight==0.5,"a character that does not climb goes no higher than its step")
-- The extender hands template values over as plain numbers; without a template the engine's
-- own defaults stand in: step 0.6, climbing 2.1 m.
player.ClientCharacter.Template=nil
fallback.context()
check(fallback.actor.stepHeight==0.6 and fallback.actor.climbHeight==2.1,
    "an unreadable template falls back to the engine's step and climbing height: "
    ..tostring(fallback.actor.stepHeight)..", "..tostring(fallback.actor.climbHeight))
player.ClientCharacter.Template={MovementStepUpHeight=0.5}
fallback.context()
Ext.Navigation.SampleSurface=function() return nil,"no navigation tile" end
Ext.Level.RaycastClosest=function() return nil end
check(not fallback.wallTrace({0,0,0},{1,0,0}),"missing navigation tiles without a physical obstacle do not sound as walls")
Ext.Level.RaycastClosest=function() return {Position={0.4,0.6,0},Normal={-1,0,0}} end
check(fallback.wallTrace({0,0,0},{1,0,0})[1]==0.4,"physical walls at the edge of grid coverage still produce wall distance")
-- The fork's fifth value: which flag of the game's walking mask bars the tile, "" for none
-- (GroundFlags.h; the bits as in the shipped aigrid of WLD_Main_A). An older extender gives four.
for _,case in ipairs({{"WalkBlockItem","WalkBlockItem"},{"Chasm","Chasm"},{"Door",nil},{"",nil},{nil,nil}}) do
    Ext.Navigation.SampleSurface=function(p) return {p[1],0,p[3]},"3:0:0","None","None",case[1] end
    local p,_,bar=fallback.surface({0,0,1})
    check(p and p[3]==1 and bar==case[2],"ground is ground, and "..tostring(case[1]).." bars it as "..tostring(case[2])..": "..tostring(bar))
end
Ext.Navigation.SampleSurface=originalSample
local hiddenReads=#reads; local fallbackScan=fallback.scan({0,0,0},5,fallback.actor)
local visibleItem=false; for _,entry in ipairs(fallbackScan) do if entry.id=="item" then visibleItem=true end end
check(visibleItem,"scanner and terrain fallback share the fresh visible-entity snapshot")
local queriedHidden=false; for i=hiddenReads+1,#reads do if reads[i]=="hidden" then queriedHidden=true end end
check(not queriedHidden,"terrain fallback does not broaden the entity scanner to hidden objects")
local Keys=module("a11y-world-keys")
local nav=module("a11y-world").new(h,Keys,module("a11y-world-audio"))
nav.tick()
local toggle=Keys.chord("A",3); local registered=false
for _,chord in ipairs(inputChords) do if chord==toggle then registered=true end end
check(nav.status().active and registered,"live HUD registers Ctrl+Shift+A with the native input broker")
inputQueue={{inputContext,toggle,false}}; nav.tick()
check(not nav.status().active and spoken[#spoken]=="Navigation focus off","registered Ctrl+Shift+A toggles navigation off and speaks")
nav.tick(); inputQueue={{inputContext,toggle,false}}; nav.tick()
check(nav.status().active and spoken[#spoken]=="Navigation focus on","Ctrl+Shift+A remains registered to restore navigation")
-- With the game's fog grid (one 4 m cell per side here), known ground is its explored layer:
-- explored ground needs no sight snapshot, fogged walkable ground is browsable but flagged.
do
    _G.WorldFrontier=module("a11y-world-frontier")
    local fogHost=module("a11y-world-host").new()
    local cells=string.char(255,0)  -- column 0 (x 0..4 m) explored, column 1 (x 4..8 m) fogged
    Ext.Navigation.GetShroud=function() return {Scale=0.125,MinX=0,MinZ=0,MaxX=16,MaxZ=8,Width=2,Height=1,Cells=cells} end
    local seen,fogged=fogHost.surface({1,0,1})
    check(seen and not fogged,"explored ground on the game map is known without a sight snapshot")
    seen,fogged=fogHost.surface({5,0,1})
    check(seen and fogged==true,"fogged walkable ground is browsable and reported as fog")
    check(fogHost.fogAt({5,0,1})==false and fogHost.fogAt({1,0,1})==true,"fog lookup follows the shroud cells")
    -- Fog that only fades keeps the map; one cell explored is a new one, at the next read.
    do
        local savedCells,savedNow=cells,now
        local first=fogHost.shroud()
        cells=string.char(200,90); now=now+11000
        check(fogHost.shroud()==first,"fog that fades without uncovering a cell is the same map")
        cells=string.char(200,128); now=now+11000
        local second=fogHost.shroud()
        check(second~=first and second.Cells==cells and fogHost.fogAt({5,0,1})==true,"a single cell uncovered is a new map at once")
        cells=string.char(200,127); now=now+11000
        check(fogHost.shroud()~=second and fogHost.fogAt({5,0,1})==false,"and so is one covered again")
        cells,now=savedCells,savedNow; fogHost.shroudCache=nil
    end
    -- Whether the party reaches an opening is asked once and kept while new fog is cleared
    -- (2026-12-07: asking every opening again was 67 to 250 ms a time).
    local asked,startOfFog=0,now
    fogHost.reaches=function() asked=asked+1; return true end
    local walker={id="player",entity=player,position={1,0,1}}
    -- The search is background work: it starts in the scan and ends over the frames after it
    -- (advanceJobs); the scan meanwhile has the last finished search's openings, none at first.
    local function search(who)
        who=who or walker
        local before=fogHost.frontier({1,0,1},math.huge,who)
        for _=1,50 do if not fogHost.jobRunning("openings") then break end; fogHost.advanceJobs() end
        return fogHost.frontier({1,0,1},math.huge,who),before
    end
    local first,during=search()
    check(#during==0 and fogHost.jobRunning("openings")==nil,"the first search runs as background work, not in the scan's frame")
    -- A chasm's bottom at the edge of the fog is no opening; ground under a table there is one.
    do
        local sample=Ext.Navigation.SampleSurface
        local function openings(flag)
            Ext.Navigation.SampleSurface=function(p) local at,key,ground,cloud=sample(p); return at,key,ground,cloud,flag end
            local host=module("a11y-world-host").new(); host.reaches=function() return true end
            host.frontier({1,0,1},math.huge,walker)
            for _=1,50 do if not host.jobRunning("openings") then break end; host.advanceJobs() end
            return #host.frontier({1,0,1},math.huge,walker)
        end
        check(openings("Chasm")==0 and openings("WalkBlockItem")==#first,"the chasm is searched for no openings")
        Ext.Navigation.SampleSurface=sample
    end
    cells=string.char(255,0,0,0); now=now+4000
    Ext.Navigation.GetShroud=function() return {Scale=0.125,MinX=0,MinZ=0,MaxX=16,MaxZ=16,Width=2,Height=2,Cells=cells} end
    local second,kept=search()
    check(#kept==#first,"while a search runs the scan keeps the last one's openings")
    check(#first>0 and #second>0 and asked==1 and fogHost.frontierCache.kept==1,
        "an opening's way is asked once and kept when the fog changes: "..#first..", "..asked)
    -- Every new map here explores or hides a cell: fog that only fades is no new map (sameExplored).
    cells=string.char(255,0,0,255); now=now+50000
    search()
    check(asked==1,"with nothing that opens a way it is not asked again: "..asked)
    fogHost.actor={combat=true}; cells=string.char(255,0,0,0); now=now+200000
    search()
    check(asked==1,"nor for minutes of a fight: "..asked)
    fogHost.actor=nil; cells=string.char(255,0,0,255); now=now+4000
    search()
    check(asked==2,"past its minute it is: "..asked)
    -- No exploration or game event: a changed route still expires, even when the
    -- last result was empty. Placing the same openings must not extend their life.
    local function expire(combat,seconds,reachable)
        fogHost.actor={combat=combat}
        local queries=0
        local old=fogHost.reaches
        fogHost.reaches=function() queries=queries+1; return reachable end
        now=now+(seconds-1)*1000
        local previous=search()
        check(queries==0 and (#previous>0)~=reachable,"keep the old answer up to its deadline")
        now=now+1000
        local refreshed=search()
        check(queries==1 and (#refreshed>0)==reachable,"refresh on unchanged ground at "..seconds.." seconds")
        fogHost.reaches=old
    end
    expire(false,60,false)
    expire(true,300,true)
    fogHost.actor=nil
    -- Forgotten answers are asked again with nothing newly explored: the way a door opened can
    -- lead onto ground long known.
    fogHost.forgetFacts(); now=now+4000
    search()
    check(asked==3,"a scene change, jump, fight or game event asks again")
    -- Another character's search is its own: asked for it, and the first one's given back after.
    local mine=fogHost.frontierCache
    local companion={id="gale",entity=player,position={1,0,1}}
    local _,meanwhile=search(companion)
    check(#meanwhile>0 and #meanwhile==#fogHost.frontier({1,0,1},math.huge,walker) and fogHost.frontierBy.gale and fogHost.frontierBy.gale.actor=="gale",
        "a companion's openings are searched for it, the first character's shown meanwhile")
    fogHost.frontier({1,0,1},math.huge,companion)
    check(fogHost.frontierCache.actor=="gale" and not fogHost.frontierBorrowed,"and once its own are found, they are what is shown")
    check(fogHost.frontier({1,0,1},math.huge,walker) and fogHost.frontierCache==mine,"and the first character's come back")
    -- F1, F2, F1 before the second search ends: the first's search is given back, none started
    -- for it, and the second's runs on with its own verdicts to be kept for it.
    local wyll={id="wyll",entity=player,position={1,0,1}}
    local askedBefore,walkerVerdicts=asked,fogHost.reachable
    fogHost.reachable={} -- as h.context gives a character chosen anew its own verdicts
    local wyllVerdicts=fogHost.reachable
    fogHost.frontier({1,0,1},math.huge,wyll)
    check(fogHost.jobRunning("openings") and fogHost.jobRunning("openings").actor=="wyll","the third character's search starts")
    fogHost.reachable=walkerVerdicts
    fogHost.frontier({1,0,1},math.huge,walker)
    check(fogHost.frontierCache==mine and fogHost.jobRunning("openings") and fogHost.jobRunning("openings").actor=="wyll",
        "switching back mid-search gives the first its own and starts no search for it")
    for _=1,50 do if not fogHost.jobRunning("openings") then break end; fogHost.advanceJobs() end
    check(fogHost.frontierBy.wyll and fogHost.frontierBy.wyll.actor=="wyll" and fogHost.frontierCache==mine and asked==askedBefore+1,
        "the third's search ends in its own keeping, its route asked once")
    check(next(wyllVerdicts)~=nil and fogHost.reachable==walkerVerdicts,"its verdicts went to its own table")
    -- A dialogue's or a fight's end forgets the ways, not the characters' searches: the third's
    -- is still given back at once, and only its verdicts go.
    fogHost.forgetFacts()
    local afterTalk=fogHost.frontier({1,0,1},math.huge,wyll)
    check(#afterTalk>0 and fogHost.frontierCache.actor=="wyll" and next(fogHost.reachableBy)==nil,
        "after a dialogue a companion's kept search is shown at once, its verdicts forgotten")
    fogHost.frontier({1,0,1},math.huge,walker)
    -- A clear while the search runs ends it: the route asked before the clear is not written
    -- after it, and the search's result is dropped (a route here spends the frame's budget).
    local cache=fogHost.frontierCache
    asked=2 -- the count the steps below were written for
    fogHost.reaches=function() asked=asked+1; now=now+5; return true end
    fogHost.forgetFacts(); cells=string.char(255,0,0,0); now=now+4000
    fogHost.frontier({1,0,1},math.huge,walker); fogHost.advanceJobs()
    check(asked==3 and fogHost.jobRunning("openings") and next(fogHost.reachable)~=nil,"the route's verdict is written before the frame goes back")
    -- The next frame (the route's 5 ms ran over the 4 ms budget, paid back within a frame).
    fogHost.forgetFacts(); now=now+16; fogHost.advanceJobs()
    check(not fogHost.jobRunning("openings") and next(fogHost.reachable)==nil and fogHost.frontierCache==cache,
        "a clear meanwhile ends the search without its verdicts or its result")
    -- A jump onto ground with no way back is other ground: its openings are asked anew, with no
    -- event of the game's for it. A walk is not, nor a jump beside a way round.
    local back,steps=true,0
    fogHost.reaches=function(_,point) if point[1]<30 and point[3]==1 and fogHost.stepping then steps=steps+1; return back end return true end
    fogHost.stepping=true; fogHost.reachable={far={yes=false,at=0}}
    local jumper={id="player",entity=player,position={1,0,1}}
    fogHost.checkReach(jumper); now=now+4000; jumper.position={6,0,1}; fogHost.checkReach(jumper)
    check(steps==1 and fogHost.reachable.far,"after a walk the answers stand")
    now=now+4000; fogHost.checkReach(jumper)
    check(steps==1,"a character standing still asks nothing")
    back=false; jumper.position={12,0,1}; fogHost.checkReach(jumper)
    check(steps==2 and not fogHost.reachable.far,"after a jump with no way back they are forgotten")
    now=startOfFog
    Ext.Navigation.GetShroud=nil; _G.WorldFrontier=nil
end
-- A large explored area keeps a window of 512 by 512 cells, the most a list holds before Lua doubles it.
do
    local savedRooms,savedShroud,savedSample=_G.WorldRooms,Ext.Navigation.GetShroud,Ext.Navigation.SampleSurface
    local asked
    _G.WorldRooms={DX={0,0,-1,1,-1,1,-1,1},DZ={-1,1,0,0,-1,-1,1,1},pace=function() end,
        segment=function(_,_,_,w,d)
            asked={w,d}
            local label={}; for i=0,w*d-1 do label[i]=-1 end
            return {label=label,clear={},stairs={},boundaries={},regions=0}
        end}
    local cells=string.rep(string.char(255),100*100)
    Ext.Navigation.GetShroud=function() return {Scale=0.125,MinX=0,MinZ=0,MaxX=800,MaxZ=800,Width=100,Height=100,Cells=cells} end
    Ext.Navigation.SampleSurface=function() return nil end
    local roomHost=module("a11y-world-host").new(); roomHost.context()
    for _=1,20 do if asked then break end; now=now+1000; roomHost.advanceRooms(); roomHost.advanceJobs() end
    check(asked and asked[1]==512 and asked[2]==512,"the room window is 512 cells a side: "..tostring(asked and asked[1]))
    _G.WorldRooms,Ext.Navigation.GetShroud,Ext.Navigation.SampleSurface=savedRooms,savedShroud,savedSample
end
-- The change-only wall radar's game side: tile flags and the layer's hazard surfaces become
-- the radar's grid, and its walk asks the pathfinder from the walk's own point, with a horizon.
do
    _G.WorldRadar=module("a11y-world-radar")
    local radarHost=module("a11y-world-host").new(); radarHost.context()
    local heights,info=Ext.Level.GetHeightsAt,Ext.Level.GetTileDebugInfo
    Ext.Level.GetHeightsAt=function() return {0} end
    Ext.Level.GetTileDebugInfo=function(p)
        local wall=p[3]>1 and p[3]<1.5 and math.abs(p[1])<1
        return {MaxHeight=0,Flags=wall and {"WalkBlock"} or {},GroundSurface=p[1]<-1.5 and "Fire" or "None",CloudSurface="None"}
    end
    local events=radarHost.radar({0.25,0,0.25},0)
    local silent=#events>0; for _,e in ipairs(events) do if e.kind~="first" then silent=false end end
    check(silent,"the radar's first poll at the cursor is silent")
    local state=radarHost.radarState
    check(state.flags["0.25,1.25,0.0"].value.WalkBlock and state.radar.config.climbHeight==radarHost.actor.climbHeight,
        "tile flags and the character's climb height reach the radar")
    check(state.flags["-1.75,0.25,0.0"] and state.flags["-1.75,0.25,0.0"].value.Danger,"a hazardous surface is a radar hazard")
    -- The game's fog over the same fire: said to be there no more than hazardAt says it. The wall
    -- under the fog stays, as the wall tones tell walls there on purpose.
    local fogAt=radarHost.fogAt
    radarHost.fogAt=function() return false end; radarHost.radarState=nil; radarHost.radar({0.25,0,0.25},0)
    local fogged=radarHost.radarState.flags
    check(fogged["-1.75,0.25,0.0"] and not fogged["-1.75,0.25,0.0"].value.Danger,"the radar tells no fire under the fog")
    check(fogged["0.25,1.25,0.0"].value.WalkBlock,"but still the wall there")
    radarHost.fogAt,radarHost.radarState=fogAt,state
    check(path.SearchHorizon==500 and type(path.SourceOriginal)=="table" and #path.SourceOriginal==3,"walk routes start at the walk's point with a search horizon")
    check(radarHost.status().radar and radarHost.status().radar.routes>0,"status reports the radar's last poll")
    check(tostring(radarHost.status().radar.readings):find("north",1,true)~=nil,"the status describes the readings when it is read")
    local scene=radarHost.scene; radarHost.scene="another level"
    radarHost.radar({0.25,0,0.25},0)
    check(radarHost.radarState~=state and radarHost.radarState.scene=="another level","a new level starts a new radar")
    local fresh=radarHost.radarState; local id=radarHost.actor.id; radarHost.actor.id="another character"
    radarHost.radar({0.25,0,0.25},0)
    check(radarHost.radarState~=fresh,"another character starts a new radar")
    radarHost.actor.id,radarHost.scene=id,scene; state=radarHost.radarState
    radarHost.radarReset(); check(radarHost.radarState.radar.state[1]==nil,"a reset forgets every verdict")
    -- The fork's SampleTile, where there is one, answers instead of the debug read.
    local sampled,debugged=0,0
    Ext.Navigation.SampleTile=function(p)
        sampled=sampled+1
        local wall=p[3]>1 and p[3]<1.5 and math.abs(p[1])<1
        return {MaxHeight=0,Flags=wall and {"WalkBlock"} or {},GroundSurface="None",CloudSurface="None"}
    end
    Ext.Level.GetTileDebugInfo=function() debugged=debugged+1; return nil end
    local tiled=module("a11y-world-host").new(); tiled.context()
    tiled.radar({0.25,0,0.25},0)
    check(sampled>0 and debugged==0 and tiled.radarState.flags["0.25,1.25,0.0"].value.WalkBlock,
        "the radar reads its tiles through SampleTile when the extender has it")
    Ext.Navigation.SampleTile=nil
    -- The debug read writes into one shared record and leaves it unchanged on a miss: a miss
    -- must not hand the radar the tile of the column asked before.
    local shared={}
    Ext.Level.GetTileDebugInfo=function(p)
        if p[1]<1 then
            shared.SubgridId=1; shared.TileX=math.floor(p[1]*2); shared.TileY=math.floor(p[3]*2)
            shared.MaxHeight=0; shared.Flags=p[1]<0 and {"WalkBlock"} or {}
            shared.GroundSurface="None"; shared.CloudSurface="None"
        end
        return shared
    end
    local debugHost=module("a11y-world-host").new(); debugHost.context()
    debugHost.radar({0.25,0,0.25},0)
    local hits,stale=0,0
    for key,c in pairs(debugHost.radarState.flags) do
        local x=tonumber(key:match("^([^,]+)"))
        if x<1 and c.value then hits=hits+1 elseif x>=1 and c.value then stale=stale+1 end
    end
    check(hits>0 and stale==0,"a missed debug read is no tile, not the last column's: "..hits.." read, "..stale.." stale")
    -- The radar's jump check as the host wires it (grid.across over the jump finder's gap test):
    -- a radar that only hands back its grid, a gap or a patch along +z from the takeoff.
    do
        local real=_G.WorldRadar
        local handed
        _G.WorldRadar={tileCentre=real.tileCentre,new=function(o)
            return {config={cell=real.config(o).cell},poll=function(grid) handed=grid; return {} end}
        end}
        _G.WorldJumps=assert(loadfile(root.."/lua/a11y-world-jumps.lua"))()
        local far,between=0,"hole"
        Ext.Level.GetHeightsAt=function(x,z)
            if z>0.75 and z<3 and between=="hole" then return nil end
            return {z>=3 and far or 0}
        end
        Ext.Level.GetTileDebugInfo=function(p)
            local mid=p[3]>0.75 and p[3]<3
            return {MaxHeight=p[2],Flags={},GroundSurface=mid and between=="fire" and "Fire" or "None",
                CloudSurface=mid and between=="cloud" and "Fire" or "None"}
        end
        local jumpHost=module("a11y-world-host").new(); jumpHost.context()
        jumpHost.radar({0.25,0,0.25},0)
        local saved={rayBlocked,rayFloor,rayFail}
        rayBlocked,rayFail=false,false
        local landing=handed.across({0.25,0,0.25},0,1,"edge")
        check(landing and landing[3]>=3,"an edge with ground across within the Jump's reach is jumpable")
        rayBlocked,rayFloor=true,false
        check(handed.across({0.25,0,0.25},0,1,"edge")==nil,"a landing behind a rock face is not")
        rayBlocked=false
        far=-(jumpHost.actor.climbHeight or 2.1)-0.5
        jumpHost.radarState.heights={}
        check(handed.across({0.25,0,0.25},0,1,"edge")==nil,"ground across lower than the climb height is the drop's floor, no landing")
        far=0; between="fire"; jumpHost.radarState.heights={}; jumpHost.radarState.flags={}
        check(handed.across({0.25,0,0.25},0,1,"hazard"),"a burning patch with safe ground beyond is jumpable")
        between="cloud"; jumpHost.radarState.flags={}
        check(handed.across({0.25,0,0.25},0,1,"hazard")==nil,"a cloud alone is not jumped over")
        rayBlocked,rayFloor,rayFail=saved[1],saved[2],saved[3]
        _G.WorldRadar,_G.WorldJumps=real,nil
    end
    Ext.Level.GetHeightsAt,Ext.Level.GetTileDebugInfo=heights,info; _G.WorldRadar=nil
end
-- Background work shares one budget a frame: jobs take turns starting a frame, a job hands the
-- frame back once the shared slice is spent, and a finished job reports its result.
do
    local wh=module("a11y-world-host").new()
    local micro=Ext.Utils.MicrosecTime
    local t=0
    Ext.Utils.MicrosecTime=function() return t end
    local log,done={},{}
    -- Each step costs 3 ms of the 4 ms budget.
    local function job(name,steps)
        return function()
            for i=1,steps do log[#log+1]=name..i; t=t+3000; wh.pace() end
            return name
        end
    end
    wh.startJob("a",job("a",3),function(result) done[#done+1]=result end)
    wh.startJob("b",job("b",2),function(result) done[#done+1]=result end)
    local function frame() t=t+16000; wh.advanceJobs() end
    wh.advanceJobs()
    check(table.concat(log,",")=="a1,a2","the first frame's slice goes to the first job until spent: "..table.concat(log,","))
    frame()
    check(table.concat(log,",")=="a1,a2,b1,b2","the next frame begins with the other job: "..table.concat(log,","))
    frame()
    check(table.concat(done,",")=="a,b" and #wh.jobs==0,"both finish and report: "..table.concat(done,","))
    -- A step that runs far over (a route of 30 ms) is paid back: the work rests for the frames
    -- the overrun would fill at 4 ms each, so it averages the budget (2026-12-13).
    local function slow(name)
        return function() for i=1,3 do log[#log+1]=name..i; t=t+30000; wh.pace() end end
    end
    wh.startJob("s",slow("s"))
    frame()
    local steps=#log
    for _=1,5 do frame() end
    check(#log==steps,"after a 30 ms step the work rests the next frames: "..table.concat(log,","))
    for _=1,3 do frame() end
    check(#log==steps+1,"and goes on once the overrun is paid back: "..table.concat(log,","))
    -- One call held for 900 ms rests the work half a second at most, and an empty list no rest.
    wh.jobs={}; wh.workRestUntil=nil
    wh.startJob("z",function() t=t+900000; wh.pace(); log[#log+1]="z2" end)
    frame()
    check(wh.workRestUntil and wh.workRestUntil-t/1000<=500,"a call held 900 ms rests the work 500 ms at most")
    wh.jobs={}; frame()
    check(wh.workRestUntil==nil,"with nothing to do there is no rest to wait out")
    wh.startJob("a",job("x",5)); wh.startJob("a",job("y",1)); frame()
    check(#wh.jobs==0 and log[#log]=="y1","a job started again by name replaces the old one")
    Ext.Utils.MicrosecTime=micro
end
-- An interaction is asked of the game first and followed after (2026-12-10: four objects said
-- "Interacting with" while the character never moved): the game's refusal is said and nothing
-- installed; an object out of reach is watched, and standing still past the watch says the
-- game's reason or that nothing happened; moving ends it unsaid; an object within reach is not
-- followed.
do
    local ih=module("a11y-world-host").new()
    local onNext,ticks=Ext.OnNextTick,{}
    Ext.OnNextTick=function(fn) ticks[#ticks+1]=fn end
    local function frames() for _=1,30 do local q=ticks; ticks={}; if #q==0 then break end; now=now+50; for _,fn in ipairs(q) do fn() end end end
    _G.WorldUI=_G.WorldUI or {}
    local realCombat=_G.WorldUI.combatHost
    local preview,hovered={canExecute=false,info={"Target point is unreachable"}},nil
    _G.WorldUI.combatHost={hoverAnswer=function(e,done) hovered=e; Ext.OnNextTick(function() done(preview) end) end,
        padMode=function() return false end}
    local acted,said,result=0,nil,nil
    ih.act=function() acted=acted+1; return true end
    ih.speak=function(text) said=text end
    local me={id="me",position={0,0,0}}
    ih.actor=me
    -- Only a preview of the object's own task refuses: the default attack's "no" is not the
    -- interaction's.
    local previewTask={TaskType="ItemUse"}
    local using={id="me",position={0,0,0},entity={ClientCharacter={InputController={PreviewTask=previewTask}}}}
    ih.actChecked(using,{6,0,0},"COCOON",function(ok,why) result={ok,why} end); frames()
    check(hovered=="COCOON" and acted==0 and result[1]==false and result[2]=="Target point is unreachable",
        "the game's refusal is said and nothing is installed")
    previewTask.TaskType="DefaultTargetAction"
    ih.actChecked(using,{1,0,0},"CHEST",function(ok,why) result={ok,why} end); frames()
    check(acted==1 and result[1]==true,"the attack's refusal does not stop the interaction")
    acted=0
    preview={canExecute=true,info={}}
    ih.actChecked(me,{6,0,0},"COCOON",function(ok) result={ok} end); frames()
    check(acted==1 and result[1]==true and ih.actWatch~=nil,"an object out of reach is installed and followed")
    ih.followAct(false,false)
    check(ih.actWatch~=nil and said==nil,"within the watch nothing is said")
    now=now+1600; ih.followAct(false,false); frames()
    check(said=="Nothing happened" and ih.actWatch==nil,"standing still past the watch says so: "..tostring(said))
    ih.actChecked(me,{6,0,0},"COCOON",function() end); frames()
    preview={canExecute=false,info={"Path is interrupted!"}}
    said=nil; now=now+1600; ih.followAct(false,false); frames()
    check(said=="Path is interrupted!","with the game's reason when it gives one: "..tostring(said))
    preview={canExecute=true,info={}}
    ih.actChecked(me,{6,0,0},"COCOON",function() end); frames()
    said=nil; ih.actor={id="me",position={1,0,0}}; ih.followAct(false,false)
    check(ih.actWatch==nil and said==nil,"moving ends the watch unsaid")
    ih.actor=me; ih.actChecked(me,{6,0,0},"COCOON",function() end); frames()
    said=nil; ih.followAct(true,false)
    check(ih.actWatch==nil and said==nil,"a screen opening ends the watch unsaid")
    ih.actChecked(me,{1,0,0},"LEVER",function() end); frames()
    check(ih.actWatch==nil,"an object within reach is not followed")
    -- What came of a use, by the story's UseFinished(character, item, success): the cage door of
    -- 2026-12-20 (Osiris line 370889, IsLocked 1), the grove's lift lever of 12-27 (0, not locked: the
    -- game starts a talk), and a use from the bag nobody ordered here (the toxin of 12-19).
    do
        local id,cage="2032b5e9-0000-4000-8000-000000000001","5c819af6-0000-4000-8000-000000000002"
        local who,door="Elves_Female_Drow_Seldarine_Player_"..id,"S_GOB_SpiderNest_CageDoor_"..cage
        local get,post,isLocked=Ext.Entity.Get,Ext.Net.PostMessageToUser,Osi.IsLocked
        local game=assert(loadfile(root.."/tests/game-fixture.lua"))().new()
        local character=game.struct("esv::Character",{UserID=65537})
        local steered=game.entity({ServerCharacter=character})
        Ext.Entity.Get=function(asked) if asked==id then return game.hand(steered) end return get(asked) end
        local toUser
        Ext.Net.PostMessageToUser=function(user,_,text) toUser=user; ih.accept(Ext.Json.Parse(text)) end
        local locked=1; Osi.IsLocked=function(asked) return asked==cage and locked or 0 end
        local walker={id=id,position={0,0,0}}; ih.actor=walker
        local thing=game.hand(game.entity({Uuid=game.struct("ls::uuid::Component",{EntityUuid=cage})}))
        ih.actChecked(walker,{6,0,0},thing,function() end); frames(); said=nil
        Server.onUseFinished(who,"OBJ_Toxin_"..id,0)
        check(said==nil and ih.actWatch~=nil,"a use that was not ordered here says and ends nothing")
        Server.onUseFinished(who,door,0)
        check(said=="locked" and ih.actWatch==nil and toUser==65537,"a locked thing says so, to whoever steers the character: "..tostring(said))
        said=nil; Server.onUseFinished(who,door,0); check(said==nil,"once")
        locked=0; ih.actChecked(walker,{6,0,0},thing,function() end); frames(); Server.onUseFinished(who,door,0)
        now=now+1600; ih.followAct(false,false); frames()
        check(said==nil and ih.actWatch==nil,"any other refusal is the game's to say, and nothing is added after it: "..tostring(said))
        ih.actChecked(walker,{6,0,0},thing,function() end); frames(); Server.onUseFinished(who,door,1)
        check(said==nil and ih.actWatch==nil,"done ends the watch unsaid")
        local heard; ih.actChecked(walker,{6,0,0},thing,function() end,function(result) heard=result end); frames()
        locked=1; Server.onUseFinished(who,door,0); check(heard=="locked" and said==nil,"a caller with its own words gets the result instead")
        ih.actChecked(walker,{6,0,0},thing,function() end,function(result) heard=result end); frames()
        Server.onUseFallback(who,door); check(heard=="refused","too big for a passage is a refusal")
        character.props.UserID=-65536; ih.actChecked(walker,{6,0,0},thing,function() end); frames(); toUser=nil
        Server.onUseFinished(who,door,0); check(toUser==nil,"a character nobody steers sends nothing")
        Ext.Entity.Get,Ext.Net.PostMessageToUser,Osi.IsLocked=get,post,isLocked
        ih.useOrdered,ih.actWatch,said=nil,nil,nil; ih.actor=me
    end
    -- With no reason from the game, its pathfinder names the cause (a cocoon 2.5 m up, 2026-12-10).
    local upMe={id="me",position={0,0,0},entity="ME"}
    ih.actor=upMe; preview={canExecute=true,info={}}
    local way=false
    ih.reaches=function() return way end
    ih.actChecked(upMe,{6,2.5,0},"COCOON",function() end); frames()
    said=nil; now=now+1600; ih.followAct(false,false); frames()
    check(said=="No way there, 2.5 m higher","no route says so, with the height: "..tostring(said))
    way=true
    ih.actChecked(upMe,{6,2.5,0},"COCOON",function() end); frames()
    said=nil; now=now+1600; ih.followAct(false,false); frames()
    check(said=="Nothing happened","with a route and no reason, that nothing happened: "..tostring(said))
    _G.WorldUI.combatHost=realCombat; Ext.OnNextTick=onNext
    -- The walk is over once the controller runs no task; a controller that cannot be read says nothing.
    local controller={RunningTask={TaskType="MoveTo"}}
    local walker={entity={ClientCharacter={InputController=controller}}}
    check(ih.walkEnded(walker)==false,"a running task is a walk under way")
    controller.RunningTask=nil
    check(ih.walkEnded(walker)==true and ih.walkEnded({entity={}})==nil,"none is its end, no controller no answer")
end
-- The room map is one layer, sampled at the height it was built at: a character who climbs and
-- drops between two heights it holds starts no build (2026-12-08, a fight on the spider ledges
-- rebuilt on every climb); another floor under the feet waits for the map to be 5 s old, and a
-- character beyond the layer rebuilds at once.
do
    _G.WorldRooms=module("a11y-world-rooms")
    local rh=module("a11y-world-host").new()
    local cells=string.char(0)
    Ext.Navigation.GetShroud=function() return {Scale=0.125,MinX=0,MinZ=0,MaxX=8,MaxZ=8,Width=1,Height=1,Cells=cells} end
    rh.scene="A/player"
    local function built(height,floor,age)
        local map={level="A",cells=cells,at=rh.time()-age,refY=0,w=2,d=1,x0=-0.25,z0=-0.25,cell=0.5,
            y={[0]=floor,[1]=floor},res={label={[0]=0,[1]=0}},rooms={},count=0}
        rh.roomMap=map; rh.roomJob=nil; rh.actor={position={0,height,0}}; rh.shroudCache=nil
        rh.advanceRooms()
        return rh.roomMap~=map or rh.roomJob~=nil
    end
    check(not built(5,5,0),"a new map that sampled the ledge under the feet is kept")
    check(not built(5,5,6) and not built(0,0,6),"climbing and dropping between floors the map holds builds nothing")
    check(not built(5,0,1),"another floor under the feet waits for the map to be 5 s old")
    check(built(5,0,6),"another floor under the feet rebuilds once the map is 5 s old")
    check(built(9,9,0),"a character beyond the map's layer rebuilds at once")
    -- The next party member's turn in a fight changes the scene, not the level.
    rh.scene="A/wyll"
    check(not built(0,0,6),"another character of the party on the same level keeps the map")
    rh.scene="B/wyll"
    check(built(0,0,0),"another level builds its own")
    Ext.Navigation.GetShroud=nil; _G.WorldRooms=nil
end
-- The fog grid is read again only once the character has moved, and every 10 s whatever
-- happens: on WLD_Main_A each read cost 70 to 80 ms (2026-12-08).
do
    local sh=module("a11y-world-host").new()
    local reads=0
    Ext.Navigation.GetShroud=function() reads=reads+1; return {Scale=0.125,MinX=0,MinZ=0,MaxX=8,MaxZ=8,Width=1,Height=1,Cells="x"} end
    sh.scene="A/player"; sh.actor={position={0,0,0}}
    local start=now
    sh.shroud(); now=start+1500; sh.shroud(); now=start+5000; sh.shroud()
    check(reads==1,"a character standing still reads the fog grid once in 5 s, read "..reads)
    sh.actor.position={3,0,0}; now=start+5500; sh.shroud()
    check(reads==2,"a character who moved has it read again")
    sh.actor.position={6,0,0}; now=start+6500; sh.shroud()
    check(reads==2,"no sooner than 2 s after the last read")
    now=start+15600; sh.shroud()
    check(reads==3,"and every 10 s whatever happens")
    now=start; Ext.Navigation.GetShroud=nil
end
do
    -- The ground's material comes from the fork's SampleTile; a footstep loads our bank once and
    -- posts the material's event from it on the character's sound object, Stone where it has none.
    local footHost=module("a11y-world-host").new()
    local sample,audio=Ext.Navigation.SampleTile,Ext.Audio; local calls,loads={},0
    Ext.Navigation.SampleTile=function(p) return p[1]>0 and {Material="Stone"} or {Material="Unassigned"} end
    Ext.Audio={LoadBank=function(b) loads=loads+1; calls[#calls+1]="load:"..b; return true end,
        PostEvent=function(o,e) calls[#calls+1]=tostring(o)..":"..e; return e~="BG3A_Footstep_Book_Medium" end}
    check(footHost.groundMaterial({1,0,0})=="Stone" and footHost.groundMaterial({-1,0,0})==nil,"the tile's material, none when unassigned")
    footHost.actor={entity="hero"}
    check(footHost.footstep("Grass","Quiet") and calls[1]=="load:BG3ACCESS_FOOTSTEPS" and calls[2]=="hero:BG3A_Footstep_Grass_Quiet",
        "a footstep loads our bank and posts the material's event on the character's sound object: "..table.concat(calls,", "))
    check(footHost.footstep("Book","Medium") and calls[#calls]=="hero:BG3A_Footstep_Stone_Medium" and loads==1,
        "a material with no step of its own steps as stone, and the bank is loaded once")
    Ext.Navigation.SampleTile=nil
    check(footHost.groundMaterial({1,0,0})==nil,"no material on an extender without SampleTile")
    Ext.Navigation.SampleTile,Ext.Audio=sample,audio
end
-- Unexplored places (the player's idea, 2026-12-12): the level's named places the party has
-- not stood in nor seen on the map, nameless unless asked, one row for a place and the places
-- inside it, and a place on another island led to through its door, never dropped.
do
    local places,nav=_G.PlaceData,_G.Nav
    _G.PlaceData={sub={TST_A={
        {"BIG","hbig",50,0,50,-5,20,{0,0,100,0,100,100,0,100}},
        {"POND","hpond",50,0,50,-5,20,{40,40,60,40,60,60,40,60}},
        {"CAVE","hcave",500,0,500,-5,20,{480,480,520,480,520,520,480,520}},
        {"HOME","hhome",-50,0,-50,-5,20,{-60,-60,-40,-60,-40,-40,-60,-40}}}}}
    local ph=module("a11y-world-host").new()
    ph.scene="TST_A/hero"; ph.markers={}
    local function rows(options,at)
        local out={}; ph.unexploredPlaces(out,{position=at or {-50,0,-50}},options or {})
        -- A nameless row behind a door carries the door's id: "door".
        local by={}; for _,item in ipairs(out) do by[item.id:find("^placedoor/") and "door" or item.id:match("[^/]+$")]=item end
        return by,out
    end
    local by,out=rows()
    check(by.BIG and by.CAVE and not by.POND and not by.HOME and #out==2,
        "the places not stood in are listed, a place inside an unexplored one is left to it")
    check(by.BIG.name=="Unexplored place" and by.BIG.kind=="places" and by.BIG.placeRow and by.BIG.marker,
        "a place has no name by default: "..tostring(by.BIG.name))
    check(by.BIG.position[1]>40 and by.BIG.position[1]<60 and by.BIG.position[3]>40 and by.BIG.position[3]<60,
        "a place is walked to at its middle")
    check(ph.resolve(by.BIG.id,{context=ph.scene})==by.BIG,"a place resolves without sight or ground under it, so I walks there")
    by=rows({placeNames=true})
    check(by.BIG.name=="Localized hbig, unexplored place","with the setting on a place says the game's name: "..tostring(by.BIG.name))
    by=rows(nil,{10,0,10})
    check(not by.BIG and by.POND,"a place stood in is explored, and the place inside it comes up")
    check(_G.Knowledge.get("places")["TST_A/BIG"] and _G.Knowledge.get("places")["TST_A/HOME"],"the places stood in are kept in the save")
    -- The nearby list only shows visited places on revealed ground. The names
    -- option belongs to the existing Unexplored list and cannot expand Places.
    do
        _G.Nav=module("a11y-nav")
        local oldFog,oldSurface,oldPath=ph.fogAt,ph.surface,ph.path
        local function nearby(names,range)
            local items,result={},{}
            ph.unexploredPlaces(items,{position={-50,0,-50}},{placeNames=names},{30,0,50},range or 10)
            for _,item in ipairs(items) do
                if item.nearbyPlace then result[item.nearbyPlace.id]=item end
            end
            return result
        end
        ph.fogAt=function() return false end
        check(not next(nearby(false)) and not next(nearby(true)),"fully fogged places stay hidden with both settings")
        ph.fogAt=function() return true end
        local visible=nearby(false)
        check(visible.BIG.inside and visible.BIG.name=="Localized hbig" and not visible.HOME,
            "the visited place at the cursor is named, the remote one is out of range")
        check(not visible.POND and not nearby(true).POND,"an unvisited place stays out with either names setting")
        rows(nil,{50,0,50})
        local pond=nearby(false).POND
        check(pond and pond.position[1]==40 and not nearby(false,9).POND,"the visited edge counts at the range limit")
        ph.fogAt=function(p) return p[1]<40 end
        check(not nearby(true).POND,"a visited place cannot reveal an edge under fog")
        ph.fogAt=function() return nil end
        check(not next(nearby(false)),"missing shroud data gives no nearby places")
        ph.surface=function(p) return p end
        local attempts=0
        ph.path=function(_,p)
            attempts=attempts+1
            return {reached=true,destination=attempts==1 and {39,0,50} or p}
        end
        local actor={position={30,0,50}}
        check(not ph.placeApproach(pond.nearbyPlace,actor) and attempts==0,"no route probes into unknown ground")
        ph.fogAt=function() return true end
        local spot,route=ph.placeApproach(pond.nearbyPlace,actor)
        check(attempts==2 and route and spot[1]>40,"a route ending outside the place is rejected")
        ph.fogAt=function(p) return p[1]~=51 end
        ph.path=function() return {reached=true,destination={51,0,50}} end
        check(not ph.placeApproach(pond.nearbyPlace,actor),"a path snapped to fogged ground is discarded")
        _G.Knowledge.get("places")["TST_A/POND"]=nil
        ph.path=function() error("a stale place must not trigger pathfinding") end
        check(not ph.placeApproach(pond.nearbyPlace,actor),"the current save must still contain the visit")
        ph.fogAt,ph.surface,ph.path=oldFog,oldSurface,oldPath
        _G.Nav=nav
    end
    -- Another island: the row stands at the first door on the way, said by what stands there
    -- once the party has seen it.
    local routed=true
    _G.Nav=setmetatable({
        regionOf=function(p) return p[1]>400 and 2 or 1 end,
        portalTables=function() return {{30,0,30,490,0,490,1,2}} end,
        routeTo=function(goal,from,opts) check(opts and opts.uncapped,"a place's door is asked for without the length cap")
            return routed and {first={30,0,30,490,0,490,1,2},firstIndex=1} or nil end,
        levelIndex=function() return {hatch={x=30,y=0,z=30,kind="hatch"}} end},{__index=nav})
    by=rows(nil,{10,0,10})
    check(by.door and by.door.entrance and by.door.position[1]==30 and by.door.leads=="entrance",
        "a place on another island is led to its door: "..tostring(by.door and by.door.leads))
    _G.Knowledge.get("seen").hatch=true
    by=rows(nil,{10,0,10})
    check(by.door.leads=="entrance: hatch","a door the party has seen is named by what it is: "..tostring(by.door.leads))
    ph.placeVia={}; routed=false
    by=rows(nil,{10,0,10})
    check(by.CAVE and not by.CAVE.entrance and by.CAVE.leads=="no known way in",
        "with no door known the place is still listed, and says so")
    -- Explored on the game's map counts only on an island the party has stood on.
    _G.Knowledge.data.places={}; ph.fogAt=function() return true end
    for _,g in ipairs(ph.placeGroupsOf("TST_A")) do g.fog=nil end
    by=rows(nil,{-50,0,-50})
    check(not by.BIG and not by.POND and by.CAVE,"a place explored on the map is not listed, unless it lies on an island never stood on")
    _G.PlaceData,_G.Nav=places,nav
end
-- Nameless places behind the same door are one row with their count (live 2026-12-17: thirty
-- identical rows); named, each keeps its own row.
do
    local places,nav=_G.PlaceData,_G.Nav
    _G.PlaceData={sub={TST_C={
        {"HALL","hhall",500,0,500,-5,20,{480,480,520,480,520,520,480,520}},
        {"VAULT","hvault",600,0,600,-5,20,{580,580,620,580,620,620,580,620}},
        {"YARD","hyard",50,0,50,-5,20,{0,0,100,0,100,100,0,100}}}}}
    _G.Nav=setmetatable({regionOf=function(p) return p[1]>400 and 2 or 1 end,
        portalTables=function() return {{30,0,30,490,0,490,1,2}} end,
        routeTo=function() return {first={30,0,30,490,0,490,1,2},firstIndex=1} end,
        levelIndex=function() return {} end},{__index=nav})
    local ph=module("a11y-world-host").new()
    ph.scene="TST_C/hero"; ph.markers={}; ph.fogAt=function() return nil end
    local out={}; ph.unexploredPlaces(out,{position={-50,0,-50}},{})
    local door,yard
    for _,item in ipairs(out) do if item.entrance then door=item elseif item.id:find("YARD") then yard=item end end
    check(#out==2 and door and yard and door.name=="2 unexplored places" and door.leads=="entrance",
        "two nameless places behind one door are one row: "..tostring(door and door.name).." of "..#out)
    -- The row keeps the ids of the places behind it, for the walk on the far side (watchPassage).
    local behind={}; for place in pairs(door.places or {}) do behind[#behind+1]=place:match("[^/]+$") end
    table.sort(behind)
    check(table.concat(behind,",")=="HALL,VAULT" and door.places[door.placeId or ""],
        "the door's row keeps the places behind it and its first: "..table.concat(behind,",").." / "..tostring(door.placeId))
    local id=door.id
    local named={}; ph.unexploredPlaces(named,{position={-50,0,-50}},{placeNames=true})
    check(#named==3,"named, each place behind the door keeps its row: "..#named)
    -- Once one of them is explored the row stays, with its id, for the other.
    ph.unexploredPlaces({},{position={500,0,500}},{})
    out={}; ph.unexploredPlaces(out,{position={-50,0,-50}},{})
    door=nil; for _,item in ipairs(out) do if item.entrance then door=item end end
    check(door and door.id==id and door.name~="2 unexplored places" and ph.markers[id]==door,
        "the row behind the door keeps its id when one of its places is explored: "..tostring(door and door.id))
    out={}; ph.unexploredPlaces(out,{position={-50,0,-50}},{placeNames=true})
    check(#out==2,"and with one of them explored, the other two: "..#out)
    _G.PlaceData,_G.Nav=places,nav
end
-- A place's point is the floor nearest the place's own height, inside it; a place in a cave
-- (another island, live 2026-12-12: the owlbear's nest) is then led to through its entrance,
-- not "arrived at" on the ground outside.
do
    local places,nav=_G.PlaceData,_G.Nav
    _G.PlaceData={sub={TST_B={{"CAMP","hcamp",50,0,50,-5,20,{0,0,100,0,100,100,0,100}}}}}
    _G.Nav=setmetatable({regionOf=function(p) return p[2]<-1 and 2 or 1 end,
        portalTables=function() return {{30,0,30,50,-3,50,1,2}} end,
        routeTo=function() return {first={30,0,30,50,-3,50,1,2},firstIndex=1} end,
        levelIndex=function() return {} end},{__index=nav})
    local ph=module("a11y-world-host").new()
    ph.scene="TST_B/hero"; ph.markers={}; ph.fogAt=function() return nil end
    ph.heights=function() return {-3,6} end
    ph.surface=function(p) return {p[1],p[2],p[3]} end
    local out={}; ph.unexploredPlaces(out,{position={-50,0,-50}},{})
    check(out[1] and out[1].entrance and out[1].position[1]==30 and out[1].leads=="entrance",
        "a place whose own floor is on another island is led to its entrance: "..tostring(out[1] and out[1].leads))
    out={}; ph.unexploredPlaces(out,{position={-50,-10,-50}},{})
    check(out[1] and not out[1].entrance and out[1].position[2]==-3,"from inside, its own floor: "..tostring(out[1] and out[1].position[2]))
    -- A floor above the place's heights is another place: the plain ground at its probe instead.
    ph.heights=function() return {40} end
    for _,g in ipairs(ph.placeGroupsOf("TST_B")) do g.target,g.targetRegion=nil,nil end
    out={}; ph.unexploredPlaces(out,{position={-50,0,-50}},{})
    check(out[1] and out[1].position[2]==0,"a floor outside the place's heights is never its point: "..tostring(out[1] and out[1].position[2]))
    -- Standing in it counts for a walk through its door; standing outside does not.
    local id=out[1].id
    check(ph.placeExplored(id,{50,0,50}) and not ph.placeExplored(id,{-50,0,-50}),
        "a place counts as reached while the party stands in it, not outside")
    check(not ph.placeExplored("place/OTHER/CAMP",{50,0,50}),"a place of another level is never reached here")
    -- Getting there counts it as stood in.
    check(ph.placeVisited(out[1].id),"a place walked to is marked")
    check(ph.placeExplored(id,{-50,0,-50}),"and then counts as explored from anywhere")
    out={}; ph.unexploredPlaces(out,{position={-50,0,-50}},{})
    check(#out==0,"and is no longer listed")
    _G.PlaceData,_G.Nav=places,nav
end
-- F1-F4 to a companion far off is no door that carried the party: no way back is written and
-- the level's maps stay; whether an opening is reached is each character's own, given back when
-- it is chosen again; the same character carried 40 m is a jump (2026-12-13).
do
    local me,note=_G.Nav.me,h.noteJump
    local jumps=0
    h.noteJump=function() jumps=jumps+1 end
    local far=entity("far",{40,0,0},{["ecl::Character"]=true}); far.Level={LevelName=player.Level.LevelName}
    h.requestedAt=-math.huge; h.context()
    h.reachable={kept={yes=true,due=math.huge}}
    local doors={}
    h.doorsScene,h.doorCells=h.level,doors
    _G.Nav.me=function() return far end
    h.requestedAt=-math.huge; h.context()
    check(jumps==0 and not h.reachable.kept and h.levelDoors()==doors and h.scene:find("/far",1,true),
        "switching to a companion 40 m off is no jump, keeps the level's maps, and has its own verdicts")
    h.reachable.mine={yes=false,due=math.huge}
    _G.Nav.me=me
    h.requestedAt=-math.huge; h.context()
    check(h.reachable.kept and not h.reachable.mine,"the first character's verdicts come back with it")
    _G.Nav.me=function() return far end
    h.requestedAt=-math.huge; h.context()
    check(h.reachable.mine,"and the companion's with the companion")
    far.Transform.Transform.Translate={80,0,0}
    h.requestedAt=-math.huge; h.context()
    check(jumps==1 and not h.reachable.mine,"the same character carried 40 m is one")
    -- A level change drops every character's kept search, the selected one having none yet.
    h.frontierCache=nil; h.frontierBy={kept={scene=h.level}}; h.frontierBorrowed={scene=h.level}
    local levelName=far.Level.LevelName
    far.Level={LevelName="Elsewhere"}
    h.requestedAt=-math.huge; h.context()
    check(next(h.frontierBy)==nil and h.frontierBorrowed==nil,"leaving the level drops the searches kept for it")
    far.Level={LevelName=levelName}
    _G.Nav.me,h.noteJump=me,note
    h.requestedAt=-math.huge; h.context()
    entities.far=nil
end
-- A passage's own conditions (live 2026-12-13): the stony crevice lets only small or tiny
-- characters through, the burrow only tiny ones; a hatch has none; InteractionDisabled is no use.
do
    local get=Ext.StaticData.Get
    Ext.StaticData.Get=function(guid) return {Name=guid} end
    local small="Tagged('WEIGHT_SMALL', context.Source) or Tagged('WEIGHT_TINY', context.Source)"
    entities.crevice={UseAction={UseActions={{Type="Teleport",Conditions=small},{Type="Unknown35",Conditions=""}}}}
    entities.burrow={UseAction={UseActions={{Type="Teleport",Conditions="Tagged('WEIGHT_TINY', context.Source)"}}}}
    entities.plainHatch={UseAction={UseActions={{Type="Teleport",Conditions=""}}}}
    entities.disabledHatch={InteractionDisabled={},UseAction={UseActions={{Type="Teleport",Conditions=""}}}}
    entities.oddCrevice={UseAction={UseActions={{Type="Teleport",Conditions="HasStatus('SNEAKING', context.Source)"}}}}
    local medium={Tag={Tags={"HUMANOID","WEIGHT_MEDIUM"}}}
    local halfling={Tag={Tags={"HUMANOID","WEIGHT_SMALL"}}}
    local ok,fits=h.passageUsable("crevice",medium)
    check(not ok and fits=="small","a passage for small characters is not for a medium one, and says who fits")
    check(h.passageUsable("crevice",halfling),"a small character may use a passage for small ones")
    ok,fits=h.passageUsable("burrow",halfling)
    check(not ok and fits=="tiny","a passage for tiny creatures is not for a small one")
    check(h.passageUsable("plainHatch",medium),"a passage without conditions is for anyone")
    check(not h.passageUsable("disabledHatch",medium),"a passage the game disables is not used")
    ok,fits=h.passageUsable("oddCrevice",medium)
    check(not ok and fits==nil,"a condition the mod cannot read keeps the passage out of a plain walk")
    entities.crevice,entities.burrow,entities.plainHatch,entities.disabledHatch,entities.oddCrevice=nil,nil,nil,nil,nil
    Ext.StaticData.Get=get
end
-- The game's edge panning is held off in memory, and only a player who had it on gets it back.
do
    local switches={DisableEdgePanning=false}
    local utils=Ext.Utils
    Ext.Utils=setmetatable({GetGlobalSwitches=function() return switches end},{__index=utils})
    local e=Host.new()
    e.holdEdgePan(false); check(switches.DisableEdgePanning==false,"nothing held, nothing written")
    e.holdEdgePan(true); check(switches.DisableEdgePanning==true,"held off with the camera")
    e.holdEdgePan(false); check(switches.DisableEdgePanning==false,"the player's own on is given back")
    switches.DisableEdgePanning=true
    e.holdEdgePan(true); e.holdEdgePan(false); check(switches.DisableEdgePanning==true,"a player's own off stays off")
    Ext.Utils=utils
end

-- The journal's map for the map cursor (h.mapScan, 2026-12-20): every marker the map draws as an
-- item of the scanner, in the map's own words; a quest's markers one row with its targets.
do
    local foe=entity("cccccccc-0000-0000-0000-000000000001",{5,0,5},{["ecl::Character"]=true})
    h.mapNode=uiObject({DataContext=uiObject({CurrentPlayer=uiObject({WorldMap=uiObject({Markers={
        uiObject({Type="Waypoint",WorldPos={100,50},Height=3,Name="hcliffs",GameObject=uiObject({})}),
        uiObject({Type="Trader",WorldPos={40,10},Height=1,Name="hgrat",GameObject=uiObject({})}),
        uiObject({Type="CharacterEnemy",WorldPos={5,5},Height=0,GameObject=uiObject({EntityUUID="cccccccc-0000-0000-0000-000000000001",WantsToTalk=true})}),
        uiObject({Type="Custom",WorldPos={7,8},Height=0,Name="hnote",GameObject=uiObject({})}),
        uiObject({Type="QuestMarker",WorldPos={1,2},Height=0,Name="hhelm",JournalItemView=uiObject({Quest=uiObject({Title="hquest"})})}),
        uiObject({Type="QuestMarker",WorldPos={3,4},Height=0,Name="hpod",JournalItemView=uiObject({Quest=uiObject({Title="hquest"})})}),
        uiObject({Type="LocationMarker",WorldPos={9,9},Height=0,Name="hgrove",GameObject=uiObject({})}),
        uiObject({Type="Portal",WorldPos={12,0},Height=0,Name="hcave",GameObject=uiObject({})})}})})})})
    -- Found shrines come from the game's record, not the markers: one beside the waypoint marker
    -- is the same shrine, one elsewhere is added, one not found is not.
    local placeTables,unlockedBefore,wpName=_G.Nav.placeTables,_G.Nav.wpUnlocked,_G.Nav.wpName
    _G.Nav.placeTables=function() return {},{{"WAYP_A","ha",nil,101,3,51},{"WAYP_B","hb",nil,-40,0,-40},{"WAYP_C","hc",nil,0,0,-90}},"L" end
    _G.Nav.wpUnlocked={WAYP_A=true,WAYP_B=true}
    _G.Nav.wpName=function(w) return "Shrine "..w[1] end
    local list=h.mapScan({0,0,0},{position={0,0,0}},{marks=false})
    local logged
    for i=#h.diagnostics,1,-1 do if h.diagnostics[i].kind=="map-markers" then logged=h.diagnostics[i].data; break end end
    -- A person moving on the map is no new make-up: nothing more is logged.
    local before=#h.diagnostics
    h.mapScan({0,0,0},{position={0,0,0}},{marks=false})
    local again=0
    for i=before+1,#h.diagnostics do if h.diagnostics[i].kind=="map-markers" then again=again+1 end end
    -- On the pad the waypoints are the game's list's and its A's: neither marker nor record lists one.
    local padList=h.mapScan({0,0,0},{position={0,0,0},keyboard=false},{marks=false})
    _G.Nav.placeTables,_G.Nav.wpUnlocked,_G.Nav.wpName=placeTables,unlockedBefore,wpName
    local padWaypoints=0
    for _,item in ipairs(padList) do if item.waypoint then padWaypoints=padWaypoints+1 end end
    check(#padList==6 and padWaypoints==0,"the pad's map cursor lists no waypoint, the rest as on the keyboard: "..#padList)
    local by={}
    for _,item in ipairs(list) do
        if not tostring(item.id):find("^map/waypoint/") then by[item.mapMarker==true and "quest" or tostring(item.mapMarker or item.kind)]=item end
    end
    check(#list==8,"each marker is an item, a quest's two markers one row, and the found shrine the markers lack: "..#list)
    local shrine
    for _,item in ipairs(list) do if item.id=="map/waypoint/WAYP_B" then shrine=item end end
    check(shrine and shrine.waypoint and shrine.kind=="objects" and shrine.name=="Shrine WAYP_B" and shrine.position[1]==-40,
        "a found waypoint the map's markers lack is listed from the game's record of found shrines")
    check(by.Portal and by.Portal.kind=="exits" and by.Portal.roomExit,"a way out is an exit")
    check(by.Waypoint and by.Waypoint.kind=="objects" and by.Waypoint.waypoint and by.Waypoint.name=="Localized hcliffs"
        and by.Waypoint.position[1]==100 and by.Waypoint.position[2]==3 and by.Waypoint.position[3]==50,
        "a waypoint is an interactable named by its mark, WorldPos as x,z and Height as y")
    check(by.Trader and by.Trader.kind=="neutrals" and by.Trader.name=="Localized hgrat" and by.Trader.typeWord,
        "a trader is named by his mark, with the map's word for traders")
    check(by.CharacterEnemy and by.CharacterEnemy.id=="cccccccc-0000-0000-0000-000000000001" and by.CharacterEnemy.kind=="enemies"
        and by.CharacterEnemy.entity==foe and by.CharacterEnemy.talk,"a person is the person, and one who wants to talk says so")
    check(by.Custom and by.Custom.kind=="marks" and by.Custom.gameMark,"the player's own marks on the map are in Marks")
    check(by.LocationMarker and by.LocationMarker.kind=="markers" and by.LocationMarker.name=="Localized hgrove",
        "a named place on the map is a point of interest")
    local quest
    for _,item in ipairs(list) do if item.questRow then quest=item end end
    check(quest and #quest.targets==2 and quest.name=="Localized hquest" and quest.targets[2].name=="Localized hpod",
        "a quest's markers are its targets inside one row")
    check(logged and logged.count==8 and logged.byType.QuestMarker==2 and logged.markers==nil and logged.waypointsFromData==1,
        "the map's make-up is logged, by type and with the shrines taken from the record, not every marker")
    check(again==0,"the same make-up is not logged again")
    h.mapNode=nil
    check(h.mapScan({0,0,0},{position={0,0,0}},{})==nil,"without the map page there is no list")
    entities["cccccccc-0000-0000-0000-000000000001"]=nil
end
-- Closing the map runs the graph's back entry, as Escape does; the map's square from its own
-- WorldCenter and WorldSize (2026-12-21).
do
    local backs=0
    local graph=_G.GraphUI
    _G.GraphUI={back=function() backs=backs+1; return true end}
    check(h.mapClose()==true and backs==1,"the map closes through the graph's back entry")
    _G.GraphUI={back=function() return false,"no back" end}
    check(h.mapClose()==false,"a refused back is a map that did not close")
    _G.GraphUI=graph
    h.mapNode=uiObject({DataContext=uiObject({CurrentPlayer=uiObject({WorldMap=uiObject({WorldCenter={-362.5,80},WorldSize={1675,1675}})})})})
    local b=h.mapBounds()
    check(b and b[1]==-362.5-837.5 and b[2]==80-837.5 and b[3]==-362.5+837.5 and b[4]==80+837.5,"the map's square is its centre plus and minus half its size")
    h.mapNode=uiObject({DataContext=uiObject({CurrentPlayer=uiObject({WorldMap=uiObject({})})})})
    check(h.mapBounds()==nil,"a map without its size has no square")
    h.mapNode=nil
end
-- The pad's journal map (2026-12-20): the map cursor is the game's centre cursor, the map
-- control's ActualCameraLookatPos, while the waypoint list (WaypointBtn) is shut.
do
    local function tree(values,children)
        local o=uiObject(values); o.VisualChildrenCount=#(children or {})
        function o:VisualChild(i) return children[i] end
        return o
    end
    -- The toggle's Nullable<bool> IsChecked is read as the graph reads it (Ext.Graph.Read):
    -- GetProperty cannot fetch it (log 2026-12-21).
    local hidden={}
    Ext.Graph={Read=function(o,name) local v=hidden[o] and hidden[o][name]; return v~=nil,v end}
    local function page(checked)
        local toggle=tree({Name="WaypointBtn"}); hidden[toggle]={IsChecked=checked}
        return tree({Name="JournalMap_c"},{tree({Name="Content"},{tree({Name="WorldMap",ActualCameraLookatPos={12,34}}),
            tree({Name="Buttons"},{toggle})})})
    end
    h.mapPadCache=nil
    local state=h.mapPadState(page(false))
    check(state.lookat and state.lookat[1]==12 and state.lookat[2]==34 and state.list==false,"the pad's map cursor is the game's map centre, x and z")
    h.mapPadCache=nil
    check(h.mapPadState(page(true)).list==true,"an open waypoint list is seen, and the map cursor stands down for it")
    -- The way to both is remembered: a second reading goes straight there; a changed page is searched anew.
    local names=0
    local function counted(values,children)
        local o=tree(values,children); local get=o.GetProperty
        function o:GetProperty(name) if name=="Name" then names=names+1 end; return get(self,name) end
        return o
    end
    local toggle=counted({Name="WaypointBtn"}); hidden[toggle]={IsChecked=false}
    local filler={}; for i=1,200 do filler[i]=counted({Name="Filler"}) end
    local inner={counted({Name="Many"},filler),counted({Name="WorldMap",ActualCameraLookatPos={5,6}}),toggle}
    local big=counted({Name="JournalMap_c"},inner)
    h.mapPadCache=nil; h.mapPadState(big); local first=names
    names=0; h.mapPadCache=nil
    local again=h.mapPadState(big)
    check(first>200 and names==2 and again.lookat[1]==5,"the second reading asks the two controls alone: "..first..", "..names)
    table.insert(inner,1,counted({Name="New"})); big.VisualChildrenCount=#inner
    h.mapPadCache=nil
    check(h.mapPadState(big).lookat[1]==5,"a page that changed is searched anew")
    Ext.Graph=nil
end
print("World host: "..checks.." visibility, ownership, terrain, route and localization checks passed")
