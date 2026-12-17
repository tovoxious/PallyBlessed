-- PallyBlessed: the plan as chat text, for the raid and for each paladin's whisper.
-- Nothing here runs unless the player clicks "Post to raid" or "Whisper paladins", or answers a blessing request.

local ADDON, ns = ...

local Chat = {}
ns.Chat = Chat

local MAX_LEN = 255

local function Plain(value)
	if ns.IsSecret(value) then
		return nil
	end
	return value
end

local function PresentClasses()
	local list = {}
	for _, class in ipairs(ns.CLASSES) do
		if (ns.Roster.classCount[class] or 0) > 0 then
			table.insert(list, class)
		end
	end
	return list
end

local function BlessLabel(palGUID, code)
	local name = ns.BLESS[code].name
	if ns.Plan:CanGreater(palGUID, code) then
		return "Greater " .. name
	end
	return name
end

-- One paladin's blessings as groups: { { code = "K", classes = { ... } }, ... } over present classes.
local function Groups(row, present)
	local groups, covered = {}, 0
	for _, code in ipairs(ns.BLESSINGS) do
		local classes = {}
		for _, class in ipairs(present) do
			if row.b[class] == code then
				table.insert(classes, class)
			end
		end
		if #classes > 0 then
			table.insert(groups, { code = code, classes = classes })
			covered = covered + #classes
		end
	end
	return groups, covered == #present
end

-- "Greater Kings (all)" or "Might (Warrior, Rogue), Wisdom (rest)"
local function RaidText(palGUID, row, present)
	local groups, coversAll = Groups(row, present)
	if #groups == 0 then
		return nil
	end
	if #groups == 1 and coversAll then
		return BlessLabel(palGUID, groups[1].code) .. " (all)"
	end
	local restIndex
	if coversAll then
		restIndex = 1
		for i, g in ipairs(groups) do
			if #g.classes > #groups[restIndex].classes then
				restIndex = i
			end
		end
	end
	local parts = {}
	for i, g in ipairs(groups) do
		if i ~= restIndex then
			local names = {}
			for _, class in ipairs(g.classes) do
				table.insert(names, ns.CLASS_LABEL[class])
			end
			table.insert(parts, BlessLabel(palGUID, g.code) .. " (" .. table.concat(names, ", ") .. ")")
		end
	end
	if restIndex then
		table.insert(parts, BlessLabel(palGUID, groups[restIndex].code) .. " (rest)")
	end
	return table.concat(parts, ", ")
end

-- Exceptions whose player and paladin are both in the group.
local function LiveExceptions(plan)
	local list = {}
	for _, e in ipairs(plan.ex) do
		local player, pal = ns.Roster:Member(e.player), ns.Roster:Member(e.pal)
		if player and pal then
			table.insert(list, { player = player, pal = pal, code = e.b })
		end
	end
	return list
end

function Chat:RaidLines()
	local plan = ns.Plan:Get()
	local present = PresentClasses()
	local blessSegs, auraSegs, judgeSegs = {}, {}, {}
	for _, p in ipairs(ns.Roster.paladins) do
		local row = plan.pal[p.guid]
		if row then
			local text = RaidText(p.guid, row, present)
			if text then
				table.insert(blessSegs, p.name .. " " .. text .. ".")
			end
			if row.aura and ns.AURAS[row.aura] then
				table.insert(auraSegs, p.name .. " " .. ns.AURAS[row.aura].name)
			end
			if row.judge and ns.JUDGEMENTS[row.judge] then
				table.insert(judgeSegs, p.name .. " " .. ns.JUDGEMENTS[row.judge].name)
			end
		end
	end
	for _, e in ipairs(LiveExceptions(plan)) do
		table.insert(blessSegs, "Also " .. ns.BLESS[e.code].name .. " on " .. e.player.name .. " from " .. e.pal.name .. ".")
	end

	local lines = {}
	if #blessSegs > 0 then
		table.insert(blessSegs, 1, "Blessings:")
		for _, line in ipairs(ns.SplitLines(ns.CHAT_TAG, blessSegs, MAX_LEN)) do
			table.insert(lines, line)
		end
	end
	local second = {}
	if #auraSegs > 0 then
		table.insert(second, "Auras: " .. table.concat(auraSegs, ", ") .. ".")
	end
	if #judgeSegs > 0 then
		table.insert(second, "Judgements: " .. table.concat(judgeSegs, ", ") .. ".")
	end
	-- How to ask for another blessing, when I'd take the request (Requests.lua).
	if ns.db.settings.whispers and ns.Plan:CanEdit() then
		table.insert(second, "Want another blessing? Whisper me \"pb might\", \"pb wisdom\" or \"pb kings\".")
	end
	if #second > 0 then
		for _, line in ipairs(ns.SplitLines(ns.CHAT_TAG, second, MAX_LEN)) do
			table.insert(lines, line)
		end
	end
	return lines
end

function Chat:WhisperLines(palGUID)
	local plan = ns.Plan:Get()
	local row = plan.pal[palGUID] or { b = {} }
	local present = PresentClasses()
	local groups, coversAll = Groups(row, present)
	local segs = {}
	if #groups == 0 then
		table.insert(segs, "No blessings for you this time.")
	elseif #groups == 1 and coversAll then
		table.insert(segs, "Your blessings: " .. BlessLabel(palGUID, groups[1].code) .. " on everyone.")
	else
		local parts = {}
		for _, g in ipairs(groups) do
			local names = {}
			for _, class in ipairs(g.classes) do
				table.insert(names, ns.CLASS_PLURAL[class])
			end
			table.insert(parts, BlessLabel(palGUID, g.code) .. " on " .. ns.JoinList(names) .. ".")
		end
		table.insert(segs, "Your blessings: " .. table.concat(parts, " "))
	end
	for _, e in ipairs(LiveExceptions(plan)) do
		if e.pal.guid == palGUID then
			table.insert(segs, "Also " .. ns.BLESS[e.code].name .. " on " .. e.player.name .. ".")
		end
	end
	local tail = {}
	if row.aura and ns.AURAS[row.aura] then
		table.insert(tail, "Aura: " .. ns.AURAS[row.aura].name .. ".")
	end
	if row.judge and ns.JUDGEMENTS[row.judge] then
		table.insert(tail, "Judgement: " .. ns.JUDGEMENTS[row.judge].name .. ".")
	end
	if #tail > 0 then
		table.insert(segs, table.concat(tail, " "))
	end
	return ns.SplitLines(ns.CHAT_TAG, segs, MAX_LEN)
end

-- The whisper name for a group member, following the game's own rule for surnames and realms.
function Chat:WhisperTarget(m)
	if not m.surname then
		return m.name
	end
	local seps = Constants and Constants.CharacterNameSeparatorConsts
	if RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() and seps and seps.CHARACTERNAME_SURNAME_SEPARATOR then
		return m.name .. seps.CHARACTERNAME_SURNAME_SEPARATOR .. m.surname
	end
	local relation = Plain(UnitRealmRelationship(m.unit))
	if relation ~= nil and relation ~= LE_REALM_RELATION_SAME then
		local sep = (seps and seps.CHARACTERNAME_REALMNAME_SEPARATOR) or "-"
		return m.name .. sep .. m.surname
	end
	return m.name
end

local function Say(text, chatType, target)
	local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
	local ok = pcall(send, text, chatType, nil, target)
	return ok
end

-- One tagged whisper (answers to blessing requests, Requests.lua).
function Chat:Whisper(target, text)
	if not Say(ns.CHAT_TAG .. " " .. text, "WHISPER", target) then
		ns.Print("couldn't whisper " .. target .. ": " .. text)
	end
end

-- Posting also shares the plan with other PallyBlessed users. A plan locked to the raid leader and
-- assistants is passed on as it is, so a post by someone else doesn't make it theirs.
local function Share()
	if ns.Plan:CanEdit() then
		ns.Plan:Set(ns.Plan:Get(), "edit")
	else
		ns.Comm:SendPlan()
	end
end

function Chat:Post()
	local lines = self:RaidLines()
	if #lines == 0 then
		ns.Print("There is no plan to post yet. Press Auto Plan first.")
		return
	end
	local channel = ns.Roster:Channel()
	if not channel then
		ns.Print("You're not in a group, so here is what the post would say:")
		for _, line in ipairs(lines) do
			ns.Print(line)
		end
		return
	end
	for _, line in ipairs(lines) do
		if not Say(line, channel) then
			ns.Print("Chat is blocked right now. Try again after the fight.")
			return
		end
	end
	Share()
end

function Chat:WhisperAll()
	local sent = 0
	for _, p in ipairs(ns.Roster.paladins) do
		if not p.isPlayer and p.online then
			local target = self:WhisperTarget(p)
			for _, line in ipairs(self:WhisperLines(p.guid)) do
				if not Say(line, "WHISPER", target) then
					ns.Print("Chat is blocked right now. Try again after the fight.")
					return
				end
			end
			sent = sent + 1
		end
	end
	if sent == 0 then
		ns.Print("There are no other paladins in your group to whisper.")
		return
	end
	Share()
end
