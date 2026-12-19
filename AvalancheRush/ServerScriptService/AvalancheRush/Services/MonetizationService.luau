--!strict
--[[
	MonetizationService (server) - Milestone 12: cosmetic shop, shared purchase entitlements and
	secure receipt handling. Mirrors Pushy Penguins' CosmeticService rules so both places agree.

	* Snowflake shop: Pushy Penguins "shop" items at the same prices (shared catalog + shared balance).
	  Validated on the server: item exists, source == "shop", not owned, enough Snowflakes, profile
	  saveable. Equips as an Avalanche Rush override only (Pushy Penguins outfit untouched).
	* Game passes (experience-wide): ownership from UserOwnsGamePassAsync on profile load (retried)
	  and after an in-game purchase (PromptGamePassPurchaseFinished re-verifies with Roblox - the
	  client's word is never enough). Pack items are added to the shared profile, never removed.
	* Developer products: MarketplaceService.ProcessReceipt. Granted only when the profile is loaded
	  AND saveable; the PurchaseId goes into the shared profile's `receipts` (same format as Pushy
	  Penguins: receipts[purchaseId] = os.time(), newest 200 kept), and the profile must be WRITTEN
	  before PurchaseGranted is returned. A receipt already in `receipts` (fulfilled here or in Pushy
	  Penguins) returns PurchaseGranted without granting again. Unknown/placeholder -> NotProcessedYet.
	* Prompts are gated by MonetizationConfig.RobuxPurchasesEnabled (off until the owner approves).
	Remotes.ShopRequest (RemoteFunction): ("Buy", itemId) | ("BuyPass", passKey) | ("BuyProduct", productKey)
	  -> ok, message.  Remotes.RewardEvent ("Reward", {snowflakes, text}) | ("PassOwned", {pass}) (table payloads, like M8).
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AR = ReplicatedStorage.AvalancheRush
local Cosmetics = require(AR.Shared.Cosmetics)
local Monetization = require(AR.Config.MonetizationConfig)
local Profile = require(script.Parent.ProfileService)
local CosmeticService = require(script.Parent.CosmeticService)

local MonetizationService = {}
local lastRequest: { [Player]: number } = {}
local MAX_RECEIPTS = 200

-- Studio test hook: ServerStorage-only override so ownership/receipt paths can be exercised without
-- any real transaction. Never set outside Studio (ignored live).
local RunService = game:GetService("RunService")
local testOwnedPasses: { [number]: { [string]: boolean } } = {}
function MonetizationService._testSetPassOwned(userId: number, passKey: string, owned: boolean)
	if RunService:IsStudio() then
		testOwnedPasses[userId] = testOwnedPasses[userId] or {}
		testOwnedPasses[userId][passKey] = owned
	end
end

local function reward(player: Player, ...: any)
	local remote = AR.Remotes:FindFirstChild("RewardEvent") :: RemoteEvent?
	if remote then
		remote:FireClient(player, ...)
	end
end

---------------------------------------------------------------- passes
local function ownsPass(player: Player, passKey: string, passId: number): boolean
	local t = testOwnedPasses[player.UserId]
	if t and t[passKey] ~= nil then
		return t[passKey]
	end
	if passId == 0 then
		return false
	end
	for _ = 1, 3 do
		local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, passId)
		if ok then
			return owns == true
		end
		task.wait(2)
	end
	return false
end

-- adds the pack's items to the shared profile (never removes anything). Returns item names added.
local function grantPass(player: Player, passKey: string): { string }
	local added = {}
	Profile.update(player, function(d)
		for _, item in Cosmetics.list do
			if item.pass == passKey and not d.owned[item.id] then
				d.owned[item.id] = true
				table.insert(added, item.name)
			end
		end
	end)
	return added
end
MonetizationService.grantPass = grantPass

local function checkPasses(player: Player)
	for key, pass in Monetization.GamePasses do
		if player.Parent ~= Players then
			return
		end
		if ownsPass(player, key, pass.id) then
			local added = grantPass(player, key)
			if #added > 0 then
				print(string.format("[AvalancheRush] %s owns %s: added %s", player.Name, key, table.concat(added, ", ")))
			end
		end
	end
end
MonetizationService.checkPasses = checkPasses

---------------------------------------------------------------- receipts
local function lobbyFireworks()
	local pad = workspace:FindFirstChild("World") and workspace.World:FindFirstChild("Lobby", true)
	local center = if pad and pad:IsA("Model") then pad:GetPivot().Position elseif pad and pad:IsA("BasePart") then pad.Position else Vector3.new(0, 3000, 52)
	for i = 1, 18 do
		task.delay(i * 0.35, function()
			local p = Instance.new("Part")
			p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.Transparency = true, false, false, false, 1
			p.Position = center + Vector3.new(math.random(-70, 70), math.random(60, 100), math.random(-70, 70))
			local e = Instance.new("ParticleEmitter")
			e.Color = ColorSequence.new(Color3.fromHSV(math.random(), 0.7, 1))
			e.LightEmission = 1
			e.Size = NumberSequence.new(1.2, 0)
			e.Speed = NumberRange.new(30, 45)
			e.SpreadAngle = Vector2.new(180, 180)
			e.Lifetime = NumberRange.new(1, 1.6)
			e.Drag = 2
			e.Rate = 0
			e.Parent = p
			p.Parent = workspace
			e:Emit(140)
			game:GetService("Debris"):AddItem(p, 3)
		end)
	end
end

local function processReceipt(info: any): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = Profile.get(player)
	if not data or not Profile.isSaveable(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- retried later; never granted unsaved
	end
	local purchaseId = tostring(info.PurchaseId)
	if type(data.receipts) ~= "table" then
		data.receipts = {}
	end
	if data.receipts[purchaseId] then
		-- already fulfilled (here or in Pushy Penguins). Make sure it is on disk before confirming.
		if Profile.save(player, false) then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local key, product = Monetization.productById(info.ProductId)
	if not key then
		warn("[AvalancheRush] unknown product", info.ProductId)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	Profile.update(player, function(d)
		d.receipts[purchaseId] = os.time()
		if product.snowflakes then
			d.snowflakes += product.snowflakes
		end
		local n = 0
		for _ in d.receipts do
			n += 1
		end
		if n > MAX_RECEIPTS then
			local oldestKey, oldest = nil, math.huge
			for k, t in d.receipts do
				if type(t) == "number" and t < oldest then
					oldestKey, oldest = k, t
				end
			end
			if oldestKey and oldestKey ~= purchaseId then
				d.receipts[oldestKey] = nil
			end
		end
	end)
	-- persist before telling Roblox it is granted. If the write fails, the receipt stays recorded in
	-- memory, so Roblox's retry on this server returns Granted without paying out twice, and the
	-- regular autosave stores it; if this server dies first, the reloaded profile has no receipt and
	-- the retry grants it once.
	if not Profile.save(player, false) then
		warn("[AvalancheRush] receipt", purchaseId, "granted in memory but not saved yet - will confirm on retry")
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if key == "Fireworks" then
		lobbyFireworks()
	end
	if product.snowflakes then
		reward(player, "Reward", { snowflakes = product.snowflakes, text = "Thank you!" })
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end
MonetizationService._processReceipt = processReceipt -- exposed for Studio tests (fake receipts)

---------------------------------------------------------------- shop requests
local function handleShop(player: Player, action: any, id: any): (boolean, string)
	local now = os.clock()
	if now - (lastRequest[player] or 0) < 0.4 then
		return false, "Slow down"
	end
	lastRequest[player] = now
	if type(action) ~= "string" or type(id) ~= "string" then
		return false, "Bad request"
	end
	local data = Profile.get(player)
	if not data then
		return false, "Profile still loading"
	end
	if action == "Buy" then
		local item = Cosmetics.byId[id]
		if not item or item.source ~= "shop" or type(item.price) ~= "number" then
			return false, "Not for sale"
		end
		if data.owned[id] then
			return false, "Already owned"
		end
		if not Profile.isSaveable(player) then
			return false, "Saving is unavailable right now - try again later"
		end
		if data.snowflakes < item.price then
			return false, "Not enough Snowflakes"
		end
		Profile.update(player, function(d)
			d.snowflakes -= item.price
			d.owned[id] = true
			d.avalanche.equipped[item.slot] = id
		end)
		CosmeticService.applyToCharacter(player)
		local left = Profile.get(player)
		-- 2026-12-18: say exactly what was charged (a quick double-buy test charged 200 + 250 correctly)
		return true, string.format("Bought %s for %d Snowflakes (%d left)", item.name, item.price, if left then left.snowflakes else 0)
	elseif action == "BuyPass" then
		local pass = Monetization.GamePasses[id]
		if not pass then
			return false, "Not for sale"
		end
		if pass.id == 0 then
			return false, "Coming soon"
		end
		if not Monetization.RobuxPurchasesEnabled then
			return false, if pass.game == "PP" then "Available in Pushy Penguins" else "Coming soon"
		end
		MarketplaceService:PromptGamePassPurchase(player, pass.id)
		return true, ""
	elseif action == "BuyProduct" then
		local product = Monetization.Products[id]
		if not product or product.id == 0 then
			return false, "Coming soon"
		end
		if not Monetization.RobuxPurchasesEnabled then
			return false, "Available in Pushy Penguins"
		end
		if not Profile.isSaveable(player) then
			return false, "Saving is unavailable right now - try again later"
		end
		MarketplaceService:PromptProductPurchase(player, product.id)
		return true, ""
	end
	return false, "Unknown action"
end

function MonetizationService.start()
	local remote = AR.Remotes:FindFirstChild("ShopRequest") :: RemoteFunction?
	if not remote then
		local rf = Instance.new("RemoteFunction")
		rf.Name = "ShopRequest"
		rf.Parent = AR.Remotes
		remote = rf
	end
	(remote :: RemoteFunction).OnServerInvoke = handleShop
	MarketplaceService.ProcessReceipt = processReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, purchased: boolean)
		if not purchased then
			return
		end
		local key, pass = Monetization.passById(passId)
		if key and ownsPass(player, key, pass.id) then -- re-verify with Roblox
			grantPass(player, key)
			reward(player, "PassOwned", { pass = key })
		end
	end)
	Profile.onLoaded(function(player)
		checkPasses(player)
	end)
	-- Studio-only test hook (no real transactions): ServerStorage.AR_MonetizationDebug:Invoke(action, ...)
	--   ("receipt", userId, productId, purchaseId) -> decision name
	--   ("pass", userId, passKey, owned) -> items added
	if RunService:IsStudio() then
		local dbg = Instance.new("BindableFunction")
		dbg.Name = "AR_MonetizationDebug"
		dbg.OnInvoke = function(action: string, userId: number, a: any, b: any)
			if action == "receipt" then
				return processReceipt({ PlayerId = userId, ProductId = a, PurchaseId = b, CurrencySpent = 0 }).Name
			elseif action == "pass" then
				MonetizationService._testSetPassOwned(userId, a, b)
				local p = Players:GetPlayerByUserId(userId)
				return if p and b then grantPass(p, a) else {}
			end
			return nil
		end
		dbg.Parent = game:GetService("ServerStorage")
	end
	Players.PlayerRemoving:Connect(function(p)
		lastRequest[p] = nil
		testOwnedPasses[p.UserId] = nil
	end)
end

return MonetizationService
