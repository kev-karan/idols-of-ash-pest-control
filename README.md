# Pest Control

A standalone, open-source mod for *Idols of Ash* (Godot 4.6, Double Precision, Jolt Physics) loaded purely through `override.cfg` and runtime autoload injection — no changes to the original `.pck`.

## Overview (v0.2)

Equips the player with a **classic 4-inch .38 6-shot revolver** to fight centipedes while preserving the game's minimalist atmosphere.

- **Damage model:** 3 body shots or 1 headshot kills a centipede.
- **Ammo (v0.2):** Infinite ammo with a crisp fire-rate cooldown (state architecture ready for reload and reserve ammo in future updates).
- **Dynamic aim & ballistic spread:** Shots are sampled uniformly inside a real angular spread cone driven by base accuracy, live player stress/fear (with lingering decay), movement speed, airborne state, rapid-fire bloom with smooth recovery, and `Right Mouse Button` zoom tightening.
- **Dynamic circle crosshair:** A minimal, pixel-crisp `640×360` hollow ring whose radius honestly reflects the active spread cone projected onto the live camera FOV, with subtle stress tremor and a restrained muted-crimson shift under high fear.
- **Stress-coupled revolver sway:** Idle sway and subtle hand tremor scale gently with nearby danger and adrenaline.
- **Persistent articulated corpses:** Killed centipedes collapse into Jolt physics `RigidBody3D` ragdolls linked with `ConeTwistJoint3D`, knocked back by the killing shot. Corpses never block the player or snag the grapple claw, and settle/freeze automatically to keep performance light.
- **Diegetic feedback:** World-space dark ash/ichor impact bursts, segment flinch, grounded procedural audio (gunshot, draw/holster click, chitin body thud, shell-crack headshot), and subtle camera kick.

## Controls

| Action | Input |
| :--- | :--- |
| Equip / Holster revolver | `Q` |
| Fire (while equipped) | `Left Mouse Button` |
| Zoom / Light ADS (existing) | `Right Mouse Button` |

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

- **Upcoming:** 6-round cylinder reload (`R`), reserve ammo refilled by collecting map Embers, optional external `.glb` model and `.wav`/`.ogg` audio loading from disk.

## Repository Hygiene

- Contains **no** proprietary game files or assets.
- Contains **no** static references to game-defined `class_name` types (runtime duck typing only).
