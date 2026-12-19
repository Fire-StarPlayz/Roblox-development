--!strict
--[[
	MonetizationConfig (Avalanche Rush) - Milestone 12. The ONLY place product IDs live in this place.
	Everything sold is cosmetic. Nothing changes speed, jumps, obstacles, revives, shortcuts or odds;
	nothing is random; no timers or limited stock.

	Game passes and developer products belong to the whole experience (universe 10504567160), so the
	Pushy Penguins IDs below are the SAME products Pushy Penguins sells: a pass bought in either place
	is owned in both (UserOwnsGamePassAsync), and pack items go into the shared profile.
	Keep PART 1 identical to ReplicatedStorage.PushyPenguins.Config.MonetizationConfig in Pushy Penguins.

	PART 2 are Avalanche Rush packs (real pass ids since 2026-12-18). An id of 0 would mean "Coming soon"
	(never prompted).
]]

local MonetizationConfig = {}

-- Master switch for Robux purchase PROMPTS in Avalanche Rush. false = shop shows packs and prices but
-- the buy buttons say "Available in Pushy Penguins" / "Coming soon". Receipt FULFILMENT is always on
-- (a Pushy Penguins purchase can be retried while the player is here and must still be honoured).
MonetizationConfig.RobuxPurchasesEnabled = true -- owner approved selling the packs (2026-12-18); live only once the place is published

MonetizationConfig.GamePasses = {
	-- PART 1: Pushy Penguins passes (live, shared)
	AuroraPack = { id = 2127186912, name = "Aurora Collection", price = 149, game = "PP", description = "Aurora Glow colour, Aurora Cape. Shimmer like the northern lights!" },
	RoyalPack = { id = 2126773038, name = "Royal Penguin Pack", price = 99, game = "PP", description = "Royal Gold colour and a Royal Crown." },
	PartyPack = { id = 2124147228, name = "Party Penguin Pack", price = 79, game = "PP", description = "Party Hat, Golden Bow Tie and Confetti Trail." },
	-- PART 2: Avalanche Rush packs (created via Open Cloud 2026-12-18 with the owner's approval)
	AR_RacingPack = { id = 2129978586, name = "Downhill Racer Pack", price = 99, game = "AR", description = "Racing Stripes colour, Pro Racing Goggles and a Speedline trail." },
	AR_WinterPack = { id = 2130152550, name = "Winter Gear Pack", price = 79, game = "AR", description = "Snowfall Beanie, Cocoa Earmuffs and a Cozy Knit scarf." },
	AR_TrailPack = { id = 2130428543, name = "Slide Trails Pack", price = 129, game = "AR", description = "Three trails: Blizzard, Sunrise and Northern Lights." },
	AR_SupporterPack = { id = 2129936583, name = "Avalanche Supporter", price = 49, game = "AR", description = "A golden Avalanche Supporter nameplate. Thank you for supporting the game!" },
}

MonetizationConfig.Products = {
	-- PART 1: Pushy Penguins developer products (live, shared). Snowflakes are spent on cosmetics only.
	Snowflakes500 = { id = 3747004858, name = "Pile of Snowflakes", price = 49, snowflakes = 500, description = "500 Snowflakes for cosmetics." },
	Snowflakes1500 = { id = 3747004863, name = "Snowdrift of Snowflakes", price = 129, snowflakes = 1500, description = "1,500 Snowflakes for cosmetics." },
	Snowflakes4000 = { id = 3747004867, name = "Avalanche of Snowflakes", price = 299, snowflakes = 4000, description = "4,000 Snowflakes for cosmetics." },
	Fireworks = { id = 3747004873, name = "Village Fireworks", price = 25, description = "A fireworks show for everyone in the server." },
}

function MonetizationConfig.productById(id: number): (string?, any)
	if id == 0 then
		return nil, nil
	end
	for key, p in MonetizationConfig.Products do
		if p.id == id then
			return key, p
		end
	end
	return nil, nil
end

function MonetizationConfig.passById(id: number): (string?, any)
	if id == 0 then
		return nil, nil
	end
	for key, p in MonetizationConfig.GamePasses do
		if p.id == id then
			return key, p
		end
	end
	return nil, nil
end

return MonetizationConfig
