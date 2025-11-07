function gadget:GetInfo()
    return {
        name      = "Gantry Placement Helper",
        desc      = "Repositions and orients gantries using scored random base samples",
        author    = "Kevin + ChatGPT",
        date      = "2025-11-06",
        license   = "GPL",
        layer     = 0,
        enabled   = true,
    }
end

if not gadgetHandler:IsSyncedCode() then
    return
end

local spGetTeamStartPosition = Spring.GetTeamStartPosition
local spGetGroundHeight      = Spring.GetGroundHeight
local spTestBuildOrder       = Spring.TestBuildOrder
local spGiveOrderToUnit      = Spring.GiveOrderToUnit
local spEcho                 = Spring.Echo

local mapSizeX = Game.mapSizeX
local mapSizeZ = Game.mapSizeZ

-- Gantry unit names (ARM, CORE, Legion)
local GANTRY_NAMES = {
    "armshltx",
    "armshltxuw",
    "corgant",
    "corgantuw",
    "leggant",
}

-- Nano names to probe ring buildability with
local NANO_DEF_NAMES = {
    "armnanotc",
    "cornanotc",
    "legnanotc",
}

local gantryDefIDs = {}
local nanoDefID    = nil

-- Config for sampling inside base
local NUM_SAMPLES   = 32         -- how many random spots to test
local SAMPLE_RADIUS = 1200       -- radius around team start, in elmos
local MIN_SCORE     = 1          -- require at least this many nano spots ok to override

-- Abstract nano ring (relative to gantry position), rotated per facing
local baseOffsets = {
    {dx =  80, dz =   0},
    {dx = -80, dz =   0},
    {dx =   0, dz =  80},
    {dx =   0, dz = -80},
    {dx =  80, dz =  80},
    {dx =  80, dz = -80},
    {dx = -80, dz =  80},
    {dx = -80, dz = -80},
}

local inReRoute = false  -- recursion guard

local function InitDefs()
    for _, name in ipairs(GANTRY_NAMES) do
        local ud = UnitDefNames[name]
        if ud then
            gantryDefIDs[ud.id] = true
        end
    end

    for _, name in ipairs(NANO_DEF_NAMES) do
        local ud = UnitDefNames[name]
        if ud then
            nanoDefID = ud.id
            break
        end
    end
end

-- Cardinal facing to map center: 0,1,2,3
local function GetCardinalFacingToMapCenter(x, z)
    local cx = mapSizeX * 0.5
    local cz = mapSizeZ * 0.5
    local dx = cx - x
    local dz = cz - z

    -- Spring convention: 0 = south (+z), 1 = east (+x), 2 = north (-z), 3 = west (-x)
    if math.abs(dx) > math.abs(dz) then
        return (dx > 0) and 1 or 3
    else
        return (dz > 0) and 0 or 2
    end
end

-- Rotate a (dx,dz) pair according to facing
-- Facing 0: identity
-- Facing 1: rotate 90 deg clockwise
-- Facing 2: rotate 180 deg
-- Facing 3: rotate 270 deg
local function RotateOffset(dx, dz, facing)
    if facing == 0 then
        return dx, dz
    elseif facing == 1 then
        return dz, -dx
    elseif facing == 2 then
        return -dx, -dz
    else -- 3
        return -dz, dx
    end
end

local function ScoreNanoRing(x, z, facing)
    if not nanoDefID then
        return 0, 0, 0
    end

    local ok      = 0
    local blocked = 0
    local total   = 0

    for _, off in ipairs(baseOffsets) do
        local rdx, rdz = RotateOffset(off.dx, off.dz, facing)
        local nx = x + rdx
        local nz = z + rdz
        local ny = spGetGroundHeight(nx, nz)

        local state = spTestBuildOrder(nanoDefID, nx, ny, nz, facing)
        total = total + 1
        if state == 2 then
            ok = ok + 1
        else
            blocked = blocked + 1
        end
    end

    return ok, blocked, total
end

local function ClampToMap(x, z)
    if x < 0 then x = 0 end
    if z < 0 then z = 0 end
    if x > mapSizeX then x = mapSizeX end
    if z > mapSizeZ then z = mapSizeZ end
    return x, z
end

local function PickBestSpot(buildDefID, teamID, origX, origZ)
    local sx, sy, sz = spGetTeamStartPosition(teamID)
    if not sx or sx <= 0 then
        sx, sz = origX, origZ
    end

    local desiredFacingAtStart = GetCardinalFacingToMapCenter(sx, sz)

    local bestX, bestY, bestZ  = nil, nil, nil
    local bestFacing           = nil
    local bestScore            = -1
    local bestDiff             = 4

    local function ConsiderSpot(px, pz)
        local py = spGetGroundHeight(px, pz)

        for facing = 0, 3 do
            local state = spTestBuildOrder(buildDefID, px, py, pz, facing)
            if state == 2 then
                local ok = ScoreNanoRing(px, pz, facing)
                local diff = math.abs(facing - desiredFacingAtStart)
                if diff > 2 then diff = 4 - diff end

                if ok > bestScore or (ok == bestScore and diff < bestDiff) then
                    bestScore  = ok
                    bestFacing = facing
                    bestDiff   = diff
                    bestX, bestY, bestZ = px, py, pz
                end
            end
        end
    end

    -- Original requested point
    ConsiderSpot(origX, origZ)

    -- Random samples around team start
    for i = 1, NUM_SAMPLES do
        local r  = SAMPLE_RADIUS * math.sqrt(math.random())
        local a  = math.random() * 2.0 * math.pi
        local px = sx + r * math.cos(a)
        local pz = sz + r * math.sin(a)
        px, pz   = ClampToMap(px, pz)
        ConsiderSpot(px, pz)
    end

    if bestScore >= MIN_SCORE and bestX and bestFacing ~= nil then
        return bestX, bestY, bestZ, bestFacing, bestScore
    end

    return nil
end

function gadget:Initialize()
    InitDefs()
    -- math.randomseed() is left to engine/startup, no os.* here
end

-- Intercept build commands and reroute gantry builds
function gadget:AllowCommand(unitID, unitDefID, teamID, cmdID, cmdParams, cmdOptions)
    -- Let internally injected orders through without touching them
    if inReRoute then
        return true
    end

    -- Only care about build commands: cmdID < 0, where -cmdID == unitDefID to build
    if cmdID >= 0 then
        return true
    end

    local buildDefID = -cmdID
    if not gantryDefIDs[buildDefID] then
        return true
    end

    if not cmdParams or (#cmdParams ~= 3 and #cmdParams ~= 4) then
        return true
    end

    local origX = cmdParams[1]
    local origY = cmdParams[2]
    local origZ = cmdParams[3]

    if not origX or not origZ then
        return true
    end

    local bestX, bestY, bestZ, bestFacing, bestScore =
        PickBestSpot(buildDefID, teamID, origX, origZ)

    if not bestX then
        spEcho(string.format(
            "[GANTRY] team %d: no better spot found for gantry, keeping original command",
            teamID
        ))
        return true
    end

    -- Issue our own command once, guarded to avoid recursion
    inReRoute = true
    spGiveOrderToUnit(unitID, cmdID, {bestX, bestY, bestZ, bestFacing}, cmdOptions or {})
    inReRoute = false

    spEcho(string.format(
        "[GANTRY] team %d: rerouted gantry build to (%.0f,%.0f) score=%d facing=%d",
        teamID, bestX, bestZ, bestScore, bestFacing
    ))

    -- Block the original command
    return false
end
