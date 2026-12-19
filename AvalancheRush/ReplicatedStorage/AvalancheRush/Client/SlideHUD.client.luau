--[[
	SlideHUD (RunContext = Client) - Milestone 1 downhill HUD, built in code.
	  Bottom centre : speedometer (bar + number; studs/s, the real configured movement value;
	                  bar turns orange above MaxSpeed = boosted range)
	  Top centre    : run timer + state hint
	  Centre        : short feedback pops (SlideFeedback attribute from the controller)
	  Left          : controls card (shown on first slide; H toggles)
	  Touch (PreferredInput = Touch): big Left / Right / Jump / Brake buttons wired into the
	                  Input Action System as InputBinding.UIButton; Restart button always.
	Palette: ice blue, cyan, white, navy, lime for success, warm orange for boost.
--]]

local SlideView = require(script.Parent:WaitForChild("SlideView"))
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local Config = require(AR.Config.SlidePhysicsConfig)
local SlideStates = require(AR.Shared.SlideStates)
-- Server Authority: input contexts live under the Player (cloned by the server from templates)
local context = Players.LocalPlayer:WaitForChild("GameplayContext")
local globalContext = Players.LocalPlayer:WaitForChild("GameplayGlobalContext")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local NAVY = Color3.fromRGB(18, 32, 68)
local ICE = Color3.fromRGB(170, 225, 255)
local CYAN = Color3.fromRGB(60, 220, 255)
local WHITE = Color3.fromRGB(255, 255, 255)
local LIME = Color3.fromRGB(150, 255, 90)
local ORANGE = Color3.fromRGB(255, 160, 60)
local PINK = Color3.fromRGB(255, 120, 200)

local function corner(parent, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r or 12)
	c.Parent = parent
end
local function stroke(parent, color, thickness)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness or 2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end
local function label(parent, props)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = WHITE
	l.TextScaled = true
	for k, v in props do
		l[k] = v
	end
	l.Parent = parent
	return l
end

local gui = Instance.new("ScreenGui")
gui.Name = "SlideHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

-- Speedometer ------------------------------------------------------------
local speedo = Instance.new("Frame")
speedo.Name = "Speedometer"
speedo.AnchorPoint = Vector2.new(0.5, 1)
speedo.Position = UDim2.new(0.5, 0, 1, -8)
speedo.Size = UDim2.fromOffset(230, 52)
speedo.BackgroundColor3 = NAVY
speedo.BackgroundTransparency = 0.25
speedo.Visible = false
speedo.Parent = gui
corner(speedo, 16)
stroke(speedo, ICE, 2)
local speedText = label(speedo, { Size = UDim2.new(0, 70, 1, -8), Position = UDim2.fromOffset(6, 4), Text = "0", TextXAlignment = Enum.TextXAlignment.Right })
label(speedo, { Size = UDim2.new(0, 50, 0, 14), Position = UDim2.fromOffset(84, 32), Text = "studs/s", TextColor3 = ICE, TextXAlignment = Enum.TextXAlignment.Left })
local barBack = Instance.new("Frame")
barBack.Position = UDim2.fromOffset(84, 10)
barBack.Size = UDim2.new(1, -96, 0, 16)
barBack.BackgroundColor3 = Color3.fromRGB(40, 60, 110)
barBack.Parent = speedo
corner(barBack, 9)
local bar = Instance.new("Frame")
bar.Size = UDim2.fromScale(0, 1)
bar.BackgroundColor3 = CYAN
bar.Parent = barBack
corner(bar, 9)
-- tick marking the normal max speed
local tick = Instance.new("Frame")
tick.Size = UDim2.new(0, 3, 1, 6)
tick.AnchorPoint = Vector2.new(0.5, 0.5)
tick.Position = UDim2.new(Config.MaxSpeed / Config.MaxBoostSpeed, 0, 0.5, 0)
tick.BackgroundColor3 = WHITE
tick.Parent = barBack

-- Snow Charge meter (2026-12-18) ----------------------------------------
-- Reads the simulation's root attribute "Charge" (0..1). Full = press boost for a Snow Rocket.
local charge = Instance.new("Frame")
charge.Name = "SnowCharge"
charge.AnchorPoint = Vector2.new(0.5, 1)
charge.Position = UDim2.new(0.5, 0, 1, -66)
charge.Size = UDim2.fromOffset(230, 34)
charge.BackgroundColor3 = NAVY
charge.BackgroundTransparency = 0.25
charge.Visible = false
charge.Parent = gui
corner(charge, 12)
local chargeStroke = stroke(charge, ICE, 2)
local chargeBack = Instance.new("Frame")
chargeBack.Position = UDim2.fromOffset(8, 7)
chargeBack.Size = UDim2.new(1, -16, 1, -14)
chargeBack.BackgroundColor3 = Color3.fromRGB(40, 60, 110)
chargeBack.Parent = charge
corner(chargeBack, 8)
local chargeFill = Instance.new("Frame")
chargeFill.Size = UDim2.fromScale(0, 1)
chargeFill.BackgroundColor3 = WHITE
chargeFill.Parent = chargeBack
corner(chargeFill, 8)
local chargeGrad = Instance.new("UIGradient")
chargeGrad.Color = ColorSequence.new(Color3.fromRGB(120, 220, 255), Color3.fromRGB(255, 160, 70))
chargeGrad.Parent = chargeFill
local chargeText = label(chargeBack, { Size = UDim2.fromScale(1, 1), Text = "SNOW CHARGE", TextColor3 = WHITE, TextStrokeColor3 = NAVY, TextStrokeTransparency = 0.2, ZIndex = 3 })

-- Timer + hint ---------------------------------------------------------
local top = Instance.new("Frame")
top.AnchorPoint = Vector2.new(0.5, 0)
top.Position = UDim2.new(0.5, 0, 0, 10)
top.Size = UDim2.fromOffset(220, 46)
top.BackgroundColor3 = NAVY
top.BackgroundTransparency = 0.25
top.Visible = false
top.Parent = gui
corner(top, 14)
stroke(top, ICE, 2)
local timerText = label(top, { Size = UDim2.new(1, -16, 1, -8), Position = UDim2.fromOffset(8, 4), Text = "0:00.00" })

local hint = label(gui, {
	Name = "Hint", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 62),
	Size = UDim2.fromOffset(520, 26), Text = "", TextColor3 = WHITE, TextStrokeTransparency = 0.4,
})

-- Feedback pop ---------------------------------------------------------
local pop = label(gui, {
	Name = "Feedback", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.32),
	Size = UDim2.fromOffset(420, 54), Text = "", TextTransparency = 1, TextStrokeTransparency = 1,
	TextStrokeColor3 = NAVY,
})
local popScale = Instance.new("UIScale")
popScale.Parent = pop
local KIND_COLORS = { finish = LIME, land = LIME, boost = ORANGE, bump = PINK, recover = CYAN, info = WHITE,
	trick = Color3.fromRGB(255, 215, 80), item = CYAN, shield = CYAN }
local popToken = 0
local function showPop(text, kind)
	popToken += 1
	local token = popToken
	pop.Text = text
	pop.TextColor3 = KIND_COLORS[kind] or WHITE
	pop.TextTransparency = 0
	pop.TextStrokeTransparency = 0.2
	popScale.Scale = 0.6
	TweenService:Create(popScale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(if kind == "finish" then 3 else 0.9, function()
		if token ~= popToken then
			return
		end
		TweenService:Create(pop, TweenInfo.new(0.3), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	end)
end
player:GetAttributeChangedSignal("SlideFeedback"):Connect(function()
	local v = player:GetAttribute("SlideFeedback")
	if type(v) ~= "string" then
		return
	end
	local text, kind = string.match(v, "^(.-)|(.-)|")
	if text then
		showPop(text, kind)
	end
end)

-- Controls card --------------------------------------------------------
local controls = Instance.new("Frame")
controls.Name = "Controls"
controls.Position = UDim2.new(0, 14, 0.5, -95)
controls.Size = UDim2.fromOffset(240, 266)
controls.BackgroundColor3 = NAVY
controls.BackgroundTransparency = 0.2
controls.Visible = false
controls.Parent = gui
corner(controls, 14)
stroke(controls, CYAN, 2)
local list = Instance.new("UIListLayout")
list.Padding = UDim.new(0, 4)
list.Parent = controls
local pad = Instance.new("UIPadding")
pad.PaddingLeft = UDim.new(0, 12)
pad.PaddingTop = UDim.new(0, 8)
pad.PaddingRight = UDim.new(0, 12)
pad.Parent = controls
local controlLines = {}
for i = 1, 9 do
	controlLines[i] = label(controls, { Size = UDim2.new(1, 0, 0, 22), TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = i, Text = "" })
end
local function refreshControls()
	local input = UserInputService.PreferredInput
	local lines
	if input == Enum.PreferredInput.Gamepad then
		lines = { "You slide automatically!", "Left stick  - steer", "A  - jump", "A in the air  - trick!", "LT  - brake", "RT  - Snow Rocket (full meter)", "LB  - use power-up", "Y  - back to start", "" }
	elseif input == Enum.PreferredInput.Touch then
		lines = { "You slide automatically!", "< >  - steer", "JUMP  - jump", "JUMP in the air  - trick!", "BRAKE  - slow down", "ROCKET  - boost (full meter)", "ITEM  - use power-up", "START  - back to start", "" }
	else
		lines = { "You slide automatically!", "A / D  or  < >  - steer", "Space  - jump", "Space in the air  - trick!", "S  - brake", "Shift / E  - Snow Rocket", "Q  - use power-up", "R  - back to start", "H  - hide this card" }
	end
	controlLines[1].TextColor3 = LIME
	for i, text in lines do
		controlLines[i].Text = text
		controlLines[i].Visible = text ~= ""
	end
end
refreshControls()
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refreshControls)
-- 2026-12-18: the card starts hidden; a small "Controls" chip shows how to open it (H, or click/tap)
local controlsDismissed = true
local chip = Instance.new("TextButton")
chip.Name = "ControlsChip"
chip.Position = UDim2.new(0, 12, 0, 162)
chip.Size = UDim2.fromOffset(132, 30)
chip.BackgroundColor3 = NAVY
chip.BackgroundTransparency = 0.2
chip.Font = Enum.Font.FredokaOne
chip.TextSize = 16
chip.TextColor3 = WHITE
chip.Text = ""
chip.Visible = false
chip.Parent = gui
corner(chip, 15)
stroke(chip, ICE, 2)
local function toggleControls()
	controls.Visible = not controls.Visible
	controlsDismissed = not controls.Visible
end
chip.Activated:Connect(toggleControls)
UserInputService.InputBegan:Connect(function(input, processed)
	-- UI-only toggle (not gameplay), so a plain key check is fine here
	if not processed and input.KeyCode == Enum.KeyCode.H then
		toggleControls()
	end
end)

-- Touch buttons --------------------------------------------------------
local touchFrame = Instance.new("Frame")
touchFrame.Name = "TouchControls"
touchFrame.BackgroundTransparency = 1
touchFrame.Size = UDim2.fromScale(1, 1)
touchFrame.Visible = false
touchFrame.Parent = gui
local function touchButton(name, text, pos, size, color)
	local b = Instance.new("TextButton")
	b.Name = name
	b.Text = text
	b.Font = Enum.Font.FredokaOne
	b.TextScaled = true
	b.TextColor3 = WHITE
	b.BackgroundColor3 = color
	b.BackgroundTransparency = 0.25
	b.AutoButtonColor = true
	b.Position = pos
	b.Size = size
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.Parent = touchFrame
	corner(b, 40)
	stroke(b, WHITE, 2)
	return b
end
local leftBtn = touchButton("Left", "<", UDim2.new(0, 80, 1, -110), UDim2.fromOffset(100, 100), NAVY)
local rightBtn = touchButton("Right", ">", UDim2.new(0, 195, 1, -110), UDim2.fromOffset(100, 100), NAVY)
local jumpBtn = touchButton("Jump", "JUMP", UDim2.new(1, -90, 1, -120), UDim2.fromOffset(120, 120), Color3.fromRGB(40, 150, 220))
local brakeBtn = touchButton("Brake", "BRAKE", UDim2.new(1, -210, 1, -80), UDim2.fromOffset(90, 90), Color3.fromRGB(200, 80, 120))
local rocketBtn = touchButton("Rocket", "ROCKET", UDim2.new(1, -90, 1, -250), UDim2.fromOffset(96, 96), ORANGE)
local itemBtn = touchButton("Item", "ITEM", UDim2.new(1, -212, 1, -195), UDim2.fromOffset(88, 88), Color3.fromRGB(60, 170, 230))

-- Power-up slot (2026-12-18) -----------------------------------------------
-- Root attrs Item / ItemN (simulation). A short slot-machine roll plays when a box hands one out.
local ItemRoll = require(AR.Shared.ItemRoll)
local ITEM_LOOKS = {
	fish = { color = Color3.fromRGB(70, 170, 255) },
	fish3 = { color = Color3.fromRGB(35, 160, 170) },
	bubble = { color = Color3.fromRGB(120, 90, 220) },
	snowman = { color = Color3.fromRGB(80, 190, 140) },
	snowball = { color = Color3.fromRGB(60, 110, 210) },
}
local slot = Instance.new("Frame")
slot.Name = "ItemSlot"
slot.AnchorPoint = Vector2.new(1, 1)
slot.Position = UDim2.new(0.5, -125, 1, -66)
slot.Size = UDim2.fromOffset(76, 76)
slot.BackgroundColor3 = NAVY
slot.BackgroundTransparency = 0.2
slot.Visible = false
slot.Parent = gui
corner(slot, 16)
local slotStroke = stroke(slot, ICE, 2)
local slotTile = Instance.new("Frame")
slotTile.Position = UDim2.fromOffset(6, 6)
slotTile.Size = UDim2.new(1, -12, 1, -12)
slotTile.BackgroundColor3 = Color3.fromRGB(40, 60, 110)
slotTile.Parent = slot
corner(slotTile, 12)
local slotGrad = Instance.new("UIGradient")
slotGrad.Rotation = 90
slotGrad.Transparency = NumberSequence.new(0, 0.25)
slotGrad.Parent = slotTile
-- drawn icons (plain GUI shapes, readable at a glance; no image assets)
local function blob(parent, x, y, w, h, color, round, z)
	local f = Instance.new("Frame")
	f.BorderSizePixel = 0
	f.Position = UDim2.fromScale(x, y)
	f.Size = UDim2.fromScale(w, h)
	f.BackgroundColor3 = color
	f.ZIndex = z or 2
	f.Parent = parent
	if round then
		local cr = Instance.new("UICorner")
		cr.CornerRadius = UDim.new(1, 0)
		cr.Parent = f
	end
	return f
end
local INK = Color3.fromRGB(20, 30, 60)
local function fishIcon(parent, x, y, s)
	local tail = blob(parent, x + 0.56 * s, y + 0.2 * s, 0.36 * s, 0.36 * s, Color3.fromRGB(255, 130, 40), false, 2)
	tail.Rotation = 45
	local body = blob(parent, x, y + 0.12 * s, 0.68 * s, 0.52 * s, Color3.fromRGB(255, 170, 60), true, 3)
	local st = Instance.new("UIStroke")
	st.Color = INK
	st.Thickness = 2
	st.Parent = body
	blob(parent, x + 0.12 * s, y + 0.26 * s, 0.14 * s, 0.14 * s, WHITE, true, 4)
	blob(parent, x + 0.15 * s, y + 0.29 * s, 0.07 * s, 0.07 * s, INK, true, 5)
end
local icons = {}
local function newIcon(kind)
	local f = Instance.new("Frame")
	f.BackgroundTransparency = 1
	f.Size = UDim2.fromScale(1, 1)
	f.Visible = false
	f.ZIndex = 2
	f.Parent = slotTile
	if kind == "fish" then
		fishIcon(f, 0.08, 0.12, 0.9)
	elseif kind == "fish3" then
		fishIcon(f, 0.05, 0.02, 0.5)
		fishIcon(f, 0.45, 0.3, 0.5)
		fishIcon(f, 0.05, 0.55, 0.5)
	elseif kind == "bubble" then
		local b = blob(f, 0.14, 0.14, 0.72, 0.72, Color3.fromRGB(170, 225, 255), true, 2)
		b.BackgroundTransparency = 0.45
		local st = Instance.new("UIStroke")
		st.Color = WHITE
		st.Thickness = 3
		st.Parent = b
		blob(f, 0.28, 0.26, 0.16, 0.16, WHITE, true, 3)
	elseif kind == "snowman" then
		for _, c in { { 0.24, 0.46, 0.52 }, { 0.32, 0.2, 0.36 } } do
			local ball = blob(f, c[1], c[2], c[3], c[3], WHITE, true, 2)
			local st = Instance.new("UIStroke")
			st.Color = INK
			st.Thickness = 1.5
			st.Parent = ball
		end
		blob(f, 0.36, 0.06, 0.28, 0.16, INK, false, 4)
		blob(f, 0.28, 0.19, 0.44, 0.05, INK, false, 4)
		blob(f, 0.47, 0.35, 0.16, 0.06, Color3.fromRGB(255, 140, 40), false, 4)
		blob(f, 0.41, 0.29, 0.05, 0.05, INK, true, 4)
		blob(f, 0.54, 0.29, 0.05, 0.05, INK, true, 4)
	elseif kind == "snowball" then
		local ball = blob(f, 0.3, 0.2, 0.6, 0.6, WHITE, true, 3)
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new(WHITE, Color3.fromRGB(170, 205, 255))
		g.Rotation = 60
		g.Parent = ball
		for i, yy in { 0.32, 0.48, 0.64 } do
			blob(f, 0.04 + (i == 2 and 0 or 0.06), yy, 0.22, 0.06, WHITE, true, 2)
		end
	end
	icons[kind] = f
end
for _, k in ItemRoll.KINDS do
	newIcon(k)
end
local unknown = label(slotTile, { Size = UDim2.new(1, -6, 1, -6), Position = UDim2.fromOffset(3, 3), Text = "?", TextColor3 = WHITE, TextStrokeColor3 = NAVY, TextStrokeTransparency = 0.1 })
local function showIcon(kind)
	for k, f in icons do
		f.Visible = k == kind
	end
	unknown.Visible = icons[kind] == nil
end
local slotKey = label(slot, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(4, 4), Size = UDim2.fromOffset(26, 26), Text = "Q", BackgroundTransparency = 0, BackgroundColor3 = ORANGE, ZIndex = 4 })
corner(slotKey, 13)
local slotUses = label(slot, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -4, 1, -4), Size = UDim2.fromOffset(28, 24), Text = "", BackgroundTransparency = 0, BackgroundColor3 = PINK, ZIndex = 4, Visible = false })
corner(slotUses, 12)
local slotScale = Instance.new("UIScale")
slotScale.Parent = slot
-- the roll: one item (picked by the server), a fresh random cycle order every pickup
local rollSeq: { { t: number, kind: string } }? = nil
local rollStart = 0
local rollFinal = ""
local rollStep = 0
local lastGiveAt: any = nil
player:GetAttributeChangedSignal("ItemGiveAt"):Connect(function()
	local v = player:GetAttribute("ItemGiveAt")
	local give = player:GetAttribute("ItemGive")
	if v ~= lastGiveAt and type(v) == "number" and type(give) == "string" then
		lastGiveAt = v
		rollFinal = string.match(give, "^(%a+%d?):") or ""
		rollSeq = ItemRoll.sequence(v, rollFinal)
		rollStart = os.clock()
		rollStep = 0
	end
end)
local lastItem = ""

local function bindTouch(actionName, button, ctx)
	local action = (ctx or context):FindFirstChild(actionName)
	if not action then
		return
	end
	local b = Instance.new("InputBinding")
	b.Name = "TouchUI"
	b.UIButton = button
	b.Parent = action
end
bindTouch("TouchSteerLeft", leftBtn)
bindTouch("TouchSteerRight", rightBtn)
bindTouch("SlideJump", jumpBtn)
bindTouch("SlideBrake", brakeBtn)
bindTouch("SlideBoost", rocketBtn)
bindTouch("SlideItem", itemBtn)

local restartBtn = Instance.new("TextButton")
restartBtn.Name = "Restart"
restartBtn.Text = "START"
restartBtn.Font = Enum.Font.FredokaOne
restartBtn.TextScaled = true
restartBtn.TextColor3 = WHITE
restartBtn.BackgroundColor3 = NAVY
restartBtn.BackgroundTransparency = 0.25
restartBtn.AnchorPoint = Vector2.new(1, 0)
restartBtn.Position = UDim2.new(1, -12, 0, 10)
restartBtn.Size = UDim2.fromOffset(90, 36)
restartBtn.Parent = gui
corner(restartBtn, 12)
stroke(restartBtn, ICE, 2)
-- the START button presses the SlideRestart action (handled in the simulation)
bindTouch("SlideRestart", restartBtn, globalContext)

-- Update loop ----------------------------------------------------------
local function formatTime(t)
	return string.format("%d:%05.2f", math.floor(t / 60), t % 60)
end

local HINTS = {
	LobbyIdle = "Waddle into the glowing gate to start sliding!",
	Waddling = "Waddle into the glowing gate to start sliding!",
	Airborne = "",
	Bumped = "Wobble!",
}

local shownSpeed = 0
RunService.RenderStepped:Connect(function(dt)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local state = SlideView.state(character)
	local sliding = SlideStates.isSlideControlled(state)
	speedo.Visible = sliding
	touchFrame.Visible = sliding and UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local runActive = player:GetAttribute("RunActive") == true
	local last = player:GetAttribute("LastRunTime")
	top.Visible = runActive or type(last) == "number"
	if runActive then
		timerText.Text = formatTime(player:GetAttribute("RunTime") or 0)
		timerText.TextColor3 = WHITE
	elseif type(last) == "number" then
		timerText.Text = formatTime(last)
		timerText.TextColor3 = LIME
	end
	-- M9: the Control hints setting (Player attribute ShowHints) hides the card entirely
	local hintsOn = player:GetAttribute("ShowHints") ~= false and player:GetAttribute("TutorialActive") ~= true
	if not hintsOn then
		controls.Visible = false
	elseif sliding and not controlsDismissed and not controls.Visible then
		controls.Visible = true
	end
	chip.Visible = hintsOn
	local pin = UserInputService.PreferredInput
	local keyText = if pin == Enum.PreferredInput.KeyboardAndMouse then "H  " else ""
	chip.Text = keyText .. (if controls.Visible then "Hide controls" else "Controls")
	chip.Position = if controls.Visible then UDim2.new(0, 14, 0.5, -129) else UDim2.new(0, 12, 0, 162)
	if not sliding and controls.Visible and not runActive and type(last) ~= "number" then
		-- keep visible in lobby before the first slide too
	end
	hint.Text = HINTS[state] or (if state == "Waddling" or state == "LobbyIdle" then "" else "")
	if type(last) == "number" and not runActive and not sliding then
		hint.Text = "Great run! Press START (R) to slide again."
	end
	-- M5: on the starting grid / in a race the RaceFlowHUD does the talking
	if player:GetAttribute("InRace") == true and not sliding then
		hint.Text = ""
	end
	-- M9: the tutorial card is doing the talking
	if player:GetAttribute("TutorialActive") == true then
		hint.Text = ""
	end
	-- Snow Charge meter
	local runOn = sliding and root ~= nil and root:GetAttribute("Run") == true
	charge.Visible = runOn
	local c = if root then root:GetAttribute("Charge") else 0
	c = if type(c) == "number" then c else 0
	chargeFill.Size = UDim2.fromScale(math.clamp(c, 0, 1), 1)
	local full = c >= 1
	local input = UserInputService.PreferredInput
	chargeText.Text = if not full then "SNOW CHARGE"
		elseif input == Enum.PreferredInput.Gamepad then "RT - SNOW ROCKET!"
		elseif input == Enum.PreferredInput.Touch then "TAP ROCKET!"
		else "SHIFT - SNOW ROCKET!"
	local pulse = (math.sin(os.clock() * 8) + 1) / 2
	chargeStroke.Color = if full then ICE:Lerp(ORANGE, pulse) else ICE
	chargeStroke.Thickness = if full then 2 + pulse * 2 else 2
	rocketBtn.BackgroundTransparency = if full then 0.05 else 0.6
	rocketBtn.Visible = runOn
	-- power-up slot
	local item = if root then root:GetAttribute("Item") else nil
	item = if type(item) == "string" then item else ""
	local uses = if root then root:GetAttribute("ItemN") else 0
	local rollT = os.clock() - rollStart
	local rolling = rollSeq ~= nil and rollT < ItemRoll.DURATION
	local justLanded = rollSeq ~= nil and not rolling and rollT < ItemRoll.DURATION + 0.6
	slot.Visible = runOn
	itemBtn.Visible = runOn and item ~= "" and not rolling
	slotKey.Text = if input == Enum.PreferredInput.Gamepad then "LB" elseif input == Enum.PreferredInput.Touch then "" else "Q"
	slotKey.Visible = slotKey.Text ~= "" and item ~= "" and not rolling
	local shown = item
	if rolling and rollSeq then
		local step = 1
		for i, s in rollSeq do
			if rollT >= s.t then
				step = i
			end
		end
		shown = rollSeq[step].kind
		if step ~= rollStep then
			rollStep = step
			slotScale.Scale = 1.08
			TweenService:Create(slotScale, TweenInfo.new(0.08), { Scale = 1 }):Play()
		end
	elseif justLanded and item == "" then
		shown = rollFinal -- the simulation picks it up a moment after the landing
	end
	local look = ITEM_LOOKS[shown]
	slotTile.BackgroundColor3 = if look then look.color else Color3.fromRGB(40, 60, 110)
	showIcon(if look then shown else "")
	slotUses.Visible = not rolling and type(uses) == "number" and uses > 1
	slotUses.Text = if type(uses) == "number" then "x" .. uses else ""
	slotStroke.Color = if item ~= "" and not rolling then ICE:Lerp(WHITE, pulse) else ICE
	if item ~= lastItem then
		if item ~= "" and item ~= rollFinal then
			slotScale.Scale = 1.25
			TweenService:Create(slotScale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
		lastItem = item
	end
	if root then
		local speed = root.AssemblyLinearVelocity.Magnitude
		shownSpeed += (speed - shownSpeed) * (1 - math.exp(-10 * dt))
		speedText.Text = tostring(math.floor(shownSpeed + 0.5))
		local frac = math.clamp(shownSpeed / Config.MaxBoostSpeed, 0, 1)
		bar.Size = UDim2.fromScale(frac, 1)
		bar.BackgroundColor3 = if shownSpeed > Config.MaxSpeed + 1 then ORANGE elseif shownSpeed > Config.MaxSpeed * 0.7 then LIME else CYAN
	end
end)
