function gadget:GetInfo()
    return {
        name      = "Eco Boom Manager",
        desc      = "Detect booming eco and donate to poorest ally",
        author    = "chatgpt",
        date      = "2025-11-05",
        license   = "GPL",
        layer     = 0,
        enabled   = true,
    }
end

if not gadgetHandler:IsSyncedCode() then
    return
end

local spGetGameFrame      = Spring.GetGameFrame
local spGetTeamList       = Spring.GetTeamList
local spGetTeamInfo       = Spring.GetTeamInfo
local spGetTeamResources  = Spring.GetTeamResources
local spShareTeamResource = Spring.ShareTeamResource

-- config
local CHECK_PERIOD_FRAMES    = 90      -- 3 seconds at 30 fps
local METAL_FULL_THRESHOLD   = 0.80
local ENERGY_FULL_THRESHOLD  = 0.85
local DONATE_METAL_FRACTION  = 0.50
local DONATE_ENERGY_FRACTION = 0.50
local MIN_INCOME_TO_DONATE   = 5

local allyTeams = {}  -- [allyTeamID] = {teamID1, teamID2, ...}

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
    local poorestTeam   = nil
    local lowestIncome  = math.huge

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
        return
    end

    local booming, curM, storM, incM, curE, storE =
        IsEcoBooming(teamID)
    if not booming then
        return
    end

    local poorest, lowestIncome = FindPoorestAlly(allyTeamList, teamID)
    if not poorest or lowestIncome >= incM then
        return
    end

    local excessM = curM - storM * METAL_FULL_THRESHOLD
    local excessE = curE - storE * ENERGY_FULL_THRESHOLD

    if excessM > 0 then
        local sendM = excessM * DONATE_METAL_FRACTION
        if sendM > 0 then
            spShareTeamResource(teamID, poorest, "metal", sendM)
        end
    end

    if excessE > 0 then
        local sendE = excessE * DONATE_ENERGY_FRACTION
        if sendE > 0 then
            spShareTeamResource(teamID, poorest, "energy", sendE)
        end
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
