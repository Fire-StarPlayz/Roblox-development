--!strict
-- Avalanche Rush server bootstrap: starts services in dependency order.
local Services = script.Parent:WaitForChild("Services")
local ORDER = { "PrivateServerService", "CharacterService", "SlideValidationService", "ProgressTrackingService", "ProfileService", "CosmeticService", "MysteryBoxService", "EmoteService", "MonetizationService", "TravelService", "FlowService", "RoundVariationService", "DayNightService", "LeaderboardService", "RaceService" }
for _, name in ORDER do
	local module = Services:FindFirstChild(name)
	if module then
		local ok, err = pcall(function()
			(require(module) :: any).start()
		end)
		if not ok then
			warn("[AvalancheRush] failed to start", name, err)
		end
	end
end
