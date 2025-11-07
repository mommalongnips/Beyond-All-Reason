function gadget:GetInfo()
    return {
        name      = "Unit Stuck Manager",
        desc      = "Detects stuck AI ground units, logs and redirects them",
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

local spGetTeamInfo      = Spring.GetTeamInfo
local spGetUnitPosition  = Spring.GetUnitPosition
local spGetUnitDefID     = Spring.GetUnitDefID
local spGetGroundHeight  = Spring.GetGroundHeight
local spGetUnitCommands  = Spring.GetUnitCommands
local spGiveOrderToUnit  = Spring.GiveOrderToUnit
local spEcho             = Spring.Echo

local CMD_MOVE   = CMD.MOVE
local CMD_FIGHT  = CMD.FIGHT
local CMD_ATTACK = CMD.ATTACK
local CMD_PATROL = CMD.PATROL
local CMD_STOP   = CMD.STOP

local mapSizeX = Game.mapSizeX
local mapSizeZ = Game.mapSizeZ

-- How often we check, in frames
local CHECK_INTERVAL_FRAMES   = 30     -- ~1 second at 30 fps
local STUCK_TIME_FRAMES       = 240    -- ~8 seconds of not moving
local MOVED_EPSILON_SQ        = 400    -- 20 elmos squared
local MIN_TARGET_DIST_SQ      = 360000 -- 600 elmos squared
local REDIRECT_COOLDOWN       = 600    -- ~20 seconds between redirects for the same unit
local SIDESTEP_DIST           = 256    -- how far to sidestep around blockage

-- unitID -> data
local trackedUnits = {}

local function IsAIControlledTeam(teamID)
    local _, _, _, isAI = spGetTeamInfo(teamID)
    return isAI
end

local function IsTrackableUnit(unitDefID)
    local ud = UnitDefs[unitDefID]
    if not ud then
        return false
    end

    if ud.isFactory or ud.isBuilding then
        return false
    end
    if not ud.canMove then
        return false
    end
    if ud.canFly then
        return false
    end

    return true
end

local function ClampToMap(x, z)
    if x < 0 then x = 0 end
    if z < 0 then z = 0 end
    if x > mapSizeX then x = mapSizeX end
    if z > mapSizeZ then z = mapSizeZ end
    return x, z
end

local function GetCommandTargetXZ(cmd)
    if not cmd or not cmd.params then
        return nil, nil
    end

    local p = cmd.params
    if #p >= 3 then
        return p[1], p[3]
    end

    return nil, nil
end

local function IsMoveTypeCmd(id)
    return (id == CMD_MOVE) or (id == CMD_FIGHT) or (id == CMD_PATROL) or (id == CMD_ATTACK)
end

local function RedirectUnit(unitID, udata, cmd, frame)
    local x, y, z = spGetUnitPosition(unitID)
    if not x then
        return
    end

    local tx, tz = GetCommandTargetXZ(cmd)
    if not tx or not tz then
        return
    end

    local dx = tx - x
    local dz = tz - z
    local distSq = dx * dx + dz * dz
    if distSq < MIN_TARGET_DIST_SQ then
        return
    end

    local dist = math.sqrt(distSq)
    if dist < 1e-3 then
        return
    end

    -- forward direction
    local fwdX = dx / dist
    local fwdZ = dz / dist

    -- perpendicular to forward (side step)
    local sideX = -fwdZ
    local sideZ =  fwdX

    local sidestep = SIDESTEP_DIST
    -- random left or right
    if math.random() < 0.5 then
        sidestep = -sidestep
    end

    local ix = x + sideX * sidestep
    local iz = z + sideZ * sidestep
    ix, iz = ClampToMap(ix, iz)
    local iy = spGetGroundHeight(ix, iz)

    local ty = spGetGroundHeight(tx, tz)

    local ud = UnitDefs[udata.defID]
    local uname = ud and ud.name or "unit"

    spEcho(string.format(
        "[STUCK] team %d %s(%d) stuck at (%.0f,%.0f), redirect via (%.0f,%.0f) to (%.0f,%.0f)",
        udata.teamID, uname, unitID, x, z, ix, iz, tx, tz
    ))

    -- clear current orders and insert sidestep + original goal
    spGiveOrderToUnit(unitID, CMD_STOP, {}, {})

    spGiveOrderToUnit(unitID, CMD_MOVE, {ix, iy, iz}, {})
    spGiveOrderToUnit(unitID, cmd.id, cmd.params, {"shift"})

    udata.stillFrames        = 0
    udata.lastX              = x
    udata.lastZ              = z
    udata.lastMoveFrame      = frame
    udata.nextRedirectFrame  = frame + REDIRECT_COOLDOWN
end

function gadget:UnitCreated(unitID, unitDefID, teamID)
    if not IsAIControlledTeam(teamID) then
        return
    end

    if not IsTrackableUnit(unitDefID) then
        return
    end

    local x, y, z = spGetUnitPosition(unitID)
    if not x then
        return
    end

    trackedUnits[unitID] = {
        teamID           = teamID,
        defID            = unitDefID,
        lastX            = x,
        lastZ            = z,
        stillFrames      = 0,
        lastMoveFrame    = 0,
        nextRedirectFrame = 0,
    }
end

function gadget:UnitDestroyed(unitID, unitDefID, teamID)
    trackedUnits[unitID] = nil
end

function gadget:GameFrame(frame)
    if (frame % CHECK_INTERVAL_FRAMES) ~= 0 then
        return
    end

    for unitID, udata in pairs(trackedUnits) do
        local x, y, z = spGetUnitPosition(unitID)
        if not x then
            -- unit might be dead or out of world
            trackedUnits[unitID] = nil
        else
            local dx = x - udata.lastX
            local dz = z - udata.lastZ
            local movedSq = dx * dx + dz * dz

            local cmds = spGetUnitCommands(unitID, 1)
            local cmd = cmds and cmds[1]

            local moving = false
            if cmd and IsMoveTypeCmd(cmd.id) then
                moving = true
            end

            if movedSq > MOVED_EPSILON_SQ then
                udata.lastX       = x
                udata.lastZ       = z
                udata.stillFrames = 0
                udata.lastMoveFrame = frame
            else
                if moving then
                    udata.stillFrames = udata.stillFrames + CHECK_INTERVAL_FRAMES
                else
                    udata.stillFrames = 0
                end
            end

            if moving
                and udata.stillFrames >= STUCK_TIME_FRAMES
                and frame >= udata.nextRedirectFrame
            then
                RedirectUnit(unitID, udata, cmd, frame)
            end
        end
    end
end
