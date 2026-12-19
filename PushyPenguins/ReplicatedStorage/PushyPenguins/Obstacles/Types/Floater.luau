--!strict
-- Obstacle type: Floater
-- API: defaults, setup(model, params, isClient) -> state (state.parts / state.cframes arrays),
--      evaluate(state, t) fills state.cframes (pure function of synced time t),
--      solid(state, i, t) -> bool (optional, for validator), render(state, t) (optional, client visuals)
local Kinematics = require(script.Parent.Parent.Kinematics)

-- Floating ice: bobs up and down by Amplitude and rocks gently by Tilt degrees.
local Floater = {}
Floater.defaults = { Amplitude = 1.5, Period = 3, Phase = 0, Tilt = 4 }

function Floater.setup(model: Model, params, _isClient: boolean)
	local mover = Kinematics.getMover(model) :: BasePart
	return { params = params, parts = { mover }, bases = { mover.CFrame }, cframes = { mover.CFrame } }
end

function Floater.evaluate(state, t: number)
	local p = state.params
	local c = Kinematics.cycle(t, p.Period, p.Phase * p.Period) / p.Period * 2 * math.pi
	local bob = math.sin(c) * p.Amplitude
	local rx = math.rad(p.Tilt) * math.sin(c * 0.5 + 1.3)
	local rz = math.rad(p.Tilt) * math.cos(c * 0.5)
	state.cframes[1] = state.bases[1] * CFrame.new(0, bob, 0) * CFrame.Angles(rx, 0, rz)
end

return Floater
