-- PallyBlessed: blessing requests by whisper. A group member whispers "pb might", "pb wisdom" or "pb kings"
-- (any capitals) and gets that blessing in place of one of their planned ones, as an exception in the plan;
-- a whisper back says from whom. Requests that come in during combat are answered when it ends.

local ADDON, ns = ...

local Requests = {
	queue = {},   -- [guid] = code, or false for an unknown word; answered after combat
	order = {},   -- guids in the order their requests came
	lastAt = {},  -- [guid] = time of the last request, to ignore repeats
}
ns.Requests = Requests

local WORDS = { might = "M", wisdom = "W", wis = "W", kings = "K", king = "K" }
local REPEAT = 3 -- seconds in which a second request from the same player is ignored
local HELP = "Whisper \"pb might\", \"pb wisdom\" or \"pb kings\" to pick a blessing."

local function Lockdown()
	return InCombatLockdown() or (C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
		and C_ChatInfo.InChatMessagingLockdown() == true)
end

-- Which planned blessing gives way to the one asked for. Might and Wisdom swap for each other first; for
-- Kings, the one the player's class gets least from goes first.
local function GivesWay(code, class)
	if code == "M" then
		return { "W", "K" }
	elseif code == "W" then
		return { "M", "K" }
	elseif ns.WISDOM_CLASSES[class] then
		return { "M", "W" }
	end
	return { "W", "M" }
end

local function CanGive(p, code)
	return ns.Roster:Caps(p.guid).bless[code] == true
end

-- The paladin to give the blessing, and the blessing it replaces (nil when it's an extra one).
-- A paladin who has nothing planned for this player comes first, me before the others.
local function PickPaladin(m, code, needs)
	local giving = {}
	for c, palGUID in pairs(needs) do
		giving[palGUID] = c
	end
	local order = {}
	for _, p in ipairs(ns.Roster.paladins) do
		if p.isPlayer then
			table.insert(order, 1, p)
		else
			table.insert(order, p)
		end
	end
	for _, p in ipairs(order) do
		if not giving[p.guid] and p.online and CanGive(p, code) then
			return p, nil
		end
	end
	for _, old in ipairs(GivesWay(code, m.class)) do
		local p = needs[old] and ns.Roster:Member(needs[old])
		if p and CanGive(p, code) then
			return p, old
		end
	end
end

-- Answers one request. code is nil for a word we don't know.
function Requests:Answer(guid, code)
	local m = ns.Roster:Member(guid)
	if not m then
		return -- left the group meanwhile
	end
	local target = ns.Chat:WhisperTarget(m)
	if not code then
		ns.Chat:Whisper(target, HELP)
		return
	end
	local name = ns.BLESS[code].name
	if not ns.Plan:CanEdit() then
		ns.Chat:Whisper(target, "Only the raid leader and assistants can change this raid's plan. Ask them for " .. name .. ".")
		return
	end
	local needs = ns.Plan:Needs(guid)
	local from = needs[code] and ns.Roster:Member(needs[code])
	if from then
		ns.Chat:Whisper(target, "You already get " .. name .. " from " .. from.name .. ".")
		return
	end
	local pal, old = PickPaladin(m, code, needs)
	if not pal then
		ns.Chat:Whisper(target, "No paladin in the group can give you " .. name .. " right now.")
		return
	end
	ns.Plan:AddException(guid, pal.guid, code)
	local instead = old and (" instead of " .. ns.BLESS[old].name) or ""
	ns.Chat:Whisper(target, "You'll get " .. name .. " from " .. pal.name .. instead .. ".")
	if not ns.Roster:HasAddon(pal.guid) then
		ns.Print(("%s asked for %s, so %s gives it now. %s doesn't have PallyBlessed: Whisper paladins tells them.")
			:format(m.name, name, pal.name, pal.name))
	end
end

-- CHAT_MSG_WHISPER. During boss fights the game hides whisper text from addons: those requests can't be read.
function Requests:OnWhisper(text, guid)
	if not ns.db.settings.whispers then
		return
	end
	if ns.IsSecret(text) or ns.IsSecret(guid) or type(text) ~= "string" or type(guid) ~= "string" then
		return
	end
	local word = text:lower():match("^%s*pb%s+(%a+)[%s%.!]*$")
	if not word or not ns.Roster:Member(guid) then
		return -- not a request, or not from someone in the group
	end
	local now = GetTime()
	if self.lastAt[guid] and now - self.lastAt[guid] < REPEAT then
		return
	end
	self.lastAt[guid] = now
	local code = WORDS[word]
	if Lockdown() then
		if self.queue[guid] == nil then
			table.insert(self.order, guid)
		end
		self.queue[guid] = code or false -- the latest request from a player wins
		return
	end
	self:Answer(guid, code)
end

-- After combat: answer what came in during the fight, in order.
function Requests:Flush()
	if Lockdown() or #self.order == 0 then
		return
	end
	local order, queue = self.order, self.queue
	self.order, self.queue = {}, {}
	for _, guid in ipairs(order) do
		self:Answer(guid, queue[guid] or nil)
	end
end
