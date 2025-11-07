#include "../../define.as"
#include "../../unit.as"
#include "../../task.as"


namespace Military {

const float WINNING_DEFENSE_TIME = 54000.0f;  // 30 minutes = 54000 frames (30 fps * 60 sec * 30 min)
const float WINNING_DEFENSE_DURATION = 1800.0f;  // 1 minute duration = 1800 frames
int winningDefenseStartFrame = -1;  // Frame when we started building extra defenses

// Base shield tracking
const int MAX_BASE_SHIELDS = 2;

// Anti-nuke building
const float ANTI_NUKE_START_TIME = 54000.0f;  // 30 minutes = 54000 frames
const float ANTI_NUKE_INTERVAL = 18000.0f;  // 10 minutes = 18000 frames (30 fps * 60 sec * 10 min)
int lastAntiNukeFrame = -1;  // Frame when last anti-nuke was built

// Nuke whore mode
const float NUKE_WHORE_START_TIME = 90000.0f;  // 50 minutes = 90000 frames (30 fps * 60 sec * 50 min)
const float NUKE_WHORE_CHANCE = 0.10f;  // 10% chance
const int NUKE_WHORE_TARGET_SILOS = 10;  // Target number of silos
bool isNukeWhoreMode = false;  // Whether we're in nuke whore mode
bool nukeWhoreChecked = false;  // Whether we've already checked at 50 minutes

// Super weapon at 60 minutes
const float SUPER_WEAPON_TIME = 108000.0f;  // 60 minutes = 108000 frames (30 fps * 60 sec * 60 min)
bool superWeaponBuilt = false;  // Whether we've built the super weapon at 60 minutes

IUnitTask@ AiMakeTask(CCircuitUnit@ unit)
{
	return aiMilitaryMgr.DefaultMakeTask(unit);
}

void AiTaskAdded(IUnitTask@ task)
{
}

void AiTaskRemoved(IUnitTask@ task, bool done)
{
}

void AiUnitAdded(CCircuitUnit@ unit, Unit::UseAs usage)
{
}

void AiUnitRemoved(CCircuitUnit@ unit, Unit::UseAs usage)
{
}

void AiLoad(IStream& istream)
{
	istream >> winningDefenseStartFrame;
	istream >> lastAntiNukeFrame;
	int nukeWhoreModeInt = 0;
	istream >> nukeWhoreModeInt;
	isNukeWhoreMode = (nukeWhoreModeInt != 0);
	istream >> nukeWhoreChecked;
	int superWeaponBuiltInt = 0;
	istream >> superWeaponBuiltInt;
	superWeaponBuilt = (superWeaponBuiltInt != 0);
}

void AiSave(OStream& ostream)
{
	ostream << winningDefenseStartFrame;
	ostream << lastAntiNukeFrame;
	ostream << (isNukeWhoreMode ? 1 : 0);
	ostream << nukeWhoreChecked;
	ostream << (superWeaponBuilt ? 1 : 0);
}

void AiUpdate()
{
	// NOTE: The 60-minute super weapon auto-build feature has been cancelled
	// due to API limitations in the AngelScript environment.
	// 
	// The fire-at-will functionality for super weapons built after 60 minutes
	// is still handled by the Lua gadget (game_superweapon_auto_fire.lua).
	// If the AI builds a super weapon after 60 minutes (via normal build_chain.json logic),
	// it will automatically be set to fire at will when powered.
}

bool IsWinning()
{
	// Check if we're winning by comparing our army cost vs enemy threat
	// If our army cost is significantly higher than enemy threat, we're likely winning
	float ourArmyCost = aiMilitaryMgr.armyCost;
	float enemyThreat = aiEnemyMgr.GetEnemyThreat(Unit::Role::ASSAULT.type) 
		+ aiEnemyMgr.GetEnemyThreat(Unit::Role::SKIRM.type)
		+ aiEnemyMgr.GetEnemyThreat(Unit::Role::HEAVY.type);
	
	// Also check resource advantage as a secondary indicator
	bool resourceAdvantage = (aiEconomyMgr.metal.income > 50.f) 
		&& (aiEconomyMgr.energy.income > 500.f);
	
	// We're winning if:
	// 1. Our army cost is at least 1.5x enemy threat, OR
	// 2. Our army cost is higher AND we have good resource income
	return (ourArmyCost > enemyThreat * 1.5f) 
		|| ((ourArmyCost > enemyThreat * 1.2f) && resourceAdvantage);
}

void AiMakeDefence(int cluster, const AIFloat3& in pos)
{
	bool shouldBuildDefense = false;
	
	// Original conditions
	if ((ai.frame > 5 * MINUTE)
		|| (aiEconomyMgr.metal.income > 10.f)
		|| (aiEnemyMgr.mobileThreat > 0.f))
	{
		shouldBuildDefense = true;
	}
	
	// After 30 minutes, if we're winning, build more defenses for a period
	if (ai.frame >= WINNING_DEFENSE_TIME && IsWinning()) {
		// Start or continue building extra defenses
		if (winningDefenseStartFrame < 0) {
			winningDefenseStartFrame = ai.frame;
		}
		
		// Build extra defenses for up to 1 minute after detecting winning state
		if ((ai.frame - winningDefenseStartFrame) < WINNING_DEFENSE_DURATION) {
			shouldBuildDefense = true;
			// Be more aggressive about defense building when winning
			// (the default behavior will build defenses, but we ensure it happens)
		} else {
			// Reset after the period ends
			winningDefenseStartFrame = -1;
		}
	} else if (winningDefenseStartFrame >= 0 && !IsWinning()) {
		// Reset if we're no longer winning
		winningDefenseStartFrame = -1;
	}
	
	if (shouldBuildDefense) {
		aiMilitaryMgr.DefaultMakeDefence(cluster, pos);
	}
}

/*
 * anti-air threat threshold;
 * air factories will stop production when AA threat exceeds
 */
// FIXME: Remove/replace, deprecated.
bool AiIsAirValid()
{
	return aiEnemyMgr.GetEnemyThreat(Unit::Role::AA.type) <= 999999.f;
}

}  // namespace Military
