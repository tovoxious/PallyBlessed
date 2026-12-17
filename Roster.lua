-- PallyBlessed: who is in the group, which of them are paladins, and what each paladin can cast.

local ADDON, ns = ...

local Roster = {
	members = {},     -- array of member tables, group order
	byGUID = {},      -- guid -> member
	paladins = {},    -- array of paladin members, highest level first
	classCount = {},  -- class token -> number of members
	hello = {},       -- guid -> caps, from other players' PallyBlessed (filled by Comm)
	dirty = false,
}
ns.Roster = Roster

local function Plain(value)
	if ns.IsSecret(value) then
		return nil
	end
	return value
end

local function ReadUnit(unit, subgroup, playerGUID)
	if not UnitExists(unit) then
		return nil
	end
	local guid = Plain(UnitGUID(unit))
	if not guid then
		return nil
	end
	local name, surname = UnitName(unit)
	name, surname = Plain(name), Plain(surname)
	local _, class = UnitClass(unit)
	class = Plain(class)
	local level = Plain(UnitLevel(unit))
	local online = Plain(UnitIsConnected(unit))
	-- The role picked in the group (right-click a portrait, Set Role, or the role check).
	local role = UnitGroupRolesAssigned and Plain(UnitGroupRolesAssigned(unit))
	return {
		guid = guid,
		unit = unit,
		name = name or "?",
		surname = (surname and surname ~= "") and surname or nil,
		class = class,
		level = (level and level > 0) and level or nil,
		subgroup = subgroup or 1,
		online = online ~= false,
		tank = role == "TANK",
		isPlayer = guid == playerGUID,
	}
end

-- Rebuilds the roster. In combat it waits until combat ends (Core calls it again then).
function Roster:Update()
	if InCombatLockdown() then
		self.dirty = true
		return
	end
	self.dirty = false
	self.playerGUID = Plain(UnitGUID("player"))

	local members = {}
	if IsInRaid() then
		for i = 1, GetNumGroupMembers() do
			local _, _, subgroup = GetRaidRosterInfo(i)
			local m = ReadUnit("raid" .. i, Plain(subgroup), self.playerGUID)
			if m then
				table.insert(members, m)
			end
		end
	else
		local me = ReadUnit("player", 1, self.playerGUID)
		if me then
			table.insert(members, me)
		end
		if IsInGroup() then
			for i = 1, 4 do
				local m = ReadUnit("party" .. i, 1, self.playerGUID)
				if m then
					table.insert(members, m)
				end
			end
		end
	end

	local byGUID, paladins, classCount = {}, {}, {}
	for _, m in ipairs(members) do
		byGUID[m.guid] = m
		if m.class then
			classCount[m.class] = (classCount[m.class] or 0) + 1
		end
		if m.class == "PALADIN" then
			table.insert(paladins, m)
		end
	end
	table.sort(paladins, function(a, b)
		local la, lb = a.level or 0, b.level or 0
		if la ~= lb then
			return la > lb
		end
		return a.guid < b.guid
	end)

	self.members, self.byGUID, self.paladins, self.classCount = members, byGUID, paladins, classCount
	ns.Fire("ROSTER")
end

function Roster:Member(guid)
	return guid and self.byGUID[guid]
end

function Roster:IsPaladin(guid)
	local m = self:Member(guid)
	return m ~= nil and m.class == "PALADIN"
end

-- The group chat channel, or nil when not in a group.
function Roster:Channel()
	if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
		return "INSTANCE_CHAT"
	elseif IsInRaid() then
		return "RAID"
	elseif IsInGroup() then
		return "PARTY"
	end
	return nil
end

-- What a paladin can cast -----------------------------------------------------
-- caps = { addon = version or nil, level, bless = {K,M,W}, greater = {K,M,W}, auras = {code}, judge = {code} }

function Roster:InvalidateCaps()
	self.myCaps = nil
end

function Roster:MyCaps()
	if self.myCaps then
		return self.myCaps
	end
	local caps = { addon = ns.VERSION, level = Plain(UnitLevel("player")) or 1, bless = {}, greater = {}, auras = {}, judge = {} }
	for code, b in pairs(ns.BLESS) do
		caps.bless[code] = ns.Known(b.ranks)
		caps.greater[code] = ns.Known(b.greater)
	end
	for code, a in pairs(ns.AURAS) do
		caps.auras[code] = ns.Known(a.ranks)
	end
	for code, j in pairs(ns.JUDGEMENTS) do
		caps.judge[code] = ns.Known(j.seal)
	end
	self.myCaps = caps
	return caps
end

-- For a paladin without the addon: whatever their level allows.
local function CapsForLevel(level)
	local caps = { level = level, bless = {}, greater = {}, auras = {}, judge = {} }
	for code, b in pairs(ns.BLESS) do
		caps.bless[code] = ns.RankForLevel(b.ranks, level) ~= nil
		caps.greater[code] = ns.RankForLevel(b.greater, level) ~= nil
	end
	for code, a in pairs(ns.AURAS) do
		caps.auras[code] = ns.RankForLevel(a.ranks, level) ~= nil
	end
	for code, j in pairs(ns.JUDGEMENTS) do
		caps.judge[code] = ns.RankForLevel(j.seal, level) ~= nil
	end
	return caps
end

function Roster:Caps(guid)
	if guid and guid == self.playerGUID then
		return self:MyCaps()
	end
	if self.hello[guid] then
		return self.hello[guid]
	end
	local m = self:Member(guid)
	-- An unknown level (out of sight) is treated as the level cap.
	return CapsForLevel((m and m.level) or 60)
end

-- Raid (or party) leader or assistant. When the raid gives everyone assistant, everyone counts.
function Roster:IsOfficer(guid)
	local m = guid and self:Member(guid)
	if not (m and m.unit) then
		return false
	end
	if Plain(IsEveryoneAssistant()) == true then
		return true
	end
	return Plain(UnitIsGroupLeader(m.unit)) == true or Plain(UnitIsGroupAssistant(m.unit)) == true
end

function Roster:HasAddon(guid)
	if guid == self.playerGUID then
		return true
	end
	return self.hello[guid] ~= nil
end
