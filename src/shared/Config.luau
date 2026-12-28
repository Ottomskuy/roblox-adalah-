--!strict

local Config = {
	-- Scene paths (matching SCENE_MANIFEST.md / Studio Workspace)
	MAP_NAME = "Map_Prolog",
	LAWN_NAME = "LawnSurface",
	SIDEWALK_NAME = "Sidewalk",
	MOWER_NAME = "Mower",

	-- Grid defaults (overridden by LawnSurface attributes if present)
	DEFAULT_CELL_SIZE = 2,
	DEFAULT_TARGET_COVERAGE = 0.95,

	-- Grass states stored in Luau buffer (2 bytes per cell)
	STATE_CUT = 0,
	STATE_TALL = 1,
	STATE_BLOCKED = 2, -- Non-cuttable (occupied by static obstacle)

	-- Stripe directions stored in byte 1 of each cell
	STRIPE_NONE = 0,
	STRIPE_A = 1, -- e.g., moving North/South (+Z / -Z)
	STRIPE_B = 2, -- e.g., moving East/West (+X / -X)

	-- Visual colors (warm sunlit palette)
	COLOR_TALL = Color3.fromRGB(72, 128, 48),
	COLOR_CUT_STRIPE_A = Color3.fromRGB(108, 176, 68),
	COLOR_CUT_STRIPE_B = Color3.fromRGB(88, 152, 54),
	COLOR_SCAN_HIGHLIGHT = Color3.fromRGB(255, 224, 64),

	-- 3D grass tuft dimensions
	TUFT_HEIGHT_TALL = 0.75,
	TUFT_HEIGHT_CUT = 0.12,

	-- "Kacamata Baca Pak Tua" (uncut grass scanner)
	SCAN_HIGHLIGHT_DURATION = 3.0,

	-- Networking batching
	BATCH_INTERVAL = 0.1,
	CUT_POLL_INTERVAL = 0.05,

	-- Controls
	START_HOLD_DURATION = 1.5,
	KEY_START_ENGINE = Enum.KeyCode.E,
	KEY_TOGGLE_BLADES = Enum.KeyCode.F,
	KEY_TOGGLE_CAMERA = Enum.KeyCode.V,
	KEY_SCAN_REMAINING = Enum.KeyCode.H,
	KEY_RADIO = Enum.KeyCode.R,

	-- First-Person POV & Third-Person Camera Settings
	CAMERA_FOV_DEFAULT = 82,
	CAMERA_FOV_THIRD_PERSON = 70,
	CAMERA_FOV_MIN = 70,
	CAMERA_FOV_MAX = 95,
	CAMERA_YAW_LIMIT = 120, -- +/- degrees
	CAMERA_PITCH_MIN = -55, -- degrees looking down
	CAMERA_PITCH_MAX = 45, -- degrees looking up
	CAMERA_MOUSE_SENSITIVITY = 0.22, -- degrees per pixel
	LOOK_TO_APEX_MAX_DEG = 7, -- degrees yaw toward turn
	LOOK_TO_APEX_SMOOTH = 8,
	HORIZON_LOCK_FACTOR = 0.80, -- 80% stable horizon, 20% chassis pitch/roll
	ENABLE_ENGINE_VIBRATION = true,
	ENGINE_VIBRATION_IDLE = 0.010,
	ENGINE_VIBRATION_CUTTING = 0.024,
	DASHBOARD_RAYCAST_DISTANCE = 12,

	-- Mower physics/movement tuning (HingeConstraint rig)
	MAX_WHEEL_ANGULAR_VELOCITY = 12, -- rad/s (~18 studs/s with 1.5-stud rear wheel radius)
	WHEEL_ACCEL = 14, -- rad/s^2 (heavy old-mower acceleration)
	WHEEL_DECEL = 28, -- rad/s^2 (braking/deceleration)
	MAX_STEER_ANGLE = 30, -- degrees (matches Steer_FL/FR Limits -30..30)
	MIN_CUT_SPEED = 0.35,

	-- Fuel & Jeriken (Sprint 1-1-2: S112-1)
	FUEL_MAX = 100,
	FUEL_DRAIN_IDLE = 0.6, -- per second
	FUEL_DRAIN_MOVING = 1.6, -- per second
	FUEL_DRAIN_BLADES_EXTRA = 0.8, -- per second
	FUEL_POUR_RATE = 25, -- per second
	FUEL_LOW_THRESHOLD = 20,

	-- Strimmer / Pemotong Jinjing (Sprint 1-1-2: S112-2)
	STRIMMER_RADIUS = 2.6, -- studs
	STRIMMER_RANGE = 9, -- studs
	STRIMMER_CUT_INTERVAL = 0.12, -- seconds

	-- Studio Assets & Pickup names (matching SCENE_MANIFEST.md)
	STUDIO_ASSETS_FOLDER = "StudioAssets",
	FUEL_CAN_MODEL = "FuelCan",
	FUEL_REFILL_STATION = "FuelRefillStation",
	FUEL_CAN_TOOL = "FuelCanTool",
	STRIMMER_PICKUP_MODEL = "StrimmerPickup",
	STRIMMER_TOOL = "StrimmerTool",

	-- Remote names (created by Server in ReplicatedStorage.Remotes)
	REMOTES_FOLDER = "Remotes",
	REMOTE_GRASS_DELTA = "GrassDelta",
	REMOTE_GRASS_SNAPSHOT = "GrassSnapshot",
	REMOTE_MOWER_ACTION = "MowerAction",
	REMOTE_MOWER_ALERT = "MowerAlert",
	REMOTE_STRIMMER_CUT = "StrimmerCut",
	REMOTE_FUEL_ACTION = "FuelAction",
	REMOTES = {
		GRASS_DELTA = "GrassDelta",
		GRASS_SNAPSHOT = "GrassSnapshot",
		MOWER_ACTION = "MowerAction",
		MOWER_ALERT = "MowerAlert",
		STRIMMER_CUT = "StrimmerCut",
		FUEL_ACTION = "FuelAction",
	},
}

return table.freeze(Config)
