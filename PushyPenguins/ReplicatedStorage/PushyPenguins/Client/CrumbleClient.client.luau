--[[
	CrumbleClient (RunContext = Client) - cracked-ice tiles that break under YOUR penguin.

	Parts tagged "Crumble": when your penguin stands on one it shakes and tints (CrumbleDelay,
	default 0.45s), then drops away and stops being solid for you, and regrows after Respawn
	(default 3.5s). Purely local: every player gets their own fresh tiles, so nobody can break
	the path for someone else. One Heartbeat loop for all tiles (a single downward raycast).
--]]
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include
local function refresh() params.FilterDescendantsInstances = CollectionService:GetTagged("Crumble") end
refresh()
CollectionService:GetInstanceAddedSignal("Crumble"):Connect(refresh)
CollectionService:GetInstanceRemovedSignal("Crumble"):Connect(refresh)

-- crack sound (2D: only you hear your own tiles break)
local SoundService = game:GetService("SoundService")
local crackPlayer = Instance.new("AudioPlayer")
crackPlayer.Name = "IceCrack"
crackPlayer.Asset = "rbxassetid://9114858583" -- ProSoundEffects: ice crackle, large block cracks
crackPlayer.Volume = 0.55
crackPlayer.Parent = SoundService
local crackOut = Instance.new("AudioDeviceOutput"); crackOut.Parent = crackPlayer
local crackWire = Instance.new("Wire"); crackWire.SourceInstance = crackPlayer; crackWire.TargetInstance = crackOut; crackWire.Parent = crackPlayer

local busy: { [BasePart]: boolean } = {}
local CRACK = Color3.fromRGB(120, 150, 185)

local function num(p: Instance, name: string, default: number): number
	local v = p:GetAttribute(name)
	return if type(v) == "number" then v else default
end

local function crumble(tile: BasePart)
	busy[tile] = true
	local home = tile.CFrame
	local color, transparency = tile.Color, tile.Transparency
	local delayTime = num(tile, "CrumbleDelay", 0.45)
	local respawn = num(tile, "Respawn", 3.5)
	crackPlayer.TimePosition = 0
	crackPlayer:Play()
	-- warning: shake + tint toward cracked grey-blue
	local start = os.clock()
	while os.clock() - start < delayTime and tile.Parent do
		local k = (os.clock() - start) / delayTime
		tile.Color = color:Lerp(CRACK, k)
		tile.CFrame = home * CFrame.new(math.random() * 0.24 - 0.12, 0, math.random() * 0.24 - 0.12)
		RunService.Heartbeat:Wait()
	end
	if not tile.Parent then busy[tile] = nil return end
	-- break: no longer solid for this player, sink and fade
	tile.CanCollide = false
	tile.CFrame = home
	local tw = TweenService:Create(tile, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = home * CFrame.new(0, -9, 0) * CFrame.Angles(0.3, 0, 0.2), Transparency = 1 })
	tw:Play()
	task.wait(respawn)
	if tile.Parent then
		tile.CFrame = home * CFrame.new(0, -1.5, 0)
		tile.Color = color
		TweenService:Create(tile, TweenInfo.new(0.35, Enum.EasingStyle.Back), { CFrame = home, Transparency = transparency }):Play()
		task.wait(0.35)
		tile.CanCollide = true
	end
	busy[tile] = nil
end

RunService.Heartbeat:Connect(function()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or #params.FilterDescendantsInstances == 0 then return end
	local hit = workspace:Raycast(root.Position, Vector3.new(0, -4.2, 0), params)
	if hit and hit.Instance:IsA("BasePart") and not busy[hit.Instance] and hit.Instance.CanCollide then
		task.spawn(crumble, hit.Instance)
	end
end)
