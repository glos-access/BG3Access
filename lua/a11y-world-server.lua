-- Read-only game visibility bridge. World actions stay in the client controller.
local M={channel="A11yWorldSight"}
local function soft(fn) local ok,value=pcall(fn); if ok then return value end end
local function uuid(entity) return soft(function() return tostring(entity.Uuid.EntityUuid) end) end
local function owns(owner,user)
    if type(owner)~="number" or type(user)~="number" then return false end
    if owner==user then return true end
    -- Network messages identify the peer with player index zero; characters
    -- identify a particular local player slot. Only that peer owns those slots.
    local peer=user>>16
    return peer>0 and peer<0xffff and user&0xffff==0 and owner>>16==peer
end
-- The character a message names, when the peer who sent it owns it; nil otherwise. In a
-- multiplayer game every player's layer talks to this one server, so nothing here acts for a
-- character its sender does not steer (a11y-nav-server asks the same).
function M.sendersCharacter(actor,user)
    if type(actor)=="string" then actor=soft(function() return Ext.Entity.Get(actor) end) end
    if not actor then return nil end
    local owner=soft(function() return actor.ServerCharacter.UserID end)
    local partyUser=soft(function() return actor.PartyMember.UserId end)
    if owns(owner,user) or owns(partyUser,user) then return actor end
    return nil
end
-- Whether a body or container holds a story item, one container deep (a bag in a chest).
function M.holdsStoryItem(entity,depth)
    depth=depth or 0
    local inventories=soft(function() return entity.InventoryOwner.Inventories end)
    if not inventories then return false end
    for _,inventory in ipairs(inventories) do
        local items=soft(function() return inventory.InventoryContainer.Items end) or {}
        for _,slot in pairs(items) do
            local item=soft(function() return slot.Item end)
            local id=item and uuid(item)
            if id and soft(function() return Osi.IsStoryItem(id)==1 end) then return true end
            if item and depth<1 and M.holdsStoryItem(item,depth+1) then return true end
        end
    end
    return false
end
-- The story items of the level, for the quest helper's "guide" and "lead" levels: each with the
-- body or container that holds it (its top holder, through bags) and where that stands. Only the
-- server sees them all; the client loses a far body's inventory (Nautiloid, 2026-11-27: the
-- Otherworldly Rune on a Dead Thrall 107 m away was missing from the client and found here
-- among 1037 items). Left out: what the party carries and what a living character carries, so
-- the helper never points at someone to rob. Names go as the game's handles; the client says them.
local function nameHandle(entity)
    return soft(function() return entity.DisplayName.NameKey.Handle.Handle end)
end
function M.storyItems(actor)
    local level=soft(function() return tostring(actor.Level.LevelName) end)
    local out={}
    for _,item in ipairs(soft(function() return Ext.Entity.GetAllEntitiesWithComponent("ServerItem") end) or {}) do
        local id=uuid(item)
        if id and soft(function() return Osi.IsStoryItem(id)==1 end) then
            local holder,inner=nil,item
            for _=1,4 do
                local owner=soft(function() return inner.InventoryMember.Inventory.InventoryIsOwned.Owner end)
                if not owner then break end
                holder=owner; inner=owner
            end
            local hid=holder and uuid(holder)
            local character=hid and soft(function() return Osi.IsCharacter(hid)==1 end)
            local keep=not holder or hid~=nil
            if character then
                keep=soft(function() return Osi.IsDead(hid)==1 end)==true
                    and soft(function() return Osi.IsPartyMember(hid,1)==1 end)~=true
            end
            local at=holder or item
            local p=soft(function() local t=at.Transform.Transform.Translate; return {t[1],t[2],t[3]} end)
            local here=soft(function() return tostring(at.Level.LevelName) end)
            -- On this level only, and only what says so: global story items of later acts
            -- (the Netherstones, the Orphic Hammer) are loaded too, with no level and
            -- placeholder positions hundreds of metres off (live 2026-11-28, 18 of 25).
            if keep and p and level and here==level then
                out[#out+1]={id=id,name=nameHandle(item),holder=hid,holderName=holder and nameHandle(holder),
                    body=character==true or nil,position=p}
                if #out>=64 then break end
            end
        end
    end
    return out
end
-- Which of the asked quest steps the story has reached, by the game's own query
-- (Osi.QuestUpdateIsUnlocked(character, quest, step), 1 when reached). The HUD's journal copy
-- is only rebuilt when the journal opens, so it missed FoundRune (the rune taken, the journal
-- "updated", 2026-11-28) while this answered 1 at once.
--
-- The story asks for a sub quest's step under its parent's name; whether the query knows the sub
-- quest's own name is not shown, so both are tried until one has answered (M.subStepsBy, logged).
M.QUEST_STEPS=1500 -- a late Act 1 journal has some 900 steps, companions' stories half of them
function M.questSteps(actor,quests)
    local id=uuid(actor)
    local out,asked={},0
    if not id or type(quests)~="table" then return out end
    local function reached(quest,step)
        return soft(function() return Osi.QuestUpdateIsUnlocked(id,quest,step)==1 end)==true
    end
    local function subReached(q,step)
        if M.subStepsBy then return reached(q[M.subStepsBy],step) end
        for _,name in ipairs({"parent","id"}) do
            if reached(q[name],step) then
                M.subStepsBy=name
                _P("[world-srv] a sub quest's steps are known by its "..(name=="id" and "own name" or "parent's")..": "..q.id.."/"..step)
                return true
            end
        end
        return false
    end
    for _,q in ipairs(quests) do
        if type(q)=="table" and type(q.id)=="string" and type(q.steps)=="table" then
            -- A closed quest is the story's own record (DB_QuestIsClosed): the HUD's journal
            -- copy kept "Escape the Nautiloid" after the Nautiloid was left (2026-11-28).
            if soft(function() local rows=Osi.DB_QuestIsClosed:Get(q.id); return rows and #rows>0 end) then
                out[#out+1]=q.id.."/#closed"
            end
            for _,step in ipairs(q.steps) do
                asked=asked+1
                if asked>M.QUEST_STEPS then
                    if not M.stepsCut then M.stepsCut=true; _P("[world-srv] quest steps past "..M.QUEST_STEPS.." are not asked, from "..q.id.." on") end
                    return out
                end
                local known
                if type(step)=="string" then
                    if type(q.parent)=="string" then known=subReached(q,step) else known=reached(q.id,step) end
                end
                if known then
                    out[#out+1]=q.id.."/"..step
                end
            end
        end
    end
    return out
end
-- Where a lever, button or plate stands, as a sighted player sees it: "on", "off", "moving",
-- or nil for an object that keeps no position. The game keeps it in two places
-- (docs/world-navigation.md, object state):
-- - the item scripts' variable CurrentState, 0 off (the closed pose), 1 on (the open pose),
--   which the story itself reads with GetVarInteger. Spring-back levers and buttons have the
--   variable too but return to rest at once; their scripts fire one Event where the
--   two-position ones fire a pair, so an object with an Event keeps no position;
-- - the constellation blackboard's Cnst.AnimationState.CurrentState, 0 and 2 the two sides
--   (2 the "On" output of Lever.clc), 4 and 5 on the way. Whether GetVarInteger reaches the
--   blackboard is not known yet; the reading goes to the log either way.
-- An object found to have neither is not asked again.
M.noSwitch={}
-- What was last sent of each object's reading, per player: every player's log holds every
-- change, not only the first player whose answer saw it.
M.sentReading={}
local CNST="Cnst.AnimationState.CurrentState"
function M.switchOf(id)
    if M.noSwitch[id] then return nil end
    local script=soft(function() return Osi.GetVarInteger(id,"CurrentState") end)
    local springs=script~=nil and soft(function() return Osi.GetVarString(id,"Event") end)
    local cnst=script==nil and soft(function() return Osi.GetVarInteger(id,CNST) end) or nil
    local reading={script=script,springs=springs,cnst=cnst}
    if type(script)=="number" and springs==nil then return script==0 and "off" or "on",reading end
    if type(cnst)=="number" then return cnst==0 and "off" or cnst==2 and "on" or "moving",reading end
    if script==nil and cnst==nil then M.noSwitch[id]=true end
    return nil,reading
end
-- One party, one answer. Every player's layer asks for sight about every 0.4 s, and in a
-- multiplayer game up to four of them ask this one server, on the host's computer. What the
-- party sees is one set for all of them on a level (party knowledge: what one member sees, all
-- know), and so are a door's state, a story flag and who is sneaking; only who is an enemy of
-- whom differs from one asker to the next. So the party's part is worked out once per level and
-- handed to everyone who asks within SHARE_MS, and the facts of each thing are gathered when
-- the first asker reaches it, so a list cut at 4096 costs no more than it did. The story items,
-- asked every 3 s, are kept for STORY_SHARE_MS the same way.
M.SHARE_MS=300
M.STORY_SHARE_MS=2500
M.shared={}
M.sharedStory={}
-- The time, or nil when the extender will not say. It fell back to 0, believed harmless; but a
-- clock stuck at 0 keeps every shared sight young for ever, and the party's sight would never
-- be read again (review of the multiplayer branch, 2026-12-20). No clock now means no sharing.
local function clock() return soft(function() return Ext.Utils.MonotonicTime() end) end
-- Everything shared and everything sent, forgotten: when the bridge stops (a reload) and
-- between the tests' answers.
function M.forgetShared() M.shared={}; M.sharedStory={}; M.sentReading={} end
-- Only what is still young is kept: a level the party has left was kept for the whole session
-- (review of the multiplayer branch, 2026-12-20).
local function dropOld(kept,now,limit)
    for level,entry in pairs(kept) do
        if not now or now-entry.at>=limit then kept[level]=nil end
    end
end
local function levelOf(e)
    local name=soft(function() return e.Level.LevelName end)
    return name~=nil and tostring(name)~="" and tostring(name) or nil
end
-- SightUuid is a sight identifier, not an entity UUID. The observer's EntityViewshed contains
-- sight GUIDs; the global aggregate maps those GUIDs to the actual visible entity handles.
local function readAggregate()
    return soft(function()
        local list=Ext.Entity.GetAllEntitiesWithComponent("ServerSightAggregatedData")
        return list[1].ServerSightAggregatedData.Entities
    end)
end
-- One viewshed as the uuids of what it sees, in its order; each thing's entity is noted in
-- found, for this call only.
local function resolve(aggregate,viewshed,found)
    local ids={}
    for _,entry in pairs(viewshed) do
        local entity=soft(function() return aggregate[entry].Entity end)
        local id=entity and uuid(entity)
        if id then ids[#ids+1]=id; found[id]=found[id] or entity end
    end
    return ids
end
-- The shared sight of a level, and for a sight read in this call the aggregate and the
-- entities it named. The shared part is plain data only: the aggregate and the viewsheds were
-- kept, and a second player's question read them in a later call, where the extender's objects
-- are expired (bg3se Docs/API.md, "Object Scopes"; review of the multiplayer branch,
-- 2026-12-20). Each member's sight is kept as the uuids it saw, and an entity is fetched again
-- by its uuid only when a later asker needs its facts.
local function sightOf(level)
    local now=clock()
    local cache=now and level and M.shared[level]
    if cache and now-cache.at<M.SHARE_MS then return cache end
    local aggregate=readAggregate()
    if not aggregate then return nil end
    local found={}
    cache={at=now,members={},facts={}}
    -- What the party sees, not only the controlled character: a sighted player has every
    -- member's sight on screen and loses nothing by switching (docs/world-navigation.md, "Who
    -- the scanner lists": in half the party turns of a fight an enemy was seen only by a
    -- companion). Members on this level only, and none while the level cannot be read (a
    -- level change): two unknown levels are not the same level, and such a sight is not kept.
    -- The hiding rules below apply to all of it.
    if not level then return cache,aggregate,found end
    for _,row in ipairs(soft(function() return Osi.DB_PartyMembers:Get(nil) end) or {}) do
        local name=type(row[1])=="string" and row[1] or nil
        local member=name and soft(function() return Ext.Entity.Get(#name>36 and name:sub(-36) or name) end)
        local id=member and uuid(member)
        if id and not cache.members[id] and levelOf(member)==level then
            local viewshed=soft(function() return member.SightEntityViewshed.Viewshed end)
            cache.members[id]=viewshed and resolve(aggregate,viewshed,found) or false
        end
    end
    dropOld(M.shared,now,M.SHARE_MS)
    if now then M.shared[level]=cache end
    return cache,aggregate,found
end
-- What every asker sees alike of one thing: what it is, a door's state, a lever's position,
-- the story flags, death. Gathered once per shared sight.
local function factsOf(cache,entity,id)
    local facts=cache.facts[id]
    if facts then return facts end
    -- A thing the shared sight names but no asker reached in the call that read it: fetched
    -- now, in this call, by its uuid.
    entity=entity or soft(function() return Ext.Entity.Get(id) end)
    local names=soft(function() return entity:GetAllComponentNames() end) or {}
    local isCharacter,isDoor,hasLock,hasInventory,usable=false,false,false,false,false
    for _,name in ipairs(names) do
        if name:find("UseAction",1,true) then usable=true end
        if name=="esv::Character" or name=="ServerCharacter" then isCharacter=true
        elseif name=="eoc::item::DoorComponent" or name=="IsDoor" then isDoor=true
        elseif name=="eoc::lock::LockComponent" or name=="Lock" then hasLock=true
        elseif name=="eoc::inventory::OwnerComponent" or name=="InventoryOwner" then hasInventory=true end
    end
    -- states: what a sighted player sees of a door at a glance, open or shut, and whether a
    -- lock holds it. Only the server answers these (Osi.IsOpened, Osi.IsLocked).
    local state={}
    if not isCharacter and (isDoor or hasLock) then
        if isDoor then
            local open=soft(function() return Osi.IsOpened(id) end)
            if type(open)=="number" then state.open=open==1 end
        end
        local locked=soft(function() return Osi.IsLocked(id) end)
        if type(locked)=="number" then state.locked=locked==1 end
    end
    local readingKey,reading
    if not isCharacter and usable then
        local switch,read=M.switchOf(id)
        if switch then state.switch=switch end
        -- The server's item flags: TransformChanged decides whether facing is said (the
        -- story turned or moved the object); the rest goes to the log until a test
        -- shows what Activated means (docs/world-navigation.md, object state).
        local flags=soft(function() return tostring(entity.ServerItem.Flags) end)
        if flags and flags:find("TransformChanged",1,true) then state.moved=true end
        -- Sent when it differs from what was sent to this player for this object last, so
        -- the log holds every change and the snapshot does not carry it each time.
        if flags~=nil or (read and (read.script~=nil or read.cnst~=nil)) then
            readingKey=tostring(flags).."|"..(read and (tostring(read.script).."|"..tostring(read.springs)
                .."|"..tostring(read.cnst)) or "")
            reading={flags=flags,switch=read}
        end
    end
    local dead=isCharacter and soft(function() return Osi.IsDead(id)==1 end)
    -- Story items, the game's own flag (Osi.IsStoryItem): an item lying in sight, or one
    -- inside a body or container in sight (Shadowheart's rune in the Dead Thrall,
    -- 2026-11-27). Living characters are left out: the party carries story items too.
    if not isCharacter and soft(function() return Osi.IsStoryItem(id)==1 end) then state.story=true end
    if hasInventory and (dead or not isCharacter) and M.holdsStoryItem(entity) then state.storyInside=true end
    -- Whom the game never shows (a11y-shown) is not listed: it would give an ambush away
    -- (no-spoilers rule, 2026-11-30). One answer for every asker, asked here, where the entity
    -- is at hand also for an asker answered from another's sight.
    local hidden=isCharacter and not dead and _G.Shown~=nil and _G.Shown.hidden(entity)~=nil
    facts={isCharacter=isCharacter,dead=dead,hidden=hidden,state=state,readingKey=readingKey,reading=reading}
    cache.facts[id]=facts
    return facts
end
-- Which side a character is on for this one, by the game's own relation, as the story asks it.
function M.side(actorId,id)
    return soft(function() return Osi.IsEnemy(actorId,id)==1 end) and "enemies"
        or soft(function() return Osi.IsAlly(actorId,id)==1 end) and "allies" or "neutrals"
end
-- The same for characters the client asks about, whom the party does not see (h.side).
function M.sides(actorId,ids)
    local out={}
    for i=1,math.min(#ids,256) do
        if type(ids[i])=="string" then out[ids[i]]=M.side(actorId,ids[i]) end
    end
    return out
end
-- Of the remembered things the client asks about (h.askGone), which are no longer in the world:
-- true for one that does not exist, is off stage, held invisible or in an inventory; false for
-- one still there. The client is not always told: the owlbear cub, off stage on the server since
-- it left for the camp, stood on the client where it was last seen (2026-12-27).
function M.gone(ids)
    local out={}
    for i=1,math.min(#ids,64) do
        local id=ids[i]
        if type(id)=="string" then
            local entity=soft(function() return Ext.Entity.Get(id) end)
            if entity then
                out[id]=soft(function() return entity.OffStage end)~=nil or soft(function() return entity.Invisibility end)~=nil
                    or soft(function() return entity.InventoryMember.Inventory end)~=nil
            else out[id]=soft(function() return Osi.Exists(id)==0 end)==true end
        end
    end
    return out
end
-- The traps the party has found and that are still armed, by the story's own rule (GLO_Tutorials,
-- "Traps tutorial"): a perception check that succeeded, whoever of the party made it, which is
-- also when the game shows the trap, and IsTrapArmed. Both are needed. A trap nobody has noticed
-- is just as armed, and a door or chest stands in plain sight with it: asked for IsTrapArmed
-- alone, the scanner would give it away.
function M.foundTraps()
    local out,asked={},{}
    for _,row in ipairs(soft(function() return Osi.DB_PerceptionSkillCheck:Get(nil,nil,1) end) or {}) do
        local id=type(row[2])=="string" and (#row[2]>36 and row[2]:sub(-36) or row[2]) or nil
        if id and not asked[id] then
            asked[id]=true
            if soft(function() return Osi.IsTrapArmed(id)==1 end) then out[#out+1]=id end
        end
    end
    return out
end
local function storyFor(actor)
    local level=levelOf(actor)
    local now=clock()
    local kept=now and level and M.sharedStory[level]
    if kept and now-kept.at<M.STORY_SHARE_MS then return kept.list end
    local list=M.storyItems(actor)
    dropOld(M.sharedStory,now,M.STORY_SHARE_MS)
    if now and level then M.sharedStory[level]={at=now,list=list} end
    return list
end
-- The answer, or nil and why there is none. The listener sends the why with the question's
-- sequence, so the asker hears that it was answered even when there is nothing to give.
function M.snapshot(actor,user,sequence,story,quests,regions,sides,gone)
    if not M.sendersCharacter(actor,user) then return nil,"not the sender's character" end
    local actorId=uuid(actor)
    local own=soft(function() return actor.SightEntityViewshed.Viewshed end)
    local cache,seen,visible={facts={}},{},{}
    local found={}
    local function take(id,entity)
        if id and not seen[id] then seen[id]=true; visible[#visible+1]={entity=entity or found[id],id=id} end
    end
    if own then
        local aggregate
        cache,aggregate,found=sightOf(levelOf(actor))
        if not cache then return nil,"no sight" end
        found=found or {}
        -- The asker's own sight first, so a list cut at 4096 keeps what the asker sees; the
        -- character itself is known by its id: the entity Ext.Entity.Get gives back need not be
        -- the same object as actor, and its sight was taken already. A party member's sight is
        -- in the shared one already; an asker outside it (no level to read, or not in the
        -- party's list) has its own viewshed read in this call.
        local mine=cache.members[actorId]
        if not mine then
            aggregate=aggregate or readAggregate()
            mine=aggregate and resolve(aggregate,own,found) or {}
        end
        for _,id in ipairs(mine) do take(id) end
        for id,ids in pairs(cache.members) do
            if id~=actorId and ids then for _,seenId in ipairs(ids) do take(seenId) end end
        end
    else
        -- CanSee is empty on the live player; kept as the fallback for an observer without an
        -- entity viewshed, and answered for that asker alone.
        local canSee=soft(function() return actor.ServerViewshedParticipant.CanSee end)
        if not canSee then return nil,"no sight" end
        for _,entity in pairs(canSee) do take(uuid(entity),entity) end
    end
    local out={actor=actorId,sequence=sequence,entities={},states={}}
    out.entities[actorId]="allies"
    -- A minigame that waits for the party or runs (a11y-minigames); absent when there is none.
    out.minigame=_G.Minigames and _G.Minigames.serverState(soft(function() return tostring(actor.Level.LevelName) end)) or nil
    -- What was sent to this player is kept for the level the player stands on: it grew with
    -- every object of every level for the whole session (review of the multiplayer branch,
    -- 2026-12-20). A level left and entered again sends each reading once more.
    local level=levelOf(actor)
    local mineSent=M.sentReading[user]
    if not mineSent or mineSent.level~=level then mineSent={level=level,ids={}}; M.sentReading[user]=mineSent end
    local sent=mineSent.ids
    local count=0
    for _,seenThing in ipairs(visible) do
        local id=seenThing.id
        local facts=factsOf(cache,seenThing.entity,id)
        local state
        for k,v in pairs(facts.state) do state=state or {}; state[k]=v end
        if facts.readingKey and sent[id]~=facts.readingKey then
            sent[id]=facts.readingKey
            state=state or {}; state.reading=facts.reading
        end
        local kind
        if facts.isCharacter then
            -- A corpse is neither enemy nor ally, so check death first;
            -- otherwise every body would be listed as a neutral character.
            kind=facts.dead and "corpses" or M.side(actorId,id)
        end
        if not facts.hidden then
            if state then out.states[id]=state end
            out.entities[id]=kind or "visible"; count=count+1
        end
        -- The whole party's sight is a longer list than one character's; a list cut here is
        -- marked, and the client says so (h.accept), rather than losing the rest in silence.
        if count>=4096 then out.cut={kept=count,of=#visible}; break end
    end
    out.traps=M.foundTraps()
    if story then out.storyItems=storyFor(actor) end
    if quests then out.questSteps=M.questSteps(actor,quests) end
    if regions then out.regions=M.regions(regions) end
    if sides then out.sides=M.sides(actorId,sides) end
    if gone then out.gone=M.gone(gone) end
    out.sightRange=soft(function() return actor.SightData.Sight end)
        or soft(function() return actor.Sight.Sight end)
    return out
end
-- Which level each asked object stands on, by the game's own query (Osi.GetRegion, as the
-- story uses it: GetRegion(S_Player_Laezel, "CRE_Main_A") in the Act 1 goals). The quest
-- helper asks for the objects of an open objective that the client does not hold, to lead to
-- the level they are on (2026-11-30).
function M.regions(ids)
    local out,asked={},0
    if type(ids)~="table" then return out end
    for _,id in ipairs(ids) do
        asked=asked+1
        if asked>64 then break end
        if type(id)=="string" then
            local level=soft(function() return Osi.GetRegion(id) end)
            if type(level)=="string" and level~="" then out[id]=level end
        end
    end
    return out
end
-- A walk out of a fight when the controller order is refused (live 2026-11-30, the beach after
-- the crash: "no executable action for target" for every point, even 10 m away), by the same
-- story command as a fight's move. That command places rather than walks a point it cannot
-- reach, so it gets only short legs the game routes to: the client sends a point of the
-- game's own route, and the server routes to it again from where the character stands now and
-- refuses unless the route is complete, ends at the point and is at most 45 m of walking.
-- While the leg lasts, a jump of more than 4 m in one tick is reported, never repeated.
-- Its end is the game's own: each leg has an event name and a move id of its own (the client's
-- number for it), the event comes when the game is done with the order and CharacterMoveToCancelled
-- when it was taken away. The event is no arrival: a leg whose way fails raises it too (2026-12-11,
-- 17 m short in a web), so the place goes along and the client judges. A purged leg raises neither.
local LEG_MAX=45
local function guidOf(name) return type(name)=="string" and name:sub(-36) or nil end
M.going={} -- the leg under way, by character
local function legOver(id,how)
    local leg=M.going[id]
    M.endLeg(id)
    if not leg then return end
    local x,y,z=Osi.GetPosition(leg.id)
    soft(function() Ext.Net.PostMessageToUser(leg.user,M.channel,Ext.Json.Stringify({legEnded=true,number=leg.number,how=how,
        position=x and {x,y,z} or nil})) end)
end
function M.onEvent(object,event)
    local id=guidOf(object)
    local leg=id and M.going[id]
    if leg and event==leg.event then legOver(id,"over") end
end
-- What came of using a thing, for whoever steers the character: "done", "locked" or "refused".
-- UseFinished ended with 0 for 76 of 1389 uses by the party (2026-11-30 to 12-28), each time for a
-- reason of the game's; whether it is a lock is asked as its own story does (GLO_UsedLockedItem
-- came for exactly those). A passage the character is too big for raises InteractionFallback.
local function useOver(character,item,result)
    local id,thing=guidOf(character),guidOf(item)
    local user=id and soft(function() return Ext.Entity.Get(id).ServerCharacter.UserID end)
    if not thing or type(user)~="number" or user<=0 then return end
    soft(function() Ext.Net.PostMessageToUser(user,M.channel,Ext.Json.Stringify({useResult=result,actor=id,item=thing})) end)
end
function M.onUseFinished(character,item,success)
    useOver(character,item,success==1 and "done" or soft(function() return Osi.IsLocked(guidOf(item))==1 end) and "locked" or "refused")
end
function M.onUseFallback(character,item) useOver(character,item,"refused") end
function M.onMoveCancelled(character,move)
    local id=guidOf(character)
    local leg=id and M.going[id]
    if leg and move==leg.number then legOver(id,"cancelled") end
end
local function dist(a,b) return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2+(a[3]-b[3])^2) end
function M.walkMove(actor,user,point,number)
    if not actor or type(point)~="table" then return false,"no actor" end
    if not M.sendersCharacter(actor,user) then return false,"not the sender's character" end
    if soft(function() return actor.CombatParticipant.CombatHandle end) then return false,"in a fight" end
    local x,y,z=tonumber(point[1]),tonumber(point[2]),tonumber(point[3])
    if not x or not y or not z or x~=x or y~=y or z~=z then return false,"invalid point" end
    local id=uuid(actor)
    local px,py,pz=Osi.GetPosition(id)
    if not px then return false,"position unknown" end
    local path=Ext.Level.BeginPathfindingImmediate(actor,{x,y,z})
    if not path then return false,"path allocation failed" end
    local okPath,why=pcall(function()
        path.CanUseLadders=true; path.CloseEnoughMin=0; path.CloseEnoughMax=0.5
        local found=Ext.Level.FindPath(path)
        if found~=true or path.DestinationReached~=true or #path.Nodes==0 then return "no complete route" end
        local last,walked={px,py,pz},0
        for _,node in ipairs(path.Nodes) do local p=node.Position; walked=walked+dist(last,{p[1],p[2],p[3]}); last={p[1],p[2],p[3]} end
        if dist(last,{x,y,z})>1 then return "route ends away from the point" end
        if walked>LEG_MAX then return string.format("leg %.0f m, more than %d",walked,LEG_MAX) end
    end)
    Ext.Level.ReleasePath(path)
    if not okPath then return false,tostring(why) end
    if why then return false,why end
    -- An order waits behind the one before it, so that one goes first, as in the game's scripts.
    number=math.tointeger(tonumber(number)) or 0
    local leg={number=number,id=id,user=user,event="A11yGuideMove"..number}
    M.endLeg(id)
    local ok,err=pcall(function()
        Osi.PurgeOsirisQueue(id)
        Osi.CharacterMoveToPosition(id,x,y,z,"Run",leg.event,number)
    end)
    if ok then M.watchLeg(id,{px,py,pz},actor); M.going[id]=leg end
    return ok,ok and nil or tostring(err)
end
-- Shift+Delete: stop a server leg the way the game's own scripts stop a scripted walk
-- (PurgeOsirisQueue after CharacterMoveToPosition, 30 goal files).
function M.walkStop(actor,user)
    if not actor then return false,"no actor" end
    if not M.sendersCharacter(actor,user) then return false,"not the sender's character" end
    M.endLeg(uuid(actor))
    local ok,err=pcall(function() Osi.PurgeOsirisQueue(uuid(actor)) end)
    return ok,ok and nil or tostring(err)
end
-- A fight stops the leg at once (live 2026-11-30: a fight began during a leg and the character
-- had 0 of 9 m of movement on its first turn): the story command would walk on in turn-based
-- mode and spend the movement. One leg per character: in a multiplayer game two players walk
-- at once, and a new leg or a stop of one must not end the other's.
M.legs={}
function M.endLeg(id)
    local tick=id and M.legs[id]
    if tick then Ext.Events.Tick:Unsubscribe(tick); M.legs[id]=nil end
    if id then M.going[id]=nil end
end
function M.watchLeg(id,from,actor)
    M.endLeg(id)
    local last,ticks=from,0
    M.legs[id]=Ext.Events.Tick:Subscribe(function()
        ticks=ticks+1
        if actor and soft(function() return actor.CombatParticipant.CombatHandle end) then
            pcall(function() Osi.PurgeOsirisQueue(id) end)
            M.legCombat=true
            legOver(id,"combat")
            return
        end
        local x,y,z=Osi.GetPosition(id)
        if x then
            local here={x,y,z}
            if dist(here,last)>4 then
                M.jump={from=last,to=here}
                Ext.Utils.PrintError(string.format("[a11y] guide leg: the character jumped %.1f m in one tick",dist(here,last)))
            end
            last=here
        end
        -- Watched no longer; its end is still the event's to tell.
        if ticks>3600 and M.legs[id] then Ext.Events.Tick:Unsubscribe(M.legs[id]); M.legs[id]=nil end
    end)
end
-- An action of the bar put on a number key, or taken off them (number 0), as the game does it
-- for a mouse drop: a request in the hotbar system's own queues (Ext.System.ServerHotbar,
-- AddSlot and RemoveSlot; tried in the game 2026-12-18, taken at once, locked bar or not). The
-- number keys fire the Custom bar's slots, slot 0 on key 1 (UISelectSlot1). Bars are the
-- keyboard's (Controller 0); the pad keeps a second set. The answer comes a moment later, once
-- the Custom bar shows the change, and says only what the game did.
local CUSTOM_BAR=5
-- What an element holds, as a plain string: a game object read on a later tick is dead, so
-- nothing of the game is kept across ticks (the first check read the old one and found nothing,
-- heard 2026-12-18 as "the game did not take it" on every key that worked).
local function actionOf(e)
    return tostring(soft(function() return e.SpellId.Prototype end) or "").."|"..tostring(soft(function() return e.Passive end) or "").."|"
        ..tostring(soft(function() return e.Item and e.Item.Uuid.EntityUuid end) or "")
end
-- The slot a number key fires. The bar's grid fills down each column first (HotBar.xaml's
-- LSGrid, Orientation Vertical, Rows = NumberOfBars), so with two rows key 2 is slot 2, not 1
-- (heard 2026-12-18: an action asked onto 3 came to 2). The keys run along the first row, one
-- per column: a key past the bar's columns (Width), or a slot past Width times Height (the rows),
-- fires nothing and is refused.
local function slotOfKey(bar,number)
    local rows=tonumber(soft(function() return bar.Height end)) or 1
    local columns=tonumber(soft(function() return bar.Width end)) or 1
    if rows<1 then rows=1 end
    if number>columns then return nil end
    local slot=(number-1)*rows
    if slot>=columns*rows then return nil end
    return slot
end
local function whole(v) return type(v)=="number" and v==math.floor(v) end
-- How long the answer waits for the game to show the change: a look every LOOK_TICKS, for at
-- most LOOK_LIMIT ticks (about two seconds); a heavy frame or a load can delay the queue.
local LOOK_TICKS,LOOK_LIMIT=10,120
-- The watch still running for each character (uuid), ended by that character's next request: the
-- first request's removals would otherwise take the action off the key the second one placed it
-- on (blindadventurer, review of #5, 2026-12-20: on 3, then at once on 4, ended on 3). The
-- earlier request goes unanswered; the later one's answer is what the player hears.
local hotkeyWatch={}
function M.hotkey(actor,user,request,reply)
    if not actor then return reply(false,"no character") end
    -- The one ownership rule of this bridge (M.sendersCharacter); this key kept its own copy
    -- of it until the review of the multiplayer branch, 2026-12-20.
    if not M.sendersCharacter(actor,user) then return reply(false,"not this player's") end
    -- Every value from the client is checked before it reaches the game's queue.
    local number,c=tonumber(request.number),soft(function() return actor.HotbarContainer end)
    local system=soft(function() return Ext.System.ServerHotbar end)
    if not c or not system then return reply(false,"no hotbar") end
    if not whole(number) or number<0 or number>12 then return reply(false,"no such key") end
    local barIndex,slotIndex=tonumber(request.bar),tonumber(request.slot)
    if not whole(barIndex) or not whole(slotIndex) or barIndex<0 or slotIndex<0 then return reply(false,"no such slot") end
    local bars=soft(function() return c.Containers[c.ActiveContainer] end) or {}
    local function bar(index)
        for _,b in ipairs(bars) do
            if b.Index==index and (tonumber(soft(function() return b.Controller end)) or 0)==0 then return b end
        end
    end
    local from,custom=bar(barIndex),bar(CUSTOM_BAR)
    if not custom then return reply(false,"no hotbar") end
    if not from then return reply(false,"action not found") end
    -- The action the client named (request.action: a spell's PrototypeID, a passive's
    -- PassiveName, an item's uuid; the same strings the server's elements hold in SpellId.Prototype,
    -- Passive and Item) is taken where it now sits on that bar: a bar repacks when a potion is
    -- used up, and the slot index the client read may hold another action by now. An action named
    -- nowhere on the bar, or not named at all, is refused: the slot asked for was once taken
    -- instead, and the client said the name it asked for over whatever was placed (blindadventurer,
    -- review of #5, 2026-12-19). A passive's slot named nothing until then (it has no PrototypeID),
    -- which was the case the fallback had covered.
    local named=type(request.action)=="string" and request.action~="" and request.action or nil
    if not named then return reply(false,"action not found") end
    local function holdsNamed(e)
        for part in actionOf(e):gmatch("[^|]+") do if part==named then return true end end
        return false
    end
    local source
    for _,e in ipairs(from.Elements or {}) do if e.Slot==slotIndex and holdsNamed(e) then source=e end end
    if not source then
        for _,e in ipairs(from.Elements or {}) do if not source and holdsNamed(e) then source=e end end
    end
    if not source then
        Ext.Utils.PrintWarning("[a11y] number key: "..named.." not found on bar "..barIndex)
        return reply(false,"action not found")
    end
    -- Every answer from here names the action the game was asked to place, for the client to
    -- say that and not only what it asked for.
    local function answer(ok,why) return reply(ok,why,named) end
    local want=actionOf(source)
    if want=="||" then return answer(false,"empty slot") end
    local target
    if number>0 then
        target=slotOfKey(custom,number)
        if not target then return answer(false,"no slot for that key") end
    end
    local actorId=soft(function() return actor.Uuid.EntityUuid end)
    if actorId and hotkeyWatch[actorId] then
        Ext.Events.Tick:Unsubscribe(hotkeyWatch[actorId])
        hotkeyWatch[actorId]=nil
    end
    -- The keyboard's Custom bar as the game holds it at this moment, read afresh each time: a game
    -- object kept across ticks is dead.
    local function customNow()
        local fresh=actorId and Ext.Entity.Get(actorId) or actor
        local now=fresh.HotbarContainer
        for _,b in ipairs(now.Containers[now.ActiveContainer]) do
            if b.Index==CUSTOM_BAR and (tonumber(soft(function() return b.Controller end)) or 0)==0 then return b end
        end
    end
    local function holds(b)
        for _,e in ipairs(b and b.Elements or {}) do if e.Slot==target and actionOf(e)==want then return true end end
        return false
    end
    -- What is to go. Taking off: wherever the action sits. Placing: whatever else holds the key,
    -- and the action on any other key, so it moves as a mouse drag moves it, not copied.
    local function stale(b)
        local out={}
        for _,e in ipairs(b and b.Elements or {}) do
            local same=actionOf(e)==want
            if (number==0 and same) or (number>0 and (e.Slot==target)~=same) then out[#out+1]=e end
        end
        return out
    end
    local function queueRemoves(list)
        local removes=system.RemoveSlot[actor] and Ext.Types.Serialize(system.RemoveSlot[actor]) or {}
        for _,e in ipairs(list) do
            removes[#removes+1]={field_0=false,RemoveSpells=false,HotbarIndex=CUSTOM_BAR,Slot=Ext.Types.Serialize(e),
                SlotIndex=e.Slot,IgnoreRequirements=true,field_61=false}
        end
        system.RemoveSlot[actor]=removes
    end
    -- Placing adds first and removes only once the key holds the action: the old action was
    -- once removed before the new one was added, so an add the game refused left the key empty
    -- (blindadventurer, review of #5, 2026-12-19). Now a refused add leaves every key as it was.
    -- Taking off, and an action already on the key, have only removals to ask.
    local phase="remove"
    local ok,err=pcall(function()
        if number>0 and not holds(custom) then
            local slot=Ext.Types.Serialize(source)
            slot.Slot,slot.IsNew,slot.Delete=target,false,false
            local adds=system.AddSlot[actor] and Ext.Types.Serialize(system.AddSlot[actor]) or {}
            adds[#adds+1]={ForceAdd=true,field_1=false,HotbarIndex=CUSTOM_BAR,HotBarController=0,Slot=slot,
                SlotIndex=target,AllowDuplicates=true}
            system.AddSlot[actor]=adds
            phase="add"
        else
            local list=stale(custom)
            -- Already there and nowhere else: nothing to ask.
            if #list==0 then phase="done" else queueRemoves(list) end
        end
    end)
    if not ok then return answer(false,tostring(err)) end
    if phase=="done" then return answer(true) end
    -- Looked at every LOOK_TICKS: the add until the key holds the action, then the removals
    -- until nothing stale is left (taking off: no key holds it), each for LOOK_LIMIT at most.
    local ticks,sub=0,nil
    local function finish(done,why)
        Ext.Events.Tick:Unsubscribe(sub)
        if actorId and hotkeyWatch[actorId]==sub then hotkeyWatch[actorId]=nil end
        answer(done,not done and why or nil)
    end
    sub=Ext.Events.Tick:Subscribe(function()
        ticks=ticks+1
        if ticks%LOOK_TICKS~=0 then return end
        local b=soft(customNow)
        -- A bar that cannot be read is no proof of anything: looked at again, within the limit.
        if not b then
            if ticks>=LOOK_LIMIT then finish(false,"no hotbar") end
            return
        end
        if phase=="add" then
            if holds(b) then
                local list=stale(b)
                if #list==0 then return finish(true) end
                local queued,why=pcall(queueRemoves,list)
                if not queued then return finish(false,tostring(why)) end
                phase,ticks="remove",0
            elseif ticks>=LOOK_LIMIT then finish(false,"not on the key") end
            return
        end
        local held=number==0 or holds(b)
        if held and #stale(b)==0 then return finish(true) end
        if ticks>=LOOK_LIMIT then
            finish(false,number==0 and "still on a key" or (held and "still on another key" or "not on the key"))
        end
    end)
    if actorId then hotkeyWatch[actorId]=sub end
end
-- How long the answers take, in the log: they run on the host's computer, for every player.
-- An answer of SLOW_MS or more is counted; the first of a quiet spell is said at once, the rest
-- in one line with their number and the slowest when the next slow one comes after SLOW_SAY_MS.
M.SLOW_MS=20
M.SLOW_SAY_MS=10000
M.slow={count=0,worst=0}
local function micro()
    return soft(function() return Ext.Utils.MicrosecTime() end) or (clock() or 0)*1000
end
function M.timing(ms,snapshot)
    if type(ms)~="number" or ms<M.SLOW_MS then return end
    local s,now=M.slow,clock()
    local entities=0
    for _ in pairs(snapshot and snapshot.entities or {}) do entities=entities+1 end
    -- With no clock every slow answer is said on its own.
    if s.since and now and now-s.since<M.SLOW_SAY_MS then
        s.count=s.count+1
        if ms>s.worst then s.worst=ms; s.entities=entities end
        return
    end
    if s.count>0 then
        soft(function() Ext.Utils.PrintWarning(string.format("[a11y] world sight: %d more slow answers, slowest %.1f ms (%d things)",
            s.count,s.worst,s.entities or 0)) end)
    end
    soft(function() Ext.Utils.PrintWarning(string.format("[a11y] world sight: an answer took %.1f ms (%d things)",ms,entities)) end)
    M.slow={count=0,worst=0,since=now}
end
-- The story's events the layer waits for. A listener stays for the session, so it is set up once and
-- asks for the module of the moment, which a reload replaces.
function M.hearStory()
    if _G.A11Y_WORLD_OSI then return end
    _G.A11Y_WORLD_OSI=true
    for _,heard in ipairs({{"EntityEvent",2,"onEvent"},{"CharacterMoveToCancelled",2,"onMoveCancelled"},
        {"UseFinished",3,"onUseFinished"},{"InteractionFallback",2,"onUseFallback"}}) do
        local ok,err=pcall(function()
            Ext.Osiris.RegisterListener(heard[1],heard[2],"after",function(...)
                local server=_G.WorldServer
                if server and server[heard[3]] then server[heard[3]](...) end
            end)
        end)
        if not ok then Ext.Utils.PrintWarning("[a11y] "..heard[1].." listener failed: "..tostring(err)) end
    end
end
function M.listen()
    M.hearStory()
    if _G.A11Y_WORLD_SERVER then Ext.Events.NetMessage:Unsubscribe(_G.A11Y_WORLD_SERVER) end
    _G.A11Y_WORLD_SERVER=Ext.Events.NetMessage:Subscribe(function(event)
        if event.Channel~=M.channel then return end
        local request=soft(function() return Ext.Json.Parse(event.Payload) end)
        if type(request)=="table" and type(request.actor)=="string"
            and (type(request.walk)=="table" or request.stop==true) then
            local actor=Ext.Entity.Get(request.actor)
            local ok,why
            if request.walk then ok,why=M.walkMove(actor,event.UserID,request.walk,request.number)
            else ok,why=M.walkStop(actor,event.UserID) end
            M.lastMove={ok=ok,why=why,point=request.walk,walk=true}
            if not ok then Ext.Utils.PrintWarning("[a11y] walk refused: "..tostring(why)) end
            soft(function() Ext.Net.PostMessageToUser(event.UserID,M.channel,Ext.Json.Stringify({moveResult=true,ok=ok,why=why,number=request.number})) end)
            return
        end
        if type(request)=="table" and type(request.actor)=="string" and type(request.hotkey)=="table" then
            local number=tonumber(request.hotkey.number)
            -- The client's own count for this request, echoed so each answer finds its question.
            local asked=tonumber(request.hotkey.request)
            -- The answer goes a few ticks later, when the event is dead: its user is read now
            -- (2026-12-18: read late, it failed unseen and no answer was ever said).
            local user=event.UserID
            local function reply(ok,why,action)
                if not ok then Ext.Utils.PrintWarning("[a11y] number key refused: "..tostring(why)) end
                local sent=soft(function() Ext.Net.PostMessageToUser(user,M.channel,
                    Ext.Json.Stringify({hotkeyResult=true,ok=ok==true,why=why,action=action,number=number,request=asked})); return true end)
                if not sent then Ext.Utils.PrintWarning("[a11y] number key answer could not be sent") end
            end
            local ok,err=pcall(M.hotkey,soft(function() return Ext.Entity.Get(request.actor) end),user,request.hotkey,reply)
            if not ok then reply(false,tostring(err)) end
            return
        end
        if type(request)~="table" or type(request.actor)~="string" or type(request.sequence)~="number" then return end
        local started=micro()
        local user=event.UserID
        local ok,snapshot,why=pcall(M.snapshot,soft(function() return Ext.Entity.Get(request.actor) end),user,request.sequence,
            request.story==true,type(request.quests)=="table" and request.quests or nil,
            type(request.regions)=="table" and request.regions or nil,
            type(request.sides)=="table" and request.sides or nil,
            type(request.gone)=="table" and request.gone or nil)
        M.timing((micro()-started)/1000,ok and type(snapshot)=="table" and snapshot)
        if not ok then
            M.error=tostring(snapshot)
            if M.error~=M.reportedError then Ext.Utils.PrintError("[a11y] world sight: "..M.error); M.reportedError=M.error end
            snapshot,why=nil,"error"
        elseif snapshot then
            M.error=nil
        end
        -- Every question is answered. A refusal or a failure went unanswered, and the asker, which
        -- asks again only once an answer comes or 1.2 s pass, sat with its sight running out
        -- (review of the multiplayer branch, 2026-12-20). A refused answer carries the sequence
        -- and the reason and no entities: the asker takes it as answered with nothing new, and
        -- keeps the sight it has until that runs out by itself.
        local answer=snapshot or {actor=request.actor,sequence=request.sequence,refused=tostring(why or "no answer")}
        local sent=soft(function() Ext.Net.PostMessageToUser(user,M.channel,Ext.Json.Stringify(answer)); return true end)
        if not sent and not M.unsentSaid then
            M.unsentSaid=true
            soft(function() Ext.Utils.PrintWarning("[a11y] world sight: an answer could not be sent") end)
        end
    end)
    M.netId=_G.A11Y_WORLD_SERVER
    return true
end
function M.stop()
    M.forgetShared()
    if M.netId then
        Ext.Events.NetMessage:Unsubscribe(M.netId)
        if _G.A11Y_WORLD_SERVER==M.netId then _G.A11Y_WORLD_SERVER=nil end
        M.netId=nil
    end
end
return M
