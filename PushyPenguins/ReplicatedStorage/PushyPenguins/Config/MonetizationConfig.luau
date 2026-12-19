--!strict
--[[
	MonetizationConfig - the ONLY place product IDs live.
	Everything sold is cosmetic or a fun social effect. Nothing gives a gameplay advantage, skips
	checkpoints, revives, or sells random rewards.

	>>> Real IDs created via Open Cloud on 2026-12-16 (universe 10504567160). id = 0 would mean
	    placeholder ("Coming soon"). Prices here are display copies; Roblox charges the Dashboard price.
--]]

local MonetizationConfig = {}

MonetizationConfig.GamePasses = {
	AuroraPack = { id = 2127186912, name = "Aurora Collection", price = 149, description = "Aurora Glow colour, Aurora Cape. Shimmer like the northern lights!" },
	RoyalPack = { id = 2126773038, name = "Royal Penguin Pack", price = 99, description = "Royal Gold colour and a Royal Crown." },
	PartyPack = { id = 2124147228, name = "Party Penguin Pack", price = 79, description = "Party Hat, Golden Bow Tie and Confetti Trail." },
	-- Avalanche Rush packs (same experience; created 2026-12-18). Owning one unlocks its items in BOTH places.
	AR_RacingPack = { id = 2129978586, name = "Downhill Racer Pack", price = 99, description = "Racing Stripes colour, Pro Racing Goggles, Speedline Trail. From Avalanche Rush!" },
	AR_WinterPack = { id = 2130152550, name = "Winter Gear Pack", price = 79, description = "Snowfall Beanie, Cocoa Earmuffs, Cozy Knit Scarf. From Avalanche Rush!" },
	AR_TrailPack = { id = 2130428543, name = "Slide Trails Pack", price = 129, description = "Blizzard, Sunrise and Northern Lights trails. From Avalanche Rush!" },
	AR_SupporterPack = { id = 2129936583, name = "Avalanche Supporter", price = 49, description = "Golden Supporter nameplate in Avalanche Rush. Thank you!" },
}

MonetizationConfig.Products = {
	Snowflakes500 = { id = 3747004858, name = "Pile of Snowflakes", price = 49, snowflakes = 500, description = "500 Snowflakes for the Boutique (cosmetics only)." },
	Snowflakes1500 = { id = 3747004863, name = "Snowdrift of Snowflakes", price = 129, snowflakes = 1500, description = "1,500 Snowflakes for the Boutique (cosmetics only)." },
	Snowflakes4000 = { id = 3747004867, name = "Avalanche of Snowflakes", price = 299, snowflakes = 4000, description = "4,000 Snowflakes for the Boutique (cosmetics only)." },
	Fireworks = { id = 3747004873, name = "Village Fireworks", price = 25, description = "Launch a fireworks show over the village for everyone!" },
}

function MonetizationConfig.productById(id: number): (string?, any)
	if id == 0 then return nil, nil end
	for key, p in MonetizationConfig.Products do
		if p.id == id then return key, p end
	end
	return nil, nil
end

function MonetizationConfig.passById(id: number): (string?, any)
	if id == 0 then return nil, nil end
	for key, p in MonetizationConfig.GamePasses do
		if p.id == id then return key, p end
	end
	return nil, nil
end

return MonetizationConfig
