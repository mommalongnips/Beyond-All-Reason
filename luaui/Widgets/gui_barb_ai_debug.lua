-- Debug widget for BARb AI hard_improved config
-- Displays counts of heavy statics, shields, and anti-nukes

function widget:GetInfo()
	return {
		name = "BARb AI Debug Display",
		desc = "Shows counts of heavy statics, shields, and anti-nukes for hard_improved AI teams. Toggle with F11 or via widget menu.",
		author = "BARb AI Debug",
		date = "2025",
		license = "GPL",
		layer = 0,
		enabled = true,
	}
end

-- Localization
local glText = gl.Text
local glColor = gl.Color
local glRect = gl.Rect
local spGetTeamList = Spring.GetTeamList
local spGetTeamLuaAI = Spring.GetTeamLuaAI
local spGetTeamUnits = Spring.GetTeamUnits
local spGetUnitDefID = Spring.GetUnitDefID
local spGetViewGeometry = Spring.GetViewGeometry

-- Unit categories
local heavyStatics = {
	["armanni"] = true,
	["cordoom"] = true,
	["armguard"] = true,
	["corpun"] = true,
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

local aiTeamData = {}

-- Count units for a team
local function countUnits(teamID, unitList)
	local heavyStaticCount = 0
	local shieldCount = 0
	local antiNukeCount = 0
	
	if not teamID or not unitList then
		return 0, 0, 0
	end
	
	local units = spGetTeamUnits(teamID)
	if not units then
		return 0, 0, 0
	end
	
	for i = 1, #units do
		local unitID = units[i]
		local unitDefID = spGetUnitDefID(unitID)
		if unitDefID then
			local unitDef = UnitDefs[unitDefID]
			if unitDef then
				local unitName = unitDef.name
				if heavyStatics[unitName] then
					heavyStaticCount = heavyStaticCount + 1
				elseif shields[unitName] then
					shieldCount = shieldCount + 1
				elseif antiNukes[unitName] then
					antiNukeCount = antiNukeCount + 1
				end
			end
		end
	end
	
	return heavyStaticCount, shieldCount, antiNukeCount
end

-- Initialize widget
function widget:Initialize()
	-- Find AI teams
	local teams = spGetTeamList()
	for i = 1, #teams do
		local teamID = teams[i]
		local _, _, isAI = Spring.GetTeamInfo(teamID)
		if isAI then
			local luaAI = spGetTeamLuaAI(teamID)
			-- Enable for all AI teams (BARb or other Circuit AIs)
			if luaAI or isAI then
				local teamName = Spring.GetTeamInfo(teamID) or ("Team " .. teamID)
				aiTeamData[teamID] = {
					heavyStatics = 0,
					shields = 0,
					antis = 0,
					teamName = teamName,
				}
			end
		end
	end
end

-- Update counts
function widget:Update(dt)
	-- Update counts every second
	if not widget.updateCounter then
		widget.updateCounter = 0
	end
	widget.updateCounter = widget.updateCounter + dt
	
	if widget.updateCounter >= 1.0 then
		widget.updateCounter = 0
		
		for teamID, data in pairs(aiTeamData) do
			local heavy, shield, anti = countUnits(teamID, nil)
			data.heavyStatics = heavy
			data.shields = shield
			data.antis = anti
		end
	end
end

-- Draw the widget
function widget:DrawScreen()
	-- Only show if there are AI teams
	local numAITeams = 0
	for _ in pairs(aiTeamData) do
		numAITeams = numAITeams + 1
	end
	
	if numAITeams == 0 then
		return
	end
	
	local vsx, vsy = spGetViewGeometry()
	
	-- Draw in top-left corner with better visibility
	local x = 20
	local y = vsy - 20
	local lineHeight = 16
	local padding = 8
	local width = 220
	
	-- Calculate total height needed
	local totalHeight = (numAITeams * 4 + 2) * lineHeight + padding * 2
	y = y - totalHeight
	
	-- Background with border
	glColor(0, 0, 0, 0.75)
	glRect(x - padding, y - padding, x + width, y + totalHeight)
	
	-- Border
	glColor(0.5, 0.5, 0.5, 1)
	glRect(x - padding, y - padding, x + width, y - padding + 2)  -- Top
	glRect(x - padding, y + totalHeight - 2, x + width, y + totalHeight)  -- Bottom
	glRect(x - padding, y - padding, x - padding + 2, y + totalHeight)  -- Left
	glRect(x + width - 2, y - padding, x + width, y + totalHeight)  -- Right
	
	-- Title with background
	local titleY = y + totalHeight - lineHeight - padding
	glColor(0.2, 0.4, 0.8, 0.9)
	glRect(x - padding + 2, titleY - 2, x + width - 2, y + totalHeight)
	
	glColor(1, 1, 1, 1)
	glText("BARb AI Debug (hard_improved)", x, titleY, 13, "o")
	y = titleY - lineHeight - 2
	
	-- Draw for each AI team
	local teamCount = 0
	for teamID, data in pairs(aiTeamData) do
		teamCount = teamCount + 1
		
		-- Team header
		glColor(0.9, 0.9, 0.9, 1)
		glText(string.format("Team %d:", teamID), x, y, 12, "o")
		y = y - lineHeight
		
		-- Heavy Statics
		glColor(1, 0.9, 0.3, 1)
		glText(string.format("  Heavy Statics: %d", data.heavyStatics), x + 10, y, 11, "o")
		y = y - lineHeight
		
		-- Shields
		glColor(0.3, 1, 0.5, 1)
		glText(string.format("  Shields: %d", data.shields), x + 10, y, 11, "o")
		y = y - lineHeight
		
		-- Anti-nukes
		glColor(0.5, 0.7, 1, 1)
		glText(string.format("  Anti-nukes: %d", data.antis), x + 10, y, 11, "o")
		y = y - lineHeight
		
		if teamCount < numAITeams then
			y = y - 3 -- Spacing between teams
		end
	end
end

