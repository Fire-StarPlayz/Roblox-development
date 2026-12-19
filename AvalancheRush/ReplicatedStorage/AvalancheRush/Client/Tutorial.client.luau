--!strict
--[[
	Tutorial (client) - Milestone 9. A short learn-by-doing guide shown once (profile
	avalanche.tutorialDone), and again from Settings > Tutorial > REPLAY.
	Steps complete from what the penguin actually does (read through SlideView / player attributes),
	never from timers, except the snowflake step which moves on after 25 s so nobody gets stuck:
	  1 start sliding  2 steer both ways  3 jump  4 brake  5 grab a snowflake  6 reach the finish
	Text matches the current input (keyboard / touch / gamepad). SKIP button (gamepad: R3) ends it.
	While it runs, Player attribute TutorialActive = true hides the controls card (no double hints).
	Display only: it doesn't change movement or rewards.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local Client = AR:WaitForChild("Client")
local SlideView = require(Client:WaitForChild("SlideView"))
local SlideStates = require(AR.Shared.SlideStates)
local UISettings = require(Client:WaitForChild("UISettings"))
UISettings.start()
local player = Players.LocalPlayer

local NAVY = Color3.fromRGB(18, 32, 68)
local ICE = Color3.fromRGB(225, 240, 255)
local CYAN = Color3.fromRGB(60, 220, 255)
local GOLD = Color3.fromRGB(255, 220, 90)
local LIME = Color3.fromRGB(150, 255, 90)

type Step = { key: string, text: { kb: string, touch: string, pad: string }, done: (any) -> boolean, timeout: number? }

local function inputKind(): string
	local p = UserInputService.PreferredInput
	return if p == Enum.PreferredInput.Gamepad then "pad" elseif p == Enum.PreferredInput.Touch then "touch" else "kb"
end
local function sliding(): boolean
	return SlideStates.isSlideControlled(SlideView.state(player.Character))
end

local STEPS: { Step } = {
	{ key = "start", text = { kb = "Waddle into the glowing gate to start sliding!", touch = "Walk into the glowing gate to start sliding!", pad = "Walk into the glowing gate to start sliding!" },
		done = function() return sliding() end },
	{ key = "steer", text = { kb = "Steer left and right with A / D (or the arrow keys)", touch = "Steer with the < and > buttons", pad = "Steer left and right with the left stick" },
		done = function(s)
			local v = SlideView.steer(player.Character)
			if v < -0.3 then s.left = true end
			if v > 0.3 then s.right = true end
			return s.left == true and s.right == true
		end },
	{ key = "jump", text = { kb = "Press Space to jump", touch = "Tap JUMP to jump", pad = "Press A to jump" },
		done = function() return SlideView.state(player.Character) == "Airborne" end },
	{ key = "brake", text = { kb = "Hold S to brake when it gets too fast", touch = "Hold BRAKE to slow down", pad = "Hold LT to brake" },
		done = function() return SlideView.braking(player.Character) end },
	{ key = "flake", text = { kb = "Grab a blue snowflake - they fill your Flow and your Snowflakes", touch = "Grab a blue snowflake - they fill your Flow and your Snowflakes", pad = "Grab a blue snowflake - they fill your Flow and your Snowflakes" },
		done = function(s)
			local n = player:GetAttribute("RunFlakes") or 0
			s.base = s.base or n
			return n > s.base
		end, timeout = 25 },
	{ key = "finish", text = { kb = "Ride to the finish! Dodge snowballs, R starts over anytime", touch = "Ride to the finish! Dodge snowballs, START starts over anytime", pad = "Ride to the finish! Dodge snowballs, Y starts over anytime" },
		done = function() return SlideView.state(player.Character) == "Finishing" or (not sliding() and player:GetAttribute("RunActive") ~= true) end },
}

local gui = Instance.new("ScreenGui")
gui.Name = "TutorialHUD"
gui.ResetOnSpawn = false
gui.DisplayOrder = 5
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")
local card = Instance.new("Frame")
card.Name = "Card"
card.AnchorPoint = Vector2.new(0.5, 0)
card.Position = UDim2.new(0.5, 0, 0, 96)
card.Size = UDim2.fromOffset(460, 74)
card.BackgroundColor3 = NAVY
card.BackgroundTransparency = 0.1
card.Parent = gui
local c = Instance.new("UICorner")
c.CornerRadius = UDim.new(0, 14)
c.Parent = card
local st = Instance.new("UIStroke")
st.Color, st.Thickness = GOLD, 2
st.Parent = card
local function lbl(props): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency, l.Font, l.TextScaled, l.TextColor3 = 1, Enum.Font.FredokaOne, true, ICE
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = card
	return l
end
local stepLabel = lbl({ Position = UDim2.fromOffset(14, 6), Size = UDim2.new(1, -110, 0, 18), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOLD, Text = "" })
local textLabel = lbl({ Position = UDim2.fromOffset(14, 26), Size = UDim2.new(1, -28, 0, 40), TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, Text = "" })
local skip = Instance.new("TextButton")
skip.Name = "Skip"
skip.Position, skip.Size = UDim2.new(1, -92, 0, 6), UDim2.fromOffset(80, 20)
skip.BackgroundColor3, skip.Font, skip.TextScaled, skip.TextColor3, skip.Text = CYAN, Enum.Font.FredokaOne, true, NAVY, "SKIP"
skip.Selectable = false -- never steal gamepad focus mid-slide
local sc = Instance.new("UICorner")
sc.CornerRadius = UDim.new(0, 8)
sc.Parent = skip
skip.Parent = card

local active = false
local token = 0
local function finish(completed: boolean)
	if not active then
		return
	end
	active = false
	token += 1
	player:SetAttribute("TutorialActive", false)
	UISettings.set("tutorialDone", true)
	if completed then
		stepLabel.Text = "TUTORIAL COMPLETE"
		textLabel.Text = "You're ready! Race other penguins, grab Snowflakes and earn new looks in the Locker."
		textLabel.TextColor3 = LIME
		task.wait(4)
	end
	if not active then
		gui.Enabled = false
	end
end

local function run()
	if active then
		return
	end
	active = true
	token += 1
	local my = token
	gui.Enabled = true
	textLabel.TextColor3 = ICE
	player:SetAttribute("TutorialActive", true)
	for i, step in STEPS do
		local state = {}
		local t0 = os.clock()
		stepLabel.Text = string.format("TUTORIAL  %d / %d", i, #STEPS)
		textLabel.Text = step.text[inputKind()]
		if UISettings.get("reducedMotion") ~= true then
			card.Position = UDim2.new(0.5, 0, 0, 84)
			TweenService:Create(card, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Position = UDim2.new(0.5, 0, 0, 96) }):Play()
		end
		while true do
			task.wait(0.1)
			if token ~= my then
				return
			end
			textLabel.Text = step.text[inputKind()]
			if step.done(state) or (step.timeout and os.clock() - t0 > step.timeout) then
				break
			end
			-- if the run ends early (restart / race reset) the run steps wait for the next slide
			if i > 1 and i < #STEPS and not sliding() then
				textLabel.Text = "Start a new slide to keep going: " .. step.text[inputKind()]
			end
		end
		stepLabel.Text = string.format("TUTORIAL  %d / %d  - nice!", i, #STEPS)
		task.wait(0.6)
		if token ~= my then
			return
		end
	end
	finish(true)
end

skip.Activated:Connect(function()
	finish(false)
end)
UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.ButtonR3 and active then
		finish(false)
	end
end)
RunService.RenderStepped:Connect(function()
	if active then
		skip.Text = if inputKind() == "pad" then "SKIP (R3)" else "SKIP"
	end
end)
player:GetAttributeChangedSignal("TutorialReplay"):Connect(function()
	task.spawn(run)
end)

-- first visit: wait for the profile, then start unless already done
local t0 = os.clock()
while not UISettings.loaded and os.clock() - t0 < 30 do
	task.wait(0.25)
end
if UISettings.loaded and not UISettings.tutorialDone then
	task.spawn(run)
end
