--!strict
--[[
	CosmeticService (server) - ownership, equipping, Boutique purchases and Robux monetization.

	* Visuals are built on the server from simple parts welded to the penguin (replicates to all).
	  They are Massless / non-colliding / non-queryable: zero gameplay effect.
	* Snowflake purchases: validated (exists, source == shop, not owned, enough Snowflakes).
	* Level items unlock automatically; achievement items are granted by ProgressionService.
	* Game passes: ownership checked on join (UserOwnsGamePassAsync, retried) and when bought
	  in-game (PromptGamePassPurchaseFinished re-verifies). Pack items are granted, never removed.
	* Developer products: MarketplaceService.ProcessReceipt. A receipt is only granted when the
	  player's data is loaded AND saveable; its PurchaseId is stored in the profile (and saved
	  immediately) so a retried receipt is never fulfilled twice. Unknown/placeholder -> NotProcessedYet.
--]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = ReplicatedStorage.PushyPenguins.Config
local Cosmetics = require(Config.CosmeticsConfig)
local Monetization = require(Config.MonetizationConfig)
local ProgressionConfig = require(Config.ProgressionConfig)
local PlayerDataService = require(ServerScriptService.PushyPenguins.Services.PlayerDataService)

local remotes = ReplicatedStorage.PushyPenguins.Remotes
local shopRemote = remotes:FindFirstChild("ShopRequest") :: RemoteFunction
local rewardRemote = remotes:FindFirstChild("RewardEvent") :: RemoteEvent

local CosmeticService = {}
local DARK = Color3.fromRGB(17, 17, 17)

local CosmeticBuilder = require(ReplicatedStorage.PushyPenguins.CosmeticBuilder)

local function applyColor(character: Model, item: any)
	-- Avalanche Rush Mystery Box colours shimmer (sparkles on the torso); other colours remove it
	local torso = character:FindFirstChild("Torso")
	local oldFx = torso and torso:FindFirstChild("MysteryColorSparkle")
	if oldFx then
		oldFx:Destroy()
	end
	if torso and item.fx == "sparkle" then
		local e = Instance.new("ParticleEmitter")
		e.Name = "MysteryColorSparkle"
		e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		e.Color = ColorSequence.new(item.color, item.color2 or item.color)
		e.LightEmission = 1
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0) })
		e.Lifetime = NumberRange.new(0.6, 1)
		e.Speed = NumberRange.new(0.5, 1.5)
		e.SpreadAngle = Vector2.new(180, 180)
		e.Rate = 10
		e.Parent = torso
	end
	for _, d in character:GetChildren() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			local original = d:GetAttribute("BaseColor")
			if original == nil and d.Color == DARK and not d.Name:find("Eye") then
				d:SetAttribute("BaseColor", d.Color)
				original = d.Color
			end
			if original ~= nil then
				local isArm = d.Name:find("Arm") ~= nil
				d.Color = if isArm and item.color2 then item.color2 else item.color
			end
		end
	end
end

CosmeticService.buildAccessory = CosmeticBuilder.buildAccessory

function CosmeticService.applyToCharacter(player: Player)
	local character = player.Character
	local data = PlayerDataService.get(player)
	if not character or not data then return end
	local head = character:FindFirstChild("Head") :: BasePart?
	local torso = character:FindFirstChild("Torso") :: BasePart?
	if not head or not torso then return end
	local folder = character:FindFirstChild("Cosmetics")
	if folder then folder:Destroy() end
	folder = Instance.new("Folder")
	folder.Name = "Cosmetics"
	folder.Parent = character
	for _, slot in Cosmetics.slots do
		local id = data.equipped[slot]
		local item = id and Cosmetics.byId[id]
		if item and data.owned[id] then
			if slot == "Color" then
				applyColor(character, item)
			else
				local model = CosmeticService.buildAccessory(character, id)
				if model then model.Parent = folder end
			end
		end
	end
	if not data.equipped.Color or not data.owned[data.equipped.Color] then
		applyColor(character, Cosmetics.byId.Color_Classic)
	end
end

---------------------------------------------------------------- ownership
local function grantPass(player: Player, passKey: string)
	local changed = false
	PlayerDataService.update(player, function(d)
		for _, item in Cosmetics.list do
			if item.pass == passKey and not d.owned[item.id] then
				d.owned[item.id] = true
				changed = true
			end
		end
	end)
	return changed
end

local function checkLevelUnlocks(player: Player)
	local data = PlayerDataService.get(player)
	if not data then return end
	local level = ProgressionConfig.levelFromXp(data.xp)
	for _, item in Cosmetics.list do
		if item.source == "level" and level >= (item.level or 999) and not data.owned[item.id] then
			PlayerDataService.update(player, function(d) d.owned[item.id] = true end)
			rewardRemote:FireClient(player, "Unlocked", item.id)
		end
	end
end
CosmeticService.checkLevelUnlocks = checkLevelUnlocks

local function ownsPass(player: Player, passId: number): boolean
	for _ = 1, 3 do
		local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, passId)
		if ok then return owns end
		task.wait(2)
	end
	return false
end

---------------------------------------------------------------- shop requests
local function handleShop(player: Player, action: any, id: any)
	if type(action) ~= "string" or type(id) ~= "string" then return false, "bad request" end
	local data = PlayerDataService.get(player)
	if not data then return false, "Data still loading" end
	if action == "Buy" then
		local item = Cosmetics.byId[id]
		if not item or item.source ~= "shop" or not item.price then return false, "Not for sale" end
		if data.owned[id] then return false, "Already owned" end
		if data.snowflakes < item.price then return false, "Not enough Snowflakes" end
		PlayerDataService.update(player, function(d)
			d.snowflakes -= item.price
			d.owned[id] = true
			d.equipped[item.slot] = id
		end)
		CosmeticService.applyToCharacter(player)
		local count = 0
		for _ in data.owned do count += 1 end
		if count >= 10 then
			local Progression = require(ServerScriptService.PushyPenguins.Services.ProgressionService) :: any
			Progression.award(player, "Collector")
		end
		return true, "Purchased!"
	elseif action == "Equip" then
		local item = Cosmetics.byId[id]
		if not item or not data.owned[id] then return false, "Not owned" end
		PlayerDataService.update(player, function(d) d.equipped[item.slot] = id end)
		CosmeticService.applyToCharacter(player)
		return true, "Equipped"
	elseif action == "Unequip" then
		if not table.find(Cosmetics.slots, id) or id == "Color" then return false, "bad slot" end
		PlayerDataService.update(player, function(d) d.equipped[id] = nil end)
		CosmeticService.applyToCharacter(player)
		return true, "Removed"
	elseif action == "BuyPass" then
		local pass = Monetization.GamePasses[id]
		if not pass or pass.id == 0 then return false, "Coming soon" end
		MarketplaceService:PromptGamePassPurchase(player, pass.id)
		return true, ""
	elseif action == "BuyProduct" then
		local product = Monetization.Products[id]
		if not product or product.id == 0 then return false, "Coming soon" end
		if not PlayerDataService.isSaveable(player) then return false, "Saving is unavailable right now - try again later" end
		MarketplaceService:PromptProductPurchase(player, product.id)
		return true, ""
	end
	return false, "unknown action"
end

---------------------------------------------------------------- receipts
local function fireworks()
	local village = workspace:FindFirstChild("World") and workspace.World:FindFirstChild("Village")
	local center = if village then village:GetPivot().Position else Vector3.new(-120, 40, 120)
	for i = 1, 18 do
		task.delay(i * 0.35, function()
			local p = Instance.new("Part")
			p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.Transparency = 1
			p.Position = center + Vector3.new(math.random(-60, 60), math.random(70, 110), math.random(-60, 60))
			local e = Instance.new("ParticleEmitter")
			e.Color = ColorSequence.new(Color3.fromHSV(math.random(), 0.7, 1))
			e.LightEmission = 1; e.Size = NumberSequence.new(1.2, 0); e.Speed = NumberRange.new(30, 45)
			e.SpreadAngle = Vector2.new(180, 180); e.Lifetime = NumberRange.new(1, 1.6); e.Drag = 2
			e.Rate = 0; e.Parent = p
			p.Parent = workspace
			e:Emit(140)
			game:GetService("Debris"):AddItem(p, 3)
		end)
	end
end

local function processReceipt(info): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player then return Enum.ProductPurchaseDecision.NotProcessedYet end
	local data = PlayerDataService.get(player)
	if not data or not PlayerDataService.isSaveable(player) then return Enum.ProductPurchaseDecision.NotProcessedYet end
	local purchaseId = tostring(info.PurchaseId)
	if data.receipts[purchaseId] then return Enum.ProductPurchaseDecision.PurchaseGranted end -- already fulfilled
	local key, product = Monetization.productById(info.ProductId)
	if not key then
		warn("[CosmeticService] unknown product", info.ProductId)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	PlayerDataService.update(player, function(d)
		d.receipts[purchaseId] = os.time()
		if product.snowflakes then d.snowflakes += product.snowflakes end
		-- keep the receipt list small (oldest first out)
		local n = 0
		for _ in d.receipts do n += 1 end
		if n > 200 then
			local oldestKey, oldest = nil, math.huge
			for k, t in d.receipts do if t < oldest then oldestKey, oldest = k, t end end
			if oldestKey then d.receipts[oldestKey] = nil end
		end
	end)
	-- persist the receipt before telling Roblox it's granted
	PlayerDataService.save(player, false)
	if key == "Fireworks" then fireworks() end
	if product.snowflakes then rewardRemote:FireClient(player, "Reward", product.snowflakes, "Thank you!") end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function CosmeticService.start()
	shopRemote.OnServerInvoke = handleShop
	MarketplaceService.ProcessReceipt = processReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		if not purchased then return end
		local key = Monetization.passById(passId)
		if key and ownsPass(player, passId) then
			grantPass(player, key)
			rewardRemote:FireClient(player, "PassOwned", key)
		end
	end)
	PlayerDataService.onLoaded(function(player, _data)
		for key, pass in Monetization.GamePasses do
			if pass.id ~= 0 and ownsPass(player, pass.id) then grantPass(player, key) end
		end
		checkLevelUnlocks(player)
		CosmeticService.applyToCharacter(player)
		player.CharacterAppearanceLoaded:Connect(function() CosmeticService.applyToCharacter(player) end)
		player.CharacterAdded:Connect(function(character)
			character:WaitForChild("Head", 5)
			task.wait(0.2)
			CosmeticService.applyToCharacter(player)
		end)
	end)
	-- level-ups unlock level cosmetics
	Players.PlayerAdded:Connect(function(player)
		player:GetAttributeChangedSignal("Level"):Connect(function() checkLevelUnlocks(player) end)
	end)
	for _, player in Players:GetPlayers() do
		player:GetAttributeChangedSignal("Level"):Connect(function() checkLevelUnlocks(player) end)
	end
end

return CosmeticService
