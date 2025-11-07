BARb AI - hard_improved Configuration
=====================================

This is a new AI configuration based on hard_aggressive with enhanced debug logging.

How to Use:
-----------
IMPORTANT: You must fully restart the game (close and reopen) for the new profile to appear in the dropdown!

1. Fully close and restart the game application
2. When setting up an AI in the game, select the AI type "BARb"
3. In the AI profile dropdown, you should now see "hard_improved" as an option
4. Select "hard_improved" from the profile dropdown
5. The AI will automatically load this configuration

If "hard_improved" doesn't appear in the dropdown after restarting:
- Make sure both folders exist:
  * luarules/configs/BARb/stable/config/hard_improved/
  * luarules/configs/BARb/stable/script/hard_improved/
- Try clearing any game cache or restarting again

Debug Features:
---------------
- Debug logging for static defense build decisions
- Debug logging for superweapon builds (Ragnarok, T3 arty, etc.)
- Debug logging for shield and anti-nuke construction
- In-game widget showing counts of:
  * Heavy statics
  * Shields
  * Anti-nukes

All build decisions are logged with:
- Game time (seconds and frame)
- Metal/energy income
- Threat values
- Unit type
- Position (x, y, z)

The debug widget appears in the top-left corner when AI teams are present.

