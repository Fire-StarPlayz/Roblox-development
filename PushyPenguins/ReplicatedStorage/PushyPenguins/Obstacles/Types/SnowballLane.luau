--!strict
-- Obstacle type: SnowballLane
-- API: defaults, setup(model, params, isClient) -> state (state.parts / state.cframes arrays),
--      evaluate(state, t) fills state.cframes (pure function of synced time t),
--      solid(state, i, t) -> bool (optional, for validator), render(state, t) (optional, client visuals)
local Kinematics = require(script.Parent.Parent.Kinematics)

-- Rolling snowballs: balls roll along the lane part's LookVector every Interval seconds.
-- Ball positions are computed from time, so every player sees the same balls (client-local parts).
local SnowballLane = {}
SnowballLane.defaults = { Interval = 2.5, Speed = 18, Radius = 2.5, Phase = 0, Knockback = 18, KnockbackHeight = 2 }

function SnowballLane.setup(model: Model, params, isClient: boolean)
	local lane = Kinematics.getMover(model) :: BasePart
	local length = lane.Size.Z
	local count = math.ceil((length / params.Speed) / params.Interval) + 1
	local state = {
		params = params, lane = lane.CFrame, length = length, count = count,
		parts = {}, bases = {}, cframes = {}, noVelocity = false,
	}
	if isClient then
		local folder = Instance.new("Folder")
		folder.Name = "LocalSnowballs"
		folder.Parent = model
		for i = 1, count do
			local ball = Instance.new("Part")
			ball.Name = "Snowball"
			ball.Shape = Enum.PartType.Ball
			ball.Size = Vector3.one * params.Radius * 2
			ball.Material = Enum.Material.Snow
			ball.Color = Color3.fromRGB(248, 252, 255)
			ball.Anchored = true
			ball.CanCollide = false
			ball.CanTouch = false
			ball.CastShadow = true
			ball:SetAttribute("KnockbackSpeed", params.Knockback)
			ball:SetAttribute("KnockbackHeight", params.KnockbackHeight)
			ball:AddTag("Hazard")
			ball.Parent = folder
			state.parts[i] = ball
			state.cframes[i] = lane.CFrame
		end
	end
	return state
end

function SnowballLane.evaluate(state, t: number)
	local p = state.params
	local c = Kinematics.cycle(t, p.Interval, p.Phase)
	local startCF = state.lane * CFrame.new(0, -state.lane.Position.Y + state.lane.Position.Y, state.length / 2)
	for i = 1, #state.parts do
		local age = c + (i - 1) * p.Interval -- seconds since this ball spawned
		local along = age * p.Speed
		local cf
		if along > state.length then
			cf = startCF * CFrame.new(0, -500, 0) -- parked out of the way
		else
			local roll = -along / p.Radius
			cf = startCF * CFrame.new(0, 0, -along) * CFrame.Angles(roll, 0, 0)
		end
		state.cframes[i] = cf
	end
end

return SnowballLane
