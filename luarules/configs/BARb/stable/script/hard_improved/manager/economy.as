#include "../../define.as"

namespace Economy {

// Do not reset army requirement on factory switch, @see Factory::AiIsSwitchAllowed
bool isSwitchAssist = false;

// eco state flags
bool isEcoBoom   = false;
bool isMetalBoom = false;
bool isEnergyBoom = false;

// previous state for logging transitions
bool prevEcoBoom   = false;
bool prevMetalBoom = false;

// check boom / log only every ~30s (30 fps -> 30 * 30 = 900)
const int ECO_BOOM_UPDATE_PERIOD = 900;

void AiLoad(IStream& istream)
{
}

void AiSave(OStream& ostream)
{
}

void LogEco(const string &in msg)
{
	AiLog("[ECO] " + msg);
}

bool IsEcoBoom()   { return isEcoBoom; }
bool IsMetalBoom() { return isMetalBoom; }
bool IsEnergyBoom(){ return isEnergyBoom; }

/*
 * struct SResourceInfo {
 *   const float current;
 *   const float storage;
 *   const float pull;
 *   const float income;
 * }
 */
void AiUpdateEconomy()
{
	const SResourceInfo@ metal  = aiEconomyMgr.metal;
	const SResourceInfo@ energy = aiEconomyMgr.energy;
	if (metal is null || energy is null) {
		return;
	}

	// Basic metal thresholds
	aiEconomyMgr.isMetalEmpty = (metal.current < metal.storage * 0.2f);
	aiEconomyMgr.isMetalFull  = (metal.current > metal.storage * 0.8f);

	// Energy thresholds, early game vs mid/late
	if (ai.frame < 3 * MINUTE) {
		// Early game: allow lower energy buffer
		aiEconomyMgr.isEnergyEmpty = false;
		aiEconomyMgr.isEnergyStalling =
			(energy.income < energy.pull) &&
			(energy.current < energy.storage * 0.3f);
	} else {
		aiEconomyMgr.isEnergyEmpty = (energy.current < energy.storage * 0.2f);
		aiEconomyMgr.isEnergyStalling =
			aiEconomyMgr.isEnergyEmpty ||
			((energy.income < energy.pull) &&
			 (energy.current < energy.storage * 0.6f));
	}

	// Default energy-to-metal conversion TeamRulesParam "mmLevel" = 0.75
	aiEconomyMgr.isEnergyFull = (energy.current > energy.storage * 0.88f);

	// Factory assist requirement, same pattern as other profiles
	isSwitchAssist = isSwitchAssist && aiFactoryMgr.isAssistRequired;
	aiFactoryMgr.isAssistRequired =
		isSwitchAssist ||
		((metal.current > metal.storage * 0.2f) && !aiEconomyMgr.isEnergyStalling);

	// Only recompute boom flags and log every ECO_BOOM_UPDATE_PERIOD frames (~30s)
	if ((ai.frame % ECO_BOOM_UPDATE_PERIOD) != 0) {
		return;
	}

	// Per-resource "booming" logic
	isMetalBoom =
		aiEconomyMgr.isMetalFull &&
		(metal.income >= metal.pull * 0.9f);  // near non-negative net metal

	isEnergyBoom =
		aiEconomyMgr.isEnergyFull &&
		!aiEconomyMgr.isEnergyStalling &&
		(energy.income >= energy.pull * 0.9f); // near non-negative net energy

	// Combined eco boom flag
	isEcoBoom = isMetalBoom && isEnergyBoom;

	// Logging on transitions only (energy boom logs removed)

	if (isMetalBoom != prevMetalBoom) {
		if (isMetalBoom) {
			LogEco(
				"Metal booming cur=" + metal.current +
				" stor=" + metal.storage +
				" inc=" + metal.income +
				" pull=" + metal.pull
			);
		} else {
			LogEco(
				"Metal boom ended cur=" + metal.current +
				" stor=" + metal.storage +
				" inc=" + metal.income +
				" pull=" + metal.pull
			);
		}
		prevMetalBoom = isMetalBoom;
	}

	if (isEcoBoom != prevEcoBoom) {
		if (isEcoBoom) {
			LogEco("Global eco boom active");
		} else {
			LogEco("Global eco boom ended");
		}
		prevEcoBoom = isEcoBoom;
	}
}

}  // namespace Economy
