--!strict
-- Obstacle type: Oscillator
-- API: defaults, setup(model, params, isClient) -> state (state.parts / state.cframes arrays),
--      evaluate(state, t) fills state.cframes (pure function of synced time t),
--      solid(state, i, t) -> bool (optional, for validator), render(state, t) (optional, client visuals)
local Kinematics = require(script.Parent.Parent.Kinematics)

-- Swings back and forth: Amplitude degrees around Axis through Pivot (mover-local).
-- Tilting platforms (pivot at center) and pendulum snowballs (pivot above).
local Oscillator = {}
Oscillator.defaults = { Axis = Vector3.new(1, 0, 0), Amplitude = 20, Period = 4, Phase = 0, Pivot = Vector3.zero }

function Oscillator.setup(model: Model, params, _isClient: boolean)
	local mover = Kinematics.getMover(model) :: BasePart
	return { params = params, parts = { mover }, bases = { mover.CFrame }, cframes = { mover.CFrame } }
end

function Oscillator.evaluate(state, t: number)
	local p = state.params
	local c = Kinematics.cycle(t, p.Period, p.Phase * p.Period) / p.Period
	local angle = math.rad(p.Amplitude) * math.sin(c * 2 * math.pi)
	state.cframes[1] = Kinematics.rotateAbout(state.bases[1], p.Pivot, p.Axis, angle)
end

return Oscillator
