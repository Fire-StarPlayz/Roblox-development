--!strict
--[[
	Flow Score, combos, near-misses, collectibles and challenge rewards (Milestone 6).
	Deterministic: the same run always scores the same. Points are multiplied by the combo
	multiplier; a bump/unstuck ends the combo but never removes points or Snowflakes.
	Shown to players in the HUD's "How Flow works" card (FlowHUD).
]]
return {
	Points = {
		Flake = 10, -- each Snowflake picked up
		Ring = 50, -- sliding through a boost ring
		NearMiss = 75, -- passing within NearMissBand of a moving obstacle without being hit
		CleanLanding = 40, -- landing a jump without bonking
		Challenge = 250, -- completing a downhill challenge
	},
	ComboStep = 0.25, -- multiplier = 1 + ComboStep * min(combo, ComboCap)
	ComboCap = 8, -- -> x3 max
	NearMissBand = 3.5, -- studs of clearance that count as a close call
	NearMissConfirm = 0.5, -- seconds without a bump before a close call is awarded
	FlakeRadius = 5,
	RingRadius = 6.5,
	LaneFraction = 0.45, -- Lane challenge: share of the leg spent in the side lane
	-- Snowflake currency (session-only until the data milestone; never touches Pushy Penguins data)
	Snowflakes = {
		PerFlake = 1,
		Challenge = 10,
		Finish = 5,
		Placement = { 10, 6, 3 }, -- official races with 2+ racers
	},
	Tick = 1 / 20,
}
