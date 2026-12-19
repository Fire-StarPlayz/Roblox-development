--!strict
-- RaceConfig - Penguin Rush tuning (shared so the UI can show names/rules)
local RaceConfig = {}

RaceConfig.MIN_PLAYERS = 2
RaceConfig.MAX_PLAYERS = 12
RaceConfig.SOLO_WAIT = 20          -- a lone queued player gets an unranked practice race after this
RaceConfig.INTERMISSION = 20
RaceConfig.LOAD_TIMEOUT = 10
RaceConfig.COUNTDOWN = 3
RaceConfig.MAX_RACE_TIME = 180
RaceConfig.FINISH_GRACE = 35       -- once the first penguin finishes, others get this long
RaceConfig.RESULTS_TIME = 9
RaceConfig.ORIGIN = Vector3.new(0, 1400, 3200) -- races are built far away in the sky
RaceConfig.DAILY_EVERY = 4         -- every Nth round uses today's fixed "Daily Course" seed (fair PBs)

RaceConfig.Modes = {
	Classic = { name = "Classic Race", bumping = false, description = "Pure parkour. No pushing." },
	Pushy = { name = "Pushy Race", bumping = true, description = "Flipper bumps allowed (E / X / Bump button)!" },
	Slide = { name = "Slide Race", bumping = false, description = "Downhill ice. Belly slide to win!" },
}
RaceConfig.ModeRotation = { "Classic", "Pushy", "Classic", "Slide" }

RaceConfig.Difficulties = {
	Easy = { allowed = { Beginner = true, Easy = true }, segments = 6, maxHardInRow = 99, hardTier = "Easy" },
	Medium = { allowed = { Beginner = true, Easy = true, Intermediate = true }, segments = 7, maxHardInRow = 2, hardTier = "Intermediate" },
	Hard = { allowed = { Easy = true, Intermediate = true, Advanced = true }, segments = 8, maxHardInRow = 2, hardTier = "Advanced" },
}
RaceConfig.DifficultyRotation = { "Easy", "Medium", "Medium", "Hard" }

-- Slide races favour momentum segments
RaceConfig.SlidePool = { SlideSprint = 3, MovingIcePlatforms = 1, FloatingGlacierBlocks = 1, RotatingIceDisks = 1, SnowySteppingStones = 1 }

-- Bumping (all players equal; purchases never change these)
RaceConfig.Bump = {
	RANGE = 6.5, COOLDOWN = 2.0, PROTECTION = 1.6, KNOCKBACK = 30, HEIGHT = 3,
	SAME_TARGET_LIMIT = 3, SAME_TARGET_WINDOW = 20, SAFE_RADIUS_FROM_CHECKPOINT = 9,
}

return RaceConfig
