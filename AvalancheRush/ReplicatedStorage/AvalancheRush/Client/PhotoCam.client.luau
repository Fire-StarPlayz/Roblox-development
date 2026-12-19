--!strict
--[[
	PhotoCam (client, 2026-12-18) - DEV TOOL for promo screenshots, not a game feature.
	Only works for the experience owner (group rank 255) or in Studio; for everyone else this script
	stops immediately and changes nothing. No GUI is added.

	Keys (keyboard):
	  ]   next camera angle        [   previous angle (back to the normal game camera at the end)
	  \   hide / show ALL on-screen UI (game HUD + Roblox top bar) for clean shots
	Angles follow your own penguin (smoothed, framed on its travel direction):
	  Game camera > Low chase > Hero front > Side track > Drone > Orbit > Telephoto side
	Client-only camera: other players see nothing, the race is unaffected.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

local function allowed(): boolean
	if RunService:IsStudio() then
		return true
	end
	if game.CreatorType == Enum.CreatorType.Group then
		local ok, rank = pcall(function()
			return player:GetRankInGroup(game.CreatorId)
		end)
		return ok and rank >= 255
	end
	return player.UserId == game.CreatorId
end
if not allowed() then
	return
end

-- each angle: where the camera sits relative to the penguin (f = travel direction, s = right, up)
-- and where it looks; fov in degrees
type Angle = { name: string, fov: number, place: (pos: Vector3, f: Vector3, s: Vector3, t: number) -> (Vector3, Vector3) }
local UP = Vector3.yAxis
local ANGLES: { Angle } = {
	{ name = "Low chase", fov = 75, place = function(p, f, s, t)
		return p - f * 11 + UP * 2.6, p + f * 8 + UP * 1.2
	end },
	{ name = "Hero front", fov = 60, place = function(p, f, s, t)
		return p + f * 10 + UP * 2 + s * 2, p + UP * 0.8
	end },
	{ name = "Side track", fov = 55, place = function(p, f, s, t)
		return p + s * 14 + UP * 2.5 + f * 2, p + f * 2 + UP * 0.5
	end },
	{ name = "Drone", fov = 65, place = function(p, f, s, t)
		return p - f * 22 + UP * 26, p + f * 25
	end },
	{ name = "Orbit", fov = 60, place = function(p, f, s, t)
		local a = t * 0.45
		local dir = f * math.cos(a) + s * math.sin(a)
		return p + dir * 13 + UP * 3.5, p + UP * 0.6
	end },
	{ name = "Telephoto side", fov = 22, place = function(p, f, s, t)
		return p - s * 45 + UP * 4 + f * 6, p + f * 3 + UP * 0.6
	end },
}

local camera = Workspace.CurrentCamera
local index = 0 -- 0 = normal game camera
local startFov = camera.FieldOfView
local heading = Vector3.new(0, 0, -1)
local smoothPos: Vector3? = nil
local smoothLook: Vector3? = nil
local clock = 0

-- hide / show all UI
local hidden = false
local hiddenGuis: { ScreenGui } = {}
local function setHidden(on: boolean)
	hidden = on
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if on then
		table.clear(hiddenGuis)
		if pg then
			for _, g in pg:GetChildren() do
				if g:IsA("ScreenGui") and g.Enabled then
					g.Enabled = false
					table.insert(hiddenGuis, g)
				end
			end
		end
	else
		for _, g in hiddenGuis do
			if g.Parent then
				g.Enabled = true
			end
		end
		table.clear(hiddenGuis)
	end
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, not on)
		StarterGui:SetCore("TopbarEnabled", not on)
	end)
	-- billboard name tags above penguins too
	for _, d in Workspace:GetDescendants() do
		if d:IsA("BillboardGui") then
			if on and d.Enabled then
				d:SetAttribute("PhotoHidden", true)
				d.Enabled = false
			elseif not on and d:GetAttribute("PhotoHidden") then
				d:SetAttribute("PhotoHidden", nil)
				d.Enabled = true
			end
		end
	end
end

local function setIndex(i: number)
	index = i % (#ANGLES + 1)
	smoothPos, smoothLook = nil, nil
	if index == 0 then
		camera.FieldOfView = startFov
	else
		print("[PhotoCam] " .. ANGLES[index].name) -- output window only, nothing on screen
	end
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.RightBracket then
		if index == 0 then
			startFov = camera.FieldOfView
		end
		setIndex(index + 1)
	elseif input.KeyCode == Enum.KeyCode.LeftBracket then
		if index == 0 then
			startFov = camera.FieldOfView
		end
		setIndex(index - 1)
	elseif input.KeyCode == Enum.KeyCode.BackSlash then
		setHidden(not hidden)
	end
end)

-- runs after the game's own camera (AvalancheCamera, priority Camera + 1) and overrides it
RunService:BindToRenderStep("PhotoCam", Enum.RenderPriority.Last.Value + 5, function(dt)
	if index == 0 then
		return
	end
	local ch = player.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	clock += dt
	local v = root.AssemblyLinearVelocity
	local flat = Vector3.new(v.X, 0, v.Z)
	local want = if flat.Magnitude > 4 then flat.Unit else Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if want.Magnitude > 0.01 then
		heading = heading:Lerp(want.Unit, math.min(1, dt * 3)).Unit
	end
	local side = heading:Cross(UP).Unit
	local angle = ANGLES[index]
	local pos, look = angle.place(root.Position, heading, side, clock)
	-- keep the camera out of the snow
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { ch }
	local down = Workspace:Raycast(pos + UP * 30, Vector3.new(0, -60, 0), params)
	if down and pos.Y < down.Position.Y + 1 then
		pos = Vector3.new(pos.X, down.Position.Y + 1, pos.Z)
	end
	-- walls / cliffs between the penguin and the camera: pull the camera in front of them
	-- (only solid scenery: other penguins and see-through parts don't count)
	local from = root.Position + UP * 1
	local block = Workspace:Raycast(from, pos - from, params)
	if block and block.Instance.Transparency < 0.5 and not block.Instance:FindFirstAncestorWhichIsA("Model") then
		pos = block.Position - (pos - from).Unit * 1.5
	elseif block and block.Instance.Transparency < 0.5 and block.Instance:FindFirstAncestorWhichIsA("Model") then
		local m = block.Instance:FindFirstAncestorWhichIsA("Model") :: Model
		if not m:FindFirstChildOfClass("Humanoid") then
			pos = block.Position - (pos - from).Unit * 1.5
		end
	end
	-- smooth the OFFSET from the penguin (smoothing world positions lags ~10 studs at race speed)
	local base = root.Position
	local k = math.min(1, dt * 8)
	smoothPos = if smoothPos then smoothPos:Lerp(pos - base, k) else pos - base
	smoothLook = if smoothLook then smoothLook:Lerp(look - base, math.min(1, dt * 12)) else look - base
	camera.FieldOfView = angle.fov
	camera.CFrame = CFrame.lookAt(base + (smoothPos :: Vector3), base + (smoothLook :: Vector3))
end)
