-- What the reader tells of the view by itself: a camera far off the character, and the way back.
local root = assert(arg[1])
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
_P = function() end
local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
local now, spoken = 0, {}
-- An entity's place, and the camera's as the extender maps it (Transform.Transform.Translate).
local function at(x)
    return game.struct("TransformComponent", { Transform = game.struct("Transform", { Translate = game.raw({ x, 0, 0 }) }) })
end
local character = game.entity({ Transform = at(0), CombatParticipant = game.none })
local camera = game.entity({ Transform = at(12) })
local entities = { ClientControl = { character }, GameCameraBehavior = { camera } }
Ext = { IO = { LoadFile = function() return nil end, SaveFile = function() end },
    Utils = { MonotonicTime = function() return now end },
    Entity = { GetAllEntitiesWithComponent = function(kind)
        local out = {}
        for i, e in ipairs(entities[kind] or {}) do out[i] = game.hand(e) end
        return out
    end } }
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
Pad = { say = function(text) spoken[#spoken + 1] = text end }

-- The camera 12 m off, then left 40 m behind on a walk (the pad's logs, 2026-12-05 to 08).
local function warned(actor)
    WorldUI = { nav = { actor = actor } }
    local nav = assert(loadfile(root .. "/lua/a11y-nav.lua"))()
    spoken = {}
    camera.components.Transform = at(12); game.update(nav.cameraTick)
    check(#spoken == 0, "a camera at its usual distance is no news")
    camera.components.Transform = at(40); game.update(nav.cameraTick)
    local first = spoken[1]
    now = now + 31000; game.update(nav.cameraTick)
    return first, spoken[2]
end
local off, again = warned({ keyboard = false, cursorMode = false })
check(off == "Camera is far away, 40 m. Pressing the left stick twice brings the view back", "cursor mode off: " .. tostring(off))
check(again == "Camera is far away, 40 m", "the way back is said once: " .. tostring(again))
local on = warned({ keyboard = false, cursorMode = true })
check(on == "Camera is far away, 40 m. Pressing the left stick brings the view back and ends cursor mode", "cursor mode on: " .. tostring(on))
local keys = warned({ keyboard = true })
check(keys == "Camera is far away, 40 m", "the keyboard hears no stick: " .. tostring(keys))
print(string.format("%d camera reader checks passed", checks))
