--!strict
--[[
	CameraController (RunContext = Client) - stable downhill chase camera.

	While the slide controller owns the penguin (SlideState is a slide state) the camera is
	Scriptable and follows a SMOOTHED heading (velocity direction, not body wobble), sits behind
	and above, looks ahead of the penguin toward upcoming terrain, widens FOV a little with
	speed (off with ReducedMotion), and pulls in when terrain/walls are between it and the
	penguin. Airborne: keeps the last ground heading and tracks height softly.
	In the lobby it hands control back to the default camera (Custom).
	Player attribute ReducedMotion = true disables FOV kick and look-ahead sway.
--]]

local SlideView = require(script.Parent:WaitForChild("SlideView"))
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local SlideStates = require(ReplicatedStorage:WaitForChild("AvalancheRush").Shared.SlideStates)

local player = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local BASE_FOV = 70
local MAX_FOV = 84
local DISTANCE = 16
local DISTANCE_PER_SPEED = 0.08
local HEIGHT = 8.5
local LOOK_AHEAD_TIME = 0.22
local YAW_SMOOTHING = 4.5
local POSITION_SMOOTHING = 12
local HEIGHT_SMOOTHING = 6
local COLLISION_RADIUS = 0.6

local active = false
local smoothYawDir = Vector3.new(0, 0, -1)
local smoothFocus: Vector3? = nil
local smoothHeight = 0
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true

local function flat(v: Vector3, fallback: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	if f.Magnitude < 0.5 then
		return fallback
	end
	return f.Unit
end

local function setActive(on: boolean, root: BasePart?)
	if on == active then
		return
	end
	active = on
	if on and root then
		camera.CameraType = Enum.CameraType.Scriptable
		smoothYawDir = flat(root.CFrame.LookVector, Vector3.new(0, 0, -1))
		smoothFocus = root.Position
		smoothHeight = root.Position.Y
	else
		camera.CameraType = Enum.CameraType.Custom
		camera.FieldOfView = BASE_FOV
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
	end
end

RunService:BindToRenderStep("AvalancheCamera", Enum.RenderPriority.Camera.Value + 1, function(dt: number)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local state = character and SlideView.state(character)
	local shouldBeActive = root ~= nil and type(state) == "string" and SlideStates.isSlideControlled(state)
		and state ~= "Finishing"
	setActive(shouldBeActive, root)
	if not active or not root or not character then
		return
	end
	local reduced = player:GetAttribute("ReducedMotion") == true
	local velocity = root.AssemblyLinearVelocity
	local speed = velocity.Magnitude
	local airborne = state == "Airborne"

	-- heading: follow velocity when moving, otherwise body facing
	local target = flat(velocity, flat(root.CFrame.LookVector, smoothYawDir))
	local yawRate = if airborne then YAW_SMOOTHING * 0.5 else YAW_SMOOTHING
	local a = 1 - math.exp(-yawRate * dt)
	smoothYawDir = flat(smoothYawDir:Lerp(target, a), target)

	-- focus point: slightly ahead of the penguin, height smoothed (soft in the air)
	local ahead = if reduced then 0 else LOOK_AHEAD_TIME
	local desiredFocus = root.Position + Vector3.new(velocity.X, 0, velocity.Z) * ahead + Vector3.new(0, 2, 0)
	local hA = 1 - math.exp(-(if airborne then HEIGHT_SMOOTHING * 0.6 else HEIGHT_SMOOTHING) * dt)
	smoothHeight += (desiredFocus.Y - smoothHeight) * hA
	-- 2026-12-18: smooth the look-ahead OFFSET from the penguin, not the world position. World-space
	-- smoothing lagged ~speed/12 studs behind, so at very high speed the penguin ran off screen.
	local pA = 1 - math.exp(-POSITION_SMOOTHING * dt)
	local want = desiredFocus - root.Position
	local prevOff = if smoothFocus then smoothFocus - root.Position else want
	prevOff = Vector3.new(prevOff.X, 0, prevOff.Z)
	local off = prevOff:Lerp(Vector3.new(want.X, 0, want.Z), pA)
	if off.Magnitude > 40 then
		off = off.Unit * 40
	end
	-- height may lag a little (soft in the air) but never more than 8 studs
	smoothHeight = math.clamp(smoothHeight, desiredFocus.Y - 8, desiredFocus.Y + 8)
	smoothFocus = Vector3.new(root.Position.X + off.X, smoothHeight, root.Position.Z + off.Z)
	local focus = smoothFocus :: Vector3

	-- camera position behind & above
	local distance = DISTANCE + math.min(speed, 100) * DISTANCE_PER_SPEED
	local desired = focus - smoothYawDir * distance + Vector3.new(0, HEIGHT, 0)

	-- collision: pull the camera in front of anything between it and the penguin
	params.FilterDescendantsInstances = { character }
	local offset = desired - focus
	local hit = Workspace:Spherecast(focus, COLLISION_RADIUS, offset, params)
	if hit then
		desired = focus + offset.Unit * math.max(hit.Distance - 0.2, 2)
	end

	-- aim a bit ahead and below the eye line so the penguin sits in the lower-middle third
	-- and the course ahead fills the screen
	camera.CFrame = CFrame.lookAt(desired, focus + smoothYawDir * 14 + Vector3.new(0, 1.5, 0))
	local fovTarget = if reduced then BASE_FOV else BASE_FOV + (MAX_FOV - BASE_FOV) * math.clamp((speed - 30) / 60, 0, 1)
	camera.FieldOfView += (fovTarget - camera.FieldOfView) * (1 - math.exp(-4 * dt))
end)
