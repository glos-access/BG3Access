-- BG3 adapter for a11y-combat.lua. Facts (docs/combat.md, live 2026-11-20 unless noted):
--   HotBar widget, gui::DCHotBar: CurrentPlayer.SelectedCharacter, CurrentPlayer.UIData
--     (ActiveSlot, ActiveTask, HitChanceDesc, DamagePreviewWithResistances); commands
--     UseSlotCommand(slot), ActionCancelCommand, TargetGameobjectCommand(character VM)
--     (the last verified in ref/bg3 Game/Combat.lua, 2026-09-24).
--   CombatantsOverlay widget (ContextName Combatants): Combatants[] (Order, CurrentCombatant = character VM with Name,
--     EntityUUID, IsCurrentTurn), CurrentCombat.
--   Minimap widget: Data.CombatLog.EntryGroups[] (CtxTransText: Text template "[1] ...",
--     Params[].Text) (ref/bg3 Game/CombatLog.lua, 2026-09-24).
--   The preview follows the picking helper's hover: rewritten after every PickingHelper system
--     update (Ext.Entity.OnSystemPostUpdate) while aiming. Verified: 85% / 2-7 on an imp.
-- Engine objects expire at the end of a tick, so nothing below keeps one between calls.
local M = {}
local function soft(fn, ...) local ok, v = pcall(fn, ...); if ok then return v end end
-- A localization handle, as the game stores a name it has not rendered. Larian's own are
-- "h" + 8 hex + "g" + 4 + "g" + 4 + "g" + 4 + "g" + 12; mods make their own shapes of hex and
-- g ("he49c8d7b6c5c4288b3e0ab938aaa92d3be73", "h34aaa6ab55ac49d38f3b1d093710e717g997": a
-- class mod's skills were read out as these, issue #45, 2026-12-13). A stats DisplayName
-- may carry ";<version>".
local function isHandle(s)
    if type(s) ~= "string" then return false end
    local h = s:match("^(h[%xg]+);?%d*$")
    return h ~= nil and #h >= 24 and #h <= 48
end

function M.new()
    local h = {}
    local function prop(o, name) if not o then return nil end return soft(function() return o:GetProperty(name) end) end
    local function list(o, name)
        local coll, out = prop(o, name), {}
        if not coll then return out end
        local n = soft(function() return #coll end) or 0
        for i = 1, math.min(n, 4096) do local v = soft(function() return coll[i] end); if v ~= nil then out[#out + 1] = v end end
        return out
    end
    local function unmarkup(s) return _G.A11y and _G.A11y.unmarkup and _G.A11y.unmarkup(s) or s end
    local function text(v)
        if v == nil then return nil end
        local s = tostring(v)
        if isHandle(s) then s = soft(function() return Ext.Loca.GetTranslatedString(s) end) or "" end
        if s == "" or s:find("^ResStr_") then return nil end
        return unmarkup(s)
    end

    function h.time() return Ext.Utils.MonotonicTime() / 1000 end
    function h.translate(key, fallback) return _G.Lang and _G.Lang.t(key, fallback) or fallback or key end
    function h.format(key, fallback, ...) return _G.Lang and _G.Lang.f(key, fallback, ...) or string.format(fallback, ...) end
    function h.speak(line, interrupt) _G.Nav.say(line, interrupt) end

    -- Open game widgets by name: the children of ContentRoot (UIWidget elements).
    -- Engine objects expire with the tick, so a found widget is reused only inside one combat
    -- tick (h.frame brackets it); other callers search afresh.
    local found
    -- frameNo counts combat ticks, one a frame: what is read per frame (h.answerSettled) is
    -- read once in it.
    local frameNo = 0
    function h.frame(open)
        found = open and {} or nil
        if open then frameNo = frameNo + 1 end
    end
    local function widget(name)
        if not found then return h.findWidget(name) end
        if found[name] ~= nil then return found[name] or nil end
        local el = h.findWidget(name)
        found[name] = el or false
        return el
    end
    function h.findWidget(name)
        local root = soft(Ext.UI.GetRoot)
        local queue, head = { root }, 1
        while head <= #queue and head <= 2048 do
            local el = queue[head]; head = head + 1
            if el then
                local kind = tostring(soft(function() return el.Type end) or "")
                if kind:match("UIWidget$") then
                    local id = text(prop(el, "ContextName")) or text(prop(el, "Name"))
                    if id == name then return el end
                else
                    for i = 1, (soft(function() return el.VisualChildrenCount end) or 0) do
                        queue[#queue + 1] = soft(function() return el:VisualChild(i) end)
                    end
                end
            end
        end
    end
    local function dc(name) return prop(widget(name), "DataContext") end
    local function run(owner, command, parameter)
        local cmd = prop(owner, command)
        if not cmd then return false end
        local can = soft(function() return cmd:CanExecute(parameter) end)
        if can == false then return false end
        return pcall(function() cmd:Execute(parameter) end) == true
    end

    -- Action resources by name, from the static ActionResource definitions.
    local resourceNames
    local function resourcesOf(entity)
        if not resourceNames then
            resourceNames = {}
            for _, id in ipairs(soft(function() return Ext.StaticData.GetAll("ActionResource") end) or {}) do
                local def = soft(function() return Ext.StaticData.Get(id, "ActionResource") end)
                if def then resourceNames[tostring(id)] = def.Name end
            end
        end
        local out = {}
        soft(function()
            for id, entries in pairs(entity.ActionResources.Resources) do
                local name = resourceNames[tostring(id)]
                local amount = entries[1] and entries[1].Amount
                if name == "ActionPoint" then out.action = amount
                elseif name == "BonusActionPoint" then out.bonus = amount
                elseif name == "ReactionActionPoint" then out.reaction = amount
                elseif name == "Movement" then out.movement = amount; out.movementMax = entries[1] and entries[1].MaxAmount end
            end
        end)
        return out
    end
    local function health(entity)
        local hp = soft(function() return entity.Health.Hp end)
        if type(hp) ~= "number" then return nil end
        return { hp = hp, max = soft(function() return entity.Health.MaxHp end) }
    end
    local function entityOf(vm)
        local uuid = prop(vm, "EntityUUID")
        return uuid and soft(Ext.Entity.Get, tostring(uuid)), uuid and tostring(uuid)
    end
    local function nameOf(vm, entity)
        return text(prop(vm, "Name")) or (entity and _G.Nav.nameOf(entity)) or h.translate("CombatSomeone", "someone")
    end
    local function isPartyEntity(entity) return soft(function() return entity.PartyMember end) ~= nil end

    -- The shared player view model. Every HUD widget's DataContext carries CurrentPlayer; the
    -- controller HUD has no HotBar, so the Minimap (x:Name kept on both HUDs) and the
    -- controller's ActionResources_c stand in (controller plan, combat-world B).
    local PLAYER_WIDGETS = { "HotBar", "Minimap", "ActionResources_c" }
    local function currentPlayer()
        for _, name in ipairs(PLAYER_WIDGETS) do
            local player = prop(dc(name), "CurrentPlayer")
            if player then return player end
        end
    end
    -- The pad: the game steers the hover and uses the action itself (A); the layer's aim
    -- override and click are keyboard machinery and would fight it. The device is the world
    -- layer's (any key returns it to the keyboard), not the graph's, which waits for an arrow.
    local function padMode()
        return soft(function() return not Ext.Navigation.CanOwnInput() and Ext.Graph.CanOwnPad() end) == true
    end
    h.padMode = padMode

    local function selected()
        local player = currentPlayer()
        local vm = prop(player, "SelectedCharacter")
        local entity, uuid = entityOf(vm)
        return player, vm, entity, uuid
    end

    -- The fight comes from the character's own components (proven in a11y-nav's controller-era
    -- M.combat): CombatParticipant.CombatHandle is set while in a fight and its CombatState
    -- lists everyone; TurnBased.IsActiveCombatTurn says whose turn it is. Live 2026-11-20 the
    -- CombatantsOverlay widget was not found during a fight: it was looked up by its x:Name, but
    -- it names itself Combatants. It only lends its order.
    local function uuidOf(e) return soft(function() return tostring(e.Uuid.EntityUuid) end) end
    local function roster(me)
        local handle = soft(function() return me.CombatParticipant.CombatHandle end)
        if not handle then return nil end
        local out = {}
        local parts = soft(function() return handle.CombatState.Participants end)
        local n = tonumber(parts and soft(function() return #parts end)) or 0
        for i = 1, math.min(n, 256) do
            local e = soft(function() return parts[i] end)
            -- Scenery joins fights too (no CanFight); it is not a combatant to read out.
            local flags = e and tostring(soft(function() return e.CombatParticipant.Flags end) or "") or ""
            if e and flags:find("CanFight", 1, true) then out[#out + 1] = e end
        end
        return out
    end
    -- Whether the game shows this creature (a11y-shown).
    local function shown(e) return not (_G.Shown and _G.Shown.hidden(e)) end
    -- The turn order overlay: each combatant's place, and its side as the game tints its
    -- portrait (CurrentCombatant.PlayerRelation in TurnOrderLib.xaml: Enemy red, Ally green,
    -- Regular neutral, Player ours).
    local function overlay()
        local order, sides = {}, {}
        for _, combatant in ipairs(list(dc("Combatants"), "Combatants")) do
            local current = prop(combatant, "CurrentCombatant")
            local uuid = prop(current, "EntityUUID")
            if uuid then
                order[tostring(uuid)] = tonumber(prop(combatant, "Order"))
                local side = prop(current, "PlayerRelation")
                if side ~= nil then sides[tostring(uuid)] = tostring(side) end
            end
        end
        return order, sides
    end
    -- Whether a combatant is named in the fight, in the order and as their turn comes: the game's
    -- overlay decides who is in the order it shows (order, from overlay()); one it leaves out only
    -- if the game shows them in the world.
    local function named(e, order) return order[uuidOf(e) or ""] ~= nil or shown(e) end
    local function active(e) return soft(function() return e.TurnBased.IsActiveCombatTurn end) == true end
    -- Enemy or not, by the game's portrait tint when the turn order shows the creature. A combat
    -- team of its own is not hostility: the grove's tieflings, Zevlor and Wyll fight beside the
    -- party in a team of theirs, and each was called an enemy on its turn and counted for the
    -- reach sounds (fight of 2026-12-07).
    local GAME_SIDES = { Enemy = "enemies", Ally = "allies", Player = "allies", Regular = "neutrals" }
    local unknownSides = {}
    local function gameSide(e, sides)
        local side = sides and sides[uuidOf(e) or ""]
        if side and not GAME_SIDES[side] and not unknownSides[side] then
            unknownSides[side] = true
            soft(function() Ext.Utils.PrintWarning("[combat] unknown turn order PlayerRelation: " .. side) end)
        end
        return side and GAME_SIDES[side]
    end
    -- The one rule for a creature's side, for the turn, the reach sounds and the scanner's
    -- creatures alike: ours; else the turn order's tint; else the server's relation (Osi.IsEnemy,
    -- the world's h.side), which is asked for whoever it has not answered yet: "neutrals" until
    -- then, never a guess from the combat team (a peaceful trader in a team of their own was an
    -- enemy by it; review of #20, 2026-12-22). Returns "allies", "enemies" or "neutrals".
    local function sideOf(e, sides)
        if isPartyEntity(e) then return "allies" end
        local side = gameSide(e, sides)
        if side then return side end
        local world = _G.WorldUI and _G.WorldUI.host
        return world and world.side and world.side(uuidOf(e) or "") or "neutrals"
    end
    local function isEnemy(e, sides) return sideOf(e, sides) == "enemies" end
    -- Which side a creature is on, in the scanner's kinds, for one the world scanner does not hold
    -- (a11y-world-host targetItem): ours, an enemy in this fight, or neither. sides: the turn
    -- order's tints, when the caller has read them already for several creatures.
    function h.relation(e, sides)
        if isPartyEntity(e) then return "allies" end
        if not sides then sides = select(2, overlay()) end
        return sideOf(e, sides)
    end
    -- The turn order's tints by uuid, for a caller asking h.relation for several creatures.
    function h.turnSides() return (select(2, overlay())) end
    local function entityName(e) return _G.Nav.nameOf(e) or h.translate("CombatSomeone", "someone") end

    -- The party members sharing the turn, as the game's own recap over the End Turn button lists
    -- them (HotBar.xaml EndTurnRecap): one that has ended carries the hourglass
    -- (PlayerCharacterProperties.EndTurnRequested), and its Cancel End Turn button stands while
    -- it could still act (CanAct; an unread CanAct offers nothing to take back). Once the last one
    -- ends the turn passes and the list is empty. withResources: what each has left, read only
    -- when R asks (h.turnShared), not on every poll.
    -- In a multiplayer game the turn can hold other players' characters; one is this player's own
    -- unless its OwnerUserID and CurrentPlayer.UserId are both read and differ (the comparison the
    -- game tints the turn order by, below). Only an own character's ended turn can be taken back
    -- by this player: "can be taken back" was said for another player's too (review of the
    -- multiplayer branch, 2026-12-20).
    local function sharing(player, withResources)
        local out = {}
        local me = prop(player, "UserId")
        for _, cvm in ipairs(list(prop(player, "UIData"), "CurrentPartyCharactersInTurn")) do
            local e, id = entityOf(cvm)
            local pcp = prop(cvm, "PlayerCharacterProperties")
            local ended = prop(pcp, "EndTurnRequested") == true
            local owner = prop(pcp, "OwnerUserID")
            local own = not (me ~= nil and owner ~= nil and tostring(owner) ~= tostring(me))
            out[#out + 1] = { id = id, entity = e, name = nameOf(cvm, e), current = prop(cvm, "IsCurrentTurn") == true,
                own = own, ended = ended, undo = ended and own and prop(cvm, "CanAct") == true, health = e and health(e),
                resources = withResources and e and resourcesOf(e) or nil }
        end
        return out
    end
    -- The turn's party list with what each has left, for R.
    function h.turnShared()
        local player = selected()
        return player and sharing(player, true) or {}
    end

    -- nil while the HUD is hidden (game menu, map): a fight does not end because a menu opened.
    -- Whose turn it is as the HUD shows it (live 2026-11-20): UIData.CurrentPartyCharactersInTurn
    -- lists the party members sharing the turn (sharing, above), and each one's IsCurrentTurn
    -- turns false once it has ended its turn. Enemies come from TurnBased.
    function h.state()
        local player, vm, entity, uuid = selected()
        if not player then return nil end
        if not entity then return nil end
        local fighters = roster(entity)
        local s = { inCombat = fighters ~= nil, acting = {} }
        s.actor = { id = uuid, name = nameOf(vm, entity), entity = entity, health = health(entity) }
        -- Its effects, buffs and harms alike, as the icons under its portrait and on the bar show
        -- them (HotBar.xaml CurrentPlayer.SelectedCharacter.StatusEffects, ls:VMStatus Name):
        -- R said none until 2026-12-09, the list it reads having never been filled.
        local conditions = {}
        for _, status in ipairs(list(vm, "StatusEffects")) do
            local name = text(prop(status, "Name"))
            if name then conditions[#conditions + 1] = name end
        end
        s.actor.conditions = conditions
        s.resources = resourcesOf(entity)
        if not fighters then return s end
        -- Y on the pad, Space on the keyboard: the turn ends once the party agrees.
        local pcp = prop(vm, "PlayerCharacterProperties")
        local requested = prop(pcp, "EndTurnRequested")
        if requested == nil then requested = prop(player, "EndTurnRequested") end
        if type(requested) == "boolean" then s.endTurnRequested = requested end
        local inTurn = sharing(player)
        -- In a multiplayer game the party's turn can hold another player's characters: the game
        -- tints their frame apart (TurnOrderLib.xaml, frameTint.Coop) by the same comparison,
        -- the character's OwnerUserID against CurrentPlayer.UserId. A turn that holds none of
        -- this player's characters is not "your turn"; they are said by name, as every player
        -- knows the others' (the player's call, 2026-12-19).
        local own = false
        for _, one in ipairs(inTurn) do if one.own then own = true end end
        -- One of them at 0 is down (dying or knocked out) and only rolls its death saves; it is
        -- marked, so the turn does not sound as if it could act (2026-12-05: Gale named among
        -- those acting for four rounds while she lay dying).
        for _, one in ipairs(inTurn) do
            if one.current then
                s.acting[#s.acting + 1] = one.name
                local hp = one.health
                if hp and hp.hp and hp.hp <= 0 then s.downed = s.downed or {}; s.downed[one.name] = true end
            end
            if one.id and one.id == uuid then s.actor.ended, s.actor.undo = one.ended, one.undo end
        end
        s.partyTurn = #inTurn > 0
        s.othersTurn = s.partyTurn and not own
        s.myTurn = s.partyTurn and not s.othersTurn and prop(vm, "IsCurrentTurn") == true
        if not s.partyTurn then
            local order, sides = overlay()
            for _, e in ipairs(fighters) do
                if active(e) and named(e, order) then
                    s.acting[#s.acting + 1] = entityName(e)
                    if isEnemy(e, sides) then s.actingEnemy = true end
                    -- One of ours acts, but the HUD's list of the party in turn is still empty:
                    -- it fills a moment later, and the turn is said from it.
                    if isPartyEntity(e) then s.partyPending = true end
                end
            end
        end
        return s
    end

    function h.order()
        local out = {}
        local player, _, me, myId = selected()
        local fighters = me and roster(me)
        if not fighters then return out end
        local order, sides = overlay()
        -- One of ours in the turn is marked as its portrait is: big while it acts, under the
        -- hourglass once it has ended (TurnBased.IsActiveCombatTurn stays true then, and the row
        -- said "acting now" for one that was done).
        local turn = {}
        for _, one in ipairs(sharing(player)) do if one.id then turn[one.id] = one end end
        for _, e in ipairs(fighters) do
            if not named(e, order) then goto continue end
            local place = order[uuidOf(e) or ""]
            local initiative = tonumber(soft(function() return e.CombatParticipant.InitiativeRoll end)) or 0
            local id = uuidOf(e) or ""
            local one = turn[id]
            local current = active(e)
            if one then current = one.current end
            out[#out + 1] = { name = entityName(e), order = place, initiative = initiative,
                current = current, selected = myId ~= nil and id == myId, ended = one and one.ended or nil,
                undo = one and one.undo or nil, health = health(e), enemy = isEnemy(e, sides), entity = e }
            ::continue::
        end
        -- The overlay's order when it has one, otherwise initiative, highest first.
        table.sort(out, function(x, y)
            if x.order and y.order then return x.order < y.order end
            if x.order or y.order then return x.order ~= nil end
            return x.initiative > y.initiative
        end)
        return out
    end

    -- What the stick points at on the pad's radial (a11y-graph-combat), and the radial's action
    -- the game holds in slot -1 (see h.armed). The radial is read every 100 ms while open, so a
    -- pick is as old as the radial's closing: A readies it at once, while B closes the radial and
    -- the game fills slot -1 only once the selector reaches a creature.
    local RADIAL_PICK = 0.5
    local radialPick, radialArmed
    function h.radialPointed(spell, name)
        if type(spell) ~= "string" or spell == "" then return end
        radialPick = { spell = spell, name = name, at = h.time() }
    end

    -- The spell the character's cast holds, by its stats name, or nil without one.
    local function castSpell()
        local spell = soft(function()
            return select(3, selected()).SpellCastIsCasting.Cast.ClientSpellCastState.Spell.Prototype
        end)
        spell = spell and tostring(spell) or ""
        return spell ~= "" and spell or nil
    end
    -- The spell really being cast for the readied one: its slot keeps the lowest level, while the
    -- cast holds the one of the level chosen, or of the next level up once the lowest has no
    -- slots left (Projectile_MagicMissile readied, Projectile_MagicMissile_2 cast, 2026-12-27).
    -- nil while the cast is not there yet, or is another action's.
    local sameSpell -- below
    local function readiedCast(id)
        local spell = castSpell()
        return spell and sameSpell(spell, id) and spell or nil
    end
    -- Whether the game itself holds that action readied, whatever its slot says (h.armed leaves slot
    -- -1 out, where the main-hand and ranged attacks sit).
    function h.holds(id) return readiedCast(id) ~= nil end
    -- The level that spell is cast at: the slot's own for the readied spell itself, else its stats'.
    local function castLevel(id, level)
        local spell = readiedCast(id)
        if not spell then return nil end
        if spell == id then return level end
        return tonumber((soft(function() return Ext.Stats.Get(spell).PowerLevel end))) or level
    end
    -- The readied action: { key, name } (the slot and its level), or nil. from: the
    -- CurrentPlayer of another HUD widget (the controller HUD has no HotBar).
    -- level is the slot's, castLevel the one it is really cast at (nil while not known yet),
    -- levels whether the spell has several.
    function h.armed(from)
        local player = from or currentPlayer()
        local ui = prop(player, "UIData")
        local slot = prop(ui, "ActiveSlot")
        if not slot then
            if ui then radialArmed = nil end
            return nil
        end
        local content = prop(slot, "Content")
        local prototype = prop(content, "PrototypeID")
        if prototype == "" then prototype = nil end
        local slotType = tostring(prop(slot, "SlotType")):match("([%w_]+)$")
        -- The HUD can leave a reaction such as Bardic Roll in ActiveSlot while the game
        -- previews walking. A reaction label alone is not a readied spell. Item slots
        -- carry a VMItem instead of a spell prototype.
        if not content or (not prototype and slotType ~= "Item") then
            radialArmed = nil
            return nil
        end
        local name = text(prop(content, "Name")) or h.translate("CombatAction", "action")
        local id = tostring(prototype or name)
        -- Hovering a creature or a body makes the game preview its default attack in a slot that
        -- is not on any bar (SlotIndex -1, live 2026-11-20). Only a slot the player readied counts.
        -- The pad's radial readies the main-hand and ranged attacks into that same slot (live
        -- 2026-12-04: aiming was never said and A went to the scanner). So slot -1 counts when it
        -- holds what the radial pointed at a moment ago, and for as long as the game keeps it.
        if tonumber(prop(slot, "SlotIndex")) == -1 then
            local pick = radialPick
            local picked = pick and h.time() - pick.at <= RADIAL_PICK and (pick.spell == id or pick.name == name)
            if radialArmed ~= id and not picked then radialArmed = nil; return nil end
            radialArmed = id
            if picked then radialPick = nil end
        else radialArmed = nil end
        -- An item's slot (a scroll) names no spell: the spell is the one its cast holds. Until
        -- 2026-12-15 the scroll's name stood in for it, no preview of the game's ever matched
        -- ("wanted Scroll of Revivify, the game previews Teleportation_Revivify_Scroll"), and
        -- every target said "No preview for this target". The key stays the slot's, so the cast
        -- appearing a moment later is the same readied action.
        local spell = id
        if not prototype then spell = castSpell() or id end
        local level = tonumber(prop(content, "SpellSlotLevel"))
        return { key = id .. "/" .. tostring(prop(content, "SpellSlotLevel") or ""), name = name, spell = spell,
            targeting = tostring(prop(content, "TargetingType") or ""), level = level,
            levels = #list(content, "SpellUpcast") > 1, castLevel = prototype and castLevel(id, level) or nil }
    end

    local function strings(o, name)
        local out = {}
        for _, entry in ipairs(list(o, name)) do
            local t = text(prop(entry, "Text")) or text(prop(entry, "Name")) or text(prop(entry, "Description"))
                or text(entry)
            if t then out[#out + 1] = t end
        end
        return out
    end
    -- The game's message for each targeting verdict code, from the game's own table of them.
    -- 1 is valid; 0, 8, 19, 20 and 24 have none.
    local VERDICTS = { [2] = "h30f76b44g7455g411egb394g589508d00e75", [3] = "he51fc5efg7d81g41e7g82eag5c5a677a74d8",
        [4] = "hf6d623d1geb63g4339gb3d3g0905286806a6", [5] = "hbc475923g5b83g42a6g933agfe1b301f7a70",
        [6] = "h5412b600g8189g4712ga2edgb0b3a7e4a590", [7] = "hb4a78bccg2de6g4573gb923ga711175811b7",
        [9] = "h326d4c74g4998g4193g9311g466d3c89250b", [10] = "h5596cd8ega626g4d6fg9c49ge6e1e293ad48",
        [11] = "ha9c46cfbg407fg43b0g994cg054ef0335ad4", [12] = "hc828e1a2g078cg4e5aga0eeg508a23104f63",
        [13] = "h28e58f18gb8f6g41dcgbb9eg0e86abe0a3a7", [14] = "he8978149gebc4g425fga23ag3d9934f01a3b",
        [15] = "hf9e07fc9g6120g42c5gba25gae397826f98a", [16] = "h326d4c74g4998g4193g9311g466d3c89250b",
        [17] = "h5412b600g8189g4712ga2edgb0b3a7e4a590", [18] = "h20c735e1gd50fg48fcga6bfg1eef99eadf58",
        [21] = "hf138ef35g4924g4d62g9d65g6b92b0183fd6", [22] = "h54b2376bgde8cg4dffg9227gf05a597a4fcc",
        [23] = "h79b6dc4egf450g4037gad34g8bfd57289b9a" }
    -- The flight from a spot as the game would make it: blocked from there, it has the character
    -- take the place beside it that is free, half a metre at most (2026-12-27: past an edge blocked
    -- from the spot itself, clear 2 cm beside it, and the game shot). So a blocked one is asked
    -- again from the tiles around that can be stood on, on the same floor; the first free one is
    -- the answer, marked beside. nil and why without one (no projectile, or an older extender).
    local BARS = { WalkBlock = true, WalkBlock2 = true, WalkBlockItem = true, WalkBlockCharacter = true, StaticBlock = true,
        GenericBlock = true, SlopeBlock = true }
    local TILE, BESIDE, STEP_UP = 0.5, 0.75, 0.6
    local AROUND = { { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
    local function flightFrom(me, spell, target, point)
        local nav = Ext.Navigation
        if not nav.ProjectilePathFrom then return nil end
        local function fly(at)
            local ok, shot = pcall(nav.ProjectilePathFrom, me, spell, target, at)
            return ok and type(shot) == "table" and shot or nil
        end
        local shot = fly(point)
        if not shot or shot.Interrupted ~= true or not nav.SampleTile then return shot end
        for _, d in ipairs(AROUND) do
            local x = (math.floor(point[1] / TILE) + 0.5 + d[1]) * TILE
            local z = (math.floor(point[3] / TILE) + 0.5 + d[2]) * TILE
            local tile = math.sqrt((x - point[1]) ^ 2 + (z - point[3]) ^ 2) <= BESIDE
                and soft(function() return nav.SampleTile({ x, point[2], z }) end) or nil
            local y = type(tile) == "table" and tonumber(tile.MaxHeight)
            local free = y and math.abs(y - point[2]) <= STEP_UP
            for _, flag in ipairs(free and tile.Flags or {}) do if BARS[tostring(flag)] then free = false; break end end
            local other = free and fly({ x, y, z })
            if other and other.Interrupted ~= true then return other, true end
        end
        return shot
    end
    -- A ranged attack has a disadvantage of its own while an enemy other than its target threatens
    -- the attacker (the target counts by its distance, under 3 m, from the spot GetHitChance is
    -- given). The game reads who threatens from the character as it stands now
    -- (eoc::combat::IsThreatenedComponent), wherever the shot is asked from: from a spot beside
    -- another enemy the disadvantage was missing, and it stayed for a spot out of a melee. So for a
    -- planned spot it is asked again there, by the rule the game fills that component with
    -- (esv::combat::ThreatenedSystem, read in bg3_dx11 2026-12-29): an enemy in the fight that can
    -- act, as far on the flat as its threat range and the character's own size reach, and less
    -- than HighGroundThreshold above or below. Of enemies the game does not show nothing is told.
    -- Returns { now, there, by }, or nil when it cannot be read or does not count.
    local function threatAt(me, spell, target, point)
        local roll = soft(function() return tostring(Ext.Stats.Get(spell).SpellRoll.Default) end)
        if not (roll and roll:find("^%s*Attack%(AttackType%.Ranged")) then return nil end
        local size = tonumber((soft(function() return me.Bound.Bound.AIBounds.Hit.Size * me.Bound.Bound.Scale end)))
        if not size then return nil end
        local world = _G.WorldUI and _G.WorldUI.host
        local height = world and world.extraData and world.extraData("HighGroundThreshold", 2.3) or 2.3
        local aimed = uuidOf(target)
        local out = { now = false, there = false }
        local by = soft(function() return me.CombatIsThreatened.ThreatenedBy end)
        for i = 1, tonumber(by and soft(function() return #by end)) or 0 do
            if soft(function() return uuidOf(by[i]) end) ~= aimed then out.now = true end
        end
        local known = false
        for _, who in ipairs(h.enemies()) do
            local e = who.entity
            local at = uuidOf(e) ~= aimed and _G.Nav.positionOf(e)
            local range = tonumber((soft(function() return e.ThreatRange.Range end)))
            known = known or range ~= nil
            if at and range and math.abs(at[2] - point[2]) < height
                and math.sqrt((at[1] - point[1]) ^ 2 + (at[3] - point[3]) ^ 2) <= range + size + 0.01
                and not soft(function() return e.StatusIncapacitated end) and not soft(function() return e.Invisibility end) then
                out.there, out.by = true, who.name
                break
            end
        end
        -- No range read from anyone: nothing is known of the spot, and the game's answer stands.
        return known and out or nil
    end
    -- hit (GetHitChance) with that one disadvantage put in or taken out, by the sums the hit chance
    -- panel shows its base with (the fork's GetHitChance): the chance in percent and whether it has
    -- disadvantage. How many there are tells whether another one stays.
    local function threatened(hit, threat)
        local chance, more = tonumber(hit.Probability), hit.Advantage == true
        local count = tonumber(hit.DisadvantageCount) or 0
        if not threat or threat.now == threat.there or not chance then return hit.Total, hit.Disadvantage end
        if threat.there then
            if hit.Disadvantage then return hit.Total, true end
            chance = more and 1 - math.sqrt(1 - chance) or chance ^ 2
        else
            if not hit.Disadvantage or count ~= 1 then return hit.Total, hit.Disadvantage end
            chance = more and 1 - (1 - chance) ^ 2 or math.sqrt(chance)
        end
        local total = math.floor(chance * 100 + 0.5)
        if chance > 0 and chance <= 0.01 then total = 1 elseif chance >= 0.99 and chance < 1 then total = 99 end
        return total, threat.there
    end
    -- The game's answer for the readied action on a target as if the character stood at point:
    -- its targeting verdict and its hit chance, through the fork's Ext.Navigation.ValidateFrom
    -- and GetHitChance (docs/combat.md, "Targeting"; both match the game's own preview from the
    -- character's spot). Whether it can kill is kept from the game's own preview (base); a hit
    -- chance only where the game's cursor would show one (base.hit, see h.preview), unless the
    -- game refuses the action from where the character stands: an enemy too far from there shows
    -- none, and from a spot in range that was said as "No preview" (2026-12-26). One refused from
    -- the spot as well keeps the game's silence: a corpse is "Invalid target!" and no chance.
    -- nil when either cannot answer. planned: a spot the character would be at by then, so who
    -- threatens it is asked there too (threatAt); the game's own firing spot is left as the game says it.
    function h.previewFrom(target, spell, point, base, planned)
        local nav = Ext.Navigation
        local _, _, me = selected()
        if not (nav and nav.GetHitChance and nav.ValidateFrom) or not me or not target or type(spell) ~= "string" or not point then return nil end
        local okHit, hit = pcall(nav.GetHitChance, me, spell, target, point)
        local okVerdict, verdict = pcall(nav.ValidateFrom, me, spell, target, point)
        if not okHit or not okVerdict or type(verdict) ~= "table" then return nil end
        local p = { lethal = base and base.lethal, info = {} }
        if type(hit) == "table" and (not base or base.hit ~= nil or (base.canExecute == false and verdict.Valid == true)) then
            p.threat = planned and threatAt(me, spell, target, point) or nil
            p.advantage = hit.Advantage
            p.hit, p.disadvantage = threatened(hit, p.threat)
        end
        p.canExecute = verdict.Valid == true
        -- The flight from there, checked as the game checks it from the character's own spot
        -- (the fork's ProjectilePathFrom; non-projectile spells have none).
        do
            local shot, beside = flightFrom(me, spell, target, point)
            if shot then
                local blockers = {}
                local name = shot.Blocker and soft(function() return _G.Nav.nameOf(shot.Blocker) end)
                if name and name ~= "" then blockers[1] = name end
                local function v(q) return q and { q[1], q[2], q[3] } or nil end
                p.shot = { beside = beside, interrupted = shot.Interrupted == true, roof = shot.BlockedByRoof == true,
                    reaches = shot.ReachesTarget == true, finish = v(shot.End), launch = v(shot.Launch), blockers = blockers }
            end
        end
        if not p.canExecute then
            local handle = VERDICTS[verdict.Code]
            local text = handle and soft(function() return Ext.Loca.GetTranslatedString(handle) end)
            if text and text ~= "" then p.info[1] = unmarkup(text) end
        end
        return p
    end
    local function containerOf(spell)
        return soft(function() local s = Ext.Stats.Get(spell); return s and s.SpellContainerID end)
    end
    -- The spell a higher level is cast from (Target_CureWounds_2 has RootSpellID
    -- Target_CureWounds), or the spell itself.
    local function rootOf(spell)
        local root = soft(function() local s = Ext.Stats.Get(spell); return s and s.RootSpellID end)
        return (root ~= nil and root ~= "") and tostring(root) or spell
    end
    -- Whether two spell ids name the same action, a container spell and its variants alike, and
    -- a spell and its higher levels (2026-12-09: Cure Wounds readied at level 2 had no preview,
    -- the game previewing Target_CureWounds_2 for the readied Target_CureWounds).
    function sameSpell(a, b)
        if a == nil or b == nil then return nil end
        a, b = tostring(a), tostring(b)
        if a == b or containerOf(a) == b or containerOf(b) == a then return true end
        return rootOf(a) == rootOf(b)
    end
    -- The game's own preview of the readied action on the aimed creature, all its parts taken
    -- in one go (docs/combat.md, "Targeting"), once the game's answer has settled
    -- (h.answerSettled): the task, the firing spot and the flight are then the aimed creature's.
    -- Until 2026-12-10 each part also said whose it was and was waited for on its own (heard
    -- 2026-12-07: the last creature's firing spot said for the next); in the 50 aims of the two
    -- fights after the settle rule none of those waits ever held an aim back, and the HUD task's
    -- own target was never once readable, so they are gone.
    --   preview, previewSpellFor: the HUD's tooltip (h.preview), and whether its RootCastSpell is
    --     spell: the HUD is the game's copy, not watched by the settle rule (heard 2026-12-07: the
    --     first aim after a change of action said the last action's damage);
    --   firing: where the game would have the character stand first (the cast's
    --     CastStartPosition): { point, distance, walk, rise, hazard }, or nil when that is where it
    --     stands (heard 2026-12-05: 12 m off and 2 m up for an archer on a ledge, the source of
    --     "not enough movement");
    --   shot: the flight, the projectile path entry the preview's CurrentIndex names:
    --     { interrupted, roof, reaches, finish, launch, aim, blockers }, nil without one.
    local SAME_SPOT = 0.5
    local function vec(p) return p and tonumber(p[1]) and { p[1], p[2], p[3] } or nil end
    local function flat(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[3] - b[3]) ^ 2) end
    -- The walk to a firing spot, kept while character and spot stand where they were: an aim is
    -- read every tick until it settles, and the route does not change in between. With it the
    -- hazard the route ends in or crosses (the world's hazardOnRoute); asked again after a
    -- second, as a surface comes and goes while both stand still.
    local firingRoute, ROUTE_FOR = {}, 1
    local function walkTo(at, start, me)
        local key = string.format("%.1f %.1f %.1f %.1f %.1f %.1f", at[1], at[2], at[3], start[1], start[2], start[3])
        if firingRoute.key ~= key or h.time() - firingRoute.at > ROUTE_FOR then
            local world = _G.WorldUI and _G.WorldUI.host
            local playerPath = world and world.lastPath
            local route = world and world.path and soft(function() return world.path(at, start, me) end)
            if world then world.lastPath = playerPath end
            local reached = route and route.reached
            local hazard = reached and type(route.nodes) == "table" and world.hazardOnRoute
                and soft(function() return world.hazardOnRoute(route.nodes, at) end) or nil
            firingRoute = { key = key, at = h.time(), walk = reached and tonumber(route.cost) or nil, hazard = hazard }
        end
        return firingRoute.walk, firingRoute.hazard
    end
    -- How long the walk to that spot is by the game's own preview, outside a fight: our route adds up
    -- the climbs and weighs the way differently there (2026-12-11: 7.4 m said for 1.64). Only once
    -- its search is done and when its walk ends at the spot: of 34 aims with a walk 28 were so, and
    -- otherwise the task can hold another walk's length. In a fight ours stands: it carries the
    -- character's own factor, to compare with the movement left.
    local NO_SEARCH = -1337
    local function gameWalk(start, me)
        if soft(function() return me.CombatParticipant.CombatHandle end) then return nil end
        return soft(function()
            local task = me.ClientCharacter.InputController.PreviewTask
            local stop = vec(task.EndData.PreviewPosition)
            if task.PathId ~= NO_SEARCH or flat(stop, start) > 0.5 or math.abs(stop[2] - start[2]) > 0.5 then return nil end
            return task.PathDistance > 0 and task.PathDistance or nil
        end)
    end
    function h.aimReadings(target, spell)
        local _, _, me = selected()
        local at = me and _G.Nav.positionOf(me)
        if not at or not (target and uuidOf(target)) then return nil end
        local r = { preview = h.preview() }
        local task = prop(prop(currentPlayer(), "UIData"), "ActiveTask")
        r.previewSpellFor = sameSpell(prop(prop(task, "RootCastSpell"), "PrototypeID"), spell)
        -- An item's slot (a scroll) names no spell, and its task's root spell was not the
        -- cast's (Scroll of Revivify, 2026-12-15: every answer was thrown away as another
        -- spell's, "No preview for this target"). The preview task itself has matched by then
        -- (h.previewMatches), so the answer is taken.
        if r.previewSpellFor == false then
            local content = prop(prop(prop(currentPlayer(), "UIData"), "ActiveSlot"), "Content")
            if content and not prop(content, "PrototypeID") then r.previewSpellFor = nil end
        end
        local cast = soft(function() return me.SpellCastIsCasting.Cast end)
        local targeting = cast and soft(function() return cast.ClientSpellCastTargeting end)
        if targeting then
            local start = vec(soft(function() return targeting.CastStartPosition end))
            if start and flat(start, at) >= 1 then
                -- The walk there by the game's own pathfinder, to compare with the movement left;
                -- up a ramp it is longer than the straight line.
                local walk, hazard = walkTo(at, start, me)
                r.firing = { point = start, distance = flat(start, at), rise = start[2] - at[2], walk = gameWalk(start, me) or walk, hazard = hazard }
            end
        end
        local entry = cast and soft(function()
            local index = cast.ClientSpellPreviewTargeting.CurrentIndex
            return index and index >= 0 and cast.ClientSpellPreviewProjectilePath.Entries[index + 1] or nil
        end)
        if entry then
            local blockers = {}
            for key, value in pairs(soft(function() return entry.Blockers end) or {}) do
                local e = type(key) == "number" and value or key
                local name = soft(function() return _G.Nav.nameOf(e) end)
                if name and name ~= "" then blockers[#blockers + 1] = name end
            end
            r.shot = { interrupted = entry.PathInterrupted == true, roof = entry.BlockedByRoof == true,
                reaches = entry.ReachesTarget == true, finish = vec(entry.EndPosition), launch = vec(entry.LaunchPosition),
                aim = vec(entry.AimPosition), blockers = blockers }
        end
        return r
    end
    -- Who the readied spell would affect, as the game outlines them: its spell preview's own set
    -- on the cast entity (the fork's ClientSpellPreviewHighlights), which holds the chosen
    -- target and everyone only caught by the area alike, kept by the preview each frame from
    -- the spell's own targeting (docs/combat.md). Living creatures and party members down at 0 HP, as { name, side }:
    -- side "self", "allies", "enemies" or "neutrals"; except: a creature left out (the aimed
    -- one, said by the preview). An empty list when the set is empty; nil without a spell
    -- preview. raw: how many entities the set held, for the log.
    --
    -- A throw outlines the object thrown as well, which sits in the thrower's inventory: it is
    -- no one caught (heard 2026-12-10, "catches Spiked Bulb", "catches Oil Flask"), so an
    -- object held in an inventory is left out. When that object bursts, the throw's own outline
    -- is not where the harm is: the Spiked Bulb missed the ettercap, broke and its explosion
    -- hit Astarion, Wyll, Gale and the ettercap while only the bulb was said. The game previews
    -- such an object's burst with its template's own Throw action radius (OnUsePeaceActions,
    -- FallbackPreviewRadius: 4 m for the Spiked Bulb, whose destruction casts
    -- Projectile_SpikedBulb, ExplodeRadius 4), so everyone in the fight (or the party, out of
    -- one) within that radius of where the flight ends is caught too, and list.blast holds it.
    local function templateOf(e)
        return soft(function() return e.ClientItem.Template end)
            or soft(function() return Ext.Template.GetRootTemplate(e.OriginalTemplate.OriginalTemplate) end)
    end
    local function burstRadius(item)
        local t = templateOf(item)
        local actions = t and soft(function() return t.OnUsePeaceActions end)
        if type(actions) == "userdata" or type(actions) == "table" then
            actions = soft(function() return actions.Value end) or actions
        end
        for _, action in ipairs(soft(function()
            local out = {}
            for i = 1, #actions do out[i] = actions[i] end
            return out
        end) or {}) do
            local r = tostring(soft(function() return action.Type end)) == "Throw"
                and tonumber(soft(function() return action.FallbackPreviewRadius end))
            if r and r > 0 then return r end
        end
    end
    local function flightEnd(cast)
        return vec(soft(function()
            local index = cast.ClientSpellPreviewTargeting.CurrentIndex
            return cast.ClientSpellPreviewProjectilePath.Entries[index + 1].EndPosition
        end)) or vec(soft(function() return cast.ClientSpellCastTargeting.Target.Position end))
    end
    function h.caught(except)
        local _, _, me, meId = selected()
        local cast = me and soft(function() return me.SpellCastIsCasting.Cast end)
        local set = cast and soft(function() return cast.ClientSpellPreviewHighlights end)
        if not set then return nil end
        local skip = except and uuidOf(except)
        local out, raw, listed, thrown = {}, 0, {}, nil
        local _, sides = overlay()
        local function add(e, id)
            listed[id] = true
            out[#out + 1] = { name = entityName(e), side = id == meId and "self" or h.relation(e, sides), at = _G.Nav.positionOf(e),
                creature = soft(function() return e.IsCharacter end) ~= nil }
        end
        for key, value in pairs(soft(function() return set.Highlights end) or {}) do
            local e = type(key) == "number" and value or key
            raw = raw + 1
            local id = e and uuidOf(e)
            if id and soft(function() return e.InventoryMember end) ~= nil then thrown = thrown or e
            else
                local hp = id and id ~= skip and health(e)
                -- A party member down at 0 HP is outlined and hit as well (2026-12-10: Thunderwave
                -- on lenar's place said only the ettercap and hit dying Astarion for 11); a blow to
                -- the dying is a failed death saving throw.
                if hp and (hp.hp > 0 or isPartyEntity(e)) then add(e, id) end
            end
        end
        local r = thrown and burstRadius(thrown)
        local at = r and flightEnd(cast)
        if at then
            out.blast = r
            local near = roster(me)
            if not near then
                near = {}
                for _, who in ipairs(h.party() or {}) do near[#near + 1] = soft(Ext.Entity.Get, who.id) end
            end
            for _, e in ipairs(near) do
                local id, p = uuidOf(e), _G.Nav.positionOf(e)
                -- The aimed creature too: a throw that misses still bursts beside it (heard
                -- 2026-12-10, the ettercap missed and hit by the bulb, not said). And a party
                -- member down at 0 HP, whom the burst hits all the same (Astarion, the same throw).
                local hp = id and not listed[id] and p and health(e)
                if hp and shown(e) and (hp.hp > 0 or isPartyEntity(e)) and math.sqrt((p[1] - at[1]) ^ 2 + (p[2] - at[2]) ^ 2 + (p[3] - at[3]) ^ 2) <= r then
                    add(e, id)
                end
            end
        end
        return out, raw
    end
    -- The kind of area the spell has, from its stats, or nil for one without: "zone" for a cone
    -- or a square from the caster (SpellType Zone), "wall", else "area" for a radius
    -- (AreaRadius, ExplodeRadius: Fireball, Ice Knife's blast).
    local areaKinds = {}
    function h.areaKind(spell)
        if type(spell) ~= "string" or spell == "" then return nil end
        if areaKinds[spell] == nil then
            areaKinds[spell] = soft(function()
                local s = Ext.Stats.Get(spell)
                if not s then return false end
                local kind = tostring(s.SpellType or "")
                if kind == "Zone" then return "zone" end
                if kind == "Wall" then return "wall" end
                -- A teleport's radius is where its target may be put, no blast: Revivify's
                -- outline held the bodies it could raise, said as "hits allies: Shaladoor,
                -- Gale" (2026-12-15).
                if kind == "Teleportation" then return false end
                if (tonumber(s.AreaRadius) or 0) > 0 or (tonumber(s.ExplodeRadius) or 0) > 0 then return "area" end
                return false
            end) or false
        end
        return areaKinds[spell] or nil
    end
    -- Whether the spell is aimed at the ground only: its SpellFlags say it cannot target a
    -- character or an item (Jump: "CannotTargetCharacter;CannotTargetItems"). Such an action is
    -- used at a point, and a creature is no target for it (2026-12-09: Jump aimed at each spider
    -- said "No preview for this target", and resting the cursor said the walking route).
    local groundOnly = {}
    function h.groundOnly(spell)
        if type(spell) ~= "string" or spell == "" then return false end
        if groundOnly[spell] == nil then
            groundOnly[spell] = soft(function()
                local flags = Ext.Stats.Get(spell).SpellFlags
                local set = {}
                if type(flags) == "table" then for _, f in pairs(flags) do set[tostring(f)] = true end
                else for f in tostring(flags or ""):gmatch("[^;]+") do set[f] = true end end
                return set.CannotTargetCharacter == true and set.CannotTargetItems == true
            end) == true
        end
        return groundOnly[spell]
    end
    -- Whether a spell with an area strikes its target first, by an attack roll on it (Ice Knife's
    -- SpellRoll "Attack(AttackType.RangedSpellAttack)"; Fireball's is a saving throw).
    local strikes = {}
    function h.strikesTarget(spell)
        if type(spell) ~= "string" or spell == "" then return false end
        if strikes[spell] == nil then
            strikes[spell] = soft(function() return tostring(Ext.Stats.Get(spell).SpellRoll.Default):find("Attack(", 1, true) ~= nil end) == true
        end
        return strikes[spell]
    end
    -- Whether the spell is meant for a creature or an object, so that at bare ground it hits
    -- nothing by itself: Fire Bolt, Magic Missile, Ice Knife's strike; not a jump, a summon, an
    -- area or a teleport.
    local creatureSpells = {}
    function h.creatureSpell(spell)
        if type(spell) ~= "string" or spell == "" or h.groundOnly(spell) then return false end
        local area = h.areaKind(spell)
        if area then return area == "area" and h.strikesTarget(spell) end
        if creatureSpells[spell] == nil then
            local kind = soft(function() return tostring(Ext.Stats.Get(spell).SpellType) end)
            -- One that asks for room to stand (Misty Step, a summons) is meant for a place.
            local place = soft(function() return tostring(Ext.Stats.Get(spell).TargetConditions):find("CanStand(", 1, true) ~= nil end) == true
            creatureSpells[spell] = kind == "Projectile" or kind == "Target" and not place
        end
        return creatureSpells[spell]
    end
    -- Whether the spell is cast from the character with no target to choose (SpellType Shout: Blade
    -- Ward, Arms of Hadar).
    local selfCasts = {}
    function h.selfCast(spell)
        if type(spell) ~= "string" or spell == "" then return false end
        if selfCasts[spell] == nil then
            selfCasts[spell] = soft(function() return tostring(Ext.Stats.Get(spell).SpellType) end) == "Shout"
        end
        return selfCasts[spell]
    end
    -- The caught set once the game has worked out the area for our aim, not after a guessed wait:
    -- right after the spell preview system's update (its post-update, nothing runs between),
    -- when the cast's own targeting, which that system reads (ClientSpellCastTargeting), names
    -- the aim: the creature, or a point within AIM_NEAR of ours (its Target or AdjustedTarget,
    -- the game may set the point on the ground). Then the set is that update's answer, and
    -- done(list, raw, info) is called with it, once. A later watch replaces this one; nil stops it.
    -- want.turn, for a zone: the answer is taken once the character has turned to the game's aim
    -- (turnedTo) and the set is the same as an update before, never earlier: until then it is the
    -- last direction's. One that does not turn gives no answer (a11y-combat, PREVIEW_GIVE_UP).
    -- info: the game's aimed point and how far it lay from ours, for the log.
    local AIM_NEAR = 1.0
    local ZONE_TURN = 10
    -- The turn from our point p to the game's aimed point at, seen from the caster at from, when
    -- it lies within ZONE_TURN degrees: a zone's aim, which the game pulls in along that line.
    local function zoneTurn(from, at, p)
        if not from or math.sqrt((at[1] - from[1]) ^ 2 + (at[3] - from[3]) ^ 2) <= AIM_NEAR then return nil end
        local function bearing(q) return math.deg(math.atan(q[3] - from[3], q[1] - from[1])) end
        local turn = math.abs((bearing(at) - bearing(p) + 180) % 360 - 180)
        return turn <= ZONE_TURN and turn or nil
    end
    -- Whether the character has turned to the point: a cone or a square goes the way it faces, and
    -- it turns to a new aim over some frames. Read in the first frame, the set was the last
    -- direction's: "catches nobody" of a Cleave at a goblin 1.1 m away, and five seconds later it
    -- caught him (2026-12-27; Wyll faced 127 degrees elsewhere). A model looks along its own -z
    -- (the aims of 2026-12-10: exactly 180 from +z once turned). The game turns it by its speed
    -- each frame and onto the angle itself at the end (0x14193b5c0). True without a direction to tell.
    local TURNED = 5
    local function turnedTo(me, p)
        local at, r = _G.Nav.positionOf(me), soft(function() return me.Transform.Transform.RotationQuat end)
        if not at or not r or not tonumber(r[4]) or math.sqrt((at[1] - p[1]) ^ 2 + (at[3] - p[3]) ^ 2) < 0.3 then return true end
        local faces, wanted = 2 * math.atan(r[2], r[4]) + math.pi, math.atan(p[1] - at[1], p[3] - at[3])
        return math.abs((math.deg(wanted - faces) + 180) % 360 - 180) <= TURNED
    end
    local areaWatch
    local function stopWatch()
        if areaWatch then soft(Ext.Entity.Unsubscribe, areaWatch.sub); areaWatch = nil end
    end
    local function aimedAt(want)
        local _, _, me = selected()
        local t = me and soft(function() return me.SpellCastIsCasting.Cast.ClientSpellCastTargeting end)
        if not t then return false end
        if want.entity then
            local id = uuidOf(want.entity)
            return id ~= nil and uuidOf(soft(function() return t.Target.Target end)) == id, nil
        end
        local p = want.point
        -- A zone (a cone or square from the caster) is aimed by its direction: the game pulls a
        -- point beyond its reach in along the same line, so the aim counts when it lies that way
        -- from the caster, within ZONE_TURN degrees.
        local from = want.zone and me and _G.Nav.positionOf(me)
        for _, target in ipairs({ soft(function() return t.Target end), soft(function() return t.AdjustedTarget end) }) do
            local at = soft(function() return target.Position end)
            if type(at) == "table" and tonumber(at[1]) then
                local d = math.sqrt((at[1] - p[1]) ^ 2 + (at[3] - p[3]) ^ 2)
                if d <= AIM_NEAR then return true, { at = { at[1], at[2], at[3] }, off = d } end
                local turn = zoneTurn(from, at, p)
                if turn then return true, { at = { at[1], at[2], at[3] }, off = d, turn = turn } end
            end
        end
        return false
    end
    function h.watchArea(want, done)
        stopWatch()
        if not want then return true end
        if not (Ext.Entity and Ext.Entity.OnSystemPostUpdate) then return false end
        local watch, since, last = {}, h.time(), nil
        watch.sub = soft(function()
            return Ext.Entity.OnSystemPostUpdate("ClientSpellPreview", function()
                if areaWatch ~= watch then return end
                local ok, matched, info = pcall(aimedAt, want)
                if not ok or not matched then return end
                local list, raw = h.caught(want.entity)
                if want.turn and want.point then
                    local turned = turnedTo(select(3, selected()), info and info.at or want.point)
                    local names = {}
                    for _, who in ipairs(list or {}) do names[#names + 1] = who.side .. who.name end
                    table.sort(names)
                    local set = turned and tostring(raw) .. table.concat(names, "|") or nil
                    local settled = set ~= nil and set == last
                    last = set
                    if not settled then return end
                    if info then info.after = h.time() - since end
                end
                stopWatch()
                pcall(done, list, raw, info)
            end)
        end)
        if not watch.sub then return false end
        areaWatch = watch
        return true
    end
    -- The fight's records in the layer's log (a11y-log, channel combat, in the extender log as
    -- "[combat] <seconds> <kind> {json}"); printed alone without it.
    local function logRecord(kind, row)
        if _G.Log then _G.Log.channel("combat", { console = true }).record(kind, row); return end
        soft(function() Ext.Utils.Print("[" .. kind .. "] " .. Ext.Json.Stringify(row, { Beautify = false })) end)
    end
    -- Each area answer, for the first fights with it: "area {json}".
    -- With where the caster stands and faces, and where everyone in the fight stands: a zone's
    -- readout named Wyll and two cocoons the cast then never touched (2026-12-10, twice), and
    -- the square can only be checked against the places.
    function h.logArea(row)
        local _, _, me = selected()
        if me then
            row.caster = _G.Nav.positionOf(me)
            row.facing = soft(function() local r = me.Transform.Transform.RotationQuat; return { r[1], r[2], r[3], r[4] } end)
            local fight = {}
            for _, e in ipairs(roster(me) or {}) do
                fight[#fight + 1] = { name = entityName(e), at = _G.Nav.positionOf(e), hp = (health(e) or {}).hp }
            end
            row.fight = fight
        end
        logRecord("area", row)
    end
    -- Each spoken answer for an aim: "aim {json}", with whose each part was, where the answer
    -- came from, our own check from the same spot beside the game's, and the sentence.
    function h.logAim(row) logRecord("aim", row) end

    -- Reach from a planned spot, heard as sounds (docs/combat.md, "Targeting"): can the character
    -- attack an enemy from there, and can any enemy attack the character there next turn.
    local MELEE_SPELL, RANGED_SPELL = "Target_MainHandAttack", "Projectile_MainHandAttack"
    -- How close an enemy has to walk to strike: the game's melee range, 1.5 m, with room for a
    -- reach weapon. Counted generously, as a wrong "safe" costs more than a missed one.
    local ENEMY_MELEE = 2.5
    -- A spell's TargetRadius may name the weapon's range instead of a number.
    local NAMED_RANGE = { MeleeMainWeaponRange = 1.5, MeleeOffHandWeaponRange = 1.5,
        RangedMainWeaponRange = 18, RangedOffHandWeaponRange = 18 }
    local function spellStat(id) return soft(function() return Ext.Stats.Get(id) end) end
    -- Whether spell can be cast at target from point, and why not: the validator's code, or how
    -- the flight ends (for the [reach] log).
    local function usable(spell, target, point)
        local nav = Ext.Navigation
        local _, _, me = selected()
        if not (nav and nav.ValidateFrom) or not me then return false, "no validator" end
        local ok, verdict = pcall(nav.ValidateFrom, me, spell, target, point)
        if not ok or type(verdict) ~= "table" then return false, "validator: " .. tostring(verdict) end
        if verdict.Valid ~= true then return false, "code " .. tostring(verdict.Code) end
        local shot = flightFrom(me, spell, target, point)
        if shot and shot.BlockedByRoof == true then return false, "roof" end
        if shot and shot.Interrupted == true then return false, "flight interrupted" end
        return true
    end
    -- The living enemies in turn order whom the game shows: who can reach a spot, and what can be
    -- hit from it, would tell where a hidden one stands. Each read walks the turn order's widgets, so a caller
    -- asking several questions of one spot reads them once and hands them on (h.enemies).
    local function liveEnemies()
        local out = {}
        for _, who in ipairs(h.order()) do
            if who.enemy and who.entity and shown(who.entity) and (not who.health or (who.health.hp or 1) > 0) then out[#out + 1] = who end
        end
        return out
    end
    h.enemies = liveEnemies
    -- What the character could do from point: { melee, ranged } with nothing readied (the
    -- weapon attacks), or { spell, school, melee, ranged } for the readied action alone.
    function h.reachFrom(point, armed, enemies)
        enemies = enemies or liveEnemies()
        local out = {}
        if armed and armed.spell then
            local stat = spellStat(armed.spell)
            local school = stat and tostring(stat.SpellSchool or "")
            out.spell = armed.spell
            out.school = school ~= "" and school ~= "None" and school or nil
            local projectile = stat and tostring(stat.SpellType or "") == "Projectile"
            out.refused = {}
            for _, who in ipairs(enemies) do
                local can, why = usable(armed.spell, who.entity, point)
                if can then
                    if out.school then out.spellReach = true
                    elseif projectile then out.ranged = true else out.melee = true end
                    break
                end
                out.refused[#out.refused + 1] = { name = who.name, why = why }
            end
            return out
        end
        for _, who in ipairs(enemies) do
            if not out.melee and usable(MELEE_SPELL, who.entity, point) then out.melee = true end
            if not out.ranged and usable(RANGED_SPELL, who.entity, point) then out.ranged = true end
            if out.melee and out.ranged then break end
        end
        return out
    end
    -- An enemy's longest damaging reach: its damaging spells and attacks in its spell book.
    -- Kept per fight and creature. nil when the spell book cannot be read.
    local rangedReach, rangedKept = {}, 0
    local function enemyReach(e)
        local fight = soft(function() return tostring(e.CombatParticipant.CombatHandle) end)
        local key = (uuidOf(e) or tostring(e)) .. "|" .. tostring(fight)
        if rangedReach[key] ~= nil then return rangedReach[key] or nil end
        if rangedKept >= 256 then rangedReach, rangedKept = {}, 0 end
        rangedKept = rangedKept + 1
        local best
        local spells = soft(function() return e.SpellBook.Spells end)
        local n = tonumber(spells and soft(function() return #spells end)) or 0
        for i = 1, math.min(n, 256) do
            local id = soft(function() return spells[i].Id.Prototype end)
            local stat = id and spellStat(id)
            if stat and tostring(soft(function() return stat.VerbalIntent end) or "") == "Damage" then
                local radius = tostring(soft(function() return stat.TargetRadius end) or "")
                local range = tonumber(radius) or NAMED_RANGE[radius]
                if range and (not best or range > best) then best = range end
            end
        end
        rangedReach[key] = n > 0 and (best or ENEMY_MELEE) or false
        return rangedReach[key] or nil
    end
    -- Is a straight line from the enemy's eyes to the spot clear of walls and ledges. What a
    -- shot or a look passes through (a railing, a window: the hit's physics group says so) is no
    -- cover, since a spot called safe that is not costs more than one left unsaid.
    local function clearLine(from, to)
        local a, b = { from[1], from[2] + 1.3, from[3] }, { to[1], to[2] + 1.0, to[3] }
        local ok, hits = pcall(Ext.Level.RaycastAll, a, b, 5, 0xC10, 0, 0)
        if not ok or not hits then return nil end
        local whole = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2 + (b[3] - a[3]) ^ 2)
        for i, p in ipairs(hits.Positions or {}) do
            local group = tostring(hits.PhysicsGroup and hits.PhysicsGroup[i] or "")
            local through = group:find("CanShootThrough", 1, true) or group:find("CanSeeThrough", 1, true)
            local d = math.sqrt((p[1] - a[1]) ^ 2 + (p[2] - a[2]) ^ 2 + (p[3] - a[3]) ^ 2)
            if not through and d < whole - 0.5 then return false end
        end
        return true
    end
    h.lineClear = clearLine
    -- What the safety of a spot rests on, for one enemy, as the game has it: where it stands, its
    -- full movement, the game's own walk from there to within melee of the spot (nil without a
    -- route) and its longest damaging reach (nil when its spell book cannot be read). nil when
    -- its place cannot be read. The verdict is a11y-combat's. The enemy's route leaves the world's
    -- last path, which its diagnostics report as the player's, as it was.
    function h.enemyReading(who, point)
        local at = who and who.entity and _G.Nav.positionOf(who.entity)
        if not at then return nil end
        local world = _G.WorldUI and _G.WorldUI.host
        local playerPath = world and world.lastPath
        local route = world and world.path and soft(function() return world.path(at, point, who.entity, nil, ENEMY_MELEE) end)
        if world then world.lastPath = playerPath end
        return { at = at, move = resourcesOf(who.entity).movementMax or 9,
            walk = route and route.reached and route.cost or nil, reach = enemyReach(who.entity) }
    end
    -- The sounds, our own short cues cut from the game's (tools/cut-combat-cues.py): melee,
    -- ranged, safe and the spell schools, through the world layer's cue player. Played by name,
    -- the game's events chose a variant at random, the bow's only behind a weapon switch the
    -- layer does not set (nothing at all without it), and ran up to 1.4 s.
    function h.reachSound(kind)
        local world = _G.WorldUI and _G.WorldUI.host
        return world and world.cue and world.cue("combat/" .. kind:lower(), 1, 0, 1) == true or false
    end
    -- The hazard at a point (fire, acid, a poison cloud on seen ground), by the game's name, or
    -- nil: the world layer's own surface check.
    function h.hazardAt(point)
        local world = _G.WorldUI and _G.WorldUI.host
        return world and world.hazardAt and point and world.hazardAt(point) or nil
    end
    -- Who attacks the character on a route, by the world layer's own opportunityAttacks.
    function h.opportunityAttacks(route, left)
        local world = _G.WorldUI and _G.WorldUI.host
        return world and world.opportunityAttacks and world.opportunityAttacks(route, left) or nil
    end
    -- The last such answer, for the trace beside the game's own warning.
    function h.lastAttacks()
        local world = _G.WorldUI and _G.WorldUI.host
        return world and world.lastAttacks or nil
    end
    -- The hazard a route ends in or crosses (its nodes from the start): the world layer's own
    -- hazardOnRoute, { name, at, ends }, or nil.
    function h.hazardOnRoute(nodes, from)
        local world = _G.WorldUI and _G.WorldUI.host
        return world and world.hazardOnRoute and nodes and from and world.hazardOnRoute(nodes, from) or nil
    end
    -- Each resting spot's answer, for the first fights with it: "reach {json}".
    function h.logReach(row) logRecord("reach", row) end
    function h.position()
        local _, _, me = selected()
        return me and _G.Nav.positionOf(me)
    end
    -- Whether the game's preview is about this target and this action yet: its preview task
    -- (ecl::CharacterTask_Spell, or DefaultTargetAction for a hover on an enemy) names both.
    -- The preview's numbers in UIData carry neither, and read a fixed moment after aiming they
    -- were at times still the last target's (2026-12-05: Command on Mari with the ranged
    -- attack's damage, Holy Flame with "Target cannot be self"). A variant (Command: Flee) is
    -- previewed under its own spell, its container being the one readied.
    -- A readied action is previewed as a Spell task; the default attack's hover preview
    -- (DefaultTargetAction) counts only while nothing is readied.
    -- Returns true, false, or nil when the character's input controller cannot be read (no
    -- preview task yet is false); and the task's spell and target for the trace.
    -- Where the game's previewed attack would be made from: the spot its own search for a place
    -- in range chose (the Spell task's MoveInSpellRangeCache), or nil. A walk out of a fight goes
    -- there: the end of our route under a web 13.8 m off was a point the game took no walk to
    -- ("no executable action for target", six tries, 2026-12-11).
    function h.firingSpot()
        local _, _, me = selected()
        local task = me and soft(function() return me.ClientCharacter.InputController.PreviewTask end)
        if not task or soft(function() return tostring(task.TaskType) end) ~= "Spell" then return nil end
        return vec(soft(function() return task.MoveInSpellRangeCache.Solution.field_0 end))
    end
    -- Where an action aimed at a point (Jump) first walks to, when the game would walk the
    -- character before it goes: the cast's CastStartPosition, as a firing spot is read
    -- (h.aimReadings), with the game's route there and the hazard that route ends in or crosses
    -- (the world's hazardOnRoute, as the cursor's route says it). A jump beyond its reach walked
    -- Gale 2.9 m through a burning web to its take-off, and only "can be used here" had been
    -- said (2026-12-20). nil when it goes from where the character stands. Read once the
    -- point's answer has settled; answerPrint compares the cast's start too.
    -- Returns { point, distance, walk, hazard }; walk is nil without a route there.
    function h.takeoff()
        local _, _, me = selected()
        local at = me and _G.Nav.positionOf(me)
        local cast = me and soft(function() return me.SpellCastIsCasting.Cast end)
        local targeting = cast and soft(function() return cast.ClientSpellCastTargeting end)
        local start = targeting and vec(soft(function() return targeting.CastStartPosition end))
        if not (at and start) or flat(start, at) < 1 then return nil end
        local world = _G.WorldUI and _G.WorldUI.host
        local playerPath = world and world.lastPath
        local route = world and world.path and soft(function() return world.path(at, start, me) end)
        if world then world.lastPath = playerPath end
        local reached = route and route.reached and type(route.nodes) == "table"
        local hazard = reached and world.hazardOnRoute and soft(function() return world.hazardOnRoute(route.nodes, at) end) or nil
        return { point = start, distance = flat(start, at), walk = gameWalk(start, me) or reached and tonumber(route.cost) or nil, hazard = hazard }
    end
    function h.previewMatches(entity, spell)
        local _, _, me = selected()
        local controller = me and soft(function() return me.ClientCharacter.InputController end)
        if not controller then return nil end
        local task = soft(function() return controller.PreviewTask end)
        if not task then return false, "none", nil end
        local kind = soft(function() return tostring(task.TaskType) end)
        local target = soft(function() return task.Target.Target end)
        local taskSpell = kind == "Spell" and soft(function() return task.Spell.Prototype end) or nil
        local want = uuidOf(entity)
        local sameTarget = want ~= nil and uuidOf(target) == want
        if kind ~= "Spell" and kind ~= "DefaultTargetAction" then return false, kind, nil end
        -- On an object the Spell task leaves its own target empty: the main-hand attack previewed
        -- on a spider-silk cocoon named it only in the cast's targeting (aim-frames, 2026-12-11),
        -- and every I on it was said to have no attack. The cast's targeting then decides.
        if kind == "Spell" and want ~= nil and uuidOf(target) == nil and aimedAt({ entity = entity }) then
            sameTarget = true; target = entity
        end
        local forSpell = spell == nil or kind == "Spell" and sameSpell(taskSpell, spell) == true
        return sameTarget and forSpell, taskSpell or kind, target and entityName(target)
    end
    -- Whether the game's move preview is for the planned spot yet: its preview task is a move
    -- (ecl::CharacterTask_MoveTo) whose target lies within WALK_NEAR of the spot, so its warnings
    -- belong to that walk, and whether it has finished its search for a way there. (PreviewPathCalculated
    -- does not say that: in the fight of 2026-12-07 it was never set.) Returns true, false, or nil
    -- when the controller cannot be read; and the task's kind, target position and what it says of the way.
    local WALK_NEAR = 1.0
    -- Whether the game's preview is the readied spell at a point (a ground-only action aimed
    -- where the cursor rests): a Spell task for it whose target lies within WALK_NEAR, and no
    -- more than POINT_RISE above or below it. zone: a cone or square aimed at a creature's place,
    -- whose target the game pulls in along the line from the caster, counts that way too
    -- (zoneTurn); only a cone or a square is to pass it, since any point on that line would
    -- count. A second value says why not, for the trace; a third is where the preview's target
    -- stands, to tell a preview that has not moved since the aim (a11y-combat, c.pointAim.was).
    -- POINT_RISE is the game's high ground (HighGroundThreshold, 2.3 m), the height the cursor's
    -- up and down tone and the field's groups (a11y-world-field CLIMB) take as another level: a
    -- preview for the floor counted for the same spot 5 m up, and Enter refused a jump there
    -- the game allows (blindadventurer, review of #6, 2026-12-19). A pulled-in zone target lies
    -- elsewhere on the ground, so its height is not compared.
    local POINT_RISE = 2.3
    function h.pointPreviewMatches(point, spell, zone)
        local _, _, me = selected()
        local controller = me and soft(function() return me.ClientCharacter.InputController end)
        if not controller or type(point) ~= "table" then return nil end
        local task = soft(function() return controller.PreviewTask end)
        if not task then return false, "no preview task" end
        local kind = soft(function() return tostring(task.TaskType) end)
        if kind ~= "Spell" then return false, "preview task " .. tostring(kind) end
        local previewed = soft(function() return task.Spell.Prototype end)
        if sameSpell(previewed, spell) ~= true then return false, "previews " .. tostring(previewed) end
        local at = soft(function() local p = task.Target.Position; return { p[1], p[2], p[3] } end)
        if at == nil then return false, "preview target has no position" end
        local level = not (tonumber(at[2]) and tonumber(point[2])) or math.abs(at[2] - point[2]) <= POINT_RISE
        if level and math.sqrt((at[1] - point[1]) ^ 2 + (at[3] - point[3]) ^ 2) <= WALK_NEAR then return true, nil, at end
        if zone == true and zoneTurn(_G.Nav.positionOf(me), at, point) ~= nil then return true, nil, at end
        return false, string.format("preview target at %.1f/%.1f/%.1f", at[1], at[2], at[3]), at
    end
    -- The game searches the way over several frames, and says itself when it is done (read in
    -- bg3_dx11.exe 2026-12-28): a search begun (0x1420619d0) keeps its goal in StartTargetInfo and its
    -- number in PathId; finished (0x142062130), PathId is NO_SEARCH again, and CanReachTarget and
    -- HasLimitPath are set. Until then the task still holds the last goal's answer.
    function h.walkPreviewMatches(point, within)
        local _, _, me = selected()
        local controller = me and soft(function() return me.ClientCharacter.InputController end)
        if not controller or type(point) ~= "table" then return nil end
        local task = soft(function() return controller.PreviewTask end)
        if not task then return false, "none", nil end
        local kind = soft(function() return tostring(task.TaskType) end)
        if kind ~= "MoveTo" then return false, kind, nil end
        local at = soft(function() local p = task.Target.Position; return { p[1], p[2], p[3] } end)
        local near = at and math.sqrt((at[1] - point[1]) ^ 2 + (at[3] - point[3]) ^ 2) <= (within or WALK_NEAR)
        local answered = soft(function()
            local p = task.StartTargetInfo.Position
            return task.PathId == NO_SEARCH and p[1] == at[1] and p[2] == at[2] and p[3] == at[3]
        end)
        local path = { calculated = answered, distance = soft(function() return task.PathDistance end),
            -- Where the game itself ends a way longer than the movement left, for the log.
            limited = soft(function() return task.HasLimitPath end), limit = soft(function() return task.PathLimitDistance end),
            reach = soft(function() return task.CanReachTarget end), takes = soft(function() return task.TaskInfo.Succeeded end) }
        return near and answered or false, kind, at, path
    end
    -- Whether the game's answer for what is aimed has stopped changing. No field marks it final:
    -- the game works it out in steps, one frame each, each from what the step before left (the
    -- aim-frames record of 2026-12-10, 48 aims). The preview task takes the target, then its
    -- firing spot (MoveInSpellRangeCache.Solution), then a verdict from the flight the spell
    -- preview drew in the frame before, from wherever that flight started; with a walk to the
    -- firing spot, the route comes back (PreviousPathId, PathDistance) and the verdict is given
    -- again; TaskInfo.Error 65536 can stand for one frame between. A jump said "Path is
    -- interrupted!" from a flight launched at the old spot, and "Not enough movement" before the
    -- room check, read a tick after the task named the point; each final answer was another.
    -- So the answer is taken once a frame has changed none of it: the task's target, result,
    -- firing spot, verdict, reasons and route, the cast's targeting and the flight shown; while
    -- the flight starts at the cast's start and, for a creature, the result names it.
    -- The result's Target is the firing-spot search: set to the new creature when the search is
    -- done, a spot found or not, 1 to 13 frames after the task names it (2026-12-10, second
    -- fight). Before that the verdict is the one from where the character stands, and it can
    -- stand still two frames: Fire Bolt on the spider on its web said "blocked, 55%" where the
    -- game then found a spot to walk to and allowed it at 65%. An open route request (PathId) is
    -- no sign of a pending answer: one stayed open 19 frames, the answer long final, until the
    -- next aim, and the ettercap was not said at all. Replayed over both fights' records (70
    -- aims), every aim the game took was read on the answer that then stood, 3 to 15 frames in.
    local function answerPrint(me)
        local task = soft(function() return me.ClientCharacter.InputController.PreviewTask end)
        if not task then return nil end
        local function at(p) return p and string.format("%.2f %.2f %.2f", p[1], p[2], p[3]) or "-" end
        local function whom(t) return t and (uuidOf(soft(function() return t.Target end)) or "-") .. "@" .. at(soft(function() return t.Position end)) or "-" end
        local parts = { tostring(soft(function() return task.TaskType end)), whom(soft(function() return task.Target end)) }
        local result = soft(function() return task.Result end)
        parts[#parts + 1] = result and whom(soft(function() return result.Target end)) .. at(soft(function() return result.Position end)) or "-"
        parts[#parts + 1] = at(soft(function() return task.MoveInSpellRangeCache.Solution.field_0 end))
        for _, name in ipairs({ "PathId", "PreviousPathId", "PathDistance" }) do parts[#parts + 1] = tostring(soft(function() return task[name] end)) end
        parts[#parts + 1] = tostring(soft(function() return task.TaskInfo.Succeeded end))
        parts[#parts + 1] = tostring(soft(function() return task.TaskInfo.Error end))
        for _, line in ipairs(soft(function() local a = {}; for _, x in ipairs(task.TaskInfo.Texts) do a[#a + 1] = x end; return a end) or {}) do
            parts[#parts + 1] = tostring(soft(function() return line.Handle.Handle end))
        end
        local busy = false
        local aimed = parts[1] == "Spell" and uuidOf(soft(function() return task.Target.Target end))
        if aimed and uuidOf(soft(function() return result.Target.Target end)) ~= aimed then busy = true end
        local cast = soft(function() return me.SpellCastIsCasting.Cast end)
        local targeting = cast and soft(function() return cast.ClientSpellCastTargeting end)
        if targeting then
            local start = soft(function() return targeting.CastStartPosition end)
            parts[#parts + 1] = whom(soft(function() return targeting.Target end)) .. whom(soft(function() return targeting.AdjustedTarget end)) .. at(start)
            local entry = soft(function()
                local index = cast.ClientSpellPreviewTargeting.CurrentIndex
                return index and index >= 0 and cast.ClientSpellPreviewProjectilePath.Entries[index + 1] or nil
            end)
            if entry then
                local launch, aim = soft(function() return entry.LaunchPosition end), soft(function() return entry.AimPosition end)
                parts[#parts + 1] = (uuidOf(soft(function() return entry.Target end)) or "-") .. at(launch) .. at(aim)
                    .. tostring(soft(function() return entry.PathInterrupted end)) .. tostring(soft(function() return entry.ReachesTarget end))
                    .. at(soft(function() return entry.EndPosition end))
                if launch and start and flat(launch, start) > SAME_SPOT then busy = true end
                -- A projectile that finds its own way round what blocks it (Magic Missile) shows
                -- the blocked flight until its way is found. The game says itself when that search
                -- is over, with a way or without (0x141ee0b00: field_9 is set from the search's
                -- result, and stays true for a flight that searches none).
                if soft(function() return entry.PathInterrupted end) == true
                    and soft(function() return entry.field_9 end) == false then busy = true end
            end
        end
        return table.concat(parts, "|"), busy
    end
    local answer = { frame = nil, seen = nil, since = 0 }
    function h.answerSettled()
        if answer.frame ~= frameNo then
            answer.frame = frameNo
            local _, _, me = selected()
            local seen, busy = nil, false
            if me then
                seen, busy = answerPrint(me)
            end
            if seen ~= answer.seen or busy then answer.seen = seen; answer.since = frameNo end
        end
        return answer.seen ~= nil and frameNo > answer.since
    end
    -- What the game's cursor shows for the aimed target (CursorText.xaml), read from the fields
    -- it binds and under its conditions, and nothing it does not show:
    --   the hit chance, with advantage and disadvantage, only while HitChanceDesc.ShowDescription
    --     is on (a heal keeps a "100%" there that the cursor never shows, heard 2026-12-09 as
    --     "100% to hit" on every ally for Healing Word);
    --   the lines of ActiveTask.Info, the red "can kill" overlay (LethalOutcome) and the attack
    --     of opportunity warning (AoOWarning);
    --   "cannot be healed" and its cause, while ActiveTask.TargetCanBeHealed is false.
    -- No damage: the game shows none on the cursor or the target; the target panel's hit chance
    -- and damage range are commented out in its files (TargetInfo.xaml, "hidden as a test"), and
    -- the field behind them,
    -- UIData.DamagePreviewWithResistances, is not kept for an action without damage: Hold Person
    -- said Healing Word's "4 to 7 damage" (2026-12-09). The action's damage is on its card.
    local CANNOT_HEAL, HEAL_BLOCKED = "h392eef12g97b6g47c8g858egd305c12f7dfd", "hb19f530dgfeb2g4d13g8d64ga8216f364f67"
    function h.preview()
        local player = currentPlayer()
        local ui = prop(player, "UIData")
        if not ui then return nil end
        local task, hit = prop(ui, "ActiveTask"), prop(ui, "HitChanceDesc")
        local info = {}
        for _, entry in ipairs(list(task, "Info")) do
            local t = text(prop(entry, "Text"))
            -- Unfilled templates ("[1]") are the game's own formatting, not text.
            if t and not t:find("%[%d+%]") then info[#info + 1] = t end
        end
        if prop(task, "TargetCanBeHealed") == false then
            info[#info + 1] = h.translate(CANNOT_HEAL, "Target cannot be healed")
            local cause = text(prop(task, "TargetHealBlockCause"))
            local line = cause and h.translate(HEAL_BLOCKED, "")
            if line and line:find("[1]", 1, true) then info[#info + 1] = line:gsub("%[1%]", function() return cause end)
            elseif cause then info[#info + 1] = cause end
        end
        local p = { task = task ~= nil, canExecute = prop(task, "CanExecute"), lethal = prop(task, "LethalOutcome") == true,
            aoo = prop(task, "AoOWarning") == true, info = info }
        -- Which action the game refuses, for the reason it does not name (h.lacking).
        if p.canExecute == false and #info == 0 then
            p.spell = soft(function()
                local spell = select(3, selected()).ClientCharacter.InputController.PreviewTask.Spell.Prototype
                return spell and tostring(spell) ~= "" and tostring(spell) or nil
            end)
        end
        if prop(hit, "ShowDescription") == true then
            p.hit = tonumber(prop(hit, "TotalHitChance"))
            p.advantages, p.disadvantages = strings(hit, "Advantages"), strings(hit, "Disadvantages")
            p.advantage, p.disadvantage = #list(hit, "Advantages") > 0, #list(hit, "Disadvantages") > 0
            p.modifiers = strings(hit, "Modifiers")
        end
        return p
    end

    -- What the selected character lacks for an action, said ("needs action"), or nil (a11y-reasons).
    function h.lacking(spell)
        local _, _, me = selected()
        return spell and me and _G.Reasons and _G.Reasons.needs(me, spell, h.format) or nil
    end

    -- The hover override. The game rebuilds the hover from the physical pointer in the
    -- PickingHelper system each frame; writing after it makes the preview, and a click,
    -- name the aimed creature or object. The fork builds the hover as ActAt does
    -- (Ext.Navigation.WriteHover, WorldAction.h): an item, a corpse and a living character
    -- are three kinds of hit, and a hit of the wrong kind hangs the game.
    -- aimTarget is an entity or a point ({x, y, z}); aimUntil ends a temporary aim (a click
    -- with nothing aimed before).
    local aimTarget, aimIsPoint, aimUntil, aimSub, aimNoted
    local trace
    local function writeAim()
        if not aimTarget then return end
        if aimUntil and h.time() > aimUntil then
            aimTarget, aimUntil = nil, nil
            local ph = Ext.ClientUI.GetPickingHelper(1)
            if ph then ph.TargetOverride = nil end
            return
        end
        local entity = not aimIsPoint and aimTarget or nil
        local p = aimIsPoint and aimTarget or _G.Nav.positionOf(entity); if not p then return end
        if not (Ext.Navigation and Ext.Navigation.WriteHover) then error("no hover in this extender build") end
        local ok, reason = Ext.Navigation.WriteHover(p, entity)
        -- Inactive picking (a menu over the world) is the game's, not a fault.
        if not ok and reason ~= "picking helper inactive" then error(reason) end
        -- A target is aimed at on its body, by the game's own point; the fork says when it has
        -- none and the floor is aimed at, where a shot can end with neither hit nor miss. Once a target.
        if entity and ok and reason ~= "hover written" and aimNoted ~= entity then
            aimNoted = entity
            trace(string.format("aim at %s: %s", entityName(entity), tostring(reason)))
        end
    end
    -- Until when a fired click still needs the hover (fireOn): a release of the aim asked for
    -- in that time waits for it, as the hover's own end. A readied attack from the bar (the
    -- game's slot -1) is let go on the combat tick after its click, which then went out with
    -- the hover released, onto whatever the game's pointer rested on (2026-12-10).
    local clickHold
    -- Rests the game's pointer on open world (below, with the click's own rest).
    local freePointer
    local function setAim(target, isPoint, untilTime)
        if not target and aimTarget and clickHold and h.time() < clickHold then
            aimUntil = clickHold
            return
        end
        if target ~= aimTarget and _G.GraphHost and _G.GraphHost.blackbox then
            pcall(_G.GraphHost.blackbox, "combat-aim", { target = target and (isPoint and "point" or entityName(target)) or "clear" })
        end
        -- Ground gets no preview from the game while its pointer lies on the interface, a creature
        -- does: back from another window the pointer lay on the minimap, and every walk of a turn
        -- was "did not start" (2026-12-28, no preview task for 16 spots and 3 walks).
        if target and isPoint and target ~= aimTarget and not padMode() then freePointer() end
        aimTarget, aimIsPoint, aimUntil = target, isPoint == true, untilTime
        if target and not aimSub then
            aimSub = Ext.Entity.OnSystemPostUpdate("PickingHelper", function()
                local ok, err = pcall(writeAim)
                if not ok and h.aimError ~= tostring(err) then
                    h.aimError = tostring(err); Ext.Utils.PrintError("[combat] aim: " .. h.aimError)
                end
            end)
        elseif not target and aimSub then
            soft(Ext.Entity.Unsubscribe, aimSub); aimSub = nil
            soft(function() Ext.ClientUI.GetPickingHelper(1).TargetOverride = nil end)
        end
    end
    -- On the pad the game aims; only an entity aim left from the keyboard goes, never the
    -- stepped cursor's point below.
    function h.aim(entity)
        if not padMode() then setAim(entity, false, nil)
        elseif aimTarget and not aimIsPoint then setAim(nil, false, nil) end
    end
    -- The pad's stepped cursor in a fight (a11y-world, B + a stick flick): the hover names the
    -- point until it is taken back, so the game's own A acts there, as the click does for Enter
    -- on the keyboard and the hover does for B + X. Clearing leaves an entity aim alone.
    function h.aimPoint(point) if point or aimIsPoint then setAim(point, point ~= nil, nil) end end
    -- An area spell aimed where the keyboard's cursor rests: the hover names the point, as the
    -- mouse resting there would, so the game's preview (and its outline set) is for it. nil
    -- gives back only a point aimed this way. The pad's cursor is the game's own already.
    function h.aimArea(point)
        if padMode() then return false end
        if point then setAim({ point[1], point[2], point[3] }, true, nil); return true end
        if aimIsPoint then setAim(nil) end
        return true
    end
    -- The game's own move preview of a planned walk (a11y-combat's planSpot): on the keyboard the
    -- hover names the spot, as the mouse resting there would, and the game fills ActiveTask for
    -- the walk, its AoOWarning among it ("Provokes Attack of Opportunity" on the sighted
    -- player's cursor, CursorText.xaml). On the pad the game's cursor already stands at a planned
    -- spot. It does not for a way asked about in passing, let go once answered: with the stick on
    -- Gale the game previewed the walk onto Gale, not to where it ends beside, and the attack of
    -- opportunity on the way went unsaid (2027-01-01).
    -- Clearing takes back only this hover, never an aim set since.
    local walkAim
    function h.previewWalk(point, passing)
        if point and (passing or not padMode()) then
            walkAim = { point[1], point[2], point[3] }
            setAim(walkAim, true, nil)
        elseif not point then
            if walkAim and aimTarget == walkAim then setAim(nil) end
            walkAim = nil
        end
    end

    -- Using an action, and a move in a fight, is the player's left click (live 2026-11-20:
    -- installing the Spell task through ActAt left it ready and unused; an SDL mouse button event
    -- was ignored). The hover names the target through the override above; then the game's own
    -- event for the left button, Action1, is fired and a frame later released (fireOn below), so
    -- the game runs the cast or the walk itself and charges for it as for any click: the action,
    -- the cooldown, the movement. Osi.UseSpell, used here until 2026-12-08, charged nothing:
    -- Piercing Shot, once a short rest, went five times in one turn. The OS cursor does not move.
    -- One frame first lets a new aim reach the hover.
    local CLICK_HOLD = 1.0
    -- Diagnostic trace (the layer's log, channel combat-trace, file only): clicks and every combat
    -- log group as it appears or changes, with its depth and entry types, to see what an attack
    -- logs. Until 2026-12-09 combat-trace.txt kept the last 400 lines, so a long fight lost its
    -- start (2026-12-01: the party's death in a cave was read from what was left).
    function trace(line)
        if _G.Log then _G.Log.channel("combat-trace").line(line) end
    end
    h.trace = trace
    -- The game's own input on what the hover names: the aim override names the target (an
    -- entity, or a point when isPoint), and two frames later the game's event is fired through
    -- its own dispatch on the keyboard, or the pad button tapped on the pad, so the pad stays the
    -- pad. On the keyboard the event, from the mouse as its button is, is pressed and a frame
    -- later released, as a key's would be: an injected click or key is dropped while the keyboard
    -- and mouse belong to no player, as after the pad (read in the game's input code 2026-12-04:
    -- 5 of 6 clicks before the pad, 0 of 25 after, Shift+I 0 of 8). The fork fires the event with
    -- the raw input of the player's own binding of it (Action1: the left button). An event that
    -- cannot be dispatched (no mapping, no such event) says why; what the fork found is traced.
    -- An event the game's UI takes only from its own input (a binding on a widget) is instead
    -- a function run at that moment, returning whether it went and what it found.
    -- Where the game believes the OS pointer is when a click is fired (Ext.Graph.MouseOver): over
    -- its interface or the world, where, and on which element, named by the element and its
    -- nearest named ancestors. A click with the pointer resting on the interface goes there, not
    -- to the hovered target; every left click of one session went unanswered while the game's
    -- preview said yes, and nothing told where they went (2026-12-10).
    local function pointerState()
        if not (Ext.Graph and Ext.Graph.MouseOver) then return "pointer unknown in this extender build" end
        local m, why = Ext.Graph.MouseOver()
        if not m then return "pointer unknown: " .. tostring(why) end
        local names, el = {}, m.Element
        while el do
            local name = text(prop(el, "Name"))
            if #names == 0 or (name and name ~= "") then
                names[#names + 1] = tostring(soft(function() return el.Type end) or "?") .. (name and name ~= "" and (" " .. name) or "")
            end
            el = soft(function() return Ext.Graph.Parent(el) end)
        end
        return string.format("pointer over %s at %s,%s of %sx%s (view %.0f,%.0f, game cursor %.0f,%.0f)%s",
            m.OverUI and "the interface" or "the world", tostring(m.MouseX), tostring(m.MouseY),
            tostring(m.Width), tostring(m.Height), tonumber(m.ViewX) or -1, tonumber(m.ViewY) or -1,
            tonumber(m.CursorX) or -1, tonumber(m.CursorY) or -1,
            #names > 0 and (", on " .. table.concat(names, " < ")) or ", on no element")
    end
    -- Where the game's pointer is rested when it lies on the interface, as fractions of the
    -- window, tried in turn: open world in the upper middle first, clear of the screen's edges
    -- (they pan the camera) and of the game's panels (portraits left, minimap top right, turn
    -- order top centre, action bar below).
    local REST_SPOTS = { { 0.5, 0.3 }, { 0.35, 0.3 }, { 0.65, 0.3 }, { 0.5, 0.45 }, { 0.35, 0.45 }, { 0.65, 0.45 } }
    -- The game sends a click to its interface whenever its pointer lies there, and a keyboard
    -- player's pointer lies where it was last left: one session's clicks, walks and attacks alike,
    -- all went to the action bar's background under it (2026-12-10). So before a click the
    -- pointer is rested on open world (Ext.Input.RestCursor: the game's own pointer and its own
    -- mouse motion event; the OS pointer does not move), each spot looked at two frames later, and
    -- the click goes once the game finds no interface under it. With no free spot the click is not
    -- made, and that is said, as the refusal in place of the caller's own sentence when it waits
    -- for the outcome (fireOn's settled); an extender without RestCursor clicks as before. The first spot is
    -- taken at the key press itself (beginRest), so the two frames the hover needs before a click
    -- are also the rest's: a rested click is as quick as any other (the rest after them had
    -- added two frames, 2026-12-10).
    local function pointerCovered()
        local m = soft(function() return Ext.Graph.MouseOver() end)
        return m, m and m.OverUI and m.Element ~= nil
    end
    local function restNext(rest)
        rest.i = rest.i + 1
        local spot = REST_SPOTS[rest.i]
        if not spot then rest.full = true; return end
        rest.x, rest.y = (tonumber(rest.m.Width) or 0) * spot[1], (tonumber(rest.m.Height) or 0) * spot[2]
        local ok, moved, detail = pcall(Ext.Input.RestCursor, rest.x, rest.y)
        if ok and moved then rest.detail = detail else rest.refused = tostring(ok and detail or moved) end
    end
    -- nil when the pointer is not on the interface, or there is no RestCursor: click at once.
    local function beginRest(what)
        if not (Ext.Graph and Ext.Graph.MouseOver and Ext.Input and Ext.Input.RestCursor) then return nil end
        local m, covered = pointerCovered()
        if not covered then return nil end
        local rest = { what = what, m = m, before = soft(pointerState), i = 0 }
        restNext(rest)
        return rest
    end
    -- The same for a hover on the ground, which waits for no click: each spot is looked at two
    -- frames later, as there. With no free spot the hover stays, as before.
    local freeing
    function freePointer()
        if freeing then return end
        freeing = soft(function() return beginRest("hover") end)
        if not freeing then return end
        local function look()
            local _, still = pointerCovered()
            if still and not freeing.refused then restNext(freeing) end
            if still and not freeing.refused and not freeing.full then
                Ext.OnNextTick(function() Ext.OnNextTick(look) end)
                return
            end
            trace(string.format("hover rest %d: %s; before: %s", freeing.i, still and "still on the interface" or "free", tostring(freeing.before)))
            freeing = nil
        end
        Ext.OnNextTick(function() Ext.OnNextTick(look) end)
    end
    local function finishRest(rest, go, fail)
        if not rest then go(); return end
        -- The pointer lies on the interface (beginRest is only reached then): a click where it lies
        -- would press whatever button is under it, the action bar or End Turn.
        if rest.refused then
            trace(string.format("%s rest refused: %s; not clicking on the interface", rest.what, rest.refused))
            fail(h.translate("CombatPointerCovered", "The game's pointer lies on its interface, with no free spot to rest it"))
            return
        end
        if rest.full then
            trace(rest.what .. " rest: no free spot; " .. tostring(soft(pointerState)))
            fail(h.translate("CombatPointerCovered", "The game's pointer lies on its interface, with no free spot to rest it"))
            return
        end
        local _, still = pointerCovered()
        trace(string.format("%s rest %d at %.0f,%.0f (%s): %s; before: %s", rest.what, rest.i, rest.x, rest.y,
            tostring(rest.detail), tostring(soft(pointerState)), tostring(rest.before)))
        if not still then go(); return end
        restNext(rest)
        if rest.refused or rest.full then finishRest(rest, go, fail); return end
        -- The game works out what lies under it on its next frame.
        Ext.OnNextTick(function() Ext.OnNextTick(function() finishRest(rest, go, fail) end) end)
    end
    -- Whether the game took a click, from its own state (logged 2026-12-28 for a buff, an attack, Magic
    -- Missile's three picks and walks): the target stands in the cast's list two updates after the
    -- click, the task it became runs (IsExecuting) after three, 18 to 42 ms. One it refuses changes
    -- nothing at all (a Fire Bolt out of reach, 60 updates). Nil when the character cannot be read.
    local function clickSigns()
        local _, _, me = selected()
        local controller = me and soft(function() return me.ClientCharacter.InputController end)
        if not controller then return nil end
        local running = soft(function() return controller.RunningTask end)
        return { targets = soft(function() return #me.SpellCastIsCasting.Cast.ClientSpellCastTargeting.Targets end) or 0,
            running = running ~= nil and tostring(soft(function() return running.Flags end)):find("IsExecuting", 1, true) ~= nil,
            new = running ~= nil and soft(function() return controller.IsNewTaskStarted end) == true }
    end
    -- done(true, nil, true) once it did, done(false, nil, true) when it has not by TAKEN_UPDATES, five
    -- times what the slowest took. A sign that comes after that, within TAKEN_LATE seconds, is told all
    -- the same. A newer order, a cancel or another character ends the watch: a walk's task, or that
    -- of a companion on the way, was taken for the refused attack's (review, 2026-12-28).
    local TAKEN_UPDATES, TAKEN_LATE = 15, 1
    local clicks = 0
    local function awaitTaken(what, before, done)
        clicks = clicks + 1
        local mine, n, from, told, who = clicks, 0, h.time(), false, select(4, selected())
        local function look()
            if mine ~= clicks or select(4, selected()) ~= who then return end
            n = n + 1
            local s = clickSigns()
            if not s then if not told then done(true) end return end
            if s.targets > before.targets or s.new or s.running and not before.running then
                trace(string.format("%s taken after %d updates, %.3f s", what, n, h.time() - from))
                done(true, nil, true)
                return
            end
            if not told and n >= TAKEN_UPDATES then
                told = true
                trace(string.format("%s not taken after %d updates, %.3f s", what, n, h.time() - from))
                done(false, nil, true)
            end
            if told and h.time() - from >= TAKEN_LATE then return end
            Ext.OnNextTick(look)
        end
        Ext.OnNextTick(look)
    end
    -- settled(ok, reason, sure), when given, is called once the click has gone (true) or was not made
    -- (false and why), and the host says nothing of its own: the caller's sentence for the click
    -- waits for it, so "Attacking" is not said for a click never made (2026-12-10). A refusal
    -- returned at once (false, why) is not called back. For a click that uses something (what "click")
    -- it waits for the game's own sign that it was taken or not (awaitTaken, sure).
    local function fireOn(target, isPoint, event, padButton, what, settled)
        local pad = padMode()
        if pad and not (Ext.Graph and Ext.Graph.TapPad) then return false, "no pad tap in this extender build" end
        if not pad and not (Ext.Input and Ext.Input.FireInputEvent) then return false, "no input event in this extender build" end
        soft(function()
            local a, p = h.armed(), h.preview()
            trace(string.format("%s %s pad=%s armed=%s canExecute=%s info=%s", what, isPoint and "point" or entityName(target),
                tostring(pad), tostring(a and a.key), tostring(p and p.canExecute), table.concat(p and p.info or {}, " | ")))
        end)
        clicks = clicks + 1
        if aimTarget ~= target then setAim(target, isPoint, h.time() + CLICK_HOLD)
        elseif aimUntil then aimUntil = h.time() + CLICK_HOLD end
        clickHold = h.time() + CLICK_HOLD
        local rest = not pad and type(event) == "string" and beginRest(what) or nil
        Ext.OnNextTick(function()
            Ext.OnNextTick(function()
                if pad then
                    soft(function() return Ext.Graph.TapPad(_G.WorldKeys.padButtons[padButton]) end)
                    if settled then settled(true) end
                    return
                end
                if type(event) == "function" then
                    local ok, done, detail = pcall(event)
                    trace(what .. " " .. tostring(ok and detail or done))
                    if settled then settled(ok and done == true)
                    elseif not (ok and done) then h.speak(h.translate("InspectionUnavailable", "Inspection unavailable")) end
                    return
                end
                local function fire(pressed)
                    local pointer = pressed and soft(pointerState) or nil
                    local ok, sent, detail = pcall(Ext.Input.FireInputEvent, event, pressed)
                    if not (ok and sent) then
                        Ext.Utils.PrintError("[combat] " .. event .. " not dispatched: " .. tostring(ok and detail or sent))
                        return false
                    elseif pressed then trace(what .. " " .. event .. " " .. tostring(detail) .. "; " .. tostring(pointer)) end
                    return true
                end
                finishRest(rest, function()
                    -- The hover is held a full second from the click itself, whatever resting took.
                    clickHold = h.time() + CLICK_HOLD
                    if aimTarget == target and aimUntil then aimUntil = clickHold end
                    -- A press the game never got is no action: say the refusal, not "Attacking".
                    local before = what == "click" and settled and clickSigns() or nil
                    if not fire(true) then
                        local why = h.translate("CombatActionRefused", "The game refused the action")
                        if settled then settled(false, why) else h.speak(why) end
                        return
                    end
                    Ext.OnNextTick(function() fire(false) end)
                    if before then awaitTaken(what, before, settled)
                    elseif settled then settled(true) end
                end, function(why)
                    if settled then settled(false, why) else h.speak(why) end
                end)
            end)
        end)
        return true
    end
    -- A readied action used on the pad is the player's own A; the layer clicks for the keyboard.
    local function click(target, isPoint, settled)
        if padMode() then return false, h.translate("CombatPadUsesA", "On the pad, A uses the readied action") end
        return fireOn(target, isPoint, "Action1", "A", "click", settled)
    end
    -- The game's own menu for an entity (Examine, Talk, Pick up...): its ContextMenu event on the
    -- keyboard, X on the pad.
    -- In a fight the event goes only once the game has worked out what the hover names
    -- (h.hoverAnswer), as Enter's use does. Fired two frames after the hover it opened nothing: on
    -- 2026-12-28 a barrel's menu came at the third press, twice, when the hover of the press before
    -- still stood, and a bear's not at all the day before. An enemy is hovered as soon as the scanner
    -- lands on it, so there the first press mostly worked. Out of a fight two frames are enough.
    -- A second press meanwhile takes the first one's place: two events would open and shut it.
    local menuAsks = 0
    function h.contextMenu(entity)
        if not entity then return false end
        menuAsks = menuAsks + 1
        local _, _, me = selected()
        if padMode() or not (me and soft(function() return me.CombatParticipant.CombatHandle end)) then
            return fireOn(entity, false, "ContextMenu", "X", "menu")
        end
        local ask, from = menuAsks, h.time()
        h.hoverAnswer(entity, function(p)
            if ask ~= menuAsks then return end
            trace(string.format("menu hover %s after %.3f s", p and "answered" or "not answered", h.time() - from))
            fireOn(entity, false, "ContextMenu", "X", "menu")
        end, true)
        return true
    end
    -- The game's Examine for an entity, as its examine key ("Examine entity", UIPinTooltip) gives
    -- it: the cursor's card (CursorText.xaml) binds that key to ExamineInput, which runs
    -- ExamineCommand on what the hover names. A sighted player examines that way with an action
    -- readied, which the menu cannot do: its event cancels the aim (2026-12-10, Shift+I six
    -- times unanswered with an attack readied). The binding listens to the widget's own input,
    -- not the game's event dispatch: the event fired sixteen times that day was taken and did
    -- nothing. So the binding's own command runs natively (Ext.Graph.RunCommand), with its own
    -- boxed parameter, the hovered target's handle. The pad's own examine is its d-pad down on
    -- the game's target.
    local function examineInput()
        local card = h.findWidget("CursorText")
        if not card then return nil, "no cursor card" end
        local queue, head = { card }, 1
        while head <= #queue and head <= 4096 do
            local el = queue[head]; head = head + 1
            if el then
                if text(prop(el, "Name")) == "ExamineInput" then return el end
                for i = 1, (soft(function() return el.VisualChildrenCount end) or 0) do
                    queue[#queue + 1] = soft(function() return el:VisualChild(i) end)
                end
            end
        end
        return nil, "no ExamineInput on the cursor card"
    end
    local function runExamine()
        if not (Ext.Graph and Ext.Graph.RunCommand) then return false, "no RunCommand in this extender build" end
        local input, why = examineInput()
        if not input then return false, why end
        if prop(input, "IsEnabled") == false then return false, "not examinable" end
        local ok, done = pcall(Ext.Graph.RunCommand, input)
        return ok and done == true, ok and (done and "ExamineCommand run" or "ExamineCommand refused") or tostring(done)
    end
    -- The game's own menu for the entity offers Examine where the cursor card's key does not:
    -- over the character the player steers, the game turns that binding off ("control
    -- disabled", 2026-12-10, Gale and Wyll; Shift+I then Examine opened the sheet). The menu's
    -- rows are generated with no name, so its Examine row is known by the kind of action it runs
    -- (TargetActionType, which the game's own style tests; Examine is 22 in its table of names,
    -- bg3_dx11.exe 0x141581260). ActionId is only the row's number in this menu.
    local EXAMINE_ACTION = 22
    local MENU_WAIT = 2.0 -- the hover's answer in a fight (ANSWER_WAIT), then the menu
    -- The open menu of WorldContextMenu.xaml's WorldContextEntity, and its rows (MenuItems).
    local function worldMenuRows()
        local root = h.findWidget("WorldContextMenu")
        local queue, head, entity = { root }, 1, nil
        while not entity and head <= #queue and head <= 256 do
            local el = queue[head]; head = head + 1
            if el then
                if text(prop(el, "Name")) == "WorldContextEntity" then entity = el
                else
                    for i = 1, (soft(function() return el.VisualChildrenCount end) or 0) do
                        queue[#queue + 1] = soft(function() return el:VisualChild(i) end)
                    end
                end
            end
        end
        local menu = entity and prop(entity, "ContextMenu")
        if not menu or prop(menu, "IsOpen") ~= true then return nil end
        local rows
        queue, head, rows = { menu }, 1, {}
        while head <= #queue and head <= 4000 do
            local el = queue[head]; head = head + 1
            if el then
                if tostring(soft(function() return el.Type end) or ""):find("MenuItem", 1, true) then rows[#rows + 1] = el
                else
                    for i = 1, (soft(function() return el.VisualChildrenCount end) or 0) do
                        queue[#queue + 1] = soft(function() return el:VisualChild(i) end)
                    end
                end
            end
        end
        return rows, menu
    end
    local function examineThroughMenu(entity)
        local opened, why = h.contextMenu(entity)
        if not opened then return false, why end
        local deadline = h.time() + MENU_WAIT
        local function look()
            local rows, menu = worldMenuRows()
            if not rows or #rows == 0 then
                if h.time() < deadline then Ext.OnNextTick(look); return end
                trace("examine menu did not open")
                h.speak(h.translate("InspectionUnavailable", "Inspection unavailable"))
                return
            end
            local seen = {}
            for _, row in ipairs(rows) do
                local header = prop(row, "Header")
                local kind = prop(header, "TargetActionType")
                seen[#seen + 1] = string.format("%s=%s/%s", tostring(text(prop(header, "Header"))), tostring(prop(header, "ActionId")), tostring(kind))
                if kind == EXAMINE_ACTION and prop(row, "IsEnabled") ~= false then
                    local ok, done = pcall(_G.InventoryGraph.runMenuCommand, Ext.Graph, menu, row)
                    trace("examine through the menu: " .. table.concat(seen, ", ") .. "; run " .. tostring(ok and done))
                    if ok and done then return end
                end
            end
            trace("examine through the menu: no Examine row in " .. table.concat(seen, ", "))
            h.speak(h.translate("InspectionUnavailable", "Inspection unavailable"))
        end
        Ext.OnNextTick(look)
        return true
    end
    function h.examine(entity)
        if not entity then return false end
        if padMode() then return false, "the pad examines with the game's own d-pad down" end
        return fireOn(entity, false, runExamine, nil, "examine", function(ok)
            if ok then return end
            local started, why = examineThroughMenu(entity)
            if not started then
                trace("examine through the menu refused: " .. tostring(why))
                h.speak(h.translate("InspectionUnavailable", "Inspection unavailable"))
            end
        end)
    end
    -- Examine a fighter out of sight, as a sighted player does from the turn order: the pointer on a
    -- portrait makes that fighter the target (ShowGameobjectInTarget, TurnOrderLib.xaml MouseEnter), and
    -- the examine key takes that target (CursorText.xaml, CurrentRegularOrCombatTurnTarget), when the
    -- game lets it. False when the turn order shows no such fighter.
    local PORTRAIT_WAIT = 1
    function h.examinePortrait(id)
        if type(id) ~= "string" or padMode() then return false end
        local order, portrait = dc("Combatants"), nil
        for _, combatant in ipairs(list(order, "Combatants")) do
            local current = prop(combatant, "CurrentCombatant")
            if tostring(prop(current, "EntityUUID")) == id then portrait = current end
        end
        if not portrait or not run(order, "ShowGameobjectInTarget", portrait) then return false end
        setAim(nil)
        local from = h.time()
        local function finish(ok, why)
            trace(string.format("examine by the portrait: %s after %.3f s", tostring(why), h.time() - from))
            if not ok then h.speak(h.translate("InspectionUnavailable", "Inspection unavailable")) end
            -- The pointer leaves the portrait. What was read before is dead by now, so it is found anew.
            local now = dc("Combatants")
            for _, combatant in ipairs(list(now, "Combatants")) do
                local current = prop(combatant, "CurrentCombatant")
                if tostring(prop(current, "EntityUUID")) == id then run(now, "HideGameobjectInTarget", current) end
            end
        end
        local function look()
            local target = prop(currentPlayer(), "CurrentRegularOrCombatTurnTarget")
            if tostring(prop(target, "EntityUUID")) == id then
                local ok, why = runExamine()
                if ok or why ~= "not examinable" then finish(ok, why); return end
            end
            if h.time() - from >= PORTRAIT_WAIT then finish(false, target and "the game does not let it" or "never the target"); return end
            Ext.OnNextTick(look)
        end
        Ext.OnNextTick(look)
        return true
    end
    -- A short hover with nothing readied, so the game previews its default attack.
    function h.hover(entity) if entity and not padMode() then setAim(entity, false, h.time() + CLICK_HOLD + 0.5) end end
    -- The game's own answer for using what stands under that hover, for the world's Enter:
    -- done(preview) once the preview task names this very thing (each task under its own field)
    -- and neither its answer nor the HUD's copy changes any more; done(nil) when the game gives
    -- none within ANSWER_WAIT. Read a fixed 0.15 s after the hover until 2026-12-28, it could
    -- still be the last thing's.
    local ANSWER_WAIT = 1
    local NAMED_BY = { "Target", "Item", "HoverTarget", "TargetCharacter", "HoverCharacter", "PreviewListenTo", "HighlightTarget" }
    -- cast: the target of the cast the hover previews names it too. On an object the attack's task
    -- leaves its own field empty (h.previewMatches).
    function h.hoverAnswer(entity, done, cast)
        local want, from, last = uuidOf(entity), h.time(), nil
        h.hover(entity)
        local function look()
            if h.time() - from >= ANSWER_WAIT then done(nil); return end
            local _, _, me = selected()
            local task = me and soft(function() return me.ClientCharacter.InputController.PreviewTask end)
            local named = false
            for _, field in ipairs(task and want and NAMED_BY or {}) do
                if uuidOf(soft(function() return task[field] end)) == want then named = true; break end
            end
            if cast and not named and aimedAt({ entity = entity }) then named = true end
            local p = named and h.answerSettled() and h.preview() or nil
            local seen = p and tostring(p.canExecute) .. "|" .. table.concat(p.info or {}, "|") or nil
            if seen and seen == last then done(p); return end
            last = seen
            Ext.OnNextTick(look)
        end
        Ext.OnNextTick(look)
    end
    function h.useOn(entity, settled)
        if not entity then return false end
        return click(entity, false, settled)
    end
    function h.useAt(point, settled)
        if not point then return false end
        return click({ point[1], point[2], point[3] }, true, settled)
    end
    -- A move in a fight is the click on the ground with nothing readied, so the game walks its
    -- own route and charges the movement, difficult terrain and all; a readied action is
    -- cancelled first, as a sighted player's right click does, or the click would cast it there.
    -- On the pad it is A on the point, as the pad's own cursor walks. Until 2026-12-08 the server
    -- walked it (Osi.CharacterMoveToPosition) with the layer's own check of the movement left.
    -- done(ok, reason, noWay), when given, is told what came of it (noWay: the game found none there),
    -- and on the keyboard the game's own answer for the walk is waited for first: one it refuses is
    -- not clicked. Four walks were clicked under "Target point is not reachable" and said to be
    -- under way (2026-12-28). The answer is taken once the game has finished its search for this
    -- point (walkPreviewMatches); its other reasons are on the HUD, whose copy is current when it
    -- agrees with the task's own verdict. MOVE_ANSWER only ends a wait for an answer that never comes.
    local MOVE_ANSWER = 1
    local NOT_REACHABLE = "ha9156ca2g7912g462cgab60gda4ada5938ce"
    function h.moveTo(point, done)
        if type(point) ~= "table" then return false end
        if h.armed() then h.cancel() end
        local target = { point[1], point[2], point[3] }
        if not done or padMode() then return fireOn(target, true, "Action1", "A", "move", done) end
        local from, who = h.time(), select(4, selected())
        clicks = clicks + 1
        clickHold = from + MOVE_ANSWER + CLICK_HOLD
        setAim(target, true, clickHold)
        local function refuse(why, noWay)
            clickHold = nil
            if aimTarget == target then setAim(nil) end
            done(false, why, noWay)
        end
        local function click()
            local ok, why = fireOn(target, true, "Action1", "A", "move", done)
            if not ok then done(false, why) end
        end
        local function ask()
            -- Another character picked meanwhile is not sent there.
            if select(4, selected()) ~= who then refuse(""); return end
            -- Nor is a walk made once something else is aimed at: a newer order has taken its place,
            -- and has its own answer. Nothing is said of the old one ("").
            if aimTarget ~= target then done(false, ""); return end
            -- Within a tile: the goal asked for just before lies near.
            local match, kind, _, path = h.walkPreviewMatches(target, TILE)
            if match == nil then click(); return end
            local late = h.time() - from >= MOVE_ANSWER
            local p = match and h.answerSettled() and h.preview() or nil
            local current = p and (path.takes == nil or p.canExecute == path.takes)
            local noWay = match and path.reach == false
            if not (noWay or current or late) then Ext.OnNextTick(ask); return end
            trace(string.format("move answer to %.1f/%.1f/%.1f after %.3f s: finished=%s reach=%s takes=%s canExecute=%s info=%s path=%s limited=%s limit=%s task=%s",
                target[1], target[2], target[3], h.time() - from, tostring(match), tostring(path and path.reach), tostring(path and path.takes),
                tostring(p and p.canExecute), p and table.concat(p.info, ", ") or "-", tostring(path and path.distance),
                tostring(path and path.limited), tostring(path and path.limit), tostring(kind)))
            if noWay then refuse(h.translate(NOT_REACHABLE, "Target point is not reachable"), true)
            elseif p and p.canExecute ~= false then click()
            else
                local why = p and table.concat(p.info, ", ") or ""
                refuse(why ~= "" and why or nil)
            end
        end
        Ext.OnNextTick(ask)
        return true
    end
    function h.cancel() clicks = clicks + 1; return run(dc("HotBar"), "ActionCancelCommand", nil) end
    -- A readied action that takes several targets (Magic Missile's three darts) or spends a pool
    -- of hit points on them (Sleep's 24): { max, pool, chosen, names, left, canForce }, or nil
    -- when the game shows no readied slot. Seen live 2026-12-15 (probes/probe-multi.lua): the
    -- slot's MaxTargets and MaxTargetingHP (0 without a pool); the targets taken so far are the
    -- cast's own ClientSpellCastTargeting.Targets, one more after each click; the task's
    -- CanForceCast turns true with the first. The task's TargetValues and HPTargetValues count
    -- the hovered target in and keep a stale value off a target, so the pool left is the limit
    -- less the hit points of the targets taken.
    -- step: the cast's SpellTargetingState, 1 while a target is chosen and 2 once a spell with a
    -- second step has its first (Revivify's scroll, live 2026-12-15: the body became the one
    -- target's Target2, and the task's Info asked "Choose destination."). An item's slot gives
    -- no MaxTargets; it counts as one.
    -- throw: an item thrown from its own slot (Caustic Bulb, live 2026-12-17) is the game's
    -- Throw with the item already taken as what is thrown: step 2 from the start, its one
    -- target's TargetingType "Throw" and the item its Target2. What it then asks for may be a
    -- creature as well as a place.
    function h.targeting()
        local player, _, me = selected()
        local ui = prop(player, "UIData")
        local content = prop(prop(ui, "ActiveSlot"), "Content")
        if not content then return nil end
        local max = tonumber(prop(content, "MaxTargets")) or 1
        -- The slot counts for the spell's lowest level: Magic Missile at level 2 has four darts,
        -- was said with three, and the third was taken for the cast ("Nothing happened",
        -- 2026-12-27). A count the stats give as a formula stays the slot's.
        local id = tostring(prop(content, "PrototypeID") or "")
        local cast = id ~= "" and readiedCast(id)
        if cast and cast ~= id then
            max = tonumber((soft(function() return Ext.Stats.Get(cast).AmountOfTargets end))) or max
        end
        local pool = tonumber(prop(content, "MaxTargetingHP")) or 0
        local t = { max = max, pool = pool > 0 and pool or nil, chosen = 0, names = {},
            canForce = prop(prop(ui, "ActiveTask"), "CanForceCast") == true }
        local targeting = me and soft(function() return me.SpellCastIsCasting.Cast.ClientSpellCastTargeting end)
        t.step = targeting and tonumber((soft(function() return targeting.SpellTargetingState end))) or nil
        local targets = targeting and soft(function() return targeting.Targets end)
        local spent = 0
        for i = 1, soft(function() return #targets end) or 0 do
            local e = soft(function() return targets[i].Target end) or soft(function() return targets[i].Target2.Target end)
            if soft(function() return tostring(targets[i].TargetingType) end) == "Throw" then t.throw = true end
            t.chosen = i
            t.names[i] = e and soft(function() return _G.Nav.nameOf(e) end) or ""
            -- The brackets keep one value: soft gives none for a target without hit points,
            -- and tonumber() with no argument is an error, which stopped the whole reading.
            spent = spent + (e and tonumber((soft(function() return e.Health.Hp end))) or 0)
        end
        if t.pool then t.left = math.max(0, t.pool - spent) end
        return t
    end
    -- The cast is under way: its phase has left the preparing ones a readied action stays in
    -- (PrepareStart, PrepareUpdate while aiming; MovementUpdate once Magic Missile's third
    -- target was taken, live 2026-12-15).
    function h.casting()
        local _, _, me = selected()
        -- A cast with no phase to read is not one under way: tostring(nil) is "nil", no
        -- preparing phase.
        local phase = me and soft(function() return me.SpellCastIsCasting.Cast.ClientSpellCastState.CastPhase end)
        if phase == nil then return false end
        phase = tostring(phase)
        return phase ~= "" and not phase:find("^Prepare")
    end
    -- Casts with the targets taken so far, fewer than the action allows: the game's own
    -- "cast anyway" (the bar's ForceCastCommand).
    function h.forceCast() return run(dc("HotBar"), "ForceCastCommand", nil) end
    -- Readies an action from the keyboard bars as a click on its slot does (the bar's own
    -- UseSlotCommand, as the action bar on Tab runs it): the walk's own jump (a11y-world,
    -- autoJump). Live 2026-12-14: Projectile_Jump is the first slot of CommonHotBar. Nothing is
    -- readied when the character has no such slot or the game greys it out.
    function h.readyAction(spell)
        if padMode() then return false, "the pad readies with its own radial" end
        local model = dc("HotBar")
        local command = prop(model, "UseSlotCommand")
        local pcp = prop(prop(prop(model, "CurrentPlayer"), "SelectedCharacter"), "PlayerCharacterProperties")
        if not command or not pcp then return false, "no action bar" end
        for _, bar in ipairs(list(pcp, "KeyboardHotBars")) do
            for _, slot in ipairs(list(bar, "SlotList")) do
                if tostring(prop(prop(slot, "Content"), "PrototypeID") or "") == spell then
                    if prop(slot, "CanUse") == false then return false, "greyed out" end
                    local ok, err = pcall(function() command:Execute(slot) end)
                    trace("ready " .. spell .. " from the bar: " .. tostring(ok or err))
                    return ok, not ok and tostring(err) or nil
                end
            end
        end
        return false, "not on the bar"
    end

    -- The combat log as plain lines (Data.CombatLog on the shared player view model).
    local function groupList() return prop(prop(prop(dc("Minimap"), "Data"), "CombatLog"), "EntryGroups") end
    local function groups() return list(prop(prop(dc("Minimap"), "Data"), "CombatLog"), "EntryGroups") end
    -- Entries whose text the game's own XAML builds from the entry itself, as its DataTemplate in
    -- MainUI Library/Tooltips.xaml does; their group carries no text. ls:VMStealthSpottedEntry
    -- (live 2026-12-06: Astarion spotted twice in the dead warriors' fight, both lines dropped):
    -- the clearly lit sentence; lightly obscured, the darkvision one; with a status or a passive,
    -- "due to" it. The template's triggers in its order, a later one winning.
    local function entryText(entry)
        if tostring(soft(function() return entry.Type end) or "") ~= "ls.VMStealthSpottedEntry" then return nil end
        local function p(name) return prop(entry, name) end
        local handle, third = "hef4a8757g53eag4970gbb6cga7b2da0c21fe", nil
        if tostring(p("ObscuredState") or "") == "LightlyObscured" then handle = "hec64a614gf5d4g42feg9790gae378a29395a" end
        if p("StatusParam") ~= nil then handle, third = "h9b3fc3a8gde15g4893gadd4gbd074ae2bd0f", p("StatusParam") end
        if p("PassiveParam") ~= nil then handle, third = "h9b3fc3a8gde15g4893gadd4gbd074ae2bd0f", p("PassiveParam") end
        return handle, { p("SpottedParam"), p("SpotterParam"), third }
    end
    local function render(group)
        local ctx = prop(group, "CtxTransText")
        local template = tostring(prop(ctx, "Text") or "")
        local params = list(ctx, "Params")
        if template == "" then
            local entries = list(group, "Entries")
            local own, ownParams
            if entries[1] then own, ownParams = entryText(entries[1]) end
            if own then template, params = own, ownParams end
        end
        if isHandle(template) then template = soft(function() return Ext.Loca.GetTranslatedString(template) end) or "" end
        if template == "" then return nil end
        local line = template:gsub("%[(%d+)%]", function(n)
            local p = params[tonumber(n)]
            return p and tostring(prop(p, "Text") or "") or ""
        end)
        -- A parameter the game leaves empty at the start leaves its separator behind (live
        -- 2026-12-06: the new round said as ". Kampfrunde 2"); no log line begins with one.
        line = unmarkup(line):gsub("%s+", " "):gsub("^[%s%.,;:]+", ""):gsub("%s+$", "")
        return line ~= "" and line or nil
    end
    -- An entry can appear before its text is filled in; it is retried for a few seconds.
    -- Entries are told apart by the object itself ("type (address)"), not by their place: the
    -- game inserts a late line under its attack, above lines it already showed (live
    -- 2026-12-04: a third damage line and the death came in above Astarion's remark; the
    -- remark, now last, was said again and the damage never).
    -- Every new entry is read, however many come at once (2026-12-06: Gale's Ice Knife on
    -- Haseid logged more than eight lines in one poll, Cefrey's death among them, and a cap of
    -- eight said none of them). The one batch not read is the game's refill of the whole log
    -- after a load: there no entry known before is left, every one is a new object, whether the
    -- log is refilled in place or shown empty first. Fewer entries than seen is no refill: a
    -- full log the game trims by more than it adds between two polls, whose new line (a death)
    -- the old place rule left unsaid.
    local logPending = {}
    local logKnown = {}
    local logEmptied = false
    local logSigs = {}
    -- Kept by entry, not by place: once the log is full every place shifts with each new line.
    -- Only the last twelve are traced, each once it has its text.
    local function traceLog(all, from)
        local sigs = {}
        for i = math.max(1, math.min(from or #all, #all - 11)), #all do
            local g = all[i]
            local id = tostring(g)
            local sig = logSigs[id]
            if sig == nil or sig == false and render(g) then
                local types = {}
                for _, e in ipairs(list(g, "Entries")) do types[#types + 1] = tostring(soft(function() return e.Type end) or "?") end
                local line = render(g)
                trace(string.format("#%d depth=%s entries=[%s] %s", i, tostring(prop(g, "ChildDepth")), table.concat(types, ","), tostring(line)))
                -- An entry without its text yet is traced again once it has it.
                sig = line ~= nil
            end
            sigs[id] = sig
        end
        logSigs = sigs
    end
    -- A poll that finds the log as it left it reads three things and stops: an entry added at
    -- the end, inserted above it or taken from the front of a full log changes the count, the
    -- first or the last entry. The whole log was copied every 0.2 s (2026-12-07, the d-pad
    -- lag). Every LOG_CHECK seconds it is read whole anyway, and an entry that came in under an
    -- unchanged count, first and last is traced and logged: that would mean the rule is wrong.
    local LOG_CHECK = 5
    local logShape, logCheckedAt = nil, -math.huge
    local function shape()
        local coll = groupList()
        if not coll then return nil end
        local n = soft(function() return #coll end) or 0
        return n .. "|" .. tostring(n > 0 and soft(function() return coll[1] end)) .. "|" .. tostring(n > 0 and soft(function() return coll[n] end)), n
    end
    function h.logSince(seen)
        if not widget("Minimap") then return nil end
        local now = h.time()
        local unchanged, n = shape()
        local checking = now - logCheckedAt >= LOG_CHECK
        if seen and unchanged and unchanged == logShape and next(logPending) == nil and not checking then return n, {}, {} end
        local all = groups()
        local known, index, added, first = {}, {}, {}, nil
        for i, g in ipairs(all) do
            local id = tostring(g)
            known[id], index[id] = true, i
            if not logKnown[id] then added[#added + 1] = id; first = first or i end
        end
        local rebuilt = #all > 0 and #added == #all and (next(logKnown) ~= nil or logEmptied)
        if #all == 0 then logEmptied = logEmptied or next(logKnown) ~= nil else logEmptied = false end
        if seen and checking and unchanged == logShape and #added > 0 and not rebuilt then
            local note = string.format("%d entries came in under an unchanged count, first and last entry", #added)
            trace(note); soft(function() Ext.Utils.PrintWarning("[combat] log: " .. note) end)
        end
        logKnown, logShape = known, unchanged
        if checking then logCheckedAt = now end
        -- The game's refill after a load is not traced line by line, only its last lines.
        if seen then soft(traceLog, all, not rebuilt and first or nil) end
        if not seen or rebuilt then
            logPending = {}
            if seen then trace(string.format("log rebuilt: %d entries taken as read, none said", #all)) end
        else
            for _, id in ipairs(added) do logPending[id] = logPending[id] or now end
        end
        local ready = {}
        for id, since in pairs(logPending) do
            local i = index[id]
            local line = i and render(all[i])
            if line then ready[#ready + 1] = { i, line }; logPending[id] = nil
            elseif not i or now - since > 3 then
                logPending[id] = nil
                trace(i and string.format("#%d dropped: no text after 3 s", i) or "an entry left the log before it had text")
            end
        end
        table.sort(ready, function(x, y) return x[1] < y[1] end)
        -- Each line with its entry types (ls.VMHitDamagedEntry, ls.VMRollFinishedEntry, ...),
        -- so a line can be told apart in any language.
        local fresh, kinds = {}, {}
        for _, r in ipairs(ready) do
            fresh[#fresh + 1] = r[2]
            local types = {}
            for _, e in ipairs(list(all[r[1]], "Entries")) do types[#types + 1] = tostring(soft(function() return e.Type end) or "") end
            kinds[#kinds + 1] = table.concat(types, ",")
        end
        return #all, fresh, kinds
    end
    -- The party the portraits show: PartyView.Characters on the selected character's
    -- PartyMember.Party (the four, in their order, live 2026-12-13). A companion waiting in camp
    -- holds PartyMember too, and in camp stands as near as the party. Without that view, the
    -- members within 40 m of the selected character. Nil with no selected character.
    local function partyMembers()
        local me = _G.Nav.me()
        local from = me and _G.Nav.positionOf(me)
        if not from then return nil end
        local members = soft(function()
            local out = {}
            for _, e in ipairs(me.PartyMember.Party.PartyView.Characters) do out[#out + 1] = e end
            return #out > 0 and out or nil
        end)
        if members then return members end
        members = {}
        for _, e in ipairs(soft(function() return Ext.Entity.GetAllEntitiesWithComponent("PartyMember") end) or {}) do
            local p = _G.Nav.positionOf(e)
            if p and math.sqrt((p[1] - from[1]) ^ 2 + (p[2] - from[2]) ^ 2 + (p[3] - from[3]) ^ 2) <= 40 then
                members[#members + 1] = e
            end
        end
        return members
    end
    -- The party with their health, for harm out of a fight (a11y-combat watchHealth).
    function h.party()
        local members = partyMembers()
        if not members then return nil end
        local out = {}
        for _, e in ipairs(members) do
            local id, hp = uuidOf(e), health(e)
            if id and hp then out[#out + 1] = { id = id, name = entityName(e), health = hp } end
        end
        return out
    end
    -- The party, with whether a level is waiting to be taken: the game's AvailableLevel above its
    -- EocLevel, the pair the level-up button follows (LevelUpAvailable, HotBar.xaml) and Trials
    -- of Tav restores when it locks experience (StoryBypass.lua).
    function h.levels()
        local members = partyMembers()
        if not members then return nil end
        local out = {}
        for _, e in ipairs(members) do
            local id = uuidOf(e)
            local level = soft(function() return e.EocLevel.Level end)
            local available = soft(function() return e.AvailableLevel.Level end)
            if id and type(level) == "number" and type(available) == "number" then
                out[#out + 1] = { id = id, name = entityName(e), ready = available > level, level = level }
            end
        end
        return out
    end
    -- The world layer (set by a11y-world-ui): stop its walk, place a named source, and whether
    -- the world HUD has the keys (not a dialogue or a menu).
    function h.danger(now) return h.world and h.world.danger and h.world.danger(now) or false end
    function h.whereIs(line) return h.world and h.world.whereIs and h.world.whereIs(line) or nil end
    function h.worldActive()
        local st = h.world and soft(h.world.status)
        return st ~= nil and st.active == true
    end
    function h.logLines()
        local out = {}
        local all = groups()
        for i = math.max(1, #all - 99), #all do local line = render(all[i]); if line then out[#out + 1] = line end end
        return out
    end

    function h.openHud()
        if not _G.CombatGraph or not widget("HotBar") then return false end
        _G.CombatGraph.open = true
        return true
    end

    -- For the action bar screen (a11y-graph-combat.lua).
    h.prop, h.list, h.text, h.dc, h.run, h.widget = prop, list, text, dc, run, widget
    return h
end

return M
