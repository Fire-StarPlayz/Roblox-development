--!strict
--[[
	Cosmetics - shared cosmetic catalog (Milestone 8). Purely visual: nothing changes movement,
	hitbox or speed (pieces are Massless / non-colliding / non-queryable).

	PART 1 mirrors Pushy Penguins' ReplicatedStorage.PushyPenguins.Config.CosmeticsConfig item for
	item (same ids, slots, colours, styles), so anything owned in Pushy Penguins shows up here.
	Keep it in sync if Pushy Penguins adds items. PART 2 is the Avalanche Rush collection (ids "AR_").
	Fields: id, name, slot, source, color, color2?, style, games ("both" | "AR"), unlock (text),
	        desc, price?/level?/pass? (Pushy Penguins sources).
	games = "AR": Pushy Penguins' catalog doesn't know the id yet, so it is worn here only; ownership is
	stored in the shared profile and is never removed. Adding the entries to Pushy Penguins' catalog
	(a separate, approved step) makes them wearable there.
	slot: Color | Hat | Neck | Face | Back | Trail | Title (Title is a nameplate line, AR only)
]]

local C = Color3.fromRGB
local list = {
	-- PART 1: Pushy Penguins items (mirror)
	{ id = "Color_Classic", name = "Classic Tux", slot = "Color", source = "default", color = C(17, 17, 17), style = "color" },
	{ id = "Color_Navy", name = "Midnight Navy", slot = "Color", source = "shop", price = 150, color = C(30, 45, 95), style = "color" },
	{ id = "Color_Berry", name = "Berry Blush", slot = "Color", source = "shop", price = 250, color = C(130, 40, 90), style = "color" },
	{ id = "Color_Mint", name = "Mint Frost", slot = "Color", source = "shop", price = 250, color = C(60, 150, 130), style = "color" },
	{ id = "Color_Glacier", name = "Glacier Blue", slot = "Color", source = "shop", price = 800, color = C(90, 160, 215), style = "color" },
	{ id = "Color_Obsidian", name = "Obsidian Sheen", slot = "Color", source = "shop", price = 1500, color = C(45, 30, 70), style = "color" },
	{ id = "Hat_FrostCrown", name = "Frost Crown", slot = "Hat", source = "shop", price = 2000, color = C(170, 225, 255), color2 = C(225, 248, 255), style = "crown", spikes = 8, spikeH = 0.6, mat = "ice" },
	{ id = "Hat_GoldMuffs", name = "Golden Earmuffs", slot = "Hat", source = "shop", price = 1000, color = C(235, 190, 70), style = "earmuffs" },
	{ id = "Glasses_Neon", name = "Neon Shades", slot = "Face", source = "shop", price = 900, color = C(255, 70, 200), style = "shades" },
	{ id = "Scarf_Starry", name = "Starry Scarf", slot = "Neck", source = "shop", price = 1200, color = C(35, 40, 110), color2 = C(255, 230, 120), style = "scarf" },
	{ id = "Backpack_Glacier", name = "Glacier Explorer Pack", slot = "Back", source = "shop", price = 1800, color = C(120, 190, 230), color2 = C(235, 245, 255), style = "backpack" },
	{ id = "Trail_Ember", name = "Ember Trail", slot = "Trail", source = "shop", price = 2500, color = C(255, 120, 40), color2 = C(255, 220, 90), style = "trail" },
	{ id = "Color_Sunset", name = "Sunset Orange", slot = "Color", source = "level", level = 8, color = C(210, 100, 40), style = "color" },
	{ id = "Color_Royal", name = "Royal Gold", slot = "Color", source = "pass", pass = "RoyalPack", color = C(200, 160, 50), style = "color" },
	{ id = "Color_Aurora", name = "Aurora Glow", slot = "Color", source = "pass", pass = "AuroraPack", color = C(70, 200, 170), color2 = C(150, 90, 230), style = "color" },
	{ id = "Hat_Beanie", name = "Cozy Beanie", slot = "Hat", source = "achievement", color = C(220, 60, 60), color2 = C(250, 250, 250), style = "beanie" },
	{ id = "Hat_Earmuffs", name = "Fluffy Earmuffs", slot = "Hat", source = "shop", price = 200, color = C(255, 150, 190), style = "earmuffs" },
	{ id = "Hat_TopHat", name = "Dapper Top Hat", slot = "Hat", source = "shop", price = 400, color = C(25, 25, 30), color2 = C(200, 40, 50), style = "tophat" },
	{ id = "Hat_Viking", name = "Snow Viking", slot = "Hat", source = "level", level = 15, color = C(140, 140, 150), color2 = C(245, 235, 210), style = "viking" },
	{ id = "Hat_SummitCrown", name = "Summit Crown", slot = "Hat", source = "achievement", color = C(250, 250, 255), color2 = C(90, 140, 255), style = "crown", spikes = 5, spikeH = 0.45, peaks = true, gem = C(255, 200, 60) },
	{ id = "Hat_ChampionCap", name = "Champion Cap", slot = "Hat", source = "achievement", color = C(255, 160, 70), color2 = C(255, 255, 255), style = "cap" },
	{ id = "Hat_RoyalCrown", name = "Royal Crown", slot = "Hat", source = "pass", pass = "RoyalPack", color = C(255, 200, 60), style = "crown" },
	{ id = "Hat_Party", name = "Party Hat", slot = "Hat", source = "pass", pass = "PartyPack", color = C(90, 160, 255), color2 = C(255, 230, 90), style = "party" },
	{ id = "Scarf_Ice", name = "Icy Scarf", slot = "Neck", source = "achievement", color = C(120, 200, 255), color2 = C(255, 255, 255), style = "scarf" },
	{ id = "Scarf_Red", name = "Classic Red Scarf", slot = "Neck", source = "shop", price = 150, color = C(210, 50, 50), color2 = C(250, 250, 250), style = "scarf" },
	{ id = "BowTie_Red", name = "Red Bow Tie", slot = "Neck", source = "achievement", color = C(210, 40, 50), style = "bowtie" },
	{ id = "BowTie_Gold", name = "Golden Bow Tie", slot = "Neck", source = "pass", pass = "PartyPack", color = C(255, 200, 60), style = "bowtie" },
	{ id = "Goggles_Snow", name = "Snow Goggles", slot = "Face", source = "achievement", color = C(255, 140, 40), color2 = C(40, 40, 50), style = "goggles" },
	{ id = "Glasses_Cool", name = "Cool Shades", slot = "Face", source = "shop", price = 300, color = C(20, 20, 25), style = "shades" },
	{ id = "Backpack_Fish", name = "Fish Backpack", slot = "Back", source = "achievement", color = C(255, 200, 60), style = "fishpack" },
	{ id = "Backpack_Explorer", name = "Explorer Pack", slot = "Back", source = "shop", price = 500, color = C(120, 80, 50), color2 = C(200, 60, 50), style = "backpack" },
	{ id = "Cape_Aurora", name = "Aurora Cape", slot = "Back", source = "pass", pass = "AuroraPack", color = C(80, 220, 180), color2 = C(160, 90, 240), style = "cape" },
	{ id = "Trail_Snow", name = "Snow Puff Trail", slot = "Trail", source = "shop", price = 350, color = C(255, 255, 255), style = "trail" },
	{ id = "Trail_Crystal", name = "Crystal Trail", slot = "Trail", source = "achievement", color = C(140, 220, 255), color2 = C(190, 140, 255), style = "trail" },
	{ id = "Trail_SlideSparkle", name = "Slide Sparkle", slot = "Trail", source = "achievement", color = C(255, 240, 150), style = "trail" },
	{ id = "Trail_Aurora", name = "Aurora Trail", slot = "Trail", source = "achievement", color = C(80, 255, 170), color2 = C(170, 90, 255), style = "trail" },
	{ id = "Trail_Rainbow", name = "Rainbow Trail", slot = "Trail", source = "level", level = 25, color = C(255, 90, 90), color2 = C(90, 140, 255), style = "trail" },
	{ id = "Trail_Confetti", name = "Confetti Trail", slot = "Trail", source = "pass", pass = "PartyPack", color = C(255, 120, 200), color2 = C(120, 230, 255), style = "trail" },
	-- Winter Fun shop drop (2026-12-18) - also in Pushy Penguins' CosmeticsConfig (same ids/prices)
	{ id = "Color_Snowman", name = "Snowman White", slot = "Color", source = "shop", price = 400, color = C(235, 240, 250), color2 = C(255, 150, 60), style = "color" },
	{ id = "Hat_PomBeanie", name = "Pom-Pom Beanie", slot = "Hat", source = "shop", price = 300, color = C(255, 170, 60), color2 = C(255, 255, 255), style = "beanie" },
	{ id = "Scarf_MintSwirl", name = "Mint Swirl Scarf", slot = "Neck", source = "shop", price = 350, color = C(80, 200, 160), color2 = C(255, 255, 255), style = "scarf" },
	{ id = "Goggles_Sunny", name = "Sunny Ski Goggles", slot = "Face", source = "shop", price = 600, color = C(255, 120, 180), color2 = C(40, 40, 60), style = "goggles" },
	{ id = "Trail_SnowballBounce", name = "Snowball Bounce Trail", slot = "Trail", source = "shop", price = 900, color = C(230, 240, 255), color2 = C(150, 190, 255), style = "trail" },
	{ id = "Cape_SledHero", name = "Sled Hero Cape", slot = "Back", source = "shop", price = 1600, color = C(220, 60, 60), color2 = C(255, 200, 60), style = "cape" },

	-- PART 2: Avalanche Rush downhill collection (earned only - unlock = the achievement that grants it)
	{ id = "AR_Color_Snowball", name = "Snowball Penguin", slot = "Color", games = "AR", color = C(205, 215, 230), color2 = C(240, 245, 255), style = "color", unlock = "AR_GlacierGlider" },
	{ id = "AR_Color_Racer", name = "Mountain Racer", slot = "Color", games = "AR", color = C(200, 40, 50), color2 = C(30, 30, 40), style = "color", unlock = "AR_Speedster" },
	{ id = "AR_Color_Aurora", name = "Aurora Penguin", slot = "Color", games = "AR", color = C(60, 190, 200), color2 = C(170, 90, 240), style = "color", unlock = "X_BothWorlds" },
	{ id = "AR_Color_Rainbow", name = "Rainbow Penguin", slot = "Color", games = "AR", color = C(255, 90, 120), color2 = C(90, 170, 255), style = "color", unlock = "AR_Wins5" },
	{ id = "AR_Color_Champion", name = "Avalanche Champion", slot = "Color", games = "AR", color = C(235, 185, 60), color2 = C(255, 240, 180), style = "color", unlock = "AR_Winner" },
	{ id = "AR_Goggles_Racing", name = "Racing Goggles", slot = "Face", games = "AR", color = C(60, 220, 255), color2 = C(20, 30, 60), style = "goggles", unlock = "AR_Podium" },
	{ id = "AR_Helmet_Winter", name = "Winter Helmet", slot = "Hat", games = "AR", color = C(240, 245, 255), color2 = C(255, 120, 60), style = "helmet", unlock = "AR_Descents10" },
	{ id = "AR_Scarf_Racing", name = "Racing Scarf", slot = "Neck", games = "AR", color = C(255, 140, 40), color2 = C(255, 255, 255), style = "scarf", unlock = "AR_FirstRace" },
	{ id = "AR_Backpack_Snowflake", name = "Snowflake Backpack", slot = "Back", games = "AR", color = C(60, 170, 255), color2 = C(230, 245, 255), style = "backpack", unlock = "AR_SnowflakeHunter" },
	{ id = "AR_Trail_Comet", name = "Comet Trail", slot = "Trail", games = "AR", color = C(255, 220, 120), color2 = C(255, 120, 60), style = "trail", unlock = "AR_ChallengeAce" },
	{ id = "AR_Trail_Frost", name = "Frost Mist Trail", slot = "Trail", games = "AR", color = C(200, 235, 255), style = "trail", unlock = "AR_FlowMaster" },
	{ id = "AR_Trail_Glacier", name = "Glacier Glow Trail", slot = "Trail", games = "AR", color = C(90, 200, 255), color2 = C(60, 120, 255), style = "trail", unlock = "X_BothWorlds" },
	{ id = "AR_Title_PenguinRacer", name = "Penguin Racer", slot = "Title", games = "AR", color = C(120, 220, 255), style = "title", unlock = "AR_FirstDescent" },
	{ id = "AR_Title_SnowballDodger", name = "Snowball Dodger", slot = "Title", games = "AR", color = C(235, 240, 255), style = "title", unlock = "AR_SlalomClean" },
	{ id = "AR_Title_GlacierGlider", name = "Glacier Glider", slot = "Title", games = "AR", color = C(140, 210, 255), style = "title", unlock = "AR_GlacierGlider" },
	{ id = "AR_Title_DownhillMaster", name = "Downhill Master", slot = "Title", games = "AR", color = C(255, 160, 80), style = "title", unlock = "AR_Descents10" },
	{ id = "AR_Title_Champion", name = "Avalanche Champion", slot = "Title", games = "AR", color = C(255, 210, 80), style = "title", unlock = "AR_Winner" },

	-- PART 3 (M12): optional Avalanche Rush cosmetic packs (source = "pass", see Config.MonetizationConfig).
	-- Looks only. Placeholder passes (id 0) cannot be bought yet.
	{ id = "AR_Color_RacingStripes", name = "Racing Stripes", slot = "Color", games = "AR", source = "pass", pass = "AR_RacingPack", color = C(30, 60, 160), color2 = C(255, 255, 255), style = "color" },
	{ id = "AR_Goggles_Pro", name = "Pro Racing Goggles", slot = "Face", games = "AR", source = "pass", pass = "AR_RacingPack", color = C(255, 210, 60), color2 = C(25, 25, 35), style = "goggles" },
	{ id = "AR_Trail_Speedline", name = "Speedline Trail", slot = "Trail", games = "AR", source = "pass", pass = "AR_RacingPack", color = C(255, 255, 255), color2 = C(60, 220, 255), style = "trail" },
	{ id = "AR_Hat_SnowBeanie", name = "Snowfall Beanie", slot = "Hat", games = "AR", source = "pass", pass = "AR_WinterPack", color = C(60, 120, 200), color2 = C(250, 250, 255), style = "beanie" },
	{ id = "AR_Hat_CocoaMuffs", name = "Cocoa Earmuffs", slot = "Hat", games = "AR", source = "pass", pass = "AR_WinterPack", color = C(140, 90, 60), style = "earmuffs" },
	{ id = "AR_Scarf_Knit", name = "Cozy Knit Scarf", slot = "Neck", games = "AR", source = "pass", pass = "AR_WinterPack", color = C(60, 150, 90), color2 = C(220, 60, 60), style = "scarf" },
	{ id = "AR_Trail_Blizzard", name = "Blizzard Trail", slot = "Trail", games = "AR", source = "pass", pass = "AR_TrailPack", color = C(235, 245, 255), color2 = C(170, 200, 230), style = "trail" },
	{ id = "AR_Trail_Sunrise", name = "Sunrise Trail", slot = "Trail", games = "AR", source = "pass", pass = "AR_TrailPack", color = C(255, 170, 80), color2 = C(255, 90, 140), style = "trail" },
	{ id = "AR_Trail_NorthernLights", name = "Northern Lights Trail", slot = "Trail", games = "AR", source = "pass", pass = "AR_TrailPack", color = C(90, 255, 180), color2 = C(120, 120, 255), style = "trail" },
	{ id = "AR_Title_Supporter", name = "Avalanche Supporter", slot = "Title", games = "AR", source = "pass", pass = "AR_SupporterPack", color = C(255, 215, 90), style = "title" },

	-- PART 4 (2026-12-18): "Snow Day" shop drop - Snowflakes only, also in Pushy Penguins' CosmeticsConfig
	{ id = "Color_Bubblegum", name = "Bubblegum Pink", slot = "Color", source = "shop", price = 300, color = C(255, 150, 200), color2 = C(255, 215, 235), style = "color" },
	{ id = "Color_Lemon", name = "Lemon Sorbet", slot = "Color", source = "shop", price = 300, color = C(255, 215, 80), color2 = C(255, 245, 190), style = "color" },
	{ id = "Color_Ocean", name = "Deep Ocean", slot = "Color", source = "shop", price = 600, color = C(30, 100, 190), color2 = C(80, 210, 225), style = "color" },
	{ id = "Color_Forest", name = "Pine Forest", slot = "Color", source = "shop", price = 600, color = C(40, 110, 70), color2 = C(150, 210, 120), style = "color" },
	{ id = "Hat_PinkTopHat", name = "Candy Top Hat", slot = "Hat", source = "shop", price = 450, color = C(255, 130, 190), color2 = C(255, 255, 255), style = "tophat" },
	{ id = "Hat_SkiCap", name = "Ski Patrol Cap", slot = "Hat", source = "shop", price = 350, color = C(220, 50, 50), color2 = C(255, 255, 255), style = "cap" },
	{ id = "Hat_StarParty", name = "Star Party Hat", slot = "Hat", source = "shop", price = 500, color = C(255, 120, 200), color2 = C(120, 230, 255), style = "party" },
	{ id = "Hat_MintMuffs", name = "Mint Earmuffs", slot = "Hat", source = "shop", price = 250, color = C(110, 230, 190), style = "earmuffs" },
	{ id = "BowTie_Blue", name = "Blueberry Bow Tie", slot = "Neck", source = "shop", price = 250, color = C(70, 130, 255), style = "bowtie" },
	{ id = "Scarf_Candy", name = "Candy Cane Scarf", slot = "Neck", source = "shop", price = 450, color = C(235, 50, 60), color2 = C(255, 255, 255), style = "scarf" },
	{ id = "Glasses_Star", name = "Gold Star Shades", slot = "Face", source = "shop", price = 500, color = C(255, 205, 60), style = "shades" },
	{ id = "Goggles_Mint", name = "Mint Ski Goggles", slot = "Face", source = "shop", price = 450, color = C(80, 230, 180), color2 = C(30, 40, 55), style = "goggles" },
	{ id = "Backpack_Sled", name = "Little Sled Pack", slot = "Back", source = "shop", price = 700, color = C(200, 60, 55), color2 = C(255, 205, 70), style = "backpack" },
	{ id = "Cape_StarryNight", name = "Starry Night Cape", slot = "Back", source = "shop", price = 1200, color = C(40, 45, 120), color2 = C(255, 230, 120), style = "cape" },
	{ id = "Trail_Bubble", name = "Bubble Trail", slot = "Trail", source = "shop", price = 600, color = C(170, 225, 255), color2 = C(255, 180, 240), style = "trail" },
	{ id = "Trail_Mint", name = "Peppermint Trail", slot = "Trail", source = "shop", price = 500, color = C(120, 255, 200), color2 = C(255, 255, 255), style = "trail" },

	-- PART 5 (2026-12-18): Mystery Box collection - found ONLY in mystery boxes while racing (free,
	-- never sold for Snowflakes or Robux). fx = "sparkle" adds a shimmer so they read as rare finds.
	{ id = "MB_Hat_CrystalCrown", name = "Crystal Crown", slot = "Hat", source = "mystery", fx = "sparkle", color = C(150, 240, 255), color2 = C(255, 255, 255), style = "crown" },
	{ id = "MB_Hat_GalaxyBeanie", name = "Galaxy Beanie", slot = "Hat", source = "mystery", fx = "sparkle", color = C(70, 35, 150), color2 = C(255, 120, 240), style = "beanie" },
	{ id = "MB_Color_Galaxy", name = "Galaxy Penguin", slot = "Color", source = "mystery", fx = "sparkle", color = C(45, 25, 100), color2 = C(110, 190, 255), style = "color" },
	{ id = "MB_Color_GoldenGlacier", name = "Golden Glacier", slot = "Color", source = "mystery", fx = "sparkle", color = C(255, 200, 70), color2 = C(150, 230, 255), style = "color" },
	{ id = "MB_Scarf_Comet", name = "Comet Scarf", slot = "Neck", source = "mystery", fx = "sparkle", color = C(255, 140, 40), color2 = C(255, 240, 140), style = "scarf" },
	{ id = "MB_Shades_Prism", name = "Prism Shades", slot = "Face", source = "mystery", fx = "sparkle", color = C(200, 120, 255), color2 = C(120, 255, 230), style = "shades" },
	{ id = "MB_Cape_Starfall", name = "Starfall Cape", slot = "Back", source = "mystery", fx = "sparkle", color = C(30, 30, 85), color2 = C(140, 220, 255), style = "cape" },
	{ id = "MB_Backpack_Iceheart", name = "Iceheart Pack", slot = "Back", source = "mystery", fx = "sparkle", color = C(140, 225, 255), color2 = C(255, 255, 255), style = "backpack" },
	{ id = "MB_Trail_Galaxy", name = "Galaxy Trail", slot = "Trail", source = "mystery", fx = "sparkle", color = C(150, 90, 255), color2 = C(80, 220, 255), style = "trail" },
	{ id = "MB_Trail_Golden", name = "Golden Hour Trail", slot = "Trail", source = "mystery", fx = "sparkle", color = C(255, 210, 80), color2 = C(255, 120, 160), style = "trail" },
}

local byId = {}
for _, item in list do
	item.games = item.games or "both"
	byId[item.id] = item
end

return { list = list, byId = byId, slots = { "Color", "Hat", "Neck", "Face", "Back", "Trail", "Title" } }
