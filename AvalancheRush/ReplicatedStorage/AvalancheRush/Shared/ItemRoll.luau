--!strict
--[[
	ItemRoll - the mystery box "slot machine" (2026-12-18). The item is chosen ONCE by the server
	(MysteryBoxService); this only builds the short suspense animation that lands on it.
	sequence(seed, final) -> { {t = seconds from start, kind = item}, ... } ending on `final` at DURATION.
	The seed is the grant time, so the order of the cycle is different every pickup, while the HUD
	(SlideHUD) and the sounds (GameAudio) agree on every step. Steps slow down towards the end.
	The server makes the item usable only once the roll has landed (ItemGiveAt = grant + DURATION).
]]

local ItemRoll = {}

ItemRoll.KINDS = { "fish", "fish3", "bubble", "snowman", "snowball" }
ItemRoll.STEPS = 11

local function interval(i: number): number
	return 0.05 + 0.17 * (i / ItemRoll.STEPS) ^ 2
end

local total = 0
for i = 1, ItemRoll.STEPS - 1 do
	total += interval(i)
end
ItemRoll.DURATION = total -- ~1.1 s: the moment the last step (the real item) lands

function ItemRoll.sequence(seed: number, final: string): { { t: number, kind: string } }
	local rng = Random.new(math.floor(seed * 1000) % 2147483647)
	local out = {}
	local t = 0
	local prev = ""
	for i = 1, ItemRoll.STEPS do
		local kind
		if i == ItemRoll.STEPS then
			kind = final
		else
			repeat
				kind = ItemRoll.KINDS[rng:NextInteger(1, #ItemRoll.KINDS)]
				-- never the same twice in a row, and don't show the answer just before landing
			until kind ~= prev and not (i == ItemRoll.STEPS - 1 and kind == final)
		end
		table.insert(out, { t = t, kind = kind })
		prev = kind
		t += interval(i)
	end
	return out
end

return ItemRoll
