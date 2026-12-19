--!strict
-- Obstacle type: Cycler
-- API: defaults, setup(model, params, isClient) -> state (state.parts / state.cframes arrays),
--      evaluate(state, t) fills state.cframes (pure function of synced time t),
--      solid(state, i, t) -> bool (optional, for validator), render(state, t) (optional, client visuals)
local Kinematics = require(script.Parent.Parent.Kinematics)

-- Disappearing / alternating platform on a fixed timeline (same for every player):
--   solid -> WARNING (blinks + shakes + stripes show) -> gone (ghost outline) -> solid again.
-- Warnings use motion and transparency, not just color (accessibility).
local Cycler = {}
Cycler.defaults = { Period = 6, OnTime = 4, WarnTime = 1.2, Phase = 0 }

function Cycler.setup(model: Model, params, isClient: boolean)
	local mover = Kinematics.getMover(model) :: BasePart
	local state = {
		params = params, parts = { mover }, bases = { mover.CFrame }, cframes = { mover.CFrame },
		baseTransparency = mover.Transparency, lastSolid = nil :: boolean?,
	}
	return state
end

function Cycler.phase(params, t: number): (string, number)
	local c = Kinematics.cycle(t, params.Period, params.Phase)
	if c < params.OnTime - params.WarnTime then
		return "solid", c
	elseif c < params.OnTime then
		return "warn", c - (params.OnTime - params.WarnTime)
	end
	return "gone", c - params.OnTime
end

function Cycler.solid(state, _i: number, t: number): boolean
	local phase = Cycler.phase(state.params, t)
	return phase ~= "gone"
end

function Cycler.evaluate(state, t: number)
	local phase, local_t = Cycler.phase(state.params, t)
	local cf = state.bases[1]
	if phase == "warn" then
		local k = local_t / state.params.WarnTime
		cf = cf * CFrame.new(math.sin(t * 60) * 0.12 * (0.5 + k), 0, math.cos(t * 53) * 0.12 * (0.5 + k))
	end
	state.cframes[1] = cf
end

function Cycler.render(state, t: number)
	local part: BasePart = state.parts[1]
	local phase, local_t = Cycler.phase(state.params, t)
	local solid = phase ~= "gone"
	if solid ~= state.lastSolid then
		state.lastSolid = solid
		part.CanCollide = solid
		part.CanQuery = solid
	end
	if phase == "solid" then
		part.Transparency = state.baseTransparency
	elseif phase == "warn" then
		-- blink faster as it gets closer to vanishing
		local rate = 4 + 10 * (local_t / state.params.WarnTime)
		part.Transparency = if math.sin(local_t * rate * math.pi) > 0 then 0.55 else state.baseTransparency
	else
		part.Transparency = 0.88
	end
end

return Cycler
