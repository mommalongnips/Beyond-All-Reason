-- Improved nuke targeting for BARb AI hard_improved config
-- Calculates high-value targets and spreads nukes to avoid redundant targeting

function gadget:GetInfo()
	return {
		name = "Improved Nuke Targeting",
		desc = "Improves nuke targeting for hard_improved AI: calculates high-value targets and spreads nukes",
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
local spGetUnitDefID = Spring.GetUnitDefID
local spGetUnitTeam = Spring.GetUnitTeam
local spGetUnitPosition = Spring.GetUnitPosition
local spGetTeamInfo = Spring.GetTeamInfo
local spGetTeamLuaAI = Spring.GetTeamLuaAI
local spGetTeamList = Spring.GetTeamList
local spGetUnitsInSphere = Spring.GetUnitsInSphere
local spGetUnitsInRectangle = Spring.GetUnitsInRectangle
local spGetUnitAllyTeam = Spring.GetUnitAllyTeam
local spGetUnitHealth = Spring.GetUnitHealth
local spGetUnitResources = Spring.GetUnitResources
local spGiveOrderToUnit = Spring.GiveOrderToUnit
local spGetUnitCommands = Spring.GetUnitCommands
local spGetGameFrame = Spring.GetGameFrame
local spGetGameSeconds = Spring.GetGameSeconds
local spEcho = Spring.Echo

local CMD_ATTACK = CMD.ATTACK

-- Nuke silo unit names
local nukeSilos = {
	["armsilo"] = true,
	["corsilo"] = true,
	["legsilo"] = true,
}

-- Track AI teams using hard_improved
local aiTeams = {}
local nukeSilosByTeam = {}  -- nukeSilosByTeam[teamID] = {unitID1, unitID2, ...}
local recentTargets = {}  -- recentTargets[teamID] = {{x, z, frame}, ...}
local TARGET_COOLDOWN = 1800  -- Don't target same area within 30 seconds (1800 frames at 30fps)
local MIN_TARGET_DISTANCE = 800.0  -- Minimum distance between nuke targets

-- High-value target types (prioritize these)
local highValueTargets = {
	-- Factories
	["factory"] = true,
	["armshltx"] = true, ["corgant"] = true, ["leggant"] = true,  -- Experimental gantries
	["armalab"] = true, ["coralab"] = true, ["legalab"] = true,  -- T2 factories
	["armavp"] = true, ["coravp"] = true, ["legavp"] = true,
	["armaap"] = true, ["coraap"] = true, ["legaap"] = true,
	-- Energy
	["armfus"] = true, ["corfus"] = true, ["legfus"] = true,  -- Fusion reactors
	["armafus"] = true, ["corafus"] = true, ["legafus"] = true,  -- Advanced fusion
	-- Superweapons
	["armbrtha"] = true, ["corint"] = true, ["leglrpc"] = true,  -- T3 arty
	["armvulc"] = true, ["corbuzz"] = true, ["legstarfall"] = true,  -- Ragnarok
	["armemp"] = true, ["cortron"] = true, ["legperdition"] = true,  -- EMP
	["armsilo"] = true, ["corsilo"] = true, ["legsilo"] = true,  -- Nuke silos
	-- Defenses
	["armanni"] = true, ["cordoom"] = true,  -- Heavy statics
	["armguard"] = true, ["corpun"] = true,
	["armgate"] = true, ["corgate"] = true, ["legdeflector"] = true,  -- Shields
	["armamd"] = true, ["corfmd"] = true, ["legabm"] = true,  -- Anti-nukes
}

function gadget:Initialize()
	-- Find AI teams
	local teams = spGetTeamList()
	for i = 1, #teams do
		local teamID = teams[i]
		local _, _, isAiTeam = spGetTeamInfo(teamID, false)
		local luaAI = spGetTeamLuaAI(teamID)
		if isAiTeam or (luaAI and luaAI ~= "") then
			-- Check if it's a BARb AI (likely hard_improved)
			if string.find(luaAI or "", "BARb") or string.find(luaAI or "", "barb") or isAiTeam then
				aiTeams[teamID] = true
				nukeSilosByTeam[teamID] = {}
				recentTargets[teamID] = {}
			end
		end
	end
end

function gadget:UnitCreated(unitID, unitDefID, teamID, builderID)
	if not aiTeams[teamID] then return end
	
	local unitDef = UnitDefs[unitDefID]
	if not unitDef then return end
	
	if nukeSilos[unitDef.name] then
		if not nukeSilosByTeam[teamID] then
			nukeSilosByTeam[teamID] = {}
		end
		table.insert(nukeSilosByTeam[teamID], unitID)
	end
end

function gadget:UnitDestroyed(unitID, unitDefID, teamID)
	if not aiTeams[teamID] then return end
	
	-- Remove from tracking
	if nukeSilosByTeam[teamID] then
		for i = #nukeSilosByTeam[teamID], 1, -1 do
			if nukeSilosByTeam[teamID][i] == unitID then
				table.remove(nukeSilosByTeam[teamID], i)
				break
			end
		end
	end
end

-- Calculate target value for a position
local function calculateTargetValue(x, z, radius, teamID)
	local value = 0.0
	local unitCount = 0
	
	-- Get units in radius
	local units = spGetUnitsInSphere(x, 0, z, radius)
	if not units then return 0.0, 0 end
	
	local nukeAllyTeam = spGetUnitAllyTeam(nukeSilosByTeam[teamID] and nukeSilosByTeam[teamID][1] or -1)
	if not nukeAllyTeam then nukeAllyTeam = Spring.GetTeamAllyTeam(teamID) end
	
		for i = 1, #units do
			local uID = units[i]
			local uTeamID = spGetUnitTeam(uID)
			if uTeamID and uTeamID ~= teamID then
				local uAllyTeam = spGetUnitAllyTeam(uID)
				if uAllyTeam and uAllyTeam ~= nukeAllyTeam then
					local uDefID = spGetUnitDefID(uID)
					if uDefID then
						local uDef = UnitDefs[uDefID]
						if uDef then
							local unitValue = 1.0
					
					-- High-value targets get multiplier
					if highValueTargets[uDef.name] then
						unitValue = 5.0  -- Factories, superweapons, fusion reactors
					elseif uDef.isFactory then
						unitValue = 5.0
					elseif uDef.isBuilding then
						if uDef.energyMake > 100 or uDef.metalMake > 5 then
							unitValue = 3.0  -- Resource production
						else
							unitValue = 1.5  -- Other buildings
						end
					elseif uDef.isMobile then
						unitValue = 0.5  -- Mobile units (less valuable, but still count)
					end
					
							-- Add health factor (more valuable if it has more health)
							local health, maxHealth = spGetUnitHealth(uID)
							if health and maxHealth and maxHealth > 0 then
								unitValue = unitValue * (1.0 + (health / maxHealth) * 0.5)
							end
							
							value = value + unitValue
							unitCount = unitCount + 1
						end
					end
				end
			end
		end
	end
	
	return value, unitCount
end

-- Check if position is too close to recent targets
local function isTooCloseToRecentTargets(x, z, teamID)
	if not recentTargets[teamID] then return false end
	
	local currentFrame = spGetGameFrame()
	for i = #recentTargets[teamID], 1, -1 do
		local target = recentTargets[teamID][i]
		if currentFrame - target.frame > TARGET_COOLDOWN then
			-- Remove old targets
			table.remove(recentTargets[teamID], i)
		else
			-- Check distance
			local dx = x - target.x
			local dz = z - target.z
			local dist = math.sqrt(dx * dx + dz * dz)
			if dist < MIN_TARGET_DISTANCE then
				return true
			end
		end
	end
	
	return false
end

-- Find best nuke target
local function findBestNukeTarget(nukeUnitID, teamID)
	local nukeX, nukeY, nukeZ = spGetUnitPosition(nukeUnitID)
	if not nukeX then return nil end
	
	local bestX, bestZ, bestValue = nil, nil, 0.0
	local searchRadius = 3000.0  -- Search radius for targets (increased for better coverage)
	local gridSize = 300.0  -- Grid size for searching (smaller = more thorough)
	local nukeRadius = 512.0  -- Nuke blast radius
	
	-- Get map bounds
	local mapSizeX = Game.mapSizeX or 8192
	local mapSizeZ = Game.mapSizeZ or 8192
	
	-- Search grid around enemy territory
	local searchStartX = math.max(0, nukeX - searchRadius)
	local searchEndX = math.min(mapSizeX, nukeX + searchRadius)
	local searchStartZ = math.max(0, nukeZ - searchRadius)
	local searchEndZ = math.min(mapSizeZ, nukeZ + searchRadius)
	
	-- Sample points on grid
	for x = searchStartX, searchEndX, gridSize do
		for z = searchStartZ, searchEndZ, gridSize do
			-- Skip if too close to recent targets
			if not isTooCloseToRecentTargets(x, z, teamID) then
				local value, unitCount = calculateTargetValue(x, z, nukeRadius, teamID)
				
				-- Prefer targets with more units
				if unitCount > 0 then
					value = value * (1.0 + unitCount * 0.1)  -- Bonus for multiple units
				end
				
				if value > bestValue then
					bestValue = value
					bestX = x
					bestZ = z
				end
			end
		end
	end
	
	if bestX and bestZ then
		-- Record this target
		if not recentTargets[teamID] then
			recentTargets[teamID] = {}
		end
		table.insert(recentTargets[teamID], {
			x = bestX,
			z = bestZ,
			frame = spGetGameFrame()
		})
		
		return bestX, bestZ
	end
	
	return nil
end

-- Intercept attack commands for nuke silos
function gadget:AllowCommand(unitID, unitDefID, teamID, cmdID, cmdParams, cmdOptions)
	if not aiTeams[teamID] then return true end
	
	local unitDef = UnitDefs[unitDefID]
	if not unitDef or not nukeSilos[unitDef.name] then return true end
	
	-- Intercept ATTACK commands for nuke silos
	if cmdID == CMD_ATTACK and cmdParams and #cmdParams >= 3 then
		-- Check if this is a ground attack (position targeting)
		local targetX, targetY, targetZ = cmdParams[1], cmdParams[2], cmdParams[3]
		
		if targetX and targetZ then
			-- Check if we should improve this target
			local currentValue, _ = calculateTargetValue(targetX, targetZ, 512.0, teamID)
			
			-- Find better target
			local betterX, betterZ = findBestNukeTarget(unitID, teamID)
			
			if betterX and betterZ then
				local betterValue, _ = calculateTargetValue(betterX, betterZ, 512.0, teamID)
				
				-- Use better target if it's significantly better (20% improvement)
				if betterValue > currentValue * 1.2 then
					local groundY = Spring.GetGroundHeight(betterX, betterZ)
					spGiveOrderToUnit(unitID, CMD_ATTACK, {betterX, groundY, betterZ}, 0)
					spEcho(string.format("[Improved Nuke] Redirected nuke from (%.0f, %.0f) to better target (%.0f, %.0f) | Value: %.1f -> %.1f", 
						targetX, targetZ, betterX, betterZ, currentValue, betterValue))
					return false  -- Block original command
				elseif isTooCloseToRecentTargets(targetX, targetZ, teamID) then
					-- Target is too close to recent target, find alternative
					if betterX and betterZ then
						local groundY = Spring.GetGroundHeight(betterX, betterZ)
						spGiveOrderToUnit(unitID, CMD_ATTACK, {betterX, groundY, betterZ}, 0)
						spEcho(string.format("[Improved Nuke] Redirected nuke from (%.0f, %.0f) to avoid redundant target (%.0f, %.0f)", 
							targetX, targetZ, betterX, betterZ))
						return false  -- Block original command
					end
				end
			end
		end
	end
	
	return true  -- Allow command
end

function gadget:GameFrame(frame)
	-- Clean up old targets periodically
	if frame % 1800 == 0 then  -- Every 60 seconds
		for teamID, targets in pairs(recentTargets) do
			for i = #targets, 1, -1 do
				if frame - targets[i].frame > TARGET_COOLDOWN then
					table.remove(targets, i)
				end
			end
		end
	end
end

