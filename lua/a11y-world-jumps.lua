-- Jumps across gaps the game's routes cannot cross: its pathfinder plans ladders and portals,
-- never a free jump. GO Mods' BG3 Access found the case and the way to look for one
-- (Game/Jumps.lua, 2026-12-06: north of the Blighted Village windmill a 5 m gap was the only way
-- from the village to the Risen Road, and the game's Jump crossed it at once). The idea is
-- theirs, the code is this project's own (docs/ideas-from-go-mods.md, 2).
--
-- Theirs lists every gap around the character. Ours is part of the walk: asked only when the
-- route to a target fails, it looks for the jump that opens the way to that target.
--
-- Search: the walkable ground the character can walk to, flooded in cell-sized steps out to
-- `radius`; from each cell at its edge, ground `gapMin`..`gapMax` metres out in `dirs`
-- directions, at most `up` higher or `drop` lower, with a real hole on the way (no ground near
-- the takeoff's height, not a wall) and outside the flooded ground. Landings nearer the target
-- than their takeoff are grouped (`group` m) and tried cheapest first: walk to the takeoff,
-- the jump, and the straight line on from the landing. A jump is kept when the game routes from
-- its landing to the target, and to its takeoff from the character, and nothing solid stands
-- between takeoff and landing (grid.wall). The game's own preview of the Jump decides at the
-- edge whether the character can make it.
--
-- The grid knows floors, not walls: a wall's top far above the takeoff reads as no ground near
-- its height, a hole. On 2026-12-13 the walk sent the player to a 3 m "gap" in the Blighted
-- Village whose far side stood behind a rock face 0.64 m from the takeoff, higher than 3 m; the
-- game's preview said "Path is interrupted!" and four clicks did nothing. The game's physics ray
-- along the jump found that face at once (M.wallAcross), so a landing behind one is dropped.
--
-- Game queries are injected, as in a11y-world-radar.lua:
--   grid.heights(x,z)   -> floor heights in that column, or nil
--   grid.blocked(x,y,z) -> true where the tile at that height bars walking (WalkBlock and kin)
--   nav.from(point,goal) -> the game's route from a point to the goal, {reached=true,...} or nil
--   nav.to(point)       -> the game's route from the character to a point, {reached=true,...}
--   nav.exhausted()     -> optional: true once the search's time is spent
--   grid.wall(from,to)  -> optional: true where something solid stands between the two points
--   grid.hazard(x,y,z)  -> optional: true where the ground at that height is a dangerous surface
--
-- The wall radar (a11y-world-radar) asks the same question at an edge or a hazard it sounds:
-- M.landingAcross is the one gap test both use.
local M={}
-- Tile flags that bar a takeoff or a landing.
M.BLOCK={WalkBlock=true,SlopeBlock=true,WalkBlockItem=true}
M.defaults={
    cell=1,        -- flood step, metres
    radius=20,     -- how far round the character the edge is looked for
    maxCells=1600, -- the flood stops here (a 20 m circle is about 1260 cells)
    step=1.0,      -- height a walk climbs or drops between two cells
    gapMin=2, gapMax=6,
    up=0.8,        -- the Jump's TargetCeiling: how much higher it may land
    drop=4,        -- no lower than this: a longer fall hurts
    hole=1.5,      -- ground within this of the takeoff's height is no hole
    dirs=16,
    group=3,       -- landings this near count as one
    tries=8,       -- landings checked with the game's routes
    walls=24,      -- physics rays asked for walls in one search; one each costs a ray
    wallSame=1,    -- a jump whose takeoff and landing both lie this near a walled one is walled too
}

-- Which of the game's physics hits on a ray from `from` (RaycastAll: positions and normals, in
-- no order) is a wall, and how far out: the nearest whose face stands upright (a floor or a
-- slope underfoot is no wall), past the ray's own start. A ray that starts inside a shape hits
-- it right there, facing back along the ray, wherever the start is put (the 2026-12-13 probe:
-- at 0.0, 0.3 and 0.6 m along, at every height); that is no wall either.
M.WALL_UPRIGHT=0.7
M.WALL_START=0.05
function M.wallAcross(hits,from)
    local best
    for _,hit in ipairs(hits or {}) do
        local p,n=hit.position,hit.normal
        local d=math.sqrt((p[1]-from[1])^2+(p[3]-from[3])^2)
        if d>M.WALL_START and math.abs(n[2])<M.WALL_UPRIGHT and (not best or d<best) then best=d end
    end
    return best
end

local function distance(a,b) return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2+(a[3]-b[3])^2) end
local function flat(a,b) return math.sqrt((a[1]-b[1])^2+(a[3]-b[3])^2) end

-- The floor height in a column nearest y within `within`, unless the tile there bars walking
-- (any: a wall or a crate at that height is no hole either).
local function floorNear(grid,x,z,y,within,any)
    local best
    for _,h in ipairs(grid.heights(x,z) or {}) do
        local d=math.abs(h-y)
        if d<=within and (not best or d<math.abs(best-y)) and (any or not grid.blocked(x,h,z)) then best=h end
    end
    return best
end

-- The ground across a gap from `takeoff` along (sx,sz), a unit direction: the nearest column
-- `gapMin`..`gapMax` metres out, every whole metre, that `outside` (optional) lets through and
-- that has unblocked ground at most `up` higher and `drop` lower; of several floors there, the
-- highest. Returns the landing {x,y,z}, the gap in metres, whether a real hole lies between
-- (no ground at all, blocked or not, within `hole` of the takeoff's height: a wall is no gap),
-- and, when the grid knows hazards, whether all between is hazard ground or hole with some
-- hazard: a burning patch to jump over. The first column with such ground answers, hole or not;
-- nil when none does. A landing on hazard ground is the caller's to bar, through grid.blocked.
function M.landingAcross(grid,takeoff,sx,sz,o,outside)
    local tx,ty,tz=takeoff[1],takeoff[2],takeoff[3]
    for gap=o.gapMin,o.gapMax do
        local x,z=tx+sx*gap,tz+sz*gap
        if not outside or outside(x,z) then
            local land
            for _,h in ipairs(grid.heights(x,z) or {}) do
                local dy=h-ty
                if dy<=o.up and -dy<=o.drop and not grid.blocked(x,h,z) and (not land or h>land) then land=h end
            end
            if land then
                local hole,over,burning=false,grid.hazard~=nil,false
                for t=1,gap-1 do
                    local bx,bz=tx+sx*t,tz+sz*t
                    local floor=floorNear(grid,bx,bz,ty,o.hole,true)
                    if not floor then hole=true
                    elseif over and grid.hazard(bx,floor,bz) then burning=true
                    else over=false end
                end
                return {x,land,z},gap,hole,over and burning
            end
        end
    end
end

-- The ground the character walks to: cells keyed "i,j" from the character's own cell, with
-- their height and how many steps away.
function M.flood(grid,from,o)
    local cells,queue={},{}
    local y0=floorNear(grid,from[1],from[3],from[2],o.step) or from[2]
    cells["0,0"]={i=0,j=0,x=from[1],y=y0,z=from[3],steps=0}
    queue[1]=cells["0,0"]
    local head,count=1,1
    local reach=o.radius/o.cell
    while head<=#queue and count<o.maxCells do
        local c=queue[head]; head=head+1
        for di=-1,1 do for dj=-1,1 do
            if di~=0 or dj~=0 then
                local i,j=c.i+di,c.j+dj
                local key=i..","..j
                if not cells[key] and i*i+j*j<=reach*reach then
                    local x,z=from[1]+i*o.cell,from[3]+j*o.cell
                    local y=floorNear(grid,x,z,c.y,o.step)
                    if y then
                        local n={i=i,j=j,x=x,y=y,z=z,steps=c.steps+1}
                        cells[key]=n; queue[#queue+1]=n; count=count+1
                    end
                end
            end
        end end
    end
    return cells
end

function M.find(grid,nav,from,goal,options)
    local o={}
    for k,v in pairs(M.defaults) do o[k]=v end
    for k,v in pairs(options or {}) do o[k]=v end
    local cells=M.flood(grid,from,o)
    local function outside(x,z)
        local i=math.floor((x-from[1])/o.cell+0.5); local j=math.floor((z-from[3])/o.cell+0.5)
        return cells[i..","..j]==nil
    end
    local found={}
    for _,c in pairs(cells) do
        local edge=false
        for di=-1,1 do for dj=-1,1 do
            if not cells[(c.i+di)..","..(c.j+dj)] then edge=true end
        end end
        local here={c.x,c.y,c.z}
        if edge and flat(here,goal)>o.gapMin then
            for k=0,o.dirs-1 do
                local a=2*math.pi*k/o.dirs
                local landing,gap,hole=M.landingAcross(grid,here,math.cos(a),math.sin(a),o,outside)
                if landing and hole and flat(landing,goal)<flat(here,goal) then
                    found[#found+1]={takeoff=here,landing=landing,gap=gap,dy=landing[2]-c.y,
                        score=c.steps*o.cell+gap+distance(landing,goal)}
                end
            end
        end
    end
    table.sort(found,function(a,b) if a.score~=b.score then return a.score<b.score end return a.gap<b.gap end)
    local kept,tried,walled,rays,walls={},0,0,0,{}
    for _,j in ipairs(found) do
        local near=false
        for _,k in ipairs(kept) do if distance(k.landing,j.landing)<o.group then near=true; break end end
        -- A landing behind a wall is no landing, and does not stand in for the ones near it. Each
        -- ray is a physics query: on a cliff or a cave rim every candidate can be walled (189 in
        -- one search, review of 2026-12-18), so the rays share the search's time and a cap, and
        -- a jump beside one already walled (takeoff and landing both within wallSame) is taken
        -- as walled without another ray.
        if not near and grid.wall then
            for _,w in ipairs(walls) do
                if distance(w.takeoff,j.takeoff)<o.wallSame and distance(w.landing,j.landing)<o.wallSame then
                    walled=walled+1; near=true; break
                end
            end
            if not near then
                if rays>=o.walls or (nav.exhausted and nav.exhausted()) then break end
                rays=rays+1
                if grid.wall(j.takeoff,j.landing) then walled=walled+1; near=true; walls[#walls+1]=j end
            end
        end
        if not near then
            kept[#kept+1]=j
            if tried>=o.tries or (nav.exhausted and nav.exhausted()) then break end
            tried=tried+1
            local after=nav.from(j.landing,goal)
            if after and after.reached then
                local walk=nav.to(j.takeoff)
                if walk and walk.reached then
                    j.after,j.walk,j.tried,j.walled=after,walk,tried,walled
                    return j,#found
                end
            end
        end
    end
    return nil,#found,tried,walled,rays
end

return M
