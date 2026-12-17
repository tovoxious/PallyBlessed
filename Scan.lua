-- PallyBlessed: reads the blessings and auras that are really on group members.
-- Only runs while buffs are readable (out of combat, no addon restriction). In combat the last
-- result stays and is refreshed when combat ends. Any hidden ("secret") value stops the read of
-- that unit and keeps its previous data.

local ADDON, ns = ...

local Scan = {
	status = {},       -- guid -> { [code] = { caster = guid or nil, expires = GetTime() based, duration, greater } }
	away = {},         -- guid -> true when dead, offline, out of sight or out of range
	auraBy = {},       -- paladin guid -> aura code seen on group members from that paladin
	myAuras = {},      -- aura code -> true when the player's own aura is on the player
	scannedMe = false,
	dirtyUnits = {},
	readAt = {},       -- guid -> GetTime() of the last full read of that member
	failed = {},       -- guid -> why the last read of that member was skipped
}
ns.Scan = Scan

local function Plain(value)
	if ns.IsSecret(value) then
		return nil
	end
	return value
end

-- All helpful auras on a unit, or nil when they can't be read right now.
local function ReadAuras(unit)
	if C_UnitAuras.GetUnitAuras then
		local ok, auras = pcall(C_UnitAuras.GetUnitAuras, unit, "HELPFUL")
		if not ok or ns.IsSecret(auras) or type(auras) ~= "table" then
			return nil
		end
		return auras
	end
	local list = {}
	for i = 1, 40 do
		local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
		if not ok or ns.IsSecret(aura) then
			return nil
		end
		if not aura then
			break
		end
		table.insert(list, aura)
	end
	return list
end

local function IsAway(m)
	if not m.online then
		return true
	end
	if Plain(UnitIsDeadOrGhost(m.unit)) then
		return true
	end
	if Plain(UnitIsVisible(m.unit)) == false then
		return true
	end
	if not m.isPlayer then
		local inRange, checked = UnitInRange(m.unit)
		inRange, checked = Plain(inRange), Plain(checked)
		if checked and not inRange then
			return true
		end
	end
	return false
end

-- Reads one member. Returns false (and keeps the old data) when anything is hidden.
local function ScanMember(m, auraBy)
	if not UnitExists(m.unit) then
		Scan.failed[m.guid] = "unit missing"
		return false
	end
	local auras = ReadAuras(m.unit)
	if not auras then
		Scan.failed[m.guid] = "buffs unreadable"
		return false
	end
	local status, mine = {}, {}
	for _, aura in ipairs(auras) do
		if ns.IsSecret(aura) then
			Scan.failed[m.guid] = "a buff is hidden"
			return false
		end
		local id = aura.spellId
		if ns.IsSecret(id) then
			Scan.failed[m.guid] = "a buff's spell is hidden"
			return false
		end
		local bless = ns.SPELL_TO_BLESS[id]
		local auraCode = ns.SPELL_TO_AURA[id]
		if bless or auraCode then
			local source, expires, duration = aura.sourceUnit, aura.expirationTime, aura.duration
			if ns.IsSecret(source) or ns.IsSecret(expires) or ns.IsSecret(duration) then
				Scan.failed[m.guid] = "a blessing's caster or time is hidden"
				return false
			end
			local caster = source and Plain(UnitGUID(source)) or nil
			if bless then
				local old = status[bless.code]
				if not old or (expires or 0) > old.expires then
					status[bless.code] = {
						caster = caster,
						expires = expires or 0,
						duration = duration or 0,
						greater = bless.greater,
					}
				end
			else
				if caster then
					auraBy[caster] = auraCode
				end
				if m.isPlayer and caster == m.guid then
					mine[auraCode] = true
				end
			end
		end
	end
	Scan.status[m.guid] = status
	Scan.readAt[m.guid] = GetTime()
	Scan.failed[m.guid] = nil
	if m.isPlayer then
		Scan.myAuras = mine
		Scan.scannedMe = true
	end
	return true
end

-- Reads every member. Does nothing while buffs are hidden.
function Scan:Full()
	if not ns.Readable() then
		return
	end
	local auraBy = {}
	local present = {}
	for _, m in ipairs(ns.Roster.members) do
		present[m.guid] = true
		self.away[m.guid] = IsAway(m) or nil
		ScanMember(m, auraBy)
	end
	for guid in pairs(self.status) do
		if not present[guid] then
			self.status[guid] = nil
			self.away[guid] = nil
		end
	end
	self.auraBy = auraBy
	wipe(self.dirtyUnits)
	ns.Fire("SCAN")
end

-- UNIT_AURA for a group unit: read just that unit, a moment later (bursts are common).
function Scan:Dirty(unit)
	self.dirtyUnits[unit] = true
	ns.Debounce("scan-units", 0.3, function()
		if not ns.Readable() then
			return
		end
		local auraBy = self.auraBy
		for _, m in ipairs(ns.Roster.members) do
			if self.dirtyUnits[m.unit] then
				self.away[m.guid] = IsAway(m) or nil
				ScanMember(m, auraBy)
			end
		end
		wipe(self.dirtyUnits)
		ns.Fire("SCAN")
	end)
end

-- What other paladins are already doing, for Auto Plan:
-- bless[paladin][class] = code when that paladin's blessing is on at least half of a class.
function Scan:Observed()
	local counts, totals = {}, {}
	for guid, status in pairs(self.status) do
		local m = ns.Roster:Member(guid)
		if m and m.class then
			totals[m.class] = (totals[m.class] or 0) + 1
			for code, s in pairs(status) do
				if s.caster then
					counts[s.caster] = counts[s.caster] or {}
					counts[s.caster][m.class] = counts[s.caster][m.class] or {}
					counts[s.caster][m.class][code] = (counts[s.caster][m.class][code] or 0) + 1
				end
			end
		end
	end
	local bless = {}
	for pal, classes in pairs(counts) do
		for class, codes in pairs(classes) do
			for code, n in pairs(codes) do
				if n * 2 >= (totals[class] or 0) then
					bless[pal] = bless[pal] or {}
					bless[pal][class] = code
				end
			end
		end
	end
	return { bless = bless, aura = self.auraBy }
end

-- Who is missing a planned blessing, and whose planned blessing runs out within threshold seconds.
-- A blessing from any paladin counts: the same blessing from two paladins does not stack.
function Scan:Summary(threshold)
	local now = GetTime()
	local missing, low, away = {}, {}, 0
	for _, m in ipairs(ns.Roster.members) do
		local needs = ns.Plan:Needs(m.guid)
		local status = self.status[m.guid]
		if self.away[m.guid] then
			if next(needs) then
				away = away + 1
			end
		elseif status then
			for code, pal in pairs(needs) do
				local s = status[code]
				if not s then
					table.insert(missing, { guid = m.guid, code = code, pal = pal })
				elseif s.expires > 0 and s.expires - now < threshold then
					table.insert(low, { guid = m.guid, code = code, pal = pal, left = s.expires - now, caster = s.caster })
				end
			end
		end
	end
	table.sort(low, function(a, b)
		return a.left < b.left
	end)
	return { missing = missing, low = low, away = away }
end

-- "/pb check [name]" ---------------------------------------------------------------
-- Prints what the scan sees on one group member (your target, or a name), to track down a wrong
-- "missing" on the Buff card.

local function Hidden(value)
	return ns.IsSecret(value) and "hidden" or tostring(value)
end

function Scan:Check(name)
	local R = ns.Roster
	local m
	if name and name ~= "" then
		local want = name:lower()
		for _, x in ipairs(R.members) do
			if x.name and x.name:lower() == want then
				m = x
			end
		end
	else
		local guid = Plain(UnitGUID("target"))
		m = guid and R:Member(guid)
	end
	if not m then
		ns.Print("check: target someone in your group, or type /pb check Name.")
		return
	end
	local out = {}
	local function Add(text)
		table.insert(out, text)
	end
	local unitGUID = Plain(UnitGUID(m.unit))
	Add(("check %s: slot %s, slot holds them: %s, %d in the group list"):format(
		m.name or "?", tostring(m.unit), tostring(unitGUID == m.guid), #R.members))
	local on = ns.ActiveRestrictions()
	Add(("buffs readable now: %s; restrictions on: %s"):format(ns.Readable() and "yes" or "no",
		#on == 0 and "none" or table.concat(on, ", ")))
	local readAt = self.readAt[m.guid]
	Add(("last read: %s; last skip: %s; counted as away: %s"):format(
		readAt and (math.floor(GetTime() - readAt) .. " s ago") or "never",
		self.failed[m.guid] or "none", tostring(self.away[m.guid] or false)))

	local auras = ReadAuras(m.unit)
	if not auras then
		Add("buffs right now: can't be read")
	else
		local others = 0
		for i, aura in ipairs(auras) do
			if ns.IsSecret(aura) then
				Add(i .. ": whole buff hidden")
			else
				local id = aura.spellId
				local bless = not ns.IsSecret(id) and ns.SPELL_TO_BLESS[id]
				local auraCode = not ns.IsSecret(id) and ns.SPELL_TO_AURA[id]
				local anyHidden = ns.IsSecret(id) or ns.IsSecret(aura.name) or ns.IsSecret(aura.sourceUnit)
					or ns.IsSecret(aura.expirationTime) or ns.IsSecret(aura.duration)
				if bless or auraCode or anyHidden then
					Add(("%d: %s (%s)%s, from %s, ends %s, lasts %s"):format(i, Hidden(aura.name), Hidden(id),
						bless and (" = blessing " .. bless.code .. (bless.greater and " greater" or "")) or "",
						Hidden(aura.sourceUnit), Hidden(aura.expirationTime), Hidden(aura.duration)))
				else
					others = others + 1
				end
			end
		end
		Add(("buffs right now: %d, %d of them not blessings or auras"):format(#auras, others))
	end

	local status = self.status[m.guid]
	if not status then
		Add("stored: nothing read yet")
	else
		local parts = {}
		for code, st in pairs(status) do
			table.insert(parts, code .. (st.greater and " greater" or "") .. ", "
				.. (st.expires > 0 and ns.FormatTime(st.expires - GetTime()) or "no end") .. " left")
		end
		Add("stored: " .. (#parts > 0 and table.concat(parts, "; ") or "no blessings"))
	end
	local needs = {}
	for code, pal in pairs(ns.Plan:Needs(m.guid)) do
		local p = R:Member(pal)
		table.insert(needs, code .. " from " .. (p and p.name or "?"))
	end
	Add("plan wants: " .. (#needs > 0 and table.concat(needs, ", ") or "nothing"))
	-- Whether my Buff card may offer Greater Blessings (Card:GreaterPaid), tested on one I know.
	local greater
	for _, code in ipairs(ns.BLESSINGS) do
		greater = greater or ns.BestRank(ns.BLESS[code].greater)
	end
	if greater then
		local ok, symbols, talent, usable = ns.Card:GreaterPaid(greater)
		Add(("my Greater Blessings: %s (Symbols of Kings: %d, Reagent Economy: %s, the game says castable: %s)"):format(
			ok and "yes" or "no", symbols, talent and "yes" or "no", usable and "yes" or "no"))
	end
	for _, line in ipairs(out) do
		ns.Print(line)
	end
end

-- true / false once the player has been read; nil before that.
function Scan:MyAuraActive(code)
	if not self.scannedMe then
		return nil
	end
	return self.myAuras[code] == true
end
