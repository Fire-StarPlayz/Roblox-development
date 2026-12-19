--!strict
--[[
	SlideMath - pure helper functions for downhill sliding (no instances, no state).
	Used by the client controller and (later) by server plausibility checks, so both agree.
--]]

local SlideMath = {}

function SlideMath.projectOnPlane(v: Vector3, n: Vector3): Vector3
	return v - n * v:Dot(n)
end

-- Gravity component along a surface with unit normal n (studs/s^2). Magnitude = g*sin(slope).
function SlideMath.downhill(n: Vector3, g: number): Vector3
	local gravity = Vector3.new(0, -g, 0)
	return gravity - n * gravity:Dot(n)
end

-- Slope angle in degrees for a surface normal
function SlideMath.slopeDegrees(n: Vector3): number
	return math.deg(math.acos(math.clamp(n.Y, -1, 1)))
end

-- Rotate v around unit axis by angle (radians, right-handed)
function SlideMath.rotate(v: Vector3, axis: Vector3, angle: number): Vector3
	return CFrame.fromAxisAngle(axis, angle) * v
end

-- Signed angle (radians) from a to b around axis
function SlideMath.signedAngle(a: Vector3, b: Vector3, axis: Vector3): number
	local cross = a:Cross(b)
	return math.atan2(cross:Dot(axis), a:Dot(b))
end

function SlideMath.lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Frame-rate independent smoothing factor
function SlideMath.alpha(rate: number, dt: number): number
	return 1 - math.exp(-rate * dt)
end

function SlideMath.safeUnit(v: Vector3, fallback: Vector3): Vector3
	local m = v.Magnitude
	if m < 1e-4 or m ~= m then
		return fallback
	end
	return v / m
end

-- Is a world point inside an (unrotated-size) part box?
function SlideMath.insideBox(cf: CFrame, size: Vector3, point: Vector3, margin: number?): boolean
	local p = cf:PointToObjectSpace(point)
	local m = margin or 0
	return math.abs(p.X) <= size.X / 2 + m and math.abs(p.Y) <= size.Y / 2 + m and math.abs(p.Z) <= size.Z / 2 + m
end

-- Turn rate (deg/s) at a given speed
function SlideMath.turnRate(speed: number, low: number, high: number, ref: number): number
	return SlideMath.lerp(low, high, math.clamp(speed / ref, 0, 1))
end

return SlideMath
