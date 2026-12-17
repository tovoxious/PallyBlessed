-- PallyBlessed: silent addon messages between players who run PallyBlessed.
--   H|guid|1|version|level|bless|greater|auras|judgements   what this paladin can cast (letters)
--   A|guid                                                  "please send the current plan"
--   P|1|time|author|...                                     the plan (see Plan:Encode)
-- Messages over 250 bytes travel in chunks: ~seq,i,n,data
-- Sends that Forever blocks (combat, boss fight, PvP match) or throttles wait and go out later.

local ADDON, ns = ...

local Comm = {
	queue = {},
	chunks = {},
	seq = 0,
	lastPlanHeard = 0,
}
ns.Comm = Comm

local MAX_LEN = 250
local CHUNK_LEN = 230

function Comm:Register()
	C_ChatInfo.RegisterAddonMessagePrefix(ns.COMM_PREFIX)
end

-- true when the message left (or can never leave and should be dropped), false to retry later.
local function RawSend(text, channel)
	local ok, result = pcall(C_ChatInfo.SendAddonMessage, ns.COMM_PREFIX, text, channel)
	if not ok then
		return true
	end
	local codes = Enum and Enum.SendAddonMessageResult
	if result == nil or result == true or not codes or result == codes.Success then
		return true
	end
	if result == codes.AddOnMessageLockdown or result == codes.AddonMessageThrottle or result == codes.ChannelThrottle then
		return false
	end
	return true
end

function Comm:Flush()
	while self.queue[1] do
		local channel = ns.Roster:Channel()
		if not channel then
			wipe(self.queue)
			return
		end
		if not RawSend(self.queue[1], channel) then
			if not self.retrying then
				self.retrying = true
				C_Timer.After(5, function()
					self.retrying = false
					self:Flush()
				end)
			end
			return
		end
		table.remove(self.queue, 1)
	end
end

function Comm:Send(text)
	if not ns.Roster:Channel() then
		return
	end
	if #text <= MAX_LEN then
		table.insert(self.queue, text)
	else
		self.seq = self.seq % 99 + 1
		local n = math.ceil(#text / CHUNK_LEN)
		for i = 1, n do
			table.insert(self.queue, "~" .. self.seq .. "," .. i .. "," .. n .. "," .. text:sub((i - 1) * CHUNK_LEN + 1, i * CHUNK_LEN))
		end
	end
	self:Flush()
end

-- Outgoing ------------------------------------------------------------------------

local function Letters(set, order)
	local out = {}
	for _, code in ipairs(order) do
		if set[code] then
			table.insert(out, code)
		end
	end
	return (#out > 0) and table.concat(out) or "-"
end

function Comm:Hello()
	local me = ns.Roster.playerGUID
	if not me or ns.Roster:Member(me) == nil then
		return
	end
	local _, class = UnitClass("player")
	if class ~= "PALADIN" then
		return
	end
	local caps = ns.Roster:MyCaps()
	self:Send(table.concat({
		"H", me, "1", ns.VERSION, tostring(caps.level or 1),
		Letters(caps.bless, ns.BLESSINGS), Letters(caps.greater, ns.BLESSINGS),
		Letters(caps.auras, ns.AURA_ORDER), Letters(caps.judge, ns.JUDGE_ORDER),
	}, "|"))
end

function Comm:Ask()
	if ns.Roster.playerGUID then
		self:Send("A|" .. ns.Roster.playerGUID)
	end
end

function Comm:SendPlan()
	local plan = ns.Plan:Get()
	if plan.shared then
		self.lastPlanHeard = GetTime()
		self:Send(ns.Plan:Encode(plan))
	end
end

-- Incoming ------------------------------------------------------------------------

local function SetOf(letters)
	local set = {}
	for code in string.gmatch(letters or "", "%a") do
		set[code] = true
	end
	return set
end

-- The sender has to be someone in the group (first part of "Name-Realm" or "Name Surname").
local function FromGroup(sender)
	local base = sender:match("^([^%-%s]+)")
	for _, m in ipairs(ns.Roster.members) do
		if m.name == base or m.name == sender then
			return true
		end
	end
	return false
end

function Comm:OnHello(fields)
	local guid, version, level = fields[2], fields[4], tonumber(fields[5])
	if not guid or guid == ns.Roster.playerGUID or fields[3] ~= "1" then
		return
	end
	local isNew = ns.Roster.hello[guid] == nil
	ns.Roster.hello[guid] = {
		addon = version,
		level = level,
		bless = SetOf(fields[6]),
		greater = SetOf(fields[7]),
		auras = SetOf(fields[8]),
		judge = SetOf(fields[9]),
	}
	ns.Fire("HELLO", guid)
	if isNew then
		-- Let the newcomer know about us too (spread out so a raid doesn't answer at once).
		ns.Debounce("hello-reply", 1 + math.random() * 3, function()
			self:Hello()
		end)
	end
end

function Comm:OnAsk(fields)
	if fields[2] == ns.Roster.playerGUID or not ns.Plan:Get().shared then
		return
	end
	local asked = GetTime()
	C_Timer.After(1 + math.random() * 2, function()
		-- Someone else already answered.
		if self.lastPlanHeard >= asked then
			return
		end
		self:SendPlan()
	end)
end

function Comm:OnPlan(text)
	self.lastPlanHeard = GetTime()
	local plan = ns.Plan:Decode(text)
	if plan and ns.Plan:ShouldTake(plan) then
		ns.Plan:Set(plan, "remote")
	end
end

function Comm:OnMessage(prefix, text, channel, sender)
	if prefix ~= ns.COMM_PREFIX or ns.IsSecret(text) or ns.IsSecret(sender) or type(text) ~= "string" then
		return
	end
	if type(sender) ~= "string" or not FromGroup(sender) then
		return
	end

	if text:sub(1, 1) == "~" then
		local seq, i, n, data = text:match("^~(%d+),(%d+),(%d+),(.*)$")
		i, n = tonumber(i), tonumber(n)
		if not (seq and i and n and n <= 20) then
			return
		end
		local key = sender .. ":" .. seq
		local set = self.chunks[key]
		if not set or set.n ~= n then
			set = { n = n, parts = {}, count = 0 }
			self.chunks[key] = set
		end
		if not set.parts[i] then
			set.parts[i] = data
			set.count = set.count + 1
		end
		if set.count < n then
			return
		end
		self.chunks[key] = nil
		text = table.concat(set.parts, "", 1, n)
	end

	local kind = text:sub(1, 1)
	if kind == "P" then
		self:OnPlan(text)
	elseif kind == "H" then
		self:OnHello({ strsplit("|", text) })
	elseif kind == "A" then
		self:OnAsk({ strsplit("|", text) })
	end
end
