--!strict
-- Race round settings (Milestone 5). Times in seconds.
return {
	MinPlayers = 2, -- queued players needed to start a round
	StudioMinPlayers = 1, -- Studio playtests only, so a solo test can run a full round
	MaxPlayers = 24, -- grid slots (2 rows of 12 behind the start gate)
	Intermission = 15,
	LoadTime = 2, -- players are placed on the grid and frozen
	Countdown = 3, -- 3, 2, 1, GO
	FinishGrace = 45, -- after the first finisher, others get this long
	MaxRaceTime = 480, -- hard cap from GO (8 min; the course takes ~3 min)
	Results = 10,
	GridSpacing = 4.5,
	GridRowGap = 6,
	RequestCooldown = 0.5, -- RaceRequest remote rate limit per player
}
