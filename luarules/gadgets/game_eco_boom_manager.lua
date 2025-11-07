function gadget:GetInfo()
    return {
        name      = "Eco Boom Manager",
        desc      = "Detect booming eco and donate to poorest ally",
        author    = "Kevin + ChatGPT",
        date      = "2025-11-05",
        license   = "GPL",
        layer     = 0,
        enabled   = true,
    }
end

if not gadgetHandler:IsSyncedCode() then
    return
end

local spGetTeamList       = Spring.GetTeamList
local spGetTeamInfo       = Spring.GetTeamInfo
local spGetTeamResources  = Spring.GetTeamResources
local spShareTeamResource = Spring.ShareTeamResource
local spEcho              = Spring.Echo

-- 30 seconds * 30 fps = 900 frames
local CHECK_PERIOD_FRAMES    = 900
local METAL_FULL_THRESHOLD   = 0.80
local ENERGY_FULL_THRESHOLD  = 0.85
local DONATE_METAL_FRACTION  = 0.50
local DONATE_ENERGY_FRACTION = 0.50
local MIN_INCOME_TO_DONATE   = 5

-- [allyTeamID] = {teamID1, teamID2, ...}
local allyTeams = {}

local function BuildAllyTeamMap()
    allyTeams = {}
    local allTeams = spGetTeamList()
    for _, teamID in ipairs(allTeams) do
        local _, _, _, allyTeamID, _, _, _, isDead = spGetTeamInfo(teamID)
        if not isDead then
            local bucket = allyTeams[allyTeamID]
            if not bucket then
                bucket = {}
                allyTeams[allyTeamID] = bucket
            end
            bucket[#bucket + 1] = teamID
        end
    end

    -- Debug: show ally mapping once at init / game start / team died
    for allyTeamID, teams in pairs(allyTeams) do
        local ids = {}
        for _, t in ipairs(teams) do
            ids[#ids + 1] = tostring(t)
        end
        spEcho(string.format(
            "[ECO DONATE] allyTeam %d teams: %s",
            allyTeamID,
            table.concat(ids, ",")
        ))
    end
end

local function IsEcoBooming(teamID)
    local curM, storM, pullM, incM = spGetTeamResources(teamID, "metal")
    local curE, storE, pullE, incE = spGetTeamResources(teamID, "energy")
    if not curM or not storM or storM <= 0 or not curE or not storE or storE <= 0 then
        return false, 0, 0, 0, 0, 0, 0
    end

    local mRatio = curM / storM
    local eRatio = curE / storE

    local metalFull   = mRatio >= METAL_FULL_THRESHOLD
    local energyFull  = eRatio >= ENERGY_FULL_THRESHOLD
    local energyStall = (incE < pullE) and (curE < storE * 0.50)

    local booming =
        metalFull and
        energyFull and
        not energyStall and
        incM >= MIN_INCOME_TO_DONATE

    return booming, curM, storM, incM, curE, storE, incE
end

local function FindPoorestAlly(teamList, myTeam)
    local poorestTeam  = nil
    local lowestIncome = math.huge

    for _, teamID in ipairs(teamList) do
        if teamID ~= myTeam then
            local _, _, _, incM = spGetTeamResources(teamID, "metal")
            if incM and incM < lowestIncome then
                lowestIncome = incM
                poorestTeam  = teamID
            end
        end
    end

    return poorestTeam, lowestIncome
end

local function TryDonate(teamID, allyTeamList)
    if #allyTeamList <= 1 then
        -- No allies to donate to
        return
    end

    local booming, curM, storM, incM, curE, storE, incE =
        IsEcoBooming(teamID)
    if not booming then
        return
    end

    local poorest, lowestIncome = FindPoorestAlly(allyTeamList, teamID)
    if not poorest then
        spEcho(string.format(
            "[ECO DONATE] team %d booming but no valid poorest ally found",
            teamID
        ))
        return
    end

    if lowestIncome >= incM then
        spEcho(string.format(
            "[ECO DONATE] team %d booming but poorest ally %d has income >= ours (myInc=%.1f, theirInc=%.1f), skipping",
            teamID, poorest, incM or 0, lowestIncome or 0
        ))
        return
    end

    local excessM = curM - storM * METAL_FULL_THRESHOLD
    local excessE = curE - storE * ENERGY_FULL_THRESHOLD

    local donatedM = 0
    local donatedE = 0

    if excessM > 0 then
        local sendM = excessM * DONATE_METAL_FRACTION
        if sendM > 0 then
            spShareTeamResource(teamID, poorest, "metal", sendM)
            donatedM = sendM
        end
    end

    if excessE > 0 then
        local sendE = excessE * DONATE_ENERGY_FRACTION
        if sendE > 0 then
            spShareTeamResource(teamID, poorest, "energy", sendE)
            donatedE = sendE
        end
    end

    if donatedM > 0 or donatedE > 0 then
        spEcho(string.format(
            "[ECO DONATE] team %d -> team %d metal=%.1f energy=%.1f (myInc=%.1f theirInc=%.1f)",
            teamID, poorest, donatedM, donatedE, incM or 0, lowestIncome or 0
        ))
    else
        spEcho(string.format(
            "[ECO DONATE] team %d booming but no excess to donate (curM=%.1f storM=%.1f curE=%.1f storE=%.1f)",
            teamID, curM or 0, storM or 0, curE or 0, storE or 0
        ))
    end
end

function gadget:Initialize()
    BuildAllyTeamMap()
end

function gadget:GameStart()
    BuildAllyTeamMap()
end

function gadget:TeamDied(teamID)
    BuildAllyTeamMap()
end

function gadget:GameFrame(frame)
    if frame % CHECK_PERIOD_FRAMES ~= 0 then
        return
    end

    for _, teams in pairs(allyTeams) do
        for _, teamID in ipairs(teams) do
            TryDonate(teamID, teams)
        end
    end
end
