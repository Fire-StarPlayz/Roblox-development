--[[
	CheckpointController (RunContext = Client)
	  * Shows a toast + local celebration when the server confirms a checkpoint.
	  * Recolors checkpoint pads you've activated (per-player, local only).
	  * ReturnToCheckpoint input action (R / D-pad down / touch button) asks the server
	    to teleport you back (server validates and rate limits).
--]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("PushyPenguins"):WaitForChild("Remotes")
local checkpointReached = remotes:WaitForChild("CheckpointReached") :: RemoteEvent
local requestRespawn = remotes:WaitForChild("RequestRespawn") :: RemoteEvent
local returnAction = ReplicatedStorage:WaitForChild("Inputs"):WaitForChild("PenguinContext"):WaitForChild("ReturnToCheckpoint") :: InputAction

local hud = player:WaitForChild("PlayerGui"):WaitForChild("PenguinHUD")
local toast = hud:WaitForChild("Toast") :: Frame
local returnButton = hud:WaitForChild("ReturnButton") :: GuiButton

local ACTIVE_COLOR = Color3.fromRGB(90, 230, 140)
local SHOWN = UDim2.new(0.5, 0, 0, 20)
local HIDDEN = UDim2.new(0.5, 0, 0, -120)

local toastToken = 0
local function showToast(title: string, subtitle: string)
	toastToken += 1
	local token = toastToken
	local titleLabel = toast:FindFirstChild("Title") :: TextLabel
	local subtitleLabel = toast:FindFirstChild("Subtitle") :: TextLabel
	titleLabel.Text = title
	subtitleLabel.Text = subtitle
	TweenService:Create(toast, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = SHOWN }):Play()
	task.delay(2.2, function()
		if token == toastToken then
			TweenService:Create(toast, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = HIDDEN }):Play()
		end
	end)
end

local function findCheckpoint(id: string): BasePart?
	for _, part in CollectionService:GetTagged("Checkpoint") do
		if part:GetAttribute("CheckpointId") == id then
			return part :: BasePart
		end
	end
	return nil
end

local function celebrate(part: BasePart)
	part.Color = ACTIVE_COLOR
	local attachment = Instance.new("Attachment")
	attachment.Position = Vector3.new(0, part.Size.Y / 2 + 0.5, 0)
	attachment.Parent = part
	local burst = Instance.new("ParticleEmitter")
	burst.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	burst.Color = ColorSequence.new(Color3.fromRGB(180, 240, 255), Color3.fromRGB(255, 220, 120))
	burst.Size = NumberSequence.new(0.8, 0)
	burst.Lifetime = NumberRange.new(0.6, 1.0)
	burst.Speed = NumberRange.new(10, 18)
	burst.SpreadAngle = Vector2.new(60, 60)
	burst.Acceleration = Vector3.new(0, -20, 0)
	burst.Rate = 0
	burst.Parent = attachment
	burst:Emit(40)
	task.delay(2, attachment.Destroy, attachment)
end

checkpointReached.OnClientEvent:Connect(function(id: string, course: string, order: number, region: string, isNew: boolean)
	local part = findCheckpoint(id)
	if isNew then
		showToast("Checkpoint " .. order .. "!", region)
		if part then
			celebrate(part)
		end
	else
		showToast("Respawn set", region .. " - checkpoint " .. order)
	end
end)

returnAction.Pressed:Connect(function()
	requestRespawn:FireServer()
end)

-- Only show the on-screen return button for touch players
local function updateButton()
	returnButton.Visible = UserInputService.PreferredInput == Enum.PreferredInput.Touch
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(updateButton)
updateButton()
