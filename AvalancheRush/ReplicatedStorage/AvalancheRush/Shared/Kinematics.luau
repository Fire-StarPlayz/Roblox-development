--!strict
--[[
	Kinematics - shared helpers for deterministic obstacle motion.
	REUSED VERBATIM from Pushy Penguins (ReplicatedStorage.PushyPenguins.Obstacles.Kinematics).
	Keep the two copies identical; Avalanche Rush-only obstacle types live in ObstacleTypes.
	Every obstacle pose is a pure function of synced server time, so all clients (and the
	server-side validator) agree on where an obstacle is without replicating its motion.
--]]

local Kinematics = {}

-- Synced clock: identical on server and all clients (within a few ms)
function Kinematics.now(): number
	return workspace:GetServerTimeNow()
end

-- Smooth 0..1 easing (sine in-out)
function Kinematics.ease(x: number): number
	x = math.clamp(x, 0, 1)
	return 0.5 - 0.5 * math.cos(x * math.pi)
end

-- Positive modulo that is stable for large time values
function Kinematics.cycle(t: number, period: number, phase: number?): number
	if period <= 0 then
		return 0
	end
	return (t + (phase or 0)) % period
end

function Kinematics.rotateAbout(base: CFrame, pivotLocal: Vector3, axisLocal: Vector3, angle: number): CFrame
	local axis = if axisLocal.Magnitude > 1e-6 then axisLocal.Unit else Vector3.yAxis
	return base * CFrame.new(pivotLocal) * CFrame.fromAxisAngle(axis, angle) * CFrame.new(-pivotLocal)
end

-- Read obstacle parameters from model attributes, falling back to type defaults
function Kinematics.readParams(model: Instance, defaults: { [string]: any }): { [string]: any }
	local params = {}
	for key, default in defaults do
		local value = model:GetAttribute(key)
		if value ~= nil and typeof(value) == typeof(default) then
			params[key] = value
		else
			params[key] = default
		end
	end
	return params
end

-- The moving part of an obstacle model: PrimaryPart, else a part named "Mover"
function Kinematics.getMover(model: Model): BasePart?
	if model.PrimaryPart then
		return model.PrimaryPart
	end
	local mover = model:FindFirstChild("Mover")
	if mover and mover:IsA("BasePart") then
		return mover
	end
	return nil
end

return Kinematics
