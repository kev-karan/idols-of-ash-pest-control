# Pest Control

A standalone, open-source mod for *Idols of Ash* (Godot 4.6, Double Precision, Jolt Physics) loaded purely through `override.cfg` and runtime autoload injection — no changes to the original `.pck`.

## Overview (v0.3)

Equips the player with a **classic 4-inch .38 6-shot revolver** to fight centipedes while preserving the game's minimalist atmosphere.

- **Variable centipede HP:** Each centipede spawns with `3–6` HP (`1` body damage, `3` headshot damage), requiring `1–2` headshots or `3–6` body shots to kill. Non-lethal headshots trigger heavier recoil, shard bursts, and a distinct critical shell-crack sound.
- **Finite ammo & Ember pickups:** Start with `6` loaded rounds in the cylinder and `0` reserve (uncapped reserve). Collecting map Embers grants `+2` reserve rounds by default (even at full health).
- **Tactile manual reload & cylinder inspection:**
  - Every chamber tracks `LOADED`, `SPENT`, or `EMPTY` state individually (visually reflected on the cylinder's brass rims and the on-demand HUD ring).
  - Press **`R`** to swing the cylinder open. If all 6 chambers are spent, pressing `R` bulk-ejects all casings at once. Otherwise `R` inserts one round into an empty chamber, tactically swaps one spent casing for a fresh round, or ejects a spent casing when pockets are empty.
  - Press **`LMB`** while the cylinder is open to snap it shut (auto-indexing to the next loaded chamber; never fires on the closing click). Pulling the trigger on an empty cylinder dry-fires.
  - **Stress-driven reload:** High fear/stress slows reload actions, adds unsteady hand tremor on the tilted inspection pose, and introduces a chance of fumbling rounds with a metallic scrape sound.
- **Kiln checkpoint persistence:** In Normal Campaign, saving at a Kiln snapshots exact per-chamber states and reserve ammo to `user://pest_control.cfg` (separate from vanilla saves) and restores them on respawn, `Restart at Checkpoint`, or `Continue`. All other modes start fresh at `6/0`.
- **On-demand diegetic HUD:** No permanent ammo clutter. A minimal bottom-right 6-chamber ring and reserve count fade in only while the cylinder is open; a brief `+2` cue appears when collecting an Ember.
- **Dynamic aim & circle crosshair:** Shots sample uniformly inside an angular spread cone driven by stress, movement, airborne state, bloom, and zoom FOV.
- **Native Sandbox options:** Injects a `REVOLVER` section into the Sandbox Menu with **`Infinite Ammo`** (default `false` — infinite reserve ammo; the 6-round cylinder still empties and requires manual reload) and **`Ammo per Ember`** (`0–6`, default `2`). Presets (`NORMAL`, `NIGHTMARE`, `UNLEASHED`) use standard defaults, while `CUSTOM` persists your selections in `user://pest_control.cfg` and displays non-default values in the paused Sandbox summary.
- **Persistent articulated corpses:** Killed centipedes collapse into Jolt physics `RigidBody3D` ragdolls linked with `ConeTwistJoint3D`, knocked back by the killing shot.

## Controls

| Action | Input |
| :--- | :--- |
| Equip / Holster revolver | `Q` |
| Fire / Close open cylinder | `Left Mouse Button` |
| Open cylinder / Eject / Insert round | `R` |
| Zoom / Light ADS (existing, suppressed while cylinder is open) | `Right Mouse Button` |

Grappling/climbing (`Left Mouse Button`) is unaffected while holstered.

## Installation

1. Copy `override.cfg` and the `pest_control/` folder into your *Idols of Ash* directory, right next to the game executable.
2. Launch the game normally.

To remove the mod, delete `override.cfg` and `pest_control/`.

### Optional File Logging

`override.cfg` intentionally keeps only the `[autoload]` entry. If you ever need to force Godot file logging on for troubleshooting, you can add the following lines to `override.cfg` (note that *Idols of Ash* v1.41 already enables it by default):

```ini
[debug]

file_logging/enable_file_logging=true
```

## Roadmap

- **Upcoming:** Optional external `.glb` model and `.wav`/`.ogg` audio loading from disk.

## Repository Hygiene

- Contains **no** proprietary game files or assets.
- Contains **no** static references to game-defined `class_name` types (runtime duck typing only).
- Never modifies `user://custom_balance_user_settings.tres` or vanilla save files.
