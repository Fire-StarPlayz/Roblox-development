--!strict
-- Obstacle type: Wind
-- API: defaults, setup(model, params, isClient) -> state (state.parts / state.cframes arrays),
--      evaluate(state, t) fills state.cframes (pure function of synced time t),
--      solid(state, i, t) -> bool (optional, for validator), render(state, t) (optional, client visuals)
local Kinematics = require(script.Parent.Parent.Kinematics)

-- Wind zone: a box (the model's PrimaryPart) that pushes penguins along its LookVector.
-- Modes (attribute Mode):
--   "Gust"   (default) predictable: calm -> WARNING (streaks start) -> gust -> calm.
--   "Steady" always on (updraft vents: point the zone's LookVector up).
--   "Rotate" always on, the zone (and anything welded to it, e.g. a weathervane arrow) spins
--            about its up axis at RotateSpeed deg/s, so the push direction sweeps around.
-- The push is applied by EnvironmentEffects (client, your own penguin); this module does visuals.
local Wind = {}
Wind.defaults = { Strength = 60, GustPeriod = 5, GustOn = 2.5, WarnTime = 1, Phase = 0, Mode = "Gust", RotateSpeed = 40, StreakRate = 60 }

-- 0 = calm .. 1 = full strength. Shared with EnvironmentEffects.
function Wind.factor(params, t: number): number
	if params.Mode == "Steady" or params.Mode == "Rotate" then
		return 1
	end
	local c = Kinematics.cycle(t, params.GustPeriod, params.Phase)
	local warnStart = params.GustPeriod - params.GustOn - params.WarnTime
	if c < warnStart then
		return 0
	elseif c < params.GustPeriod - params.GustOn then
		return 0.15 * (c - warnStart) / params.WarnTime
	end
	local into = c - (params.GustPeriod - params.GustOn)
	return math.min(1, 0.15 + into / 0.3)
end

-- Heading of a rotating zone at time t (yaw in radians, added to the zone's authored CFrame)
function Wind.yaw(params, t: number): number
	return math.rad((params.RotateSpeed * t + params.Phase) % 360)
end

function Wind.setup(model: Model, params, isClient: boolean)
	local zone = Kinematics.getMover(model) :: BasePart
	local state = { params = params, zone = zone, parts = {}, bases = {}, cframes = {}, emitter = nil :: ParticleEmitter?, base = zone.CFrame }
	if params.Mode == "Rotate" then
		state.parts = { zone }
		state.cframes = { zone.CFrame }
	end
	if isClient then
		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "WindStreaks"
		emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
		emitter.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
		emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.55), NumberSequenceKeypoint.new(1, 1) })
		emitter.Size = NumberSequence.new(0.5, 0.2)
		emitter.Squash = NumberSequence.new(-3)
		emitter.Lifetime = NumberRange.new(0.6, 1.0)
		emitter.Speed = NumberRange.new(35, 50)
		emitter.SpreadAngle = Vector2.new(4, 4)
		emitter.EmissionDirection = Enum.NormalId.Front
		emitter.Shape = Enum.ParticleEmitterShape.Box
		emitter.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
		emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
		emitter.Rate = 0
		emitter.Parent = zone
		state.emitter = emitter
	end
	return state
end

function Wind.evaluate(state, t: number)
	if state.params.Mode == "Rotate" then
		state.cframes[1] = state.base * CFrame.Angles(0, Wind.yaw(state.params, t), 0)
	end
end

function Wind.render(state, t: number)
	if state.emitter then
		local f = Wind.factor(state.params, t)
		state.emitter.Rate = state.params.StreakRate * f + (if f > 0 then 8 else 0)
	end
end

return Wind
