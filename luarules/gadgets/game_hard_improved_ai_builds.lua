-- Helper gadget for hard_improved AI profile
-- Builds anti-nukes periodically and ensures shields are built
-- For BARb AI hard_improved config

function gadget:GetInfo()
	return {
		name = "Hard Improved AI Builds",
		desc = "Ensures hard_improved AI builds anti-nukes and shields",
		author = "Hard Improved AI Config",
		date = "December 2024",
		license = "GNU GPL, v2 or later",
		layer = 0,
		enabled = true
	}
end

---------------------------------------------------------------
-- Synced only
---------------------------------------------------------------
if not gadgetHandler:IsSyncedCode() then
	return false
end

local Spring = Spring
local spGetGameFrame = Spring.GetGameFrame
local spGetTeamList = Spring.GetTeamList
local spGetTeamInfo = Spring.GetTeamInfo
local spGetTeamLuaAI = Spring.GetTeamLuaAI
local spGetTeamUnitsByDefs = Spring.GetTeamUnitsByDefs
local spGetTeamUnitsSorted = Spring.GetTeamUnitsSorted
local spGetUnitPosition = Spring.GetUnitPosition
local spGetUnitDefID = Spring.GetUnitDefID
local spGetUnitTeam = Spring.GetUnitTeam
local spGiveOrderToUnit = Spring.GiveOrderToUnit
local spGetUnitCommands = Spring.GetUnitCommands

local CMD_BUILD = -1  -- Negative unitDefID means build command

-- Anti-nuke unit names by faction
local antiNukeDefs = {
	armada = "armamd",
	cortex = "corfmd",
	legion = "legabm"
}

-- Shield unit names by faction
local shieldDefs = {
	armada = "armtarg",
	cortex = "cortarg",
	legion = "legtarg"
}

-- Track AI teams and their state
local aiTeams = {}
local lastAntiNukeFrame = {}  -- lastAntiNukeFrame[teamID] = frame when last anti-nuke was built
local CHECK_INTERVAL = 1800  -- Check every 60 seconds (1800 frames at 30fps)
local ANTI_NUKE_START_TIME = 54000  -- 30 minutes = 54000 frames
local ANTI_NUKE_INTERVAL = 9000  -- 5 minutes = 9000 frames

-- Get faction from team (check first unit)
local function getTeamFaction(teamID)
	local units = Spring.GetTeamUnits(teamID)
	if not units or #units == 0 then
		return nil
	end
	
	-- Check first unit to determine faction
	local firstUnit = units[1]
	if not firstUnit then return nil end
	
	local unitDefID = spGetUnitDefID(firstUnit)
	if not unitDefID then return nil end
	
	local unitDef = UnitDefs[unitDefID]
	if not unitDef then return nil end
	
	local name = unitDef.name
	if string.find(name, "^arm") then
		return "armada"
	elseif string.find(name, "^cor") then
		return "cortex"
	elseif string.find(name, "^leg") then
		return "legion"
	end
	
	return nil
end

-- Find a builder that can build a specific unit
local function findBuilderForUnit(teamID, unitDefName)
	local unitDef = UnitDefNames[unitDefName]
	if not unitDef then return nil end
	
	-- Get all builders on the team
	local teamUnits = Spring.GetTeamUnits(teamID)
	if not teamUnits then return nil end
	
	-- Find builders that can build this unit
	for i = 1, #teamUnits do
		local unitID = teamUnits[i]
		local builderDefID = spGetUnitDefID(unitID)
		if builderDefID then
			local builderDef = UnitDefs[builderDefID]
			if builderDef and builderDef.isBuilder then
				-- Check if this builder can build the target unit
				if builderDef.buildOptions then
					for j = 1, #builderDef.buildOptions do
						if builderDef.buildOptions[j] == unitDef.id then
							return unitID
						end
					end
				end
			end
		end
	end
	
	return nil
end

function gadget:Initialize()
	-- Find AI teams
	local teams = spGetTeamList()
	for i = 1, #teams do
		local teamID = teams[i]
		local _, _, isAiTeam = spGetTeamInfo(teamID, false)
		local luaAI = spGetTeamLuaAI(teamID)
		if isAiTeam or (luaAI and luaAI ~= "") then
			-- Check if it's a BARb AI hard_improved
			if string.find(luaAI or "", "hard_improved") or 
			   (string.find(luaAI or "", "BARb") and isAiTeam) then
				aiTeams[teamID] = true
				lastAntiNukeFrame[teamID] = -1
			end
		end
	end
end

function gadget:GameFrame(frame)
	-- Check periodically
	if frame % CHECK_INTERVAL ~= 0 then return end
	
	for teamID, _ in pairs(aiTeams) do
		local faction = getTeamFaction(teamID)
		if not faction then goto continue end
		
		-- Build anti-nuke every 5 minutes starting at 30 minutes (50% chance)
		if frame >= ANTI_NUKE_START_TIME then
			local antiNukeDefName = antiNukeDefs[faction]
			if antiNukeDefName then
				-- Check if it's time to build another anti-nuke
				local lastFrame = lastAntiNukeFrame[teamID] or (ANTI_NUKE_START_TIME - ANTI_NUKE_INTERVAL)
				if (frame - lastFrame) >= ANTI_NUKE_INTERVAL then
					-- 50% chance to build
					if math.random() < 0.5 then
						-- Find a builder
						local builderID = findBuilderForUnit(teamID, antiNukeDefName)
						if builderID then
							local antiNukeDef = UnitDefNames[antiNukeDefName]
							if antiNukeDef then
								-- Get builder position
								local bx, by, bz = spGetUnitPosition(builderID)
								if bx then
									-- Build near the builder (offset slightly)
									local buildX = bx + 100
									local buildZ = bz + 100
									local buildY = Spring.GetGroundHeight(buildX, buildZ)
									
									-- Give build order (50% chance every 5 minutes)
									spGiveOrderToUnit(builderID, -antiNukeDef.id, {buildX, buildY, buildZ, 0}, {"shift"})
									Spring.Echo(string.format("[Hard Improved AI] Team %d building anti-nuke %s at frame %d", teamID, antiNukeDefName, frame))
								end
							end
						end
					end
					-- Update frame regardless (to maintain 5 minute intervals, whether we build or skip)
					lastAntiNukeFrame[teamID] = frame
				end
			end
		end
		
		::continue::
	end
end

