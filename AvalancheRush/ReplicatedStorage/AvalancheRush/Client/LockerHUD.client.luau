--!strict
--[[
	LockerHUD (client, display + requests only) - Milestone 8.
	  * LOCKER button (lobby only): tabs per cosmetic slot with every owned item (equip / take off),
	    an Achievements tab (how to unlock each, what it gives) and a Stats tab; TRAVEL button to
	    Pushy Penguins. Equipping asks the server (Remotes.LockerRequest), which checks ownership.
	  * Toasts for achievements / unlocks / travel messages (Remotes.RewardEvent).
	  * "Progress won't save" notice when the profile couldn't load (DataSaveable = false).
	All data shown comes from Remotes.ProfileSync (server snapshot).
	  * M12 SHOP tab: Snowflake shop (Pushy Penguins Boutique items, same prices), cosmetic packs and
	    Snowflake bundles with their Robux price and contents. Buttons only send Remotes.ShopRequest;
	    the server validates everything and decides whether a Roblox purchase prompt may open.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local Cosmetics = require(AR.Shared.Cosmetics)
local Achievements = require(AR.Config.AchievementsConfig)
local Monetization = require(AR.Config.MonetizationConfig)
local remotes = AR:WaitForChild("Remotes")
local player = Players.LocalPlayer

local NAVY = Color3.fromRGB(18, 32, 68)
local ICE = Color3.fromRGB(225, 240, 255)
local CYAN = Color3.fromRGB(60, 220, 255)
local GOLD = Color3.fromRGB(255, 220, 90)
local PINK = Color3.fromRGB(255, 120, 200)

local gui = Instance.new("ScreenGui")
gui.Name = "LockerHUD"
gui.ResetOnSpawn = false
gui.DisplayOrder = 6
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(p: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = p
end
local function button(parent: Instance, text: string, pos: UDim2, size: UDim2, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Position, b.Size, b.BackgroundColor3 = pos, size, color
	b.Font, b.TextScaled, b.TextColor3, b.Text = Enum.Font.FredokaOne, true, NAVY, text
	corner(b, 10)
	b.Parent = parent
	return b
end
local function label(parent: Instance, props): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = ICE
	l.TextScaled = true
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

-- 2026-12-18: Boutique-style layout (matches Pushy Penguins' Penguin Boutique): try-on preview on the left,
-- a grid of item cards (colour/gradient swatch, name, status, Buy / Equip / Take off button), tabs per slot,
-- Packs, Snowflakes, Goals and Stats. Data + requests are unchanged (server validates everything).
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")
local CosmeticBuilder = require(AR.Shared.CosmeticBuilder)
local PP_NAVY = Color3.fromRGB(22, 36, 72)
local ORANGE = Color3.fromRGB(255, 160, 70)
local GREEN = Color3.fromRGB(70, 180, 110)
local GREY = Color3.fromRGB(95, 105, 135)
local RED = Color3.fromRGB(230, 90, 80)
local CARD = Color3.fromRGB(40, 60, 110)
local SUB = Color3.fromRGB(190, 205, 235)
local WHITE = Color3.new(1, 1, 1)
local FONT = Enum.Font.FredokaOne
local FLAKE = "\u{2744}"

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local i = Instance.new(class)
	for k, v in props do
		(i :: any)[k] = v
	end
	i.Parent = parent
	return i
end

local openBtn = button(gui, "LOCKER", UDim2.fromOffset(16, 100), UDim2.fromOffset(110, 34), CYAN)
local panel = make("Frame", { Name = "Locker", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.52), Size = UDim2.fromOffset(720, 520), BackgroundColor3 = PP_NAVY, BackgroundTransparency = 0.03, Visible = false }, gui)
make("UISizeConstraint", { MaxSize = Vector2.new(720, 520) }, panel)
corner(panel, 18)
make("UIStroke", { Color = ORANGE, Thickness = 2 }, panel)
make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(18, 6), Size = UDim2.new(1, -330, 0, 44), Font = FONT, TextSize = 28, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = WHITE, Text = "Penguin Locker" }, panel)
local flakeLabel = make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -160, 0, 10), Size = UDim2.fromOffset(140, 36), Font = FONT, TextSize = 22, TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Color3.fromRGB(255, 225, 140), Text = FLAKE .. " 0" }, panel)
local travelBtn = make("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -54, 0, 10), Size = UDim2.fromOffset(96, 36), BackgroundColor3 = ORANGE, Font = FONT, TextSize = 16, TextColor3 = WHITE, Text = "TRAVEL" }, panel)
corner(travelBtn, 18)
local closeBtn = make("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 10), Size = UDim2.fromOffset(36, 36), BackgroundColor3 = RED, Font = FONT, TextSize = 20, TextColor3 = WHITE, Text = "X" }, panel)
corner(closeBtn, 18)

local tabs = make("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(14, 54), Size = UDim2.new(1, -28, 0, 40), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X }, panel)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center }, tabs)
local PREVIEW_W = 180
local preview = make("ViewportFrame", { Name = "TryOn", Position = UDim2.fromOffset(14, 102), Size = UDim2.new(0, PREVIEW_W, 1, -146), BackgroundColor3 = Color3.fromRGB(34, 54, 100), Ambient = Color3.fromRGB(190, 195, 210), LightColor = WHITE, LightDirection = Vector3.new(-0.6, -1, 0.8) }, panel)
corner(preview, 12)
make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, -4), Size = UDim2.new(1, 0, 0, 30), Font = Enum.Font.GothamMedium, TextSize = 11, TextWrapped = true, TextColor3 = Color3.fromRGB(200, 215, 240), Text = "Tap an item to try it on", ZIndex = 2 }, preview)
local world = make("WorldModel", {}, preview)
local pcam = make("Camera", { FieldOfView = 38, CFrame = CFrame.lookAt(Vector3.new(0, 1.2, -12.5), Vector3.new(0, 0.75, 0)) }, preview)
preview.CurrentCamera = pcam
local grid = make("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(14 + PREVIEW_W + 12, 102), Size = UDim2.new(1, -(28 + PREVIEW_W + 12), 1, -146), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6 }, panel)
make("UIGridLayout", { CellSize = UDim2.fromOffset(160, 150), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
local list = make("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(14, 102), Size = UDim2.new(1, -28, 1, -146), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6, Visible = false }, panel)
make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, list)
make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -10), Size = UDim2.new(1, -40, 0, 28), Font = FONT, TextSize = 16, TextColor3 = Color3.fromRGB(200, 215, 240), Text = "All items are cosmetic. They never change how your penguin plays." }, panel)

local snap: any = { owned = {}, equipped = {}, achievements = {}, stats = {}, snowflakes = 0 }
local currentTab = "Hat"
local tryOn: { [string]: string } = {}
local rig: Model? = nil
local DARK = Color3.fromRGB(17, 17, 17)
local achName: { [string]: string } = {}
for _, a in Achievements do
	achName[a.id] = a.name
end

local function fmtTime(t: number): string
	return if t > 0 then string.format("%d:%05.2f", math.floor(t / 60), t % 60) else "-"
end

-- list rows (Goals / Stats tabs)
local function row(order: number, text: string, color: Color3, height: number?)
	local f = make("Frame", { LayoutOrder = order, Size = UDim2.new(1, -8, 0, height or 34), BackgroundColor3 = CARD }, list)
	corner(f, 10)
	make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), Font = FONT, TextSize = 16, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = color, Text = text }, f)
end

local render: () -> ()
local toast: (string) -> ()
local function request(action: string, arg: string)
	task.spawn(function()
		(remotes.LockerRequest :: RemoteFunction):InvokeServer(action, arg)
	end)
end
-- M12: shop requests; the server answers with (ok, message)
local function shopRequest(action: string, arg: string)
	task.spawn(function()
		local rf = remotes:FindFirstChild("ShopRequest") :: RemoteFunction?
		if not rf then
			return
		end
		local ok, okServer, msg = pcall(function()
			return (rf :: RemoteFunction):InvokeServer(action, arg)
		end)
		if ok and type(msg) == "string" and msg ~= "" then
			toast(msg)
		elseif not ok then
			toast("Shop unavailable - try again")
		end
		local _ = okServer
	end)
end

local function passOwned(passKey: string): boolean
	local any = false
	for _, item in Cosmetics.list do
		if item.pass == passKey then
			any = true
			if not snap.owned[item.id] then
				return false
			end
		end
	end
	return any
end

---------------------------------------------------------------- try-on preview (client only, nothing is bought)
local function baseRig(): Model?
	local src = StarterPlayer:FindFirstChild("StarterCharacter")
	if not src then
		return nil
	end
	local m = src:Clone()
	for _, d in m:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("Humanoid") or d:IsA("Sound") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	return m :: Model
end

-- 2026-12-18: trails only draw while moving, so the try-on shows a marker pole next to the
-- penguin with the trail streaming off it like a waving flag (same as the PP Boutique). The
-- camera pulls back a little while a trail is shown so the pole and flag fit in the window.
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
	if not item or item.slot ~= "Trail" then
		pcam.CFrame = CAM_NORMAL
		return
	end
	pcam.CFrame = CAM_TRAIL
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
	if rig then
		rig:Destroy()
		rig = nil
	end
	local m = baseRig()
	if not m then
		return
	end
	m:PivotTo(CFrame.new())
	m.Parent = world
	for _, slot in { "Color", "Hat", "Face", "Neck", "Back" } do
		local id = tryOn[slot] or snap.equipped[slot]
		local item = if id and id ~= "none" then Cosmetics.byId[id] else nil
		if item and slot == "Color" then
			for _, p in m:GetChildren() do
				if p:IsA("BasePart") and p.Color == DARK and not p.Name:find("Eye") then
					p.Color = if p.Name:find("Arm") and item.color2 then item.color2 else item.color
				end
			end
		elseif item then
			local ok, acc = pcall(CosmeticBuilder.buildAccessory, m, id)
			if ok and typeof(acc) == "Instance" then
				for _, p in acc:GetDescendants() do
					if p:IsA("BasePart") then
						p.Anchored = true
					end
				end
				acc.Parent = m
			end
		end
	end
	rig = m
	buildTrailFlag(tryOn.Trail or snap.equipped.Trail)
end

local spin = 0
RunService.RenderStepped:Connect(function(dt)
	if flag and panel.Visible and preview.Visible then
		placeFlag(os.clock())
	end
	if rig and panel.Visible and preview.Visible then
		spin += dt * 0.8
		rig:PivotTo(CFrame.Angles(0, math.sin(spin) * 0.9, 0))
	end
end)
panel:GetPropertyChangedSignal("Visible"):Connect(function()
	if not panel.Visible then
		table.clear(tryOn)
	end
end)

---------------------------------------------------------------- cards
local function card(order: number, name: string, color: Color3, color2: Color3?, status: string, buttonText: string, buttonColor: Color3, onClick: (() -> ())?, tryIds: { [string]: string }?, rare: boolean?)
	local c = make("TextButton", { Text = "", AutoButtonColor = tryIds ~= nil, BackgroundColor3 = CARD, LayoutOrder = order }, grid)
	corner(c, 12)
	if rare then
		-- Mystery Box finds: shimmering rainbow-gold outline + tag
		local st = make("UIStroke", { Thickness = 2.5, Color = WHITE, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, c)
		make("UIGradient", { Rotation = 30, Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 120, 200)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 215, 90)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(90, 220, 255)),
		}) }, st)
		local tag = make("TextLabel", { Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(58, 16), BackgroundColor3 = Color3.fromRGB(150, 90, 230), Font = FONT, TextSize = 10, TextColor3 = WHITE, Text = "MYSTERY" }, c)
		corner(tag, 8)
	end
	if tryIds then
		c.Activated:Connect(function()
			for slot, id in tryIds do
				tryOn[slot] = id
			end
			rebuildPreview()
		end)
	end
	local swatch = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 10), Size = UDim2.fromOffset(54, 54), BackgroundColor3 = color }, c)
	corner(swatch, 27)
	if color2 then
		make("UIGradient", { Color = ColorSequence.new(color, color2), Rotation = 45 }, swatch)
		swatch.BackgroundColor3 = WHITE
	end
	make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(6, 66), Size = UDim2.new(1, -12, 0, 22), Font = FONT, TextSize = 15, TextWrapped = true, TextColor3 = WHITE, Text = name }, c)
	make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(6, 88), Size = UDim2.new(1, -12, 0, 18), Font = Enum.Font.GothamMedium, TextSize = 11, TextWrapped = true, TextColor3 = SUB, Text = status }, c)
	local b = make("TextButton", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -8), Size = UDim2.new(1, -20, 0, 30), BackgroundColor3 = buttonColor, AutoButtonColor = onClick ~= nil, Font = FONT, TextSize = 15, TextColor3 = WHITE, Text = buttonText }, c)
	corner(b, 15)
	if onClick then
		b.Activated:Connect(onClick)
	end
end

local function itemCard(order: number, item: any)
	local cur = snap.equipped[item.slot]
	local owned = snap.owned[item.id] == true or item.source == "default"
	local equipped = cur == item.id or (item.source == "default" and (cur == nil or cur == "none"))
	local status, btn, col, click
	if equipped then
		status = "Equipped"
		if item.slot == "Color" then
			btn, col = "Equipped", GREEN
		else
			btn, col, click = "Take off", GREEN, function()
				request("Unequip", item.slot)
			end
		end
	elseif owned then
		status, btn, col, click = "Owned", "Equip", ORANGE, function()
			request("Equip", item.id)
		end
	elseif item.source == "shop" and type(item.price) == "number" then
		local have = snap.snowflakes or 0
		status = if have >= item.price then "Snowflake shop" else string.format("Need %d more", item.price - have)
		btn, col, click = FLAKE .. " " .. item.price, if have >= item.price then ORANGE else GREY, function()
			shopRequest("Buy", item.id)
		end
	elseif item.source == "pass" then
		local pass = Monetization.GamePasses[item.pass]
		status = "In the " .. (if pass then pass.name else "pack")
		btn, col, click = "See pack", GREY, function()
			currentTab = "Packs"
			render()
		end
	elseif item.source == "mystery" then
		status = "Found in Mystery Boxes"
		btn, col = "Race to find", Color3.fromRGB(150, 90, 230)
	elseif item.unlock then
		status = "Goal: " .. (achName[item.unlock] or "Avalanche Rush")
		btn, col = "Locked", GREY
	elseif item.source == "level" then
		status = string.format("Level %d in Pushy Penguins", item.level or 0)
		btn, col = "Locked", GREY
	else
		status = "Earn it in Pushy Penguins"
		btn, col = "Locked", GREY
	end
	local try = if item.slot ~= "Title" then { [item.slot] = item.id } else nil
	card(order, item.name, item.color, item.color2, status, btn, col, click, try, item.source == "mystery")
end

local function packKeys(): { string }
	local keys = {}
	for key in Monetization.GamePasses do
		table.insert(keys, key)
	end
	table.sort(keys, function(x, y)
		local pa, pb = Monetization.GamePasses[x], Monetization.GamePasses[y]
		if pa.game ~= pb.game then
			return pa.game == "AR"
		end
		return pa.price < pb.price
	end)
	return keys
end

local function renderPacks()
	for i, key in packKeys() do
		local pass = Monetization.GamePasses[key]
		local items, try = {}, {}
		for _, item in Cosmetics.list do
			if item.pass == key then
				table.insert(items, item)
				if item.slot ~= "Title" then
					try[item.slot] = item.id
				end
			end
		end
		local c1 = if items[1] then items[1].color else ORANGE
		local c2 = if items[2] then items[2].color elseif items[1] then items[1].color2 else nil
		local owned = passOwned(key)
		local btn, col, click
		if owned then
			btn, col = "Owned", GREEN
		elseif pass.id == 0 then
			btn, col = "Soon", GREY
		else
			btn, col, click = string.format("R$ %d", pass.price), if Monetization.RobuxPurchasesEnabled then ORANGE else GREY, function()
				shopRequest("BuyPass", key)
			end
		end
		card(i, pass.name, c1, c2, string.format("%d item%s - looks only", #items, if #items == 1 then "" else "s"), btn, col, click, if next(try) then try else nil)
	end
end

local function renderBundles()
	for i, key in { "Snowflakes500", "Snowflakes1500", "Snowflakes4000" } do
		local product = Monetization.Products[key]
		card(i, product.name, Color3.fromRGB(120, 200, 255), WHITE, string.format("%s %d Snowflakes", FLAKE, product.snowflakes or 0),
			string.format("R$ %d", product.price), if Monetization.RobuxPurchasesEnabled then ORANGE else GREY, function()
				shopRequest("BuyProduct", key)
			end)
	end
end

local TAB_ORDER = { "Hat", "Color", "Neck", "Face", "Back", "Trail", "Title", "Packs", "Snowflakes", "Goals", "Stats" }
local TAB_NAMES = { Hat = "Hats", Color = "Colours", Neck = "Neck", Face = "Face", Back = "Back", Trail = "Trails", Title = "Titles", Packs = "Packs", Snowflakes = FLAKE .. " Snowflakes", Goals = "Goals", Stats = "Stats" }
local tabButtons: { [string]: TextButton } = {}

render = function()
	flakeLabel.Text = FLAKE .. " " .. tostring(snap.snowflakes or 0)
	for key, b in tabButtons do
		b.BackgroundColor3 = if key == currentTab then ORANGE else GREY
	end
	for _, c in grid:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	for _, c in list:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local listMode = currentTab == "Goals" or currentTab == "Stats"
	list.Visible, grid.Visible, preview.Visible = listMode, not listMode, not listMode
	if currentTab == "Goals" then
		local have = {}
		for _, id in snap.achievements do
			have[id] = true
		end
		for i, a in Achievements do
			local gives = {}
			for _, item in Cosmetics.list do
				if item.unlock == a.id then
					table.insert(gives, item.name)
				end
			end
			row(i, string.format("%s  %s - %s  (+%d %s%s)", if have[a.id] then "DONE" else "    ", a.name, a.desc, a.snowflakes or 0, FLAKE, if #gives > 0 then ", " .. table.concat(gives, ", ") else ""),
				if have[a.id] then Color3.fromRGB(255, 225, 140) else WHITE, 44)
		end
		return
	elseif currentTab == "Stats" then
		local st = snap.stats or {}
		local lines = {
			string.format("Snowflakes: %d (shared with Pushy Penguins)", snap.snowflakes or 0),
			string.format("Runs: %d   Finished: %d   Best time: %s", st.runs or 0, st.finishes or 0, fmtTime(st.bestTime or 0)),
			string.format("Races: %d   Wins: %d   Podiums: %d", st.races or 0, st.wins or 0, st.podiums or 0),
			string.format("Best Flow: %d   Snowflakes picked up: %d   Challenges: %d", st.bestFlow or 0, st.flakes or 0, st.challenges or 0),
			if snap.saveable then "Progress is saved." else "Progress can't be saved right now (this session only).",
		}
		for i, t in lines do
			row(i, t, WHITE)
		end
		return
	end
	rebuildPreview()
	if currentTab == "Packs" then
		renderPacks()
		return
	elseif currentTab == "Snowflakes" then
		renderBundles()
		return
	end
	-- slot tab: owned first, then the Snowflake shop by price, then items to earn / packs
	local items = {}
	for _, item in Cosmetics.list do
		if item.slot == currentTab then
			table.insert(items, item)
		end
	end
	local function rank(item: any): number
		if snap.owned[item.id] or item.source == "default" then
			return 0
		elseif item.source == "shop" then
			return 1 + (item.price or 0) / 100000
		end
		return 3
	end
	table.sort(items, function(x, y)
		local rx, ry = rank(x), rank(y)
		if rx ~= ry then
			return rx < ry
		end
		return x.name < y.name
	end)
	for i, item in items do
		itemCard(i, item)
	end
end

for i, key in TAB_ORDER do
	local b = make("TextButton", { LayoutOrder = i, Size = UDim2.fromOffset(0, 34), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = GREY, Font = FONT, TextSize = 16, TextColor3 = WHITE, Text = TAB_NAMES[key] }, tabs)
	make("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, b)
	corner(b, 17)
	tabButtons[key] = b
	b.Activated:Connect(function()
		currentTab = key
		render()
	end)
end

-- M9: gamepad - X opens/closes, selection starts on the first tab, B closes
local function setOpen(open: boolean)
	panel.Visible = open
	if open then
		render()
		if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
			GuiService.SelectedObject = tabs:FindFirstChildOfClass("TextButton")
		end
	elseif GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(panel) then
		GuiService.SelectedObject = nil
	end
end
openBtn.Activated:Connect(function()
	setOpen(not panel.Visible)
end)
closeBtn.Activated:Connect(function()
	setOpen(false)
end)
UserInputService.InputBegan:Connect(function(input)
	local running = player:GetAttribute("RunActive") == true or player:GetAttribute("InRace") == true
	if input.KeyCode == Enum.KeyCode.ButtonX and not running then
		setOpen(not panel.Visible)
	elseif input.KeyCode == Enum.KeyCode.ButtonB and panel.Visible then
		setOpen(false)
	end
end)
travelBtn.Activated:Connect(function()
	(remotes.TravelRequest :: RemoteEvent):FireServer()
end)

;(remotes:WaitForChild("ProfileSync") :: RemoteEvent).OnClientEvent:Connect(function(s)
	if typeof(s) == "table" then
		snap = s
		if panel.Visible then
			render()
		end
	end
end)

-- toasts (top centre, under the timer)
local queue: { string } = {}
local showing = false
local function pump()
	if showing or #queue == 0 then
		return
	end
	showing = true
	local text = table.remove(queue, 1) :: string
	local t = Instance.new("TextLabel")
	t.AnchorPoint = Vector2.new(0.5, 0)
	t.Position, t.Size = UDim2.new(0.5, 0, 0, 70), UDim2.fromOffset(420, 46)
	t.BackgroundColor3, t.BackgroundTransparency = NAVY, 0.1
	t.Font, t.TextScaled, t.TextColor3, t.Text = Enum.Font.FredokaOne, true, GOLD, text
	corner(t, 12)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 10), UDim.new(0, 10)
	pad.Parent = t
	t.Parent = gui
	task.delay(3.2, function()
		TweenService:Create(t, TweenInfo.new(0.4), { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
		task.wait(0.45)
		t:Destroy()
		showing = false
		pump()
	end)
end
toast = function(text: string)
	if #queue < 4 then
		table.insert(queue, text)
	end
	pump()
end
;(remotes:WaitForChild("RewardEvent") :: RemoteEvent).OnClientEvent:Connect(function(kind, d)
	d = if typeof(d) == "table" then d else {}
	if kind == "Achievement" then
		local items = if typeof(d.items) == "table" and #d.items > 0 then "  Unlocked: " .. table.concat(d.items, ", ") else ""
		toast(string.format("Achievement: %s  +%d snowflakes%s", tostring(d.name), d.snowflakes or 0, items))
	elseif kind == "Travel" then
		toast(tostring(d.text))
	elseif kind == "Reward" then -- M12: Snowflake bundle delivered
		toast(string.format("+%d Snowflakes - %s", tonumber(d.snowflakes) or 0, tostring(d.text or "Thank you!")))
	elseif kind == "PassOwned" then
		local pass = Monetization.GamePasses[tostring(d.pass)]
		toast(string.format("%s unlocked - find it in your Locker!", if pass then pass.name else "Pack"))
	end
end)

-- lobby only; a notice when saving is unavailable
local notice = label(gui, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -130), Size = UDim2.fromOffset(460, 22), TextColor3 = PINK, TextStrokeTransparency = 0.3, Visible = false,
	Text = "Progress can't be saved right now - your rewards last for this session only." })
game:GetService("RunService").RenderStepped:Connect(function()
	local running = player:GetAttribute("RunActive") == true or player:GetAttribute("InRace") == true
	openBtn.Visible = not running
	openBtn.Text = if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then "LOCKER (X)" else "LOCKER"
	if running and panel.Visible then
		setOpen(false)
	end
	notice.Visible = player:GetAttribute("DataLoaded") == true and player:GetAttribute("DataSaveable") == false and not running
end)
