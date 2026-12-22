-- PallyBlessed: class and spell data for WoW: Forever.
-- Spell IDs and levels come from the Forever game data (client build 1.60.1.71427).

local ADDON, ns = ...

ns.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "1.0.0"
ns.TITLE = "PallyBlessed"
ns.CHAT_TAG = "[PallyBlessed]"
ns.COMM_PREFIX = "PallyBlessed"
ns.SYMBOL_OF_KINGS = 21177
-- Legacy talent: "Your class abilities no longer require reagents purchaseable from vendors" (no Symbol needed).
ns.REAGENT_ECONOMY = 1225503
ns.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
ns.db = nil -- the saved variables table; Core sets it when the addon loads

-- Classes in the order the planner shows them. Pets can't be buffed on Forever.
ns.CLASSES = { "WARRIOR", "ROGUE", "PRIEST", "DRUID", "PALADIN", "HUNTER", "MAGE", "WARLOCK", "SHAMAN" }
ns.CLASS_LABEL = {
	WARRIOR = "Warrior", ROGUE = "Rogue", PRIEST = "Priest", DRUID = "Druid", PALADIN = "Paladin",
	HUNTER = "Hunter", MAGE = "Mage", WARLOCK = "Warlock", SHAMAN = "Shaman",
}
ns.CLASS_PLURAL = {
	WARRIOR = "Warriors", ROGUE = "Rogues", PRIEST = "Priests", DRUID = "Druids", PALADIN = "Paladins",
	HUNTER = "Hunters", MAGE = "Mages", WARLOCK = "Warlocks", SHAMAN = "Shamans",
}
ns.CLASS_SHORT = {
	WARRIOR = "War", ROGUE = "Rog", PRIEST = "Pri", DRUID = "Dru", PALADIN = "Pal",
	HUNTER = "Hun", MAGE = "Mage", WARLOCK = "Lock", SHAMAN = "Sha",
}
ns.CLASS_INDEX = {}
for i, class in ipairs(ns.CLASSES) do
	ns.CLASS_INDEX[class] = i
end

-- Who gets what from Auto Plan. Might is melee attack power only, so hunters and casters skip it.
ns.MIGHT_MELEE = { WARRIOR = true, ROGUE = true }
ns.MIGHT_CLASSES = { WARRIOR = true, ROGUE = true, PALADIN = true, DRUID = true, SHAMAN = true }
ns.WISDOM_CLASSES = { PRIEST = true, MAGE = true, WARLOCK = true, HUNTER = true, PALADIN = true, DRUID = true, SHAMAN = true }

-- Blessings. Rank lists are { spellID, level } from lowest to highest.
ns.BLESSINGS = { "K", "M", "W" }
ns.BLESS = {
	K = {
		name = "Kings", full = "Blessing of Kings", greaterFull = "Greater Blessing of Kings",
		ranks = { { 20217, 20 } },
		greater = { { 25898, 60 } },
	},
	M = {
		name = "Might", full = "Blessing of Might", greaterFull = "Greater Blessing of Might",
		ranks = { { 19740, 4 }, { 19834, 12 }, { 19835, 22 }, { 19836, 32 }, { 19837, 42 }, { 19838, 52 }, { 25291, 60 } },
		greater = { { 25782, 52 }, { 25916, 60 } },
	},
	W = {
		name = "Wisdom", full = "Blessing of Wisdom", greaterFull = "Greater Blessing of Wisdom",
		ranks = { { 19742, 14 }, { 19850, 24 }, { 19852, 34 }, { 19853, 44 }, { 19854, 54 }, { 25290, 60 } },
		greater = { { 25894, 54 }, { 25918, 60 } },
	},
}

-- Auras. Devotion, Retribution and Concentration reach the party; the resistance auras reach the raid.
ns.AURA_ORDER = { "D", "R", "C", "S", "F", "I" }
-- The party auras, most wanted first: Auto Plan gives each party these from its own paladins.
ns.PARTY_AURAS = { "D", "R", "C" }
ns.AURAS = {
	D = { name = "Devotion", full = "Devotion Aura",
		ranks = { { 465, 1 }, { 10290, 10 }, { 643, 20 }, { 10291, 30 }, { 1032, 40 }, { 10292, 50 }, { 10293, 60 } } },
	R = { name = "Retribution", full = "Retribution Aura",
		ranks = { { 7294, 16 }, { 10298, 26 }, { 10299, 36 }, { 10300, 46 }, { 10301, 56 } } },
	C = { name = "Concentration", full = "Concentration Aura", ranks = { { 19746, 22 } } },
	S = { name = "Shadow Resistance", full = "Shadow Resistance Aura", raid = true,
		ranks = { { 19876, 28 }, { 19895, 40 }, { 19896, 52 } } },
	F = { name = "Frost Resistance", full = "Frost Resistance Aura", raid = true,
		ranks = { { 19888, 32 }, { 19897, 44 }, { 19898, 56 } } },
	I = { name = "Fire Resistance", full = "Fire Resistance Aura", raid = true,
		ranks = { { 19891, 36 }, { 19899, 48 }, { 19900, 60 } } },
}

-- Judgements come from the matching seal, so "can cast" means "knows the seal".
-- Menus list all four. Auto Plan never picks Justice: Wisdom, Light, Crusader in a raid,
-- Crusader, Wisdom, Light in a party (dungeons).
ns.JUDGE_ORDER = { "W", "L", "C", "J" }
ns.JUDGE_AUTO_RAID = { "W", "L", "C" }
ns.JUDGE_AUTO_PARTY = { "C", "W", "L" }
ns.JUDGEMENTS = {
	W = { name = "Wisdom", seal = { { 20166, 38 }, { 20356, 48 }, { 20357, 58 } } },
	L = { name = "Light", seal = { { 20165, 30 }, { 20347, 40 }, { 20348, 50 }, { 20349, 60 } } },
	C = { name = "Crusader", seal = { { 21082, 6 }, { 20162, 12 }, { 20305, 22 }, { 20306, 32 }, { 20307, 42 }, { 20308, 52 } } },
	J = { name = "Justice", seal = { { 20164, 22 } } },
}

-- Reverse lookups: spellID -> what it is.
ns.SPELL_TO_BLESS = {}
for code, b in pairs(ns.BLESS) do
	for _, r in ipairs(b.ranks) do
		ns.SPELL_TO_BLESS[r[1]] = { code = code, greater = false }
	end
	for _, r in ipairs(b.greater) do
		ns.SPELL_TO_BLESS[r[1]] = { code = code, greater = true }
	end
end
ns.SPELL_TO_AURA = {}
for code, a in pairs(ns.AURAS) do
	for _, r in ipairs(a.ranks) do
		ns.SPELL_TO_AURA[r[1]] = code
	end
end

-- Spell helpers ---------------------------------------------------------------

function ns.SpellKnown(spellID)
	if not (C_SpellBook and C_SpellBook.IsSpellKnown) then
		return false
	end
	local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
	return ok and known == true
end

-- True when the player knows any rank in the list.
function ns.Known(list)
	for i = #list, 1, -1 do
		if ns.SpellKnown(list[i][1]) then
			return true
		end
	end
	return false
end

-- Highest rank the player knows whose level is at most maxLevel (nil: no cap).
function ns.BestRank(list, maxLevel)
	for i = #list, 1, -1 do
		local id, level = list[i][1], list[i][2]
		if (not maxLevel or level <= maxLevel) and ns.SpellKnown(id) then
			return id
		end
	end
	return nil
end

-- Highest rank a paladin of this level could have learned (for paladins without the addon).
function ns.RankForLevel(list, level)
	local best
	for _, r in ipairs(list) do
		if level and r[2] <= level then
			best = r[1]
		end
	end
	return best
end

-- Themes: the art across the top of the planner and the Buff card, the corner guards and the border.
-- art: Media/<art>.png, drawn in the left <crop> of a 512 x 128 texture, <aspect> times as wide as tall.
-- planner / card: { width, x, y } of the art from the frame's top left.
-- plain: no art; the windows use the game's standard window frame and the buttons its tooltip frame.
ns.THEMES = {
	{ key = "ashbringer", name = "Ashbringer", art = "ashbringer", crop = 1, aspect = 4, corner = "corner",
		border = { 0.42, 0.33, 0.15 }, cardBorder = { 0.24, 0.19, 0.13 },
		planner = { 448, -115, 72 }, card = { 208, -64, 33 } },
	{ key = "lightbringer", name = "Lightbringer", art = "lightbringer", crop = 0.75, aspect = 3,
		corner = "corner-lightbringer", border = { 0.30, 0.38, 0.50 }, cardBorder = { 0.21, 0.27, 0.36 },
		planner = { 336, -60, 63 }, card = { 160, -34, 50 } },
	{ key = "scarlet", name = "Scarlet Crusade", art = "scarlet", crop = 1, aspect = 4,
		corner = "corner-scarlet", border = { 0.55, 0.12, 0.09 }, cardBorder = { 0.38, 0.09, 0.07 },
		planner = { 448, -115, 60 }, card = { 224, -68, 50 } },
	{ key = "charger", name = "Forsaken Charger", art = "charger", crop = 0.875, aspect = 3.5,
		corner = "corner-charger", border = { 0.54, 0.42, 0.16 }, cardBorder = { 0.36, 0.28, 0.12 },
		planner = { 420, -122, 121 }, card = { 182, -59, 53 } },
	{ key = "none", name = "None", plain = true },
}
ns.THEME_BY_KEY = {}
for _, theme in ipairs(ns.THEMES) do
	ns.THEME_BY_KEY[theme.key] = theme
end

function ns.SpellName(spellID)
	local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
	return name
end

function ns.SpellIcon(spellID)
	local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)
	return icon or 134400 -- question mark icon
end

-- Icon for a blessing, aura or judgement code, by its first rank.
function ns.BlessIcon(code, greater)
	local b = ns.BLESS[code]
	if not b then
		return nil
	end
	return ns.SpellIcon((greater and b.greater or b.ranks)[1][1])
end
