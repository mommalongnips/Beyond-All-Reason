-- Debug logging gadget for BARb AI hard_improved config
-- Logs build decisions for static defenses, superweapons, shields, and anti-nukes

function gadget:GetInfo()
	return {
		name = "BARb AI Debug Logger",
		desc = "Logs late game build decisions for hard_improved AI config",
		author = "BARb AI Debug",
		date = "2025",
		license = "GPL",
		layer = 0,
		enabled = true,
	}
end

if not gadgetHandler:IsSyncedCode() then
	return false
end

-- Localization
local spEcho = Spring.Echo
local spGetGameFrame = Spring.GetGameFrame
local spGetGameSeconds = Spring.GetGameSeconds
local spGetUnitTeam = Spring.GetUnitTeam
local spGetUnitPosition = Spring.GetUnitPosition
local spGetUnitDefID = Spring.GetUnitDefID
local spGetTeamResources = Spring.GetTeamResources
local spGetTeamLuaAI = Spring.GetTeamLuaAI
local spGetTeamList = Spring.GetTeamList
local spGetUnitHealth = Spring.GetUnitHealth

-- Debug enabled flag (check if using hard_improved config)
local debugEnabled = false
local configPath = "luarules/configs/BARb/stable/config/hard_improved"
local hardImprovedTeams = {}

-- Unit categories for debugging
local superweapons = {
	-- Armada
	["armmercury"] = true,   -- AA
	["armemp"] = true,      -- EMP
	["armbrtha"] = true,    -- T3 arty
	["armvulc"] = true,     -- Ragnarok
	["armamd"] = true,      -- Anti-nuke (also in antiNukes)
	["armsilo"] = true,     -- Nuke silo
	-- Cortex
	["corscreamer"] = true, -- AA
	["cortron"] = true,     -- EMP
	["corint"] = true,      -- T3 arty
	["corbuzz"] = true,     -- Ragnarok
	["corfmd"] = true,      -- Anti-nuke (also in antiNukes)
	["corsilo"] = true,     -- Nuke silo
	-- Legion (if applicable)
	["leglupara"] = true,
	["legperdition"] = true,
	["leglrpc"] = true,
	["legstarfall"] = true,
	["legabm"] = true,
	["legsilo"] = true,
}

local heavyStatics = {
	["armanni"] = true,     -- T3 arty
	["cordoom"] = true,     -- T3 arty
	["armguard"] = true,    -- Heavy defense
	["corpun"] = true,      -- Heavy defense
}

local shields = {
	["armgate"] = true,
	["armgatet3"] = true,
	["corgate"] = true,
	["corgatet3"] = true,
}

local antiNukes = {
	["armamd"] = true,
	["corfmd"] = true,
}

local aiTeams = {}

-- Check if a team is using hard_improved config
-- Note: We can't directly detect which config an AI is using from Lua,
-- so we'll enable debug for all AI teams and let the user filter if needed
local function isUsingHardImproved(teamID)
	-- Since we can't reliably detect the config from Lua, assume all BARb AIs might be hard_improved
	-- The user should enable this gadget only when using hard_improved
	return hardImprovedTeams[teamID] ~= nil
end

-- Get threat value (simplified - would need actual threat map access)
local function getThreatAtPosition(x, z, teamID)
	-- This is a placeholder - actual threat calculation would need access to AI's threat map
	-- For now, return 0 as we can't access internal AI state
	-- The AngelScript code will log actual threat values when available
	return 0
end

-- Log build decision
local function logBuildDecision(unitID, unitDefID, teamID)
	local unitDef = UnitDefs[unitDefID]
	if not unitDef then
		return
	end
	
	local unitName = unitDef.name
	local category = nil
	
	-- Determine category
	if superweapons[unitName] then
		category = "superweapon"
	elseif heavyStatics[unitName] then
		category = "heavy_static"
	elseif shields[unitName] then
		category = "shield"
	elseif antiNukes[unitName] then
		category = "anti_nuke"
	else
		return -- Not a unit we're tracking
	end
	
	-- Get unit position
	local x, y, z = spGetUnitPosition(unitID)
	if not x then
		return
	end
	
	-- Get game time
	local gameFrame = spGetGameFrame()
	local gameSeconds = spGetGameSeconds()
	
	-- Get team resources (income)
	local metalIncome, metalStorage, metalPull, metalMake, metalUse = spGetTeamResources(teamID, "metal")
	local energyIncome, energyStorage, energyPull, energyMake, energyUse = spGetTeamResources(teamID, "energy")
	
	-- Get threat (placeholder - would need AI threat map)
	local threat = getThreatAtPosition(x, z, teamID)
	
	-- Format log message
	local logMsg = string.format(
		"[BARb Debug] Build Decision: %s | Category: %s | Team: %d | Time: %.1fs (frame %d) | Metal Income: %.1f | Energy Income: %.1f | Threat: %.1f | Position: (%.1f, %.1f, %.1f)",
		unitName,
		category,
		teamID,
		gameSeconds,
		gameFrame,
		metalIncome or 0,
		energyIncome or 0,
		threat,
		x,
		y,
		z
	)
	
	spEcho(logMsg)
end

-- Check if team is AI using hard_improved
function gadget:Initialize()
	-- Scan teams to find AI teams
	-- Note: We enable debug for all AI teams since we can't reliably detect which config they're using
	local teams = spGetTeamList()
	for i = 1, #teams do
		local teamID = teams[i]
		local _, _, isAI = Spring.GetTeamInfo(teamID)
		if isAI then
			local luaAI = spGetTeamLuaAI(teamID)
			if luaAI and luaAI ~= "" then
				-- Check if it's a BARb AI (Circuit AI)
				-- BARb AI typically has luaAI set to something like "BARb"
				if string.find(luaAI, "BARb") or string.find(luaAI, "barb") or luaAI == "" then
					aiTeams[teamID] = true
					hardImprovedTeams[teamID] = true  -- Assume hard_improved for now
					debugEnabled = true
				end
			else
				-- Some AIs might not have luaAI set, but are still Circuit AIs
				-- Check if team has AI by checking if it's not human
				aiTeams[teamID] = true
				hardImprovedTeams[teamID] = true  -- Assume hard_improved for now
				debugEnabled = true
			end
		end
	end
	
	if debugEnabled then
		spEcho("[BARb Debug] Debug logging enabled for hard_improved AI config")
		spEcho("[BARb Debug] Monitoring " .. #teams .. " teams for build decisions")
	end
end

-- Hook into unit creation (for early detection)
function gadget:UnitCreated(unitID, unitDefID, teamID, builderID)
	-- We'll log in UnitFinished instead to ensure unit is fully initialized
end

-- Alternative: Hook into UnitFinished instead
function gadget:UnitFinished(unitID, unitDefID, teamID)
	if not debugEnabled or not aiTeams[teamID] then
		return
	end
	
	-- Check if this is a unit we want to log
	local unitDef = UnitDefs[unitDefID]
	if not unitDef then
		return
	end
	
	local unitName = unitDef.name
	
	-- Log when units are finished (complements the build decision logs from AngelScript)
	-- This confirms the build was completed
	if superweapons[unitName] or heavyStatics[unitName] or shields[unitName] or antiNukes[unitName] then
		local category = nil
		if superweapons[unitName] then
			category = "superweapon"
		elseif heavyStatics[unitName] then
			category = "heavy_static"
		elseif shields[unitName] then
			category = "shield"
		elseif antiNukes[unitName] then
			category = "anti_nuke"
		end
		
		-- Get unit position
		local x, y, z = spGetUnitPosition(unitID)
		if x then
			local gameFrame = spGetGameFrame()
			local gameSeconds = spGetGameSeconds()
			local metalIncome, _, _, _, _ = spGetTeamResources(teamID, "metal")
			local energyIncome, _, _, _, _ = spGetTeamResources(teamID, "energy")
			
			spEcho(string.format(
				"[BARb Debug] Build Completed: %s | Category: %s | Team: %d | Time: %.1fs (frame %d) | Metal Income: %.1f | Energy Income: %.1f | Position: (%.1f, %.1f, %.1f)",
				unitName, category, teamID, gameSeconds, gameFrame,
				metalIncome or 0, energyIncome or 0, x, y, z
			))
		end
	end
end

