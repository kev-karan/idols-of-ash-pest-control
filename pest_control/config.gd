extends RefCounted

# Pest Control - Central Configuration
# Classic 4-inch .38 6-shot service revolver balance & feel constants.

# --- Damage & Centipede HP ---
const CENTIPEDE_MAX_HP: int = 3
const BODY_SHOT_DAMAGE: int = 1
const HEADSHOT_DAMAGE: int = 3

# --- Ballistics & Fire Rate ---
const FIRE_COOLDOWN_SEC: float = 0.34
const MAX_RANGE: float = 250.0

# --- Ammo (v0.1 infinite; structured for future cylinder reload & pickups) ---
const INFINITE_AMMO: bool = true
const CYLINDER_CAPACITY: int = 6
const STARTING_RESERVE_AMMO: int = 12
const AMMO_PER_HEALTH_PICKUP: int = 6
const RELOAD_DURATION_SEC: float = 1.6

# --- Controls ---
const TOGGLE_EQUIP_KEY: int = KEY_Q
const RELOAD_KEY: int = KEY_R  # Reserved for future reload support

# --- Physics Layers ---
const WORLD_COLLISION_MASK: int = 1
const HITBOX_COLLISION_LAYER: int = 1 << 15  # Layer 16 (unused by base game)

# --- Game Feel / Camera Kick ---
const CAMERA_KICK_PITCH_RAD: float = 0.032
const CAMERA_KICK_YAW_JITTER_RAD: float = 0.008
const CAMERA_KICK_RECOVERY_RATIO: float = 0.65
const CAMERA_KICK_RECOVERY_DURATION: float = 0.13

# --- Muzzle Flash ---
const MUZZLE_FLASH_ENERGY: float = 1.35
const MUZZLE_FLASH_RANGE: float = 5.5
const MUZZLE_FLASH_DURATION: float = 0.055

# --- Ragdoll & Persistent Corpse ---
const BODY_KILL_IMPULSE: float = 190.0
const HEADSHOT_KILL_IMPULSE: float = 310.0
const ADJACENT_IMPULSE_RATIO: float = 0.28
const CORPSE_LINEAR_DAMP: float = 0.22
const CORPSE_ANGULAR_DAMP: float = 1.35
const CORPSE_SETTLE_SPEED_THRESHOLD: float = 0.12
const CORPSE_SETTLE_ANGULAR_THRESHOLD: float = 0.20
const CORPSE_SETTLE_HOLD_SEC: float = 4.5
const CORPSE_MAX_ACTIVE_SEC: float = 18.0
const CORPSE_MAX_JOINT_LINK_DIST: float = 8.0

# --- Metadata Keys ---
const META_CENTIPEDE: StringName = &"pest_control_centipede"
const META_HIT_ZONE: StringName = &"pest_control_hit_zone"
const META_SECTION_ROOT: StringName = &"pest_control_section_root"
const META_HP: StringName = &"pest_control_hp"
const META_DEAD: StringName = &"pest_control_dead"
const META_HOOKED: StringName = &"pest_control_hooked"
const META_BASE_TRANSFORM: StringName = &"pest_control_base_xform"
