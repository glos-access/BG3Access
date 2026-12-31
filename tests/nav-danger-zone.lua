-- What the reader tells of the minimap's red glow: once on entering a danger zone, once on leaving it.
local root = assert(arg[1])
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
_P = function() end
local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
local spoken = {}
Ext = { IO = { LoadFile = function() return nil end, SaveFile = function() end }, Utils = { MonotonicTime = function() return 0 end },
    Entity = { GetAllEntitiesWithComponent = function() return {} end } }
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
Pad = { say = function(text) spoken[#spoken + 1] = text end }

-- The danger zone, as Minimap.xaml binds it: CurrentPlayer.SelectedCharacter
-- .PlayerCharacterProperties.IsInDangerZone. The character carries its EntityUUID
-- (a11y-combat-host reads it there).
do
    local nav = assert(loadfile(root .. "/lua/a11y-nav.lua"))()
    local function companion(id)
        local properties = game.view("ls.VMPlayerCharacterProperties", { IsInDangerZone = false })
        return game.view("ls.VMCharacter", { EntityUUID = id, PlayerCharacterProperties = properties }), properties
    end
    local tav, tavs = companion("tav")
    local gale, gales = companion("gale")
    local player = game.view("ls.VMPlayer", { SelectedCharacter = tav })
    local minimap = game.view("ls.UIWidget", { DataContext = game.view("ls.VMWidget", { CurrentPlayer = player }) })
    local function pass(visible)
        spoken = {}
        game.update(function()
            nav.dangerTick({ { name = "Overlay" }, { name = "Minimap", visible = visible, node = game.hand(minimap) } })
        end)
        return table.concat(spoken, "|")
    end
    check(pass() == "", "outside, nothing is said")
    tavs.props.IsInDangerZone = true
    check(pass() == "In a danger zone" and pass() == "", "entering is said once")
    check(pass(false) == "" and pass() == "", "a minimap away for a moment is no leaving")
    player.props.SelectedCharacter = gale
    check(pass() == "", "a companion outside, chosen: nobody has left")
    player.props.SelectedCharacter = tav
    check(pass() == "In a danger zone", "back to the one inside, the glow is back")
    gales.props.IsInDangerZone = true; player.props.SelectedCharacter = gale
    check(pass() == "", "a companion inside as well is no news")
    gales.props.IsInDangerZone = false
    check(pass() == "Out of the danger zone" and pass() == "", "leaving is said once")
    tavs.props.IsInDangerZone = true; player.props.SelectedCharacter = tav; pass()
    tavs.props.IsInDangerZone = nil
    check(pass() == "", "a mark that cannot be read is no leaving")
    player.props.SelectedCharacter = game.none
    check(pass() == "", "no character chosen, nothing is said")
end
print(string.format("%d danger zone checks passed", checks))
