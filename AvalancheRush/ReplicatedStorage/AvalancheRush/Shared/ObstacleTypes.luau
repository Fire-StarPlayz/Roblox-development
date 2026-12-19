--!strict
--[[
	ObstacleTypes - Avalanche Rush obstacle catalogue (Milestone 3).
	An obstacle is a Model tagged "AR_Obstacle" with attributes:
	  Kind (string, a key below), BaseCFrame (CFrame: mover rest pose), plus per-kind params.
	PrimaryPart / "Mover" = the hazard volume. Parts with attribute Follow=true move rigidly with it.
	A part named "Warning" is the telegraph (glows before the hazard becomes active).

	pose(params, t, base, route) -> CFrame, active: boolean, telegraph: number (0..1)
	All poses are pure functions of synced server time (Kinematics.now()).
]]

local Kinematics = require(script.Parent.Kinematics)

export type TypeDef = {
	defaults: { [string]: any },
	label: string,
	strength: number,
	pose: (p: { [string]: any }, t: number, base: CFrame, route: any) -> (CFrame, boolean, number),
}

local TAU = math.pi * 2
local Types: { [string]: TypeDef } = {}

-- Ice wall sliding across the lane (ping-pong, eased at the ends so it is readable)
Types.Slider = {
	defaults = { Period = 4, Amplitude = 12, Phase = 0 },
	label = "Ice wall!",
	strength = 30,
	pose = function(p, t, base)
		local c = Kinematics.cycle(t, p.Period, p.Phase)
		local half = p.Period / 2
		local k = if c < half then Kinematics.ease(c / half) else 1 - Kinematics.ease((c - half) / half)
		return base * CFrame.new((k * 2 - 1) * p.Amplitude, 0, 0), true, 0
	end,
}

-- Ice boulder swinging across the slide from a frame above it
Types.Pendulum = {
	defaults = { Period = 3.2, Angle = 55, Pivot = 18, Phase = 0 },
	label = "Whack!",
	strength = 38,
	pose = function(p, t, base)
		local c = Kinematics.cycle(t, p.Period, p.Phase)
		local angle = math.rad(p.Angle) * math.sin(TAU * c / p.Period)
		return Kinematics.rotateAbout(base, Vector3.new(0, p.Pivot, 0), Vector3.zAxis, angle), true, 0
	end,
}

-- Rotating ice bar sweeping around a hub
Types.Spinner = {
	defaults = { Period = 5, Phase = 0, Direction = 1 },
	label = "Spun out!",
	strength = 34,
	pose = function(p, t, base)
		local c = Kinematics.cycle(t, p.Period, p.Phase)
		return base * CFrame.Angles(0, p.Direction * TAU * c / p.Period, 0), true, 0
	end,
}

-- Glacier spikes: warning glow -> rise -> up -> sink -> down
Types.Popper = {
	defaults = { Period = 4, Warn = 0.9, Up = 1.3, Height = 6, Phase = 0 },
	label = "Spikes!",
	strength = 26,
	pose = function(p, t, base)
		local c = Kinematics.cycle(t, p.Period, p.Phase)
		local rise, fall = 0.2, 0.3
		local h, tele = 0, 0
		if c < p.Warn then
			tele = c / p.Warn
		elseif c < p.Warn + rise then
			h = Kinematics.ease((c - p.Warn) / rise)
			tele = 1
		elseif c < p.Warn + p.Up then
			h = 1
		elseif c < p.Warn + p.Up + fall then
			h = 1 - Kinematics.ease((c - p.Warn - p.Up) / fall)
		end
		return base * CFrame.new(0, -p.Height * (1 - h), 0), h > 0.5, tele
	end,
}

-- Giant snowball rolling down the course along the route (From -> To), rising out of and
-- sinking into the snow at the ends. Radius = half the mover's size.
Types.Roller = {
	defaults = { Period = 7, From = 0, To = 150, Lateral = 0, Weave = 0, Radius = 4, Phase = 0 },
	label = "Snowballed!",
	strength = 32,
	pose = function(p, t, base, route)
		local c = Kinematics.cycle(t, p.Period, p.Phase)
		local frac = c / p.Period
		local d = p.From + (p.To - p.From) * frac
		local pos, _, up, right = route:sample(d)
		local s = math.clamp(math.min(frac, 1 - frac) / 0.06, 0, 1)
		local lat = p.Lateral + p.Weave * math.sin(c * 1.3)
		local centre = pos + right * lat + up * (p.Radius * (2 * s - 1))
		return CFrame.fromMatrix(centre, right, up) * CFrame.Angles(-d / p.Radius, 0, 0), s > 0.6, 0
	end,
}

return Types
