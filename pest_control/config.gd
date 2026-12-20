extends RefCounted

# Pest Control - Central Configuration
# Classic 4-inch .38 6-shot service revolver balance & feel constants.

# --- Damage & Centipede HP ---
const CENTIPEDE_MIN_HP: int = 3
const CENTIPEDE_MAX_HP: int = 6
const BODY_SHOT_DAMAGE: int = 1
const HEADSHOT_DAMAGE: int = 3

# --- Ballistics & Fire Rate ---
const FIRE_COOLDOWN_SEC: float = 0.34
const DRY_FIRE_COOLDOWN_SEC: float = 0.24
const MAX_RANGE: float = 250.0

# --- Ammo & Manual Reload (v0.3) ---
const CYLINDER_CAPACITY: int = 6
const STARTING_LOADED_ROUNDS: int = 6
const STARTING_RESERVE_AMMO: int = 0
const DEFAULT_AMMO_PER_EMBER: int = 2
const SANDBOX_AMMO_PER_EMBER_MIN: int = 0
const SANDBOX_AMMO_PER_EMBER_MAX: int = 6
const RELOAD_OPEN_DURATION: float = 0.24
const RELOAD_BULK_EJECT_DURATION: float = 0.35
const RELOAD_INSERT_DURATION: float = 0.36
const RELOAD_SWAP_DURATION: float = 0.46
const RELOAD_EJECT_ONE_DURATION: float = 0.28
const RELOAD_CLOSE_DURATION: float = 0.22
const RELOAD_STRESS_START: float = 0.45
const RELOAD_STRESS_MAX_SLOWDOWN: float = 1.55
const RELOAD_FUMBLE_MAX_CHANCE: float = 0.42
const RELOAD_FUMBLE_EXTRA_MIN: float = 0.18
const RELOAD_FUMBLE_EXTRA_MAX: float = 0.26
const RELOAD_HUD_HOLD_SEC: float = 0.50
const RELOAD_HUD_FADE_IN_SEC: float = 0.16
const RELOAD_HUD_FADE_OUT_SEC: float = 0.42
const PICKUP_CUE_DURATION_SEC: float = 1.80

# --- Persistence ---
const PERSISTENCE_CONFIG_PATH: String = "user://pest_control.cfg"
const VANILLA_SAVE_PATH: String = "user://saved_game_data.tres"

# --- Controls ---
const TOGGLE_EQUIP_KEY: int = KEY_Q
const RELOAD_KEY: int = KEY_R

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

# --- Ballistic Spread, Stress & Bloom ---
const BASE_HIP_SPREAD_DEG: float = 1.20
const MIN_SPREAD_DEG: float = 0.35
const MAX_SPREAD_DEG: float = 22.0
const MOVE_SPREAD_MAX_DEG: float = 4.80
const MOVE_SPREAD_REF_SPEED: float = 8.0  # Climber sprint speed (WalkSpeed 4.0 * 2.0)
const AIRBORNE_SPREAD_DEG: float = 3.60
const AIRBORNE_SPEED_SPREAD_MAX_DEG: float = 1.50
const AIRBORNE_SPEED_REF_MIN: float = 8.0
const AIRBORNE_SPEED_REF_MAX: float = 28.0
const AIRBORNE_GRACE_FRAMES: int = 4  # Matches climber last_grounded_frames_ago grace
const STRESS_SPREAD_MAX_DEG: float = 10.5
const STRESS_CURVE_EXPONENT: float = 1.15
const STRESS_RISE_RATE_MODERATE: float = 0.75  # Gradual wind-up during sustained sprint / mild tension
const STRESS_RISE_RATE_SPIKE: float = 4.5  # Immediate spike on big falls, close centipedes, or bites
const STRESS_SPIKE_THRESHOLD: float = 0.45
const STRESS_DECAY_RATE: float = 0.15  # Matches lingering heartbeat and panting in game_audio.gd
const THREAT_DIST_FAR: float = 24.0
const THREAT_DIST_NEAR: float = 8.5
const THREAT_PROX_EXPONENT: float = 1.05
const THREAT_BODY_DIST_FAR: float = 18.0
const THREAT_BODY_DIST_NEAR: float = 5.5
const THREAT_BODY_WEIGHT: float = 0.85
const THREAT_AGGRO_MAX_DIST: float = 28.0
const THREAT_HUNTING_BONUS: float = 0.20
const THREAT_ATTACK_BONUS: float = 0.35
const HIGH_DAMAGE_STRESS_MS: int = 3000
const INJURED_STRESS_FLOOR: float = 0.65
const GAME_STRESS_WALK_DEADZONE: float = 0.22
const BLOOM_PER_SHOT_DEG: float = 2.4
const BLOOM_MAX_DEG: float = 6.5
const BLOOM_RECOVERY_DELAY_SEC: float = 0.10
const BLOOM_RECOVERY_RATE_DEG: float = 4.2
const ZOOM_FOV_HIP_DEG: float = 75.0
const ZOOM_FOV_ADS_DEG: float = 35.0
const ZOOM_BASE_MULT: float = 0.35
const ZOOM_MOVE_MULT: float = 0.65
const ZOOM_STRESS_MULT: float = 0.68
const ZOOM_BLOOM_MULT: float = 0.75
const SPREAD_EXPAND_SPEED: float = 14.0
const SPREAD_CONTRACT_SPEED: float = 9.0

# --- Dynamic Circle Crosshair ---
const CROSSHAIR_RING_HALF_WIDTH_PX: float = 0.62  # Unbroken 1px crisp ring on diagonals at 640x360
const CROSSHAIR_HALO_WIDTH_PX: float = 1.0
const CROSSHAIR_CALM_COLOR: Color = Color(0.84, 0.81, 0.75, 0.56)
const CROSSHAIR_STRESS_COLOR: Color = Color(0.82, 0.38, 0.32, 0.66)
const CROSSHAIR_HALO_COLOR: Color = Color(0.04, 0.04, 0.04, 0.34)
const CROSSHAIR_STRESS_TINT_START: float = 0.43
const CROSSHAIR_STRESS_TINT_EXPONENT: float = 0.55
const CROSSHAIR_MAX_JITTER_PX: float = 2.20
const CROSSHAIR_RADIUS_BREATH_PX: float = 1.10
const CROSSHAIR_RADIUS_SMOOTH_SPEED: float = 18.0
const CROSSHAIR_FADE_DURATION_SEC: float = 0.12
const CROSSHAIR_DRAW_FADE_START: float = 0.30
const CROSSHAIR_DRAW_FADE_END: float = 0.95

# --- Viewmodel Stress Sway ---
const VIEWMODEL_STRESS_SWAY_MULT: float = 3.8
const VIEWMODEL_STRESS_TREMOR_POS: float = 0.0078
const VIEWMODEL_STRESS_TREMOR_ROT: float = 0.042
const VIEWMODEL_STRESS_ADS_DAMP: float = 0.65
const VIEWMODEL_STRESS_TREMOR_EXPONENT: float = 2.6

# --- Metadata Keys ---
const META_CENTIPEDE: StringName = &"pest_control_centipede"
const META_HIT_ZONE: StringName = &"pest_control_hit_zone"
const META_SECTION_ROOT: StringName = &"pest_control_section_root"
const META_HP: StringName = &"pest_control_hp"
const META_DEAD: StringName = &"pest_control_dead"
const META_HOOKED: StringName = &"pest_control_hooked"
const META_BASE_TRANSFORM: StringName = &"pest_control_base_xform"
