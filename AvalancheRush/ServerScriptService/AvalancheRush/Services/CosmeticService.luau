--!strict
--[[
	CosmeticService (server) - Milestone 8. Wears the player's shared cosmetics on their penguin and
	handles Locker requests. Ownership always comes from the server profile (never from the client
	or teleport data). Equipping here writes Avalanche Rush overrides (profile.avalanche.equipped) so
	what you wear in Pushy Penguins is never changed by Avalanche Rush.
	Remotes.LockerRequest (RemoteFunction): ("Equip", itemId) | ("Unequip", slot) -> ok, message
	Visuals: CosmeticBuilder pieces welded to Head/Torso (Massless, no collision/query/touch);
	Color items tint the dark feathers like Pushy Penguins does.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AR = ReplicatedStorage.AvalancheRush
local Cosmetics = require(AR.Shared.Cosmetics)
local CosmeticBuilder = require(AR.Shared.CosmeticBuilder)
local Profile = require(script.Parent.ProfileService)

local CosmeticService = {}
local DARK = Color3.fromRGB(17, 17, 17)
local lastRequest: { [Player]: number } = {}

local function applyColor(character: Model, item: any)
	-- Mystery Box colours shimmer (sparkles on the torso); other colours remove it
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

function CosmeticService.applyToCharacter(player: Player)
	local character = player.Character
	if not character or not Profile.get(player) then
		return
	end
	if not (character:FindFirstChild("Head") and character:FindFirstChild("Torso")) then
		return
	end
	local old = character:FindFirstChild("Cosmetics")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Cosmetics"
	local eq = Profile.equipped(player)
	applyColor(character, Cosmetics.byId[eq.Color or "Color_Classic"] or Cosmetics.byId.Color_Classic)
	for _, slot in Cosmetics.slots do
		local id = eq[slot]
		if id and slot ~= "Color" then
			local ok, model = pcall(CosmeticBuilder.buildAccessory, character, id)
			if ok and model then
				model.Parent = folder
			elseif not ok then
				warn("[AvalancheRush] cosmetic build failed", id, model)
			end
		end
	end
	folder.Parent = character
end

local function handle(player: Player, action: any, arg: any): (boolean, string)
	local now = os.clock()
	if now - (lastRequest[player] or 0) < 0.3 then
		return false, "Slow down"
	end
	lastRequest[player] = now
	if type(action) ~= "string" or type(arg) ~= "string" then
		return false, "Bad request"
	end
	local data = Profile.get(player)
	if not data then
		return false, "Profile still loading"
	end
	if action == "Equip" then
		local item = Cosmetics.byId[arg]
		if not item or not data.owned[arg] then
			return false, "Not owned"
		end
		Profile.update(player, function(d)
			d.avalanche.equipped[item.slot] = arg
		end)
	elseif action == "Unequip" then
		if not table.find(Cosmetics.slots, arg) or arg == "Color" then
			return false, "Bad slot"
		end
		Profile.update(player, function(d)
			d.avalanche.equipped[arg] = false
		end)
	else
		return false, "Unknown action"
	end
	CosmeticService.applyToCharacter(player)
	return true, "OK"
end

function CosmeticService.start()
	(AR.Remotes.LockerRequest :: RemoteFunction).OnServerInvoke = handle
	Profile.onLoaded(function(player)
		CosmeticService.applyToCharacter(player)
		player.CharacterAdded:Connect(function(character)
			character:WaitForChild("Torso", 10)
			task.wait(0.3)
			CosmeticService.applyToCharacter(player)
		end)
	end)
	Players.PlayerRemoving:Connect(function(p)
		lastRequest[p] = nil
	end)
end

return CosmeticService
