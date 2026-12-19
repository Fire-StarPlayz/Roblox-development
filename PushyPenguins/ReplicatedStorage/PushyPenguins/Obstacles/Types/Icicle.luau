--!strict
-- Obstacle type: Icicle
-- API: defaults, setup(model, params, isClient) -> state (state.parts / state.cframes arrays),
--      evaluate(state, t) fills state.cframes (pure function of synced time t),
--      solid(state, i, t) -> bool (optional, for validator), render(state, t) (optional, client visuals)
local Kinematics = require(script.Parent.Parent.Kinematics)

-- Falling icicle on a fixed timeline: hang -> shake + floor marker (warning) -> fall -> hidden -> regrow.
-- Only dangerous while falling (CanQuery toggled locally so hazard checks ignore it otherwise).
local Icicle = {}
Icicle.defaults = { Period = 4, HangTime = 2, WarnTime = 0.9, Drop = 14, Phase = 0 }
local FALL_GRAVITY = 140

function Icicle.setup(model: Model, params, _isClient: boolean)
	local mover = Kinematics.getMover(model) :: BasePart
	local marker = model:FindFirstChild("Marker") :: BasePart?
	return {
		params = params, parts = { mover }, bases = { mover.CFrame }, cframes = { mover.CFrame },
		marker = marker, fallTime = math.sqrt(2 * params.Drop / FALL_GRAVITY), lastActive = nil :: boolean?,
	}
end

function Icicle.phase(state, t: number): (string, number)
	local p = state.params
	local c = Kinematics.cycle(t, p.Period, p.Phase)
	if c < p.HangTime - p.WarnTime then
		return "hang", c
	elseif c < p.HangTime then
		return "warn", c - (p.HangTime - p.WarnTime)
	elseif c < p.HangTime + state.fallTime then
		return "fall", c - p.HangTime
	elseif c < p.Period - 0.4 then
		return "hidden", 0
	end
	return "regrow", (c - (p.Period - 0.4)) / 0.4
end

function Icicle.evaluate(state, t: number)
	local phase, lt = Icicle.phase(state, t)
	local cf = state.bases[1]
	if phase == "warn" then
		cf = cf * CFrame.Angles(0, 0, math.sin(t * 45) * math.rad(4))
	elseif phase == "fall" then
		cf = cf - Vector3.new(0, 0.5 * FALL_GRAVITY * lt * lt, 0)
	elseif phase == "hidden" then
		cf = cf - Vector3.new(0, state.params.Drop, 0)
	end
	state.cframes[1] = cf
end

function Icicle.render(state, t: number)
	local part: BasePart = state.parts[1]
	local phase, lt = Icicle.phase(state, t)
	local active = phase == "fall"
	if active ~= state.lastActive then
		state.lastActive = active
		part.CanQuery = active
	end
	if phase == "hidden" then
		part.Transparency = 1
	elseif phase == "regrow" then
		part.Transparency = 1 - lt
	else
		part.Transparency = 0.1
	end
	if state.marker then
		state.marker.Transparency = if phase == "warn" or phase == "fall" then 0.25 + 0.2 * math.sin(t * 20) else 1
	end
end

return Icicle
