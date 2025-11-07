local gadget = gadget ---@type Gadget

function gadget:GetInfo()
	return {
		name = "Capture Only Enemy",
		desc = "prevents capturing allied units unless owned by AI",
		author = "Floris",
		date = "March 2023",
		license = "GNU GPL, v2 or later",
		layer = 0,
		enabled = true
	}
end

if not gadgetHandler:IsSyncedCode() then
	return
end

local CMD_CAPTURE = CMD.CAPTURE

function gadget:AllowCommand(unitID, unitDefID, teamID, cmdID, cmdParams, cmdOptions)
	-- accepts: CMD.CAPTURE
	if not cmdParams or not cmdParams[1] then
		return true
	end
	
	local targetUnitID = cmdParams[1]
	local targetTeamID = Spring.GetUnitTeam(targetUnitID)
	
	-- Check if target unit exists and has a valid team
	if not targetTeamID then
		return true
	end
	
	local targetTeamInfo = Spring.GetTeamInfo(targetTeamID)
	if not targetTeamInfo then
		return true
	end
	
	local isDead = select(4, targetTeamInfo)
	if Spring.GetUnitAllyTeam(unitID) == Spring.GetUnitAllyTeam(targetUnitID) and not isDead and not Spring.GetTeamLuaAI(targetTeamID) then
		return false
	end
	return true
end

function gadget:Initialize()
	gadgetHandler:RegisterAllowCommand(CMD_CAPTURE)
end
