# TRush

**TRush** is a 3D first-person ecological restoration game built with Godot 4.7.

## Current systems

- First-person movement, mouse look and sprint.
- Click-to-collect waste with a limited bag.
- Expanded 120 × 120 forest environment with randomized trees, ground vegetation and rocks.
- Four collectible waste categories with different recycling rewards.
- Upgraded recycling station with animated deposit feedback.
- Rounded HUD panels, timed notifications, mission prompts, pause menu and session statistics.
- Day and night cycle with no dead time: upgrades any time; nights bring glowing rare waste, nocturnal wildlife and tree planting.
- Respawning waste (slower as the forest heals), passive income from restoration, combos and critical pickups.
- Automation: visible volunteers and drones that collect waste, plus a compost plant; offline progress panel.
- Five upgrade tracks: movement speed, bag capacity, recycling value, collection range and day duration.
- Forest restoration milestones with more detailed wandering wildlife: hornero, zorro gris and venado de campo.
- Progressive zone discovery milestones and four restoration achievements.
- Interactive bestiary with educational species descriptions and persistent unlocks.
- Prestige reset with persistent upgrades and a prestige reward.
- Versioned local save in `user://trush_save.json` (autosave every 30 s and on exit; migrates the old `trush_save.cfg`).
- All balance and content is data-driven from `data/*.json` (see [docs/ECONOMY.md](docs/ECONOMY.md)).

## Controls

- **W A S D**: move
- **Mouse**: look
- **Shift**: sprint
- **Left click**: collect waste (day or night)
- **E**: deposit the bag near the recycling station
- **T**: plant a native tree (at night)
- **Esc**: release mouse; click to capture again

## Run locally

Import `project.godot` using Godot 4.7 and press F5.

See [docs/GODOT_GITHUB_WORKFLOW.md](docs/GODOT_GITHUB_WORKFLOW.md) for the GitHub Desktop workflow and [docs/AUTOMATED_VALIDATION.md](docs/AUTOMATED_VALIDATION.md) for CI validation.

## Validation status

The repository changes are reviewed statically, but a Godot runtime/import check must still be performed on a local Godot installation. Primitive meshes are placeholders pending final art, animation, sound, deeper biome simulation and balancing.
