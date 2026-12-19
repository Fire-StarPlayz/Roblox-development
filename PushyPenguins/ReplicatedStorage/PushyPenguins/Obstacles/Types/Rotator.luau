--!strict
-- Obstacle type: Rotator
-- API: defaults, setup(model, params, isClient) -> state (state.parts / state.cframes arrays),
--      evaluate(state, t) fills state.cframes (pure function of synced time t),
--      solid(state, i, t) -> bool (optional, for validator), render(state, t) (optional, client visuals)
local Kinematics = require(script.Parent.Parent.Kinematics)

-- Spins forever around Axis (mover-local) at Speed deg/s. Spinning disks, sweeper beams, rolling logs.
local Rotator = {}
Rotator.defaults = { Axis = Vector3.new(0, 1, 0), Speed = 45, Phase = 0, Pivot = Vector3.zero }

function Rotator.setup(model: Model, params, _isClient: boolean)
	local mover = Kinematics.getMover(model) :: BasePart
	return { params = params, parts = { mover }, bases = { mover.CFrame }, cframes = { mover.CFrame } }
end

function Rotator.evaluate(state, t: number)
	local p = state.params
	-- keep the angle small for precision with large server times
	local angle = math.rad(((t * p.Speed) + p.Phase) % 360)
	state.cframes[1] = Kinematics.rotateAbout(state.bases[1], p.Pivot, p.Axis, angle)
end

return Rotator
