--!strict
--[[
	SitController (client) - 2026-12-18. Benches and the campfire logs have "SitSpot" attachments
	with a Sit prompt. Built-in Seats don't work with the custom penguin rig (the seat weld dragged
	the chair along or left the camera in the floor), so the Seats are Disabled and sitting is done
	here: the root is placed on the spot, facing its direction, and held still (anchored on this
	client; movement is client-owned in Pushy Penguins). Jump or any move key stands you up.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local SIT_HEIGHT = 1.25 -- root centre above the seat top (penguin sits low on its belly)

local sitting: BasePart? = nil
local hidden: { ProximityPrompt } = {}

local function stand()
	local root = sitting
	if not root then return end
	sitting = nil
	root.Anchored = false
	root.CFrame = root.CFrame + Vector3.new(0, 1.4, 0) + root.CFrame.LookVector * 1.5
	for _, p in hidden do p.Enabled = true end
	table.clear(hidden)
	player:SetAttribute("Sitting", false)
end

ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who ~= player or prompt.Name ~= "SitPrompt" then return end
	local spot = prompt.Parent
	if not spot or not spot:IsA("Attachment") then return end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or sitting then return end
	root.AssemblyLinearVelocity = Vector3.zero
	root.CFrame = spot.WorldCFrame + Vector3.new(0, SIT_HEIGHT, 0)
	root.Anchored = true
	sitting = root
	prompt.Enabled = false
	table.insert(hidden, prompt)
	player:SetAttribute("Sitting", true)
end)

UserInputService.JumpRequest:Connect(stand)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not sitting then return end
	local k = input.KeyCode
	if k == Enum.KeyCode.W or k == Enum.KeyCode.A or k == Enum.KeyCode.S or k == Enum.KeyCode.D
		or k == Enum.KeyCode.Up or k == Enum.KeyCode.Down or k == Enum.KeyCode.Left or k == Enum.KeyCode.Right then
		stand()
	end
end)
player.CharacterRemoving:Connect(function()
	sitting = nil
	for _, p in hidden do p.Enabled = true end
	table.clear(hidden)
end)
