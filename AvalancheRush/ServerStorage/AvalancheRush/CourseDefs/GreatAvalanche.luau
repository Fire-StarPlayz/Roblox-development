--[[
	The Great Avalanche: the flagship mountain (Milestone 4). Built by Tools.CourseBuilder:
	  local B = require(game.ServerStorage.AvalancheRush.Tools.CourseBuilder:Clone())
	  print(B.build(require(game.ServerStorage.AvalancheRush.CourseDefs.GreatAvalanche:Clone())))
	Eight regions, summit to village. Lengths and `at` positions are multiplied by `scale`
	(tune the run time here: 1.0 is about 2 min, 1.3 about 2.5-3 min at typical speeds).
	Rules kept by every leg (course geometry standards, see DevDocs):
	  * width >= 40 (bridges 44), halfpipes 46; turns <= 50 deg over >= 200 studs (radius >= 230);
	  * pitch always downhill (finish leg is the only near-flat part); transitions >= 24 studs;
	  * the centre line is always free of solid objects (dividers/trees/snowbanks sit off-centre);
	  * kickers sit ON the continuing slope: jumps are optional and never need a precise landing.
]]

local def = {
	id = "GreatAvalanche",
	name = "The Great Avalanche",
	step = 8,
	scale = 1.5, -- M4 playtest: 1.3 gave a 2:33 autopilot run; 1.5 aims at ~3 min (brief: 3-5 min)
	startY = 3000,
	startWidth = 64,
	finishPlaza = 110,
	village = true,
	mountains = true,
	legs = {},
}

local function leg(t)
	t.transition = t.transition or 32
	t.bank = t.bank or 0
	if t.berms == nil then
		t.berms = true
	end
	table.insert(def.legs, t)
end

-- REGION 1: SUMMIT LAUNCH - learn to steer: wide, gentle, big spaced snowbanks, pads, small jumps
local R1 = "Summit Launch"
leg({ name = "Starting Slope", region = R1, kind = "Slope", length = 240, yaw = 0, pitch = -12, width = 66, surface = "PackedSnow", scenery = "summit",
	piles = { { at = 130, lateral = -20, solid = true } }, pads = { { at = 200, lateral = 0 } } })
leg({ name = "First Curve", region = R1, kind = "Turn", length = 220, yaw = 35, pitch = -10, bank = 10, width = 60, surface = "PackedSnow", scenery = "summit",
	kickers = { { at = 150, size = "small" } } })
leg({ name = "Snowbank Run", region = R1, kind = "Obstacles", length = 240, yaw = -35, pitch = -13, width = 62, surface = "PackedSnow", scenery = "summit",
	piles = { { at = 70, lateral = 18, solid = true }, { at = 150, lateral = -18, solid = true } }, pads = { { at = 215, lateral = 8 } } })
leg({ name = "Practice Jump", region = R1, kind = "Jump", length = 170, yaw = 0, pitch = -14, width = 58, surface = "PackedSnow", scenery = "summit",
	kickers = { { at = 70, size = "small" } } })
leg({ name = "Summit Sweep", region = R1, kind = "Turn", length = 240, yaw = 45, pitch = -9, bank = 14, width = 56, surface = "PackedSnow", scenery = "summit" })

-- REGION 2: SNOWBALL VALLEY - chaotic avoidance: giant + crossing rollers, slalom, alternate route
local R2 = "Snowball Valley"
leg({ name = "Valley Entry", region = R2, kind = "Slope", length = 220, yaw = -20, pitch = -11, width = 70, surface = "Snow", scenery = "valley",
	obstacles = { { at = 60, kind = "Roller", length = 150, lateral = -14, Period = 6, Weave = 4, Radius = 6 } } })
leg({ name = "Snowball Slalom", region = R2, kind = "Obstacles", length = 280, yaw = 0, pitch = -12, width = 72, surface = "Snow", scenery = "valley",
	obstacles = {
		{ at = 45, kind = "Roller", length = 160, lateral = 14, Period = 5.5, Weave = 6, Phase = 1 },
		{ at = 70, kind = "Roller", length = 160, lateral = -16, Period = 6.5, Weave = 14, Phase = 3 },
		{ at = 120, kind = "Roller", length = 140, lateral = 0, Period = 7, Weave = 20, Phase = 0.5 },
	},
	piles = { { at = 50, lateral = -6 }, { at = 100, lateral = 10 }, { at = 150, lateral = -12 }, { at = 200, lateral = 6 } } })
leg({ name = "Valley Split", region = R2, kind = "Split", length = 260, yaw = 25, pitch = -10, width = 78, surface = "Snow", scenery = "valley",
	islands = { { at = 40, length = 190, lateral = 22, half = 5 } },
	pads = { { at = 120, lateral = 31 } },
	obstacles = { { at = 60, kind = "Roller", length = 150, lateral = -10, Period = 5, Weave = 8, Radius = 5 } } })
leg({ name = "Crossfire Curve", region = R2, kind = "Turn", length = 230, yaw = -40, pitch = -9, bank = 14, width = 62, surface = "Snow", scenery = "valley",
	obstacles = { { at = 40, kind = "Roller", length = 150, lateral = 0, Period = 6, Weave = 18, Phase = 2 } } })
leg({ name = "Avalanche Warning", region = R2, kind = "Obstacles", length = 240, yaw = 10, pitch = -13, width = 70, surface = "Snow", scenery = "valley",
	obstacles = {
		{ at = 40, kind = "Roller", length = 70, lateral = -18, Period = 4, Weave = 3, Radius = 7 },
		{ at = 55, kind = "Roller", length = 60, lateral = 18, Period = 4, Weave = 3, Radius = 7, Phase = 2 },
		{ at = 160, kind = "Roller", length = 70, lateral = -10, Period = 4, Weave = 6, Radius = 6, Phase = 1 },
	}, pads = { { at = 120, lateral = 0 } } })

-- REGION 3: GLACIER GAUNTLET - ice momentum + route choice: spikes, alternating barriers, ice tunnel
local R3 = "Glacier Gauntlet"
leg({ name = "Frozen River", region = R3, kind = "Ice", length = 230, yaw = 0, pitch = -10, width = 58, surface = "SlipperyIce", wiggle = 10, scenery = "glacier",
	obstacles = { { at = 110, kind = "Popper", lateral = -12, width = 18, Phase = 0 }, { at = 110, kind = "Popper", lateral = 12, width = 18, Phase = 2 } } })
leg({ name = "Spike Field", region = R3, kind = "Hazards", length = 240, yaw = 20, pitch = -10, width = 58, surface = "RoughIce", scenery = "glacier",
	obstacles = {
		{ at = 50, kind = "Slider", Amplitude = 16, Period = 3.8 },
		{ at = 110, kind = "Popper", lateral = -14, width = 16, Phase = 1 }, { at = 110, kind = "Popper", lateral = 0, width = 12, Phase = 3 }, { at = 110, kind = "Popper", lateral = 14, width = 16, Phase = 1 },
		{ at = 180, kind = "Slider", Amplitude = 16, Period = 3.2, Phase = 1.6 },
	} })
leg({ name = "Ice Tunnel", region = R3, kind = "Tunnel", length = 220, yaw = -30, pitch = -9, width = 54, surface = "SlipperyIce", tunnel = "ice", scenery = "glacier",
	obstacles = { { at = 150, kind = "Spinner", Period = 5 } } })
leg({ name = "Slippery Curve", region = R3, kind = "Turn", length = 230, yaw = 45, pitch = -8, bank = 16, width = 54, surface = "SlipperyIce", scenery = "glacier" })
leg({ name = "Ice Barriers", region = R3, kind = "Hazards", length = 220, yaw = 0, pitch = -10, width = 58, surface = "RoughIce", scenery = "glacier",
	obstacles = {
		{ at = 40, kind = "Slider", Amplitude = 15, Period = 3.4, Phase = 0 },
		{ at = 100, kind = "Slider", Amplitude = 15, Period = 3.4, Phase = 1.7 },
		{ at = 160, kind = "Slider", Amplitude = 15, Period = 3.4, Phase = 0 },
	} })

-- REGION 4: CRYSTAL CAVERN - spectacle: glowing tunnels, crystal gates, branching tunnels, boost rings
local R4 = "Crystal Cavern"
leg({ name = "Cavern Mouth", region = R4, kind = "Tunnel", length = 180, yaw = -25, pitch = -11, width = 54, surface = "RoughIce", tunnel = "crystal", scenery = "cavern", color = Color3.fromRGB(150, 170, 230) })
leg({ name = "Crystal Slalom", region = R4, kind = "Hazards", length = 250, yaw = 0, pitch = -10, width = 58, surface = "RoughIce", tunnel = "crystal", scenery = "cavern", color = Color3.fromRGB(160, 160, 235),
	obstacles = {
		{ at = 50, kind = "Slider", style = "Crystal", color = Color3.fromRGB(255, 120, 200), Amplitude = 14, Period = 3.6 },
		{ at = 120, kind = "Spinner", style = "Crystal", color = Color3.fromRGB(190, 140, 255), Period = 5.5 },
		{ at = 190, kind = "Slider", style = "Crystal", color = Color3.fromRGB(60, 220, 255), Amplitude = 14, Period = 3.6, Phase = 1.8 },
	} })
leg({ name = "Forking Tunnels", region = R4, kind = "Split", length = 260, yaw = 30, pitch = -10, width = 76, surface = "RoughIce", tunnel = "crystal", scenery = "cavern", color = Color3.fromRGB(150, 170, 230),
	islands = { { at = 30, length = 200, lateral = -20, half = 4, color = Color3.fromRGB(120, 100, 200) } },
	rings = { { at = 90, lateral = -31 }, { at = 170, lateral = -31 } } })
leg({ name = "Ring Run", region = R4, kind = "Rings", length = 220, yaw = -25, pitch = -12, width = 54, surface = "RoughIce", tunnel = "crystal", scenery = "cavern", color = Color3.fromRGB(160, 160, 235),
	rings = { { at = 50 }, { at = 110, lateral = -10 }, { at = 170, lateral = 10 } } })
leg({ name = "Color Gates", region = R4, kind = "Hazards", length = 220, yaw = 0, pitch = -10, width = 58, surface = "RoughIce", scenery = "cavern",
	obstacles = {
		{ at = 60, kind = "Pendulum", style = "Crystal", color = Color3.fromRGB(255, 120, 200), Period = 3.4 },
		{ at = 150, kind = "Pendulum", style = "Crystal", color = Color3.fromRGB(60, 220, 255), Period = 3.4, Phase = 1.7 },
	} })

-- REGION 5: FROSTBITE FOREST - natural branching: tree slalom, moving logs, wooden bridge, shortcut
local R5 = "Frostbite Forest"
leg({ name = "Pine Slope", region = R5, kind = "Obstacles", length = 250, yaw = 30, pitch = -11, width = 62, surface = "Snow", scenery = "forest",
	piles = { { at = 50, lateral = -18, tree = true }, { at = 100, lateral = 17, tree = true }, { at = 150, lateral = -15, tree = true }, { at = 200, lateral = 18, tree = true } } })
leg({ name = "Rolling Logs", region = R5, kind = "Hazards", length = 230, yaw = -20, pitch = -10, width = 58, surface = "Snow", scenery = "forest",
	obstacles = {
		{ at = 60, kind = "Slider", style = "Log", Amplitude = 16, Period = 4.2 },
		{ at = 150, kind = "Slider", style = "Log", Amplitude = 16, Period = 4.2, Phase = 2.1 },
	} })
leg({ name = "Wooden Bridge", region = R5, kind = "Bridge", length = 170, yaw = 0, pitch = -8, width = 46, surface = "PackedSnow", scenery = "forest", color = Color3.fromRGB(196, 150, 110) })
leg({ name = "Forest Shortcut", region = R5, kind = "Split", length = 260, yaw = 35, pitch = -10, width = 76, surface = "Snow", scenery = "forest",
	islands = { { at = 30, length = 200, lateral = 22, half = 5 } },
	pads = { { at = 60, lateral = 31 } }, rings = { { at = 140, lateral = 31 } } })
leg({ name = "Snowdrifts", region = R5, kind = "Obstacles", length = 220, yaw = -25, pitch = -11, width = 62, surface = "Snow", scenery = "forest",
	piles = { { at = 40, lateral = 12 }, { at = 80, lateral = -10 }, { at = 120, lateral = 4 }, { at = 160, lateral = -14 }, { at = 200, lateral = 14 } },
	kickers = { { at = 100, size = "small" } } })

-- REGION 6: RAINBOW RAPIDS - high energy: aurora tunnel, colored lanes, halfpipes, big curved ramp
local R6 = "Rainbow Rapids"
leg({ name = "Aurora Tunnel", region = R6, kind = "Tunnel", length = 230, yaw = 0, pitch = -13, width = 54, surface = "PackedSnow", tunnel = "rainbow", lanes = true, scenery = "rainbow", color = Color3.fromRGB(220, 235, 255),
	rings = { { at = 80 }, { at = 160 } } })
leg({ name = "Rainbow Halfpipe", region = R6, kind = "Halfpipe", length = 280, yaw = 30, pitch = -10, width = 46, surface = "PackedSnow", berms = "halfpipe", lanes = true, scenery = "rainbow", color = Color3.fromRGB(255, 190, 230) })
leg({ name = "Lane Gates", region = R6, kind = "Hazards", length = 230, yaw = -30, pitch = -11, width = 58, surface = "PackedSnow", lanes = true, scenery = "rainbow",
	obstacles = {
		{ at = 60, kind = "Slider", style = "Gate", color = Color3.fromRGB(255, 230, 90), Amplitude = 15, Period = 3.6 },
		{ at = 150, kind = "Slider", style = "Gate", color = Color3.fromRGB(150, 255, 90), Amplitude = 15, Period = 3.6, Phase = 1.8 },
	}, pads = { { at = 105, lateral = -14 }, { at = 105, lateral = 14 } } })
leg({ name = "Big Curved Ramp", region = R6, kind = "Jump", length = 220, yaw = 0, pitch = -13, width = 60, surface = "PackedSnow", lanes = true, scenery = "rainbow",
	kickers = { { at = 70, size = "big" } }, rings = { { at = 150 } } })
leg({ name = "Aurora Halfpipe", region = R6, kind = "Halfpipe", length = 260, yaw = -40, pitch = -10, width = 46, surface = "PackedSnow", berms = "halfpipe", lanes = true, scenery = "rainbow", color = Color3.fromRGB(190, 220, 255) })

-- REGION 7: AVALANCHE ALLEY - most chaotic: wide canyon, many rollers, barriers, branching avoidance
local R7 = "Avalanche Alley"
leg({ name = "Canyon Drop", region = R7, kind = "Obstacles", length = 260, yaw = 20, pitch = -13, width = 80, surface = "Snow", scenery = "canyon",
	obstacles = {
		{ at = 40, kind = "Roller", length = 80, lateral = -24, Period = 4.5, Weave = 5, Radius = 7 },
		{ at = 55, kind = "Roller", length = 70, lateral = 22, Period = 4.5, Weave = 5, Radius = 7, Phase = 2.2 },
		{ at = 160, kind = "Roller", length = 80, lateral = 0, Period = 5, Weave = 22, Radius = 5, Phase = 1.5 },
	} })
leg({ name = "Alley Split", region = R7, kind = "Split", length = 260, yaw = -20, pitch = -12, width = 80, surface = "Snow", scenery = "canyon",
	islands = { { at = 30, length = 200, lateral = -24, half = 6 } },
	obstacles = { { at = 60, kind = "Roller", length = 170, lateral = 12, Period = 5, Weave = 10, Radius = 6 } },
	pads = { { at = 140, lateral = -33 } } })
leg({ name = "Snow Ramps", region = R7, kind = "Jump", length = 210, yaw = 0, pitch = -14, width = 72, surface = "Snow", scenery = "canyon",
	kickers = { { at = 60, size = "small", lateral = -18 }, { at = 60, size = "small", lateral = 18 }, { at = 140, size = "small" } } })
leg({ name = "Barrier Canyon", region = R7, kind = "Hazards", length = 240, yaw = 30, pitch = -12, width = 72, surface = "Snow", scenery = "canyon",
	obstacles = {
		{ at = 50, kind = "Slider", Amplitude = 22, Period = 4 },
		{ at = 70, kind = "Roller", length = 150, lateral = 16, Period = 5.5, Weave = 6, Radius = 6 },
		{ at = 150, kind = "Slider", Amplitude = 22, Period = 4, Phase = 2 },
	} })
leg({ name = "The Avalanche", region = R7, kind = "Obstacles", length = 230, yaw = -25, pitch = -12, width = 76, surface = "Snow", scenery = "canyon",
	-- a predictable rolling barrage: same period, staggered lanes, always a gap
	obstacles = {
		{ at = 40, kind = "Roller", length = 65, lateral = -24, Period = 4, Radius = 6, Phase = 0 },
		{ at = 40, kind = "Roller", length = 65, lateral = 0, Period = 4, Radius = 6, Phase = 1.33 },
		{ at = 40, kind = "Roller", length = 65, lateral = 24, Period = 4, Radius = 6, Phase = 2.66 },
		{ at = 155, kind = "Roller", length = 60, lateral = -12, Period = 4, Radius = 6, Phase = 0.7 },
		{ at = 155, kind = "Roller", length = 60, lateral = 12, Period = 4, Radius = 6, Phase = 2.7 },
	} })

-- REGION 8: FINAL FREEFALL - finale: huge downhill, big safe jump, rings, sprint, village plaza
local R8 = "Final Freefall"
leg({ name = "Freefall Descent", region = R8, kind = "Slope", length = 280, yaw = 0, pitch = -18, width = 66, surface = "PackedSnow", scenery = "freefall",
	pads = { { at = 80, lateral = -10 }, { at = 180, lateral = 10 } } })
leg({ name = "The Big Jump", region = R8, kind = "Jump", length = 230, yaw = 0, pitch = -16, width = 72, surface = "PackedSnow", scenery = "freefall",
	kickers = { { at = 70, size = "big" } }, rings = { { at = 160, lateral = -12 }, { at = 160, lateral = 12 } } })
leg({ name = "Final Sprint", region = R8, kind = "Recovery", length = 200, yaw = 0, pitch = -6, width = 66, surface = "PackedSnow", scenery = "freefall",
	pads = { { at = 60, lateral = 0 }, { at = 140, lateral = 0 } } })
leg({ name = "Finish", region = R8, kind = "Finish", length = 70, yaw = 0, pitch = 1.5, width = 70, surface = "PackedSnow", transition = 24 })

-- M6: Snowflake trails (collectible paths) and downhill challenges (5-20 s each, while sliding).
-- flakes: { at, length, lateral, weave, waves, count, color }  (unscaled studs, like everything here)
-- M7: each trail also gets a mirrored twin (CourseVariation picks A/B per round) unless fixed = true;
-- branch = true marks a challenge that needs its leg's side lane (skipped when the round closes it).
-- challenge kinds: Clean (no bump in the leg), Rings (pass `target` rings), Flakes (collect `target`,
-- default 75% of the leg's trail), Lane (ride the side lane past the divider for 60% of it)
local CRYSTAL = Color3.fromRGB(255, 140, 220)
local EXTRA = {
	["Starting Slope"] = { flakes = { { at = 30, length = 150, lateral = 0, weave = 10, count = 8 } } },
	["Snowbank Run"] = { flakes = { { at = 20, length = 190, lateral = 0, weave = 14, waves = 1.5, count = 10 } },
		challenge = { name = "Snowflake Trail", kind = "Flakes", hint = "Follow the snowflakes!" } },
	["Summit Sweep"] = { flakes = { { at = 40, length = 160, lateral = -12, weave = 0, count = 7 } } },
	["Valley Entry"] = { flakes = { { at = 20, length = 120, lateral = 12, weave = 6, count = 6 } } },
	["Snowball Slalom"] = { challenge = { name = "Snowball Slalom", kind = "Clean", hint = "Dodge every snowball!" } },
	["Valley Split"] = { challenge = { name = "Color Lane", kind = "Lane", branch = true, hint = "Take the orange boost lane (right)" } },
	["Crossfire Curve"] = { flakes = { { at = 150, length = 70, lateral = 0, count = 5 } } },
	["Frozen River"] = { flakes = { { at = 10, length = 90, lateral = 0, weave = 12, count = 7 } } },
	["Ice Tunnel"] = { flakes = { { at = 20, length = 110, lateral = -10, weave = 6, count = 7 } } },
	["Ice Barriers"] = { challenge = { name = "Glacier Dodge", kind = "Clean", hint = "Slip past the ice walls!" } },
	["Forking Tunnels"] = { flakes = { { at = 40, length = 180, lateral = -31, count = 8, color = CRYSTAL, fixed = true } },
		challenge = { name = "Crystal Collector", kind = "Flakes", target = 6, branch = true, hint = "Grab the crystals in the left tunnel" } },
	["Ring Run"] = { challenge = { name = "Ring Rush", kind = "Rings", hint = "Slide through every ring!" } },
	["Pine Slope"] = { flakes = { { at = 30, length = 200, lateral = 0, weave = 5, waves = 2, count = 10 } } },
	["Wooden Bridge"] = { flakes = { { at = 20, length = 130, lateral = 0, count = 6 } } },
	["Forest Shortcut"] = { challenge = { name = "Shortcut Scout", kind = "Lane", branch = true, hint = "Find the shortcut lane (right)" } },
	["Snowdrifts"] = { flakes = { { at = 20, length = 180, lateral = -4, weave = 12, count = 8 } } },
	["Aurora Tunnel"] = { challenge = { name = "Boost Tunnel", kind = "Rings", hint = "Hit both boost rings!" } },
	["Rainbow Halfpipe"] = { flakes = { { at = 30, length = 220, lateral = 0, weave = 17, waves = 2, count = 12, color = CRYSTAL } } },
	["Canyon Drop"] = { flakes = { { at = 100, length = 140, lateral = 10, weave = 8, count = 7 } } },
	["The Avalanche"] = { challenge = { name = "Avalanche Escape", kind = "Clean", hint = "Escape the avalanche untouched!" } },
	["Freefall Descent"] = { flakes = { { at = 20, length = 240, lateral = 0, weave = 14, waves = 1.5, count = 12 } } },
	["The Big Jump"] = { challenge = { name = "Air Show", kind = "Rings", target = 1, hint = "Fly through a ring after the big jump!" } },
	["Final Sprint"] = { flakes = { { at = 20, length = 160, lateral = 0, count = 8 } } },
}
for _, l in def.legs do
	local e = EXTRA[l.name]
	if e then
		for k, v in e do
			l[k] = v
		end
	end
end

return def
