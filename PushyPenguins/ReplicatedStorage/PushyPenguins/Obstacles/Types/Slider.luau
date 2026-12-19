--!strict
-- Obstacle type: Slider
-- API: defaults, setup(model, params, isClient) -> state (state.parts / state.cframes arrays),
--      evaluate(state, t) fills state.cframes (pure function of synced time t),
--      solid(state, i, t) -> bool (optional, for validator), render(state, t) (optional, client visuals)
local Kinematics = require(script.Parent.Parent.Kinematics)

-- Moves between its edit pose (A) and A + Offset (B, in the mover's local space):
-- hold A, travel, hold B, travel back. Used for moving platforms, gates and timed bridges.
local Slider = {}
Slider.defaults = { Offset = Vector3.new(0, 0, -20), HoldA = 1, MoveTime = 2, HoldB = 1, Phase = 0 }

function Slider.setup(model: Model, params, _isClient: boolean)
	local mover = Kinematics.getMover(model) :: BasePart
	return { params = params, parts = { mover }, bases = { mover.CFrame }, cframes = { mover.CFrame } }
end

function Slider.fraction(params, t: number): number
	local period = params.HoldA + params.MoveTime * 2 + params.HoldB
	local c = Kinematics.cycle(t, period, params.Phase)
	if c < params.HoldA then
		return 0
	end
	c -= params.HoldA
	if c < params.MoveTime then
		return Kinematics.ease(c / params.MoveTime)
	end
	c -= params.MoveTime
	if c < params.HoldB then
		return 1
	end
	c -= params.HoldB
	return 1 - Kinematics.ease(c / params.MoveTime)
end

function Slider.evaluate(state, t: number)
	local f = Slider.fraction(state.params, t)
	state.cframes[1] = state.bases[1] * CFrame.new(state.params.Offset * f)
end

return Slider
