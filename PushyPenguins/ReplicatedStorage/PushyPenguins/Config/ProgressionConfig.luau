--!strict
--[[
	ProgressionConfig - Snowflake rewards, XP and levels, achievements (shared by server + UI).
	One currency (Snowflakes) earned only through play. Levels unlock titles/cosmetics, never
	movement advantages. Rewards that can be farmed are first-time-only or capped.
--]]

local ProgressionConfig = {}

ProgressionConfig.Rewards = {
	NewCheckpoint = { snowflakes = 3, xp = 10 },      -- first time only (per mountain checkpoint)
	RegionFirstComplete = { snowflakes = 60, xp = 150 },
	SummitFirst = { snowflakes = 500, xp = 1000 },
	SummitRepeat = { snowflakes = 75, xp = 150 },     -- once per server session per player
	Collectible = { snowflakes = 20, xp = 40 },
	RaceFinish = { snowflakes = 15, xp = 40 },
	RacePlace = { [1] = { snowflakes = 40, xp = 80 }, [2] = { snowflakes = 25, xp = 50 }, [3] = { snowflakes = 15, xp = 30 } },
	RacePersonalBest = { snowflakes = 10, xp = 20 },
	RaceDNF = { snowflakes = 5, xp = 15 },            -- thanks for racing
	DailyFirstPlay = { snowflakes = 25, xp = 25 },
}

-- XP needed to go from level n to n+1 grows gently
function ProgressionConfig.xpForLevel(level: number): number
	return math.floor(100 + 60 * (level - 1) ^ 1.25)
end

function ProgressionConfig.levelFromXp(xp: number): (number, number, number)
	local level, remaining = 1, xp
	while remaining >= ProgressionConfig.xpForLevel(level) and level < 100 do
		remaining -= ProgressionConfig.xpForLevel(level)
		level += 1
	end
	return level, remaining, ProgressionConfig.xpForLevel(level)
end

-- Titles unlocked by level (display only)
ProgressionConfig.LevelTitles = {
	{ level = 1, title = "Hatchling" }, { level = 3, title = "Waddler" }, { level = 6, title = "Snow Scout" },
	{ level = 10, title = "Ice Skater" }, { level = 15, title = "Glacier Guide" }, { level = 20, title = "Crystal Climber" },
	{ level = 30, title = "Blizzard Veteran" }, { level = 40, title = "Peak Penguin" }, { level = 50, title = "Mountain Legend" },
}

return ProgressionConfig
