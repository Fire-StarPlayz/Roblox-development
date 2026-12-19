--[[
	TutorialController (RunContext = Client) - short first-time tutorial:
	  1 waddle  2 jump  3 belly slide  4 follow the trail to the Mountain Gate.
	Each step completes when you actually do it. Skipped if the player attribute TutorialDone is
	true (set by PlayerDataService from saved data). Tells the server when finished.
	Hints adapt to keyboard / gamepad / touch via UserInputService.PreferredInput.
--]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("PushyPenguins"):WaitForChild("Remotes")

-- wait for saved data (up to 6s) so returning players skip it
local t0 = os.clock()
while player:GetAttribute("DataLoaded") == nil and os.clock() - t0 < 6 do
	task.wait(0.2)
end
if player:GetAttribute("TutorialDone") then
	return
end

local hud = player:WaitForChild("PlayerGui"):WaitForChild("PenguinHUD")
local panel = Instance.new("Frame")
panel.Name = "TutorialHint"
panel.AnchorPoint = Vector2.new(0.5, 1)
panel.Position = UDim2.new(0.5, 0, 1, -110)
panel.Size = UDim2.fromOffset(460, 70)
panel.BackgroundColor3 = Color3.fromRGB(22, 36, 72)
panel.BackgroundTransparency = 0.15
panel.Parent = hud
local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 16); c.Parent = panel
local stroke = Instance.new("UIStroke"); stroke.Color = Color3.fromRGB(255, 160, 70); stroke.Thickness = 2; stroke.Parent = panel
local step = Instance.new("TextLabel")
step.BackgroundTransparency = 1
step.Size = UDim2.new(0, 60, 1, 0)
step.Font = Enum.Font.FredokaOne
step.TextSize = 30
step.TextColor3 = Color3.fromRGB(255, 180, 90)
step.Parent = panel
local text = Instance.new("TextLabel")
text.BackgroundTransparency = 1
text.Position = UDim2.fromOffset(60, 0)
text.Size = UDim2.new(1, -72, 1, 0)
text.Font = Enum.Font.FredokaOne
text.TextSize = 20
text.TextWrapped = true
text.TextXAlignment = Enum.TextXAlignment.Left
text.TextColor3 = Color3.new(1, 1, 1)
text.Parent = panel

local function input(kb: string, pad: string, touch: string): string
	local pref = UserInputService.PreferredInput
	if pref == Enum.PreferredInput.Gamepad then return pad end
	if pref == Enum.PreferredInput.Touch then return touch end
	return kb
end

local function show(n: number, msg: string)
	step.Text = tostring(n)
	text.Text = msg
	panel.Size = UDim2.fromOffset(420, 64)
	TweenService:Create(panel, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Size = UDim2.fromOffset(460, 70) }):Play()
end

local function getRoot()
	local character = player.Character or player.CharacterAdded:Wait()
	return character, character:WaitForChild("HumanoidRootPart")
end

-- 1. Waddle
show(1, input("Use W A S D to waddle around.", "Use the left stick to waddle around.", "Use the joystick to waddle around."))
local _, root = getRoot()
local start = root.Position
repeat task.wait(0.2); _, root = getRoot() until (root.Position - start).Magnitude > 14

-- 2. Jump
show(2, input("Press Space to jump. Press it again in the air for a flap jump!", "Press A to jump. Press again in the air for a flap jump!", "Tap the jump button. Tap again in the air for a flap jump!"))
local character
character, root = getRoot()
local baseY = root.Position.Y
repeat
	task.wait(0.1)
	character, root = getRoot()
	local action = character:GetAttribute("action")
until root.Position.Y > baseY + 3.5 or action == "DoubleJump"

-- 3. Belly slide
show(3, input("Run, then press Shift to belly slide! Jump while sliding to launch.", "Run, then press B to belly slide! Jump while sliding to launch.", "Run, then tap Slide to belly slide! Jump while sliding to launch."))
repeat
	task.wait(0.1)
	character = player.Character
until character and character:GetAttribute("action") == "BellySlide"

-- 4. Follow the trail to the mountain gate
show(4, "Great sliding! Follow the glowing trail to the Great Mountain.")
local gatePad: BasePart? = nil
for _, d in workspace.World.Mountain.Route:GetChildren() do
	if d:GetAttribute("CheckpointId") == "Mountain_1" then gatePad = d end
end
local beam: Beam? = nil
local function attachBeam()
	if not gatePad then return end
	local chr, r = getRoot()
	local a0 = Instance.new("Attachment"); a0.Name = "TutorialA0"; a0.Parent = r
	local a1 = gatePad:FindFirstChild("TutorialA1") or Instance.new("Attachment")
	a1.Name = "TutorialA1"; a1.Position = Vector3.new(0, 2, 0); a1.Parent = gatePad
	local b = Instance.new("Beam")
	b.Attachment0 = a0; b.Attachment1 = a1
	b.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	b.TextureMode = Enum.TextureMode.Static
	b.TextureLength = 4
	b.TextureSpeed = 1.5
	b.Width0 = 1.5; b.Width1 = 1.5
	b.FaceCamera = true
	b.LightEmission = 1
	b.Color = ColorSequence.new(Color3.fromRGB(255, 200, 100))
	b.Transparency = NumberSequence.new(0.2)
	b.Parent = r
	beam = b
end
attachBeam()
local charConn = player.CharacterAdded:Connect(function()
	task.wait(0.5)
	attachBeam()
end)
local done = false
local conn = remotes.CheckpointReached.OnClientEvent:Connect(function(id)
	if id == "Mountain_1" then done = true end
end)
repeat task.wait(0.2) until done
conn:Disconnect()
charConn:Disconnect()
if beam then beam:Destroy() end

show(5, input("You're on the mountain! Checkpoints save your spot. Press R to return to your last checkpoint.", "You're on the mountain! Press D-pad Down to return to your last checkpoint.", "You're on the mountain! Tap the ↺ button to return to your last checkpoint."))
local tutorialDone = remotes:FindFirstChild("TutorialDone")
if tutorialDone then tutorialDone:FireServer() end
player:SetAttribute("TutorialDone", true)
task.wait(7)
TweenService:Create(panel, TweenInfo.new(0.4), { BackgroundTransparency = 1 }):Play()
task.wait(0.4)
panel:Destroy()
