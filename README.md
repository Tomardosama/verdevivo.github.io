# TRush

**TRush** is a 3D first-person ecological restoration game built with Godot 4.7.

## Current systems

- First-person movement, mouse look and sprint.
- Click-to-collect waste with a limited bag.
- Four biomes, each with its own waste, fauna, look and mechanic: temperate forest, wetland (floating waste drifts), Atlantic coast (tides bring waste in waves) and grassland (wind pushes light waste).
- Twelve waste types with different recycling rewards.
- Upgraded recycling station with animated deposit feedback.
- Rounded HUD panels, timed notifications, mission prompts, pause menu and session statistics.
- Day and night cycle with no dead time: upgrades any time; nights bring glowing rare waste, nocturnal wildlife and tree planting.
- Respawning waste (slower as the forest heals), passive income from restoration, combos and critical pickups.
- Automation: visible volunteers and drones that collect waste, plus a compost plant; offline progress panel.
- Five upgrade tracks: movement speed, bag capacity, recycling value, collection range and day duration.
- 40 native species (10 per biome) that appear with restoration; photograph them (F) to complete their bestiary entry and earn a small permanent bonus.
- Real zones: log and wire-fence barriers that open at 35% and 70% restoration, with higher-value waste behind them.
- "Renacer del bioma" prestige: earn Seeds and spend them in a 20-node permanent talent tree; choose which unlocked biome to restart in.
- 43 achievements mapped to Steam ids, an achievements panel, short first-hour missions and a skippable tutorial.
- Versioned local save in `user://trush_save.json` (autosave every 30 s and on exit; migrates the old `trush_save.cfg`).
- All balance and content is data-driven from `data/*.json` (see [docs/ECONOMY.md](docs/ECONOMY.md)).

## Controls

- **W A S D**: move
- **Mouse**: look
- **Shift**: sprint
- **Left click**: collect waste (day or night)
- **E**: deposit the bag near the recycling station
- **F**: take a photo of the animal in the crosshair
- **T**: plant a native tree (at night)
- **Esc**: release mouse; click to capture again

## Run locally

Import `project.godot` using Godot 4.7 and press F5.

See [docs/GODOT_GITHUB_WORKFLOW.md](docs/GODOT_GITHUB_WORKFLOW.md) for the GitHub Desktop workflow and [docs/AUTOMATED_VALIDATION.md](docs/AUTOMATED_VALIDATION.md) for CI validation.

## Validation status

The repository changes are reviewed statically, but a Godot runtime/import check must still be performed on a local Godot installation. Primitive meshes are placeholders pending final art, animation, sound, deeper biome simulation and balancing.
