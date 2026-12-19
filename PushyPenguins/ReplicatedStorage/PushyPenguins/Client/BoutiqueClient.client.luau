--[[
	BoutiqueClient (RunContext = Client) - the Penguin Boutique (wardrobe + shop).
	Open at the village Boutique counter or with the "Shop" menu button.
	Tabs: one per cosmetic slot, Packs (Robux game passes), Snowflakes (Robux products).
	Every action is a ShopRequest the server validates; the client only displays state.
	Try-on: tap any card to see it on the rotating penguin preview (client-only, nothing is bought).
--]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")

local player = Players.LocalPlayer
local PP = ReplicatedStorage:WaitForChild("PushyPenguins")
local remotes = PP:WaitForChild("Remotes")
local Cosmetics = require(PP.Config.CosmeticsConfig)
local Monetization = require(PP.Config.MonetizationConfig)
local Achievements = require(PP.Config.Achievements)
local CosmeticBuilder = require(PP:WaitForChild("CosmeticBuilder"))
local hud = player:WaitForChild("PlayerGui"):WaitForChild("PenguinHUD")
local notify = PP.Client:WaitForChild("Notify", 10)

local NAVY = Color3.fromRGB(22, 36, 72)
local ORANGE = Color3.fromRGB(255, 160, 70)
local GREEN = Color3.fromRGB(70, 180, 110)
local GREY = Color3.fromRGB(95, 105, 135)
local FONT = Enum.Font.FredokaOne
local state = nil
local tab = "Hat"

local unlockHint = {}
for _, a in Achievements.list do if a.unlock then unlockHint[a.unlock] = a.name end end

local function make(class, props, parent)
	local i = Instance.new(class)
	for k, v in props do (i :: any)[k] = v end
	i.Parent = parent
	return i
end
local function round(p, r) make("UICorner", { CornerRadius = UDim.new(0, r or 12) }, p) end

local frame = make("Frame", { Name = "Boutique", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.52), Size = UDim2.fromOffset(720, 520), BackgroundColor3 = NAVY, BackgroundTransparency = 0.03, Visible = false, ZIndex = 40 }, hud)
make("UISizeConstraint", { MaxSize = Vector2.new(720, 520) }, frame)
round(frame, 18)
make("UIStroke", { Color = ORANGE, Thickness = 2 }, frame)
local title = make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(18, 6), Size = UDim2.new(1, -120, 0, 44), Font = FONT, TextSize = 28, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.new(1, 1, 1), Text = "Penguin Boutique", ZIndex = 41 }, frame)
local flakeLabel = make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -56, 0, 10), Size = UDim2.fromOffset(160, 36), Font = FONT, TextSize = 22, TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Color3.fromRGB(255, 225, 140), Text = "❄ 0", ZIndex = 41 }, frame)
local close = make("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 10), Size = UDim2.fromOffset(36, 36), BackgroundColor3 = Color3.fromRGB(230, 90, 80), Font = FONT, TextSize = 20, TextColor3 = Color3.new(1, 1, 1), Text = "X", ZIndex = 42 }, frame)
round(close, 18)
close.Activated:Connect(function() frame.Visible = false end)
frame:GetPropertyChangedSignal("Visible"):Connect(function()
	if not frame.Visible then table.clear(tryOn) end
end)

local tabs = make("ScrollingFrame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(14, 54), Size = UDim2.new(1, -28, 0, 40), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X, ZIndex = 41 }, frame)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, tabs)
local PREVIEW_W = 180
local preview = make("ViewportFrame", { Name = "TryOn", Position = UDim2.fromOffset(14, 102), Size = UDim2.new(0, PREVIEW_W, 1, -146), BackgroundColor3 = Color3.fromRGB(34, 54, 100), Ambient = Color3.fromRGB(190, 195, 210), LightColor = Color3.new(1, 1, 1), LightDirection = Vector3.new(-0.6, -1, 0.8), ZIndex = 41 }, frame)
round(preview, 12)
make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, -4), Size = UDim2.new(1, 0, 0, 30), Font = Enum.Font.GothamMedium, TextSize = 11, TextWrapped = true, TextColor3 = Color3.fromRGB(200, 215, 240), Text = "Tap an item to try it on", ZIndex = 42 }, preview)
local world = make("WorldModel", {}, preview)
local pcam = make("Camera", { FieldOfView = 38, CFrame = CFrame.lookAt(Vector3.new(0, 1.2, -12.5), Vector3.new(0, 0.75, 0)) }, preview)
preview.CurrentCamera = pcam
local tryOn: { [string]: string } = {}
local rig: Model? = nil
local DARK = Color3.fromRGB(17, 17, 17)

local grid = make("ScrollingFrame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(14 + PREVIEW_W + 12, 102), Size = UDim2.new(1, -(28 + PREVIEW_W + 12), 1, -146), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6, ZIndex = 41 }, frame)
make("UIGridLayout", { CellSize = UDim2.fromOffset(160, 150), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
local message = make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -10), Size = UDim2.new(1, -40, 0, 28), Font = FONT, TextSize = 16, TextColor3 = Color3.fromRGB(200, 215, 240), Text = "All items are cosmetic. They never change how your penguin plays.", ZIndex = 41 }, frame)

local TAB_NAMES = { Color = "Colours", Hat = "Hats", Neck = "Neck", Face = "Face", Back = "Back", Trail = "Trails", Packs = "Packs", Snowflakes = "❄ Snowflakes" }
local TAB_ORDER = { "Hat", "Color", "Neck", "Face", "Back", "Trail", "Packs", "Snowflakes" }
local tabButtons = {}
local refresh

local function request(action: string, id: string)
	local ok, result, msg = pcall(function() return remotes.ShopRequest:InvokeServer(action, id) end)
	if not ok then message.Text = "Something went wrong, try again" return end
	if msg and msg ~= "" then message.Text = msg end
	_ = result
end

local function baseRig(): Model?
	local src = StarterPlayer:FindFirstChild("StarterCharacter")
	if not src then return nil end
	local m = src:Clone()
	for _, d in m:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("Humanoid") or d:IsA("Sound") then d:Destroy()
		elseif d:IsA("BasePart") then d.Anchored = true end
	end
	return m
end

-- 2026-12-18: trails only draw while moving, so the try-on shows a marker pole next to the
-- penguin with the trail streaming off it like a waving flag. The camera pulls back a little
-- while a trail is shown so the pole and flag fit in the window.
local flag: Folder? = nil
local flagSegs: { BasePart } = {}
local CAM_NORMAL = CFrame.lookAt(Vector3.new(0, 1.2, -12.5), Vector3.new(0, 0.75, 0))
local CAM_TRAIL = CFrame.lookAt(Vector3.new(-1.2, 1.5, -16.5), Vector3.new(-1.2, 0.9, 0))
local FLAG_N = 14
local POLE_X, POLE_TOP = -2.5, 3.1
local function placeFlag(t: number)
	for i, seg in flagSegs do
		local a = (i - 1) / (FLAG_N - 1)
		local wave = math.sin(a * 7 - t * 5) * 0.22 * (0.3 + a)
		local sway = math.sin(a * 5 - t * 4) * 0.18 * a
		local p = Vector3.new(POLE_X - 0.2 - a * 0.55 + sway, POLE_TOP - 0.3 - a * 2.9, 0.15 + a * 0.3 + wave)
		seg.CFrame = CFrame.new(p) * CFrame.Angles(0, 0, math.rad(-15) + sway)
	end
end
local function buildTrailFlag(id: string?)
	if flag then
		flag:Destroy()
		flag = nil
	end
	table.clear(flagSegs)
	local item = if id and id ~= "none" then Cosmetics.byId[id] else nil
	local cam = (world.Parent :: any).CurrentCamera
	if not item or item.slot ~= "Trail" then
		if cam then cam.CFrame = CAM_NORMAL end
		return
	end
	if cam then cam.CFrame = CAM_TRAIL end
	local f = Instance.new("Folder")
	f.Name = "TrailFlag"
	local function part(size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material?): Part
		local p = Instance.new("Part")
		p.Anchored = true
		p.CanCollide = false
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Material = mat or Enum.Material.SmoothPlastic
		p.Parent = f
		return p
	end
	local floorY = -2.5
	part(Vector3.new(0.22, POLE_TOP - floorY, 0.22), CFrame.new(POLE_X, (POLE_TOP + floorY) / 2, 0), Color3.fromRGB(235, 240, 250))
	part(Vector3.new(0.45, 0.45, 0.45), CFrame.new(POLE_X, POLE_TOP + 0.15, 0), item.color2 or item.color, Enum.Material.Neon).Shape = Enum.PartType.Ball
	part(Vector3.new(1.1, 0.2, 1.1), CFrame.new(POLE_X, floorY + 0.1, 0), Color3.fromRGB(200, 215, 235))
	local c1, c2 = item.color, item.color2 or item.color
	for i = 1, FLAG_N do
		local a = (i - 1) / (FLAG_N - 1)
		local seg = part(Vector3.new(0.7 - a * 0.3, 0.3, 0.08), CFrame.new(), c1:Lerp(c2, a), Enum.Material.Neon)
		seg.Transparency = 0.05 + a * 0.6
		table.insert(flagSegs, seg)
	end
	placeFlag(0)
	f.Parent = world
	flag = f
end

local function rebuildPreview()
	if rig then rig:Destroy() rig = nil end
	if not state then return end
	local m = baseRig()
	if not m then return end
	m:PivotTo(CFrame.new())
	m.Parent = world
	for _, slot in Cosmetics.slots do
		local id = tryOn[slot] or state.equipped[slot]
		if id == "none" then id = nil end
		local item = id and Cosmetics.byId[id]
		if item and slot == "Color" then
			for _, p in m:GetChildren() do
				if p:IsA("BasePart") and p.Color == DARK and not p.Name:find("Eye") then
					p.Color = if p.Name:find("Arm") and item.color2 then item.color2 else item.color
				end
			end
		elseif item and slot ~= "Trail" then
			local acc = CosmeticBuilder.buildAccessory(m, id)
			if acc then
				for _, p in acc:GetDescendants() do if p:IsA("BasePart") then p.Anchored = true end end
				acc.Parent = m
			end
		end
	end
	rig = m
	buildTrailFlag(tryOn.Trail or state.equipped.Trail)
end

local spin = 0
RunService.RenderStepped:Connect(function(dt)
	if flag and frame.Visible then
		placeFlag(os.clock())
	end
	if rig and frame.Visible then
		spin += dt * 0.8
		rig:PivotTo(CFrame.Angles(0, math.sin(spin) * 0.9, 0))
	end
end)

local function card(order: number, name: string, color: Color3, color2: Color3?, status: string, buttonText: string, buttonColor: Color3, onClick: (() -> ())?, tryIds: { [string]: string }?)
	local c = make("TextButton", { Text = "", AutoButtonColor = tryIds ~= nil, BackgroundColor3 = Color3.fromRGB(40, 60, 110), LayoutOrder = order, ZIndex = 42 }, grid)
	if tryIds then
		c.Activated:Connect(function()
			for slot, id in tryIds do tryOn[slot] = id end
			rebuildPreview()
		end)
	end
	round(c, 12)
	local swatch = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 10), Size = UDim2.fromOffset(54, 54), BackgroundColor3 = color, ZIndex = 43 }, c)
	round(swatch, 27)
	if color2 then make("UIGradient", { Color = ColorSequence.new(color, color2), Rotation = 45 }, swatch) swatch.BackgroundColor3 = Color3.new(1, 1, 1) end
	make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(6, 66), Size = UDim2.new(1, -12, 0, 22), Font = FONT, TextSize = 15, TextWrapped = true, TextColor3 = Color3.new(1, 1, 1), Text = name, ZIndex = 43 }, c)
	make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(6, 88), Size = UDim2.new(1, -12, 0, 18), Font = Enum.Font.GothamMedium, TextSize = 11, TextWrapped = true, TextColor3 = Color3.fromRGB(190, 205, 235), Text = status, ZIndex = 43 }, c)
	local b = make("TextButton", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -8), Size = UDim2.new(1, -20, 0, 30), BackgroundColor3 = buttonColor, AutoButtonColor = onClick ~= nil, Font = FONT, TextSize = 15, TextColor3 = Color3.new(1, 1, 1), Text = buttonText, ZIndex = 43 }, c)
	round(b, 15)
	if onClick then b.Activated:Connect(onClick) end
end

refresh = function()
	if not state then return end
	flakeLabel.Text = "❄ " .. tostring(state.snowflakes)
	for key, b in tabButtons do b.BackgroundColor3 = if key == tab then ORANGE else GREY end
	for _, c in grid:GetChildren() do if c:IsA("GuiObject") then c:Destroy() end end
	rebuildPreview()
	if tab == "Packs" then
		local i = 0
		for key, pass in Monetization.GamePasses do
			i += 1
			local sample
			local owned = true
			local packTry = {}
			for _, item in Cosmetics.list do if item.pass == key then sample = sample or item packTry[item.slot] = item.id if not state.owned[item.id] then owned = false end end end
			local available = pass.id ~= 0
			card(i, pass.name, sample and sample.color or ORANGE, sample and sample.color2, pass.description,
				if owned then "Owned" elseif available then "R$ " .. pass.price else "Coming soon",
				if owned then GREEN elseif available then ORANGE else GREY,
				if owned or not available then nil else function() request("BuyPass", key) end, packTry)
		end
		return
	elseif tab == "Snowflakes" then
		local keys = {}
		for key in Monetization.Products do table.insert(keys, key) end
		table.sort(keys, function(a, b) return Monetization.Products[a].price < Monetization.Products[b].price end)
		for i, key in keys do
			local p = Monetization.Products[key]
			local available = p.id ~= 0
			card(i, p.name, Color3.fromRGB(200, 230, 255), Color3.fromRGB(120, 180, 255), p.description,
				if available then "R$ " .. p.price else "Coming soon", if available then ORANGE else GREY,
				if available then function() request("BuyProduct", key) end else nil)
		end
		return
	end
	local order = 0
	if tab ~= "Color" then
		order += 1
		local wearing = state.equipped[tab] ~= nil
		card(order, "None", Color3.fromRGB(60, 70, 100), nil, "Take it off", if wearing then "Remove" else "✔", if wearing then GREY else GREEN, if wearing then function() request("Unequip", tab) end else nil, { [tab] = "none" })
	end
	for _, item in Cosmetics.list do
		if item.slot == tab then
			order += 1
			local owned = state.owned[item.id] == true
			local equipped = state.equipped[tab] == item.id
			local status, text, color, click
			if equipped then
				status, text, color = "Wearing", "Equipped", GREEN
			elseif owned then
				status, text, color, click = "Owned", "Equip", ORANGE, function() request("Equip", item.id) end
			elseif item.source == "shop" then
				local afford = state.snowflakes >= (item.price or 0)
				status, text, color = "Boutique item", "❄ " .. item.price, if afford then ORANGE else GREY
				click = function() request("Buy", item.id) end
			elseif item.source == "achievement" then
				status, text, color = "Earn: " .. (unlockHint[item.id] or "achievement"), "Locked", GREY
			elseif item.source == "level" then
				status, text, color = "Reach level " .. tostring(item.level), "Locked", GREY
			elseif item.source == "avalanche" then
				status, text, color = "Earn it in Avalanche Rush", "Locked", GREY
			elseif item.source == "mystery" then
				status, text, color = "Avalanche Rush Mystery Box", "Mystery", Color3.fromRGB(150, 90, 230)
			elseif item.source == "pass" then
				local pass = Monetization.GamePasses[item.pass]
				status, text, color = "Part of " .. (pass and pass.name or "a pack"), "See Packs", GREY
				click = function() tab = "Packs" refresh() end
			end
			card(order + (if owned then 0 else 100), item.name, item.color, item.color2, status, text, color, click, { [tab] = item.id })
		end
	end
end

for i, key in TAB_ORDER do
	local b = make("TextButton", { Size = UDim2.fromOffset(if key == "Snowflakes" then 120 else 82, 36), BackgroundColor3 = GREY, Font = FONT, TextSize = 15, TextColor3 = Color3.new(1, 1, 1), Text = TAB_NAMES[key], LayoutOrder = i, ZIndex = 42 }, tabs)
	round(b, 18)
	tabButtons[key] = b
	b.Activated:Connect(function() tab = key refresh() end)
end

local function open()
	for _, name in { "AchievementsPanel", "SettingsPanel", "LiftPanel" } do
		local p = hud:FindFirstChild(name)
		if p then p.Visible = false end
	end
	frame.Visible = not frame.Visible
	if frame.Visible then refresh() end
end

-- menu button next to Goals / Settings
task.defer(function()
	local menu = hud:WaitForChild("Menu", 10)
	if not menu then return end
	local b = make("TextButton", { Size = UDim2.fromOffset(60, 60), BackgroundColor3 = NAVY, BackgroundTransparency = 0.15, Font = FONT, TextSize = 13, TextWrapped = true, TextColor3 = Color3.new(1, 1, 1), Text = "🎩\nShop", LayoutOrder = -1 }, menu)
	round(b, 30)
	make("UIStroke", { Color = ORANGE, Thickness = 2 }, b)
	b.Activated:Connect(open)
end)

ProximityPromptService.PromptTriggered:Connect(function(prompt)
	if prompt.Name == "BoutiquePrompt" then open() end
end)

remotes:WaitForChild("DataSync").OnClientEvent:Connect(function(snapshot)
	state = snapshot
	if frame.Visible then refresh() end
end)

remotes:WaitForChild("RewardEvent").OnClientEvent:Connect(function(kind, a)
	if kind == "Unlocked" then
		local item = Cosmetics.byId[a]
		if item and notify then notify:Fire("New cosmetic!", item.name .. " is in your Boutique wardrobe.", ORANGE, 3) end
	elseif kind == "PassOwned" then
		local pass = Monetization.GamePasses[a]
		if pass and notify then notify:Fire("Thank you!", pass.name .. " unlocked. Equip it in the Boutique.", GREEN, 3.5) end
	elseif kind == "Achievement" then
		local def = Achievements.byId[a]
		if def and def.unlock and Cosmetics.byId[def.unlock] then
			task.delay(3.8, function()
				if notify then notify:Fire("Reward unlocked", Cosmetics.byId[def.unlock].name .. " added to your wardrobe", ORANGE, 2.5) end
			end)
		end
	end
end)
