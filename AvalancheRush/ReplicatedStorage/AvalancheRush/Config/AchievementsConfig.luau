--!strict
--[[
	Avalanche Rush achievements (Milestone 8). Deterministic, earned only, no streaks or timers.
	Ids starting "AR_" are Avalanche Rush; "X_" are universe-wide (need progress from both games).
	Stored in the shared profile's `achievements` map (same map Pushy Penguins uses; it ignores ids
	it doesn't know). Granting is idempotent: an id already present never pays out again.
	check(av, shared) gets the profile's `avalanche` section and the whole shared profile.
]]
return {
	{ id = "AR_FirstDescent", name = "First Descent", desc = "Finish a run down The Great Avalanche.", snowflakes = 25,
		check = function(av) return av.finishes >= 1 end },
	{ id = "AR_FirstRace", name = "Off the Grid", desc = "Finish an official race.", snowflakes = 25,
		check = function(av) return av.raceFinishes >= 1 end },
	{ id = "AR_Podium", name = "Podium Penguin", desc = "Finish top 3 in a race with 2+ racers.", snowflakes = 40,
		check = function(av) return av.podiums >= 1 end },
	{ id = "AR_Winner", name = "King of the Slide", desc = "Win a race with 2+ racers.", snowflakes = 60,
		check = function(av) return av.wins >= 1 end },
	{ id = "AR_Wins5", name = "Rainbow Rider", desc = "Win 5 races with 2+ racers.", snowflakes = 100,
		check = function(av) return av.wins >= 5 end },
	{ id = "AR_Descents10", name = "Downhill Master", desc = "Finish 10 runs.", snowflakes = 60,
		check = function(av) return av.finishes >= 10 end },
	{ id = "AR_Speedster", name = "Mountain Racer", desc = "Finish a run in under 3:00.", snowflakes = 50,
		check = function(av) return av.bestTime > 0 and av.bestTime < 180 end },
	{ id = "AR_SnowflakeHunter", name = "Snowflake Hunter", desc = "Collect 100 Snowflakes on the course.", snowflakes = 40,
		check = function(av) return av.flakes >= 100 end },
	{ id = "AR_ChallengeAce", name = "Challenge Ace", desc = "Complete 10 downhill challenges.", snowflakes = 50,
		check = function(av) return av.challenges >= 10 end },
	{ id = "AR_SlalomClean", name = "Snowball Dodger", desc = "Complete the Snowball Slalom challenge.", snowflakes = 30,
		check = function(av) return av.challengeDone["Snowball Slalom"] == true end },
	{ id = "AR_GlacierGlider", name = "Glacier Glider", desc = "Complete the Glacier Dodge challenge.", snowflakes = 30,
		check = function(av) return av.challengeDone["Glacier Dodge"] == true end },
	{ id = "AR_FlowMaster", name = "In the Flow", desc = "Score 3,000 Flow in a single run.", snowflakes = 50,
		check = function(av) return av.bestFlow >= 3000 end },
	{ id = "X_BothWorlds", name = "Both Worlds", desc = "Reach the summit in Pushy Penguins and finish a run in Avalanche Rush.", snowflakes = 75,
		check = function(av, shared) return av.finishes >= 1 and type(shared.mountain) == "table" and (shared.mountain.summits or 0) >= 1 end },
}
