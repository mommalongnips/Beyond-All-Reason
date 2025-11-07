local gadget = gadget ---@type Gadget

function gadget:GetInfo()
	return {
		name    = 'AI Base No Collision',
		desc    = 'Disables unit collision for AI units when they are in their own base area',
		author  = 'Hard Improved AI Config',
		date    = 'December 2024',
		license = 'GNU GPL, v2 or later',
		layer   = 0,
		enabled = true
	}
end

----------------------------------------------------------------
-- Synced only
----------------------------------------------------------------
if not gadgetHandler:IsSyncedCode() then
	return false
end

local GetTeamInfo = Spring.GetTeamInfo
local GetTeamUnits = Spring.GetTeamUnits
local GetUnitPosition = Spring.GetUnitPosition
local GetUnitTeam = Spring.GetUnitTeam
local SetUnitBlocking = Spring.SetUnitBlocking
local GetUnitDefID = Spring.GetUnitDefID
local UnitDefs = UnitDefs

-- Base radius for collision disabling (in elmos)
-- Units within this distance from their base will have collision disabled
local BASE_COLLISION_RADIUS = 1200.0

-- Check interval (every N frames) to reduce performance impact
local CHECK_INTERVAL = 30  -- Check every second at 30 fps

-- Cache AI teams and their base positions
local aiTeams = {}
local aiBasePositions = {}  -- [teamID] = {x, y, z}
local unitsInBase = {}  -- [unitID] = true if unit is in base and collision disabled
local lastCheckFrame = 0

-- Initialize AI teams and find their base positions
function gadget:Initialize()
	-- Find all AI teams
	local teams = Spring.GetTeamList()
	for i = 1, #teams do
		local teamID = teams[i]
		local _, _, _, isAiTeam = GetTeamInfo(teamID, false)
		local isLuaAI = (Spring.GetTeamLuaAI(teamID) ~= nil)
		if isAiTeam or isLuaAI then
			aiTeams[teamID] = true
			
			-- Find base position by looking for commander or factories
			local units = GetTeamUnits(teamID)
			local basePos = nil
			
			-- Try to find commander first (most reliable base marker)
			for j = 1, #units do
				local unitID = units[j]
				local unitDefID = GetUnitDefID(unitID)
				if unitDefID and UnitDefs[unitDefID] then
					local unitDef = UnitDefs[unitDefID]
					-- Check if it's a commander
					if unitDef.customParams and unitDef.customParams.iscommander then
						local x, y, z = GetUnitPosition(unitID)
						if x then
							basePos = {x = x, y = y, z = z}
							break
						end
					end
				end
			end
			
			-- If no commander found, use first factory
			if not basePos then
				for j = 1, #units do
					local unitID = units[j]
					local unitDefID = GetUnitDefID(unitID)
					if unitDefID and UnitDefs[unitDefID] then
						local unitDef = UnitDefs[unitDefID]
						if unitDef.isFactory then
							local x, y, z = GetUnitPosition(unitID)
							if x then
								basePos = {x = x, y = y, z = z}
								break
							end
						end
					end
				end
			end
			
			-- Store base position
			if basePos then
				aiBasePositions[teamID] = basePos
			end
		end
	end
end

-- Update base positions periodically (commanders/factories can move)
local function UpdateBasePositions()
	-- Update base positions for AI teams
	for teamID, _ in pairs(aiTeams) do
		local units = GetTeamUnits(teamID)
		local basePos = nil
		
		-- Find commander or first factory
		for j = 1, #units do
			local unitID = units[j]
			local unitDefID = GetUnitDefID(unitID)
			if unitDefID and UnitDefs[unitDefID] then
				local unitDef = UnitDefs[unitDefID]
				if (unitDef.customParams and unitDef.customParams.iscommander) or unitDef.isFactory then
					local x, y, z = GetUnitPosition(unitID)
					if x then
						basePos = {x = x, y = y, z = z}
						if unitDef.customParams and unitDef.customParams.iscommander then
							break  -- Prefer commander position
						end
					end
				end
			end
		end
		
		if basePos then
			aiBasePositions[teamID] = basePos
		end
	end
end

-- Check if unit is in base and update collision accordingly
function gadget:UnitCreated(unitID, unitDefID, teamID)
	if not aiTeams[teamID] then
		return  -- Not an AI team
	end
	
	-- Check if unit is mobile (only mobile units need collision disabled)
	local unitDef = UnitDefs[unitDefID]
	if not unitDef or not unitDef.isMobile then
		return  -- Only affect mobile units
	end
	
	-- Check position immediately
	gadget:CheckUnitCollision(unitID, unitDefID, teamID)
end

-- Check unit collision status
function gadget:CheckUnitCollision(unitID, unitDefID, teamID)
	if not aiTeams[teamID] then
		return
	end
	
	local basePos = aiBasePositions[teamID]
	if not basePos then
		return  -- No base position found for this team
	end
	
	local x, y, z = GetUnitPosition(unitID)
	if not x then
		return
	end
	
	-- Calculate distance from base
	local dx = x - basePos.x
	local dz = z - basePos.z
	local distance = math.sqrt(dx * dx + dz * dz)
	
	local wasInBase = unitsInBase[unitID] == true
	
	if distance <= BASE_COLLISION_RADIUS then
		-- Unit is in base - disable collision
		if not wasInBase then
			-- Disable collision: SetUnitBlocking(unitID, blocking, crushable, collide, crushable, shootable)
			SetUnitBlocking(unitID, false, false, false, false, true)
			unitsInBase[unitID] = true
		end
	else
		-- Unit is outside base - enable collision
		if wasInBase then
			-- Re-enable collision
			local unitDef = UnitDefs[unitDefID]
			if unitDef then
				-- Restore default blocking behavior
				SetUnitBlocking(unitID, true, unitDef.crushable or false, true, unitDef.crushable or false, true)
			end
			unitsInBase[unitID] = nil
		end
	end
end

-- Periodically check all AI units
function gadget:GameFrame(frame)
	-- Update base positions every 10 seconds
	if frame % (CHECK_INTERVAL * 10) == 0 then
		UpdateBasePositions()
	end
	
	-- Check unit positions every second
	if frame % CHECK_INTERVAL ~= 0 then
		return
	end
	
	-- Check all AI units for collision status
	for teamID, _ in pairs(aiTeams) do
		local units = GetTeamUnits(teamID)
		for i = 1, #units do
			local unitID = units[i]
			local unitDefID = GetUnitDefID(unitID)
			if unitDefID then
				local unitDef = UnitDefs[unitDefID]
				if unitDef and unitDef.isMobile then
					gadget:CheckUnitCollision(unitID, unitDefID, teamID)
				end
			end
		end
	end
end

-- Clean up when unit is destroyed
function gadget:UnitDestroyed(unitID, unitDefID, teamID)
	unitsInBase[unitID] = nil
end

-- Handle unit transfers (if unit is shared)
function gadget:UnitTaken(unitID, unitDefID, oldTeamID, newTeamID)
	unitsInBase[unitID] = nil
	-- Re-check collision status for new team
	if aiTeams[newTeamID] then
		gadget:CheckUnitCollision(unitID, unitDefID, newTeamID)
	end
end

