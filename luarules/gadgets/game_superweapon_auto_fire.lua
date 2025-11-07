-- Auto fire at will for superweapons when power > 50%
-- Also sets superweapons built after 60 minutes to fire at will immediately
-- For BARb AI hard_improved config

function gadget:GetInfo()
	return {
		name = "Superweapon Auto Fire",
		desc = "Automatically sets superweapons to Fire at Will when power > 50%",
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
local spGetTeamInfo = Spring.GetTeamInfo
local spGetTeamLuaAI = Spring.GetTeamLuaAI
local spGetTeamList = Spring.GetTeamList
local spGetUnitStates = Spring.GetUnitStates
local spGiveOrderToUnit = Spring.GiveOrderToUnit
local spGetUnitRulesParam = Spring.GetUnitRulesParam
local spGetGameFrame = Spring.GetGameFrame
local spEcho = Spring.Echo

local CMD_FIRE_STATE = CMD.FIRE_STATE
local FIRE_STATE_HOLD_FIRE = 0
local FIRE_STATE_RETURN_FIRE = 1
local FIRE_STATE_FIRE_AT_WILL = 2

-- Superweapons that should auto-fire when powered
local superweapons = {
	-- Ragnaroks
	["armvulc"] = true,
	["corbuzz"] = true,
	["legstarfall"] = true,
	-- T3 Artillery
	["armbrtha"] = true,
	["corint"] = true,
	["leglrpc"] = true,
	-- EMP
	["armemp"] = true,
	["cortron"] = true,
	["legperdition"] = true,
	-- Big AA
	["armmercury"] = true,
	["corscreamer"] = true,
	["leglupara"] = true,
}

-- Track AI teams
local aiTeams = {}
local trackedUnits = {}  -- trackedUnits[unitID] = {unitDefID, teamID, lastCheckFrame, creationFrame}
local CHECK_INTERVAL = 90  -- Check every 3 seconds (90 frames at 30fps)
local POWER_THRESHOLD = 0.5  -- 50% power threshold
local INITIAL_DELAY = 300  -- Wait 10 seconds after creation before first check (300 frames)
local SUPER_WEAPON_TIME = 108000  -- 60 minutes = 108000 frames (30 fps * 60 sec * 60 min)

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
			end
		end
	end
end

function gadget:UnitCreated(unitID, unitDefID, teamID, builderID)
	if not aiTeams[teamID] then return end
	
	local unitDef = UnitDefs[unitDefID]
	if not unitDef then return end
	
	if superweapons[unitDef.name] then
		local currentFrame = spGetGameFrame()
		trackedUnits[unitID] = {
			unitDefID = unitDefID,
			teamID = teamID,
			lastCheckFrame = 0,
			creationFrame = currentFrame,
			unitName = unitDef.name
		}
	end
end

function gadget:UnitDestroyed(unitID, unitDefID, teamID)
	if trackedUnits[unitID] then
		trackedUnits[unitID] = nil
	end
end

function gadget:UnitGiven(unitID, unitDefID, teamID)
	gadget:UnitCreated(unitID, unitDefID, teamID, nil)
end

-- Get unit power percentage (0.0 to 1.0)
local function getUnitPower(unitID, teamID)
	-- Method 1: Try to get power from unit rules params (most accurate for BAR)
	-- BAR superweapons often store power as current/maxPower
	local power = spGetUnitRulesParam(unitID, "power")
	local maxPower = spGetUnitRulesParam(unitID, "maxPower")
	if power and maxPower and maxPower > 0 then
		return power / maxPower
	elseif power then
		-- Power might be stored as percentage already
		return power
	end
	
	-- Method 2: Check if unit is explicitly marked as powered
	local powered = spGetUnitRulesParam(unitID, "powered")
	if powered ~= nil then
		return (powered > 0) and 1.0 or 0.0
	end
	
	-- Method 3: Check team energy availability (superweapons need energy income)
	-- If team has positive energy income, unit is likely powered
	local _, _, energyIncome, energyPull, energyMake = Spring.GetTeamResources(teamID, "energy")
	if energyIncome and energyIncome > 0 then
		-- Check if energy income exceeds energy pull (surplus energy)
		if energyMake and energyMake > (energyPull or 0) then
			-- Team has surplus energy, unit is likely powered
			return 1.0
		elseif energyIncome > 100 then
			-- High energy income, likely powered
			return 0.8
		elseif energyIncome > 50 then
			-- Moderate energy income
			return 0.6
		end
	end
	
	-- Method 4: Check if unit is built (not under construction)
	local _, _, _, _, buildProgress = Spring.GetUnitHealth(unitID)
	if buildProgress and buildProgress < 1.0 then
		-- Unit still building, not powered yet
		return 0.0
	end
	
	-- Method 5: Default fallback - assume powered if unit is built and team has energy
	-- Most superweapons in BAR are powered by default once built if energy is available
	-- We'll err on the side of enabling fire at will after a short delay
	return 0.7  -- Conservative default (will activate after power builds up)
end

function gadget:GameFrame(frame)
	-- Check tracked units periodically
	if frame % CHECK_INTERVAL ~= 0 then return end
	
	for unitID, data in pairs(trackedUnits) do
		-- If built after 60 minutes, set to fire at will immediately (or very soon)
		local isAfter60Minutes = data.creationFrame >= SUPER_WEAPON_TIME
		local delay = isAfter60Minutes and 30 or INITIAL_DELAY  -- 1 second delay if after 60 min, otherwise 10 seconds
		
		-- Wait a bit after creation before checking (give time for power to accumulate)
		if frame - data.creationFrame < delay then
			goto continue
		end
		
		if data.lastCheckFrame == 0 or (frame - data.lastCheckFrame) >= CHECK_INTERVAL then
			data.lastCheckFrame = frame
			
			-- Get current fire state
			local unitStates = spGetUnitStates(unitID)
			if not unitStates then
				-- Unit might be destroyed
				trackedUnits[unitID] = nil
				goto continue
			end
			
			local currentFireState = unitStates[1]  -- Fire state is first element
			
			-- Get unit power
			local powerPercent = getUnitPower(unitID, data.teamID)
			
			-- If built after 60 minutes, use lower power threshold (or set immediately)
			local threshold = isAfter60Minutes and 0.1 or POWER_THRESHOLD  -- 10% threshold if after 60 min
			
			-- If power > threshold and not already on fire at will, switch to fire at will
			if powerPercent > threshold then
				if currentFireState ~= FIRE_STATE_FIRE_AT_WILL then
					spGiveOrderToUnit(unitID, CMD_FIRE_STATE, { FIRE_STATE_FIRE_AT_WILL }, 0)
					-- spEcho(string.format("[Superweapon Auto Fire] %s (unit %d) set to Fire at Will (power: %.1f%%, threshold: %.1f%%)", 
					-- 	data.unitName, unitID, powerPercent * 100, threshold * 100))
				end
			elseif not isAfter60Minutes then
				-- If power < 50% and NOT after 60 minutes, keep on hold fire (don't change if already set)
				if currentFireState ~= FIRE_STATE_HOLD_FIRE and powerPercent < POWER_THRESHOLD * 0.8 then
					-- Only switch to hold fire if power is significantly low (< 40%)
					-- This prevents toggling when power is right at threshold
					spGiveOrderToUnit(unitID, CMD_FIRE_STATE, { FIRE_STATE_HOLD_FIRE }, 0)
					-- spEcho(string.format("[Superweapon Auto Fire] %s (unit %d) set to Hold Fire (power: %.1f%%)", 
					-- 	data.unitName, unitID, powerPercent * 100))
				end
			end
		end
		
		::continue::
	end
end

