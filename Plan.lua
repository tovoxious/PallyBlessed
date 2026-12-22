-- PallyBlessed: the plan (who blesses which class, auras, judgements, exceptions) and Auto Plan.
--
-- plan = {
--   v = 1, author = guid, time = GetServerTime(), shared = true when it was posted or received,
--   pal = { [paladinGUID] = { b = { [CLASS] = "K"|"M"|"W" }, aura = code or nil, judge = code or nil } },
--   ex  = { { player = guid, pal = paladinGUID, b = "K"|"M"|"W" }, ... },
--   lock = true when a raid leader or assistant made it with "leader and assistants only" on,
-- }

local ADDON, ns = ...

local Plan = {}
ns.Plan = Plan

local function NewPlan(shared)
	return {
		v = 1,
		author = ns.Roster.playerGUID,
		time = GetServerTime(),
		shared = shared and true or false,
		pal = {},
		ex = {},
	}
end

function Plan:Get()
	if not ns.db.plan then
		ns.db.plan = NewPlan(false)
	end
	return ns.db.plan
end

-- source: "edit" (changed by hand), "auto" (Auto Plan button), "remote" (from another player).
-- Plans are only made when someone asks for one; nothing is planned automatically.
function Plan:Set(plan, source)
	if source == "edit" or source == "auto" then
		plan.author = ns.Roster.playerGUID
		plan.time = GetServerTime()
		plan.shared = true
		plan.lock = self:WantLock() or nil
	elseif source == "remote" then
		plan.shared = true
	else
		plan.shared = false
	end
	ns.db.plan = plan
	ns.Fire("PLAN", source)
end

-- Forgets the plan (the group it was for is gone). Nothing is sent.
function Plan:Clear()
	ns.db.plan = nil
	ns.Fire("PLAN", "clear")
end

local function Row(plan, palGUID)
	local row = plan.pal[palGUID]
	if not row then
		row = { b = {} }
		plan.pal[palGUID] = row
	end
	return row
end

-- Leader and assistants only (raids) -----------------------------------------------

-- Whether my plans should carry the lock: the setting is on and I'm the raid leader or an assistant.
function Plan:WantLock()
	return ns.db.settings.officersOnly and IsInRaid() and ns.Roster:IsOfficer(ns.Roster.playerGUID) and true or false
end

-- Whether the current plan's lock is in force: we're in a raid and whoever locked it is still leader or assistant.
function Plan:Locked()
	local plan = self:Get()
	return plan.lock and plan.shared and IsInRaid() and ns.Roster:IsOfficer(plan.author) and true or false
end

-- Whether I may change the plan (Auto Plan or by hand).
function Plan:CanEdit()
	return not self:Locked() or ns.Roster:IsOfficer(ns.Roster.playerGUID)
end

local function Editable()
	if Plan:CanEdit() then
		return true
	end
	ns.Print("only the raid leader and assistants can change this plan.")
	return false
end

-- Whether a plan from another player should replace ours.
function Plan:ShouldTake(incoming)
	local R = ns.Roster
	if IsInRaid() then
		local fromOfficer = R:IsOfficer(incoming.author)
		if self:Locked() and not fromOfficer then
			return false
		end
		-- A locked plan from the leader or an assistant beats any plan made by someone else, whatever the times.
		if incoming.lock and fromOfficer and not R:IsOfficer(self:Get().author) then
			return true
		end
	end
	return self:IsNewer(incoming, self:Get())
end

-- After the setting changes: if I'm leader or assistant in a raid, re-share the plan with the lock on or off.
function Plan:Restamp()
	local plan = self:Get()
	if plan.shared and IsInRaid() and ns.Roster:IsOfficer(ns.Roster.playerGUID) then
		self:Set(plan, "edit")
	end
end

-- Auto Plan button: a fresh plan, shared.
function Plan:RunAuto()
	if Editable() then
		self:Set(self:AutoPlan(true), "auto")
	end
end

-- Clear Plan button: an empty plan, shared, so every PallyBlessed in the group drops the old one too.
-- (Plan:Clear only forgets it here, for when the group is gone.)
function Plan:RunClear()
	if Editable() then
		self:Set(NewPlan(true), "edit")
	end
end

-- Editing (each call counts as a hand edit and is shared) -----------------------

function Plan:SetCell(palGUID, class, code)
	if not Editable() then
		return
	end
	local plan = self:Get()
	Row(plan, palGUID).b[class] = code
	self:Set(plan, "edit")
end

function Plan:SetAura(palGUID, code)
	if not Editable() then
		return
	end
	local plan = self:Get()
	Row(plan, palGUID).aura = code
	self:Set(plan, "edit")
end

function Plan:SetJudge(palGUID, code)
	if not Editable() then
		return
	end
	local plan = self:Get()
	Row(plan, palGUID).judge = code
	self:Set(plan, "edit")
end

function Plan:AddException(playerGUID, palGUID, code)
	if not Editable() then
		return
	end
	local plan = self:Get()
	for i = #plan.ex, 1, -1 do
		local e = plan.ex[i]
		if e.player == playerGUID and e.pal == palGUID then
			table.remove(plan.ex, i)
		end
	end
	table.insert(plan.ex, { player = playerGUID, pal = palGUID, b = code })
	self:Set(plan, "edit")
end

function Plan:RemoveException(playerGUID, palGUID)
	if not Editable() then
		return
	end
	local plan = self:Get()
	for i = #plan.ex, 1, -1 do
		local e = plan.ex[i]
		if e.player == playerGUID and e.pal == palGUID then
			table.remove(plan.ex, i)
		end
	end
	self:Set(plan, "edit")
end

-- Reading -----------------------------------------------------------------------

-- The blessings a player should have: { [code] = paladinGUID }. Only paladins in the group count.
function Plan:Needs(playerGUID)
	local m = ns.Roster:Member(playerGUID)
	local needs = {}
	if not (m and m.class) then
		return needs
	end
	local plan = self:Get()
	for _, p in ipairs(ns.Roster.paladins) do
		local row = plan.pal[p.guid]
		local code = row and row.b[m.class]
		for _, e in ipairs(plan.ex) do
			if e.player == playerGUID and e.pal == p.guid then
				code = e.b
			end
		end
		if code and not needs[code] then
			needs[code] = p.guid
		end
	end
	return needs
end

-- Whether a paladin can cast the Greater version (known for addon users, by level for the rest).
function Plan:CanGreater(palGUID, code)
	local caps = ns.Roster:Caps(palGUID)
	return caps.greater[code] == true
end

-- Newer plan wins. A plan that was only made locally always loses to a shared one.
function Plan:IsNewer(a, b)
	if not a then
		return false
	end
	if not b then
		return true
	end
	if a.shared and not b.shared then
		return true
	end
	if b.shared and not a.shared then
		return false
	end
	if a.time ~= b.time then
		return (a.time or 0) > (b.time or 0)
	end
	return (a.author or "") > (b.author or "")
end

-- Auto Plan -----------------------------------------------------------------------

local function AllClasses(code)
	local job = {}
	for _, class in ipairs(ns.CLASSES) do
		job[class] = code
	end
	return job
end

local function Split()
	local job = {}
	for _, class in ipairs(ns.CLASSES) do
		job[class] = ns.MIGHT_MELEE[class] and "M" or "W"
	end
	return job
end

local function OnClasses(set, code)
	local job = {}
	for class in pairs(set) do
		job[class] = code
	end
	return job
end

-- Which blessings a job needs the paladin to know.
local function JobNeeds(job)
	local need = {}
	for _, code in pairs(job) do
		need[code] = true
	end
	return need
end

local function CanDo(caps, job)
	for code in pairs(JobNeeds(job)) do
		if not caps.bless[code] then
			return false
		end
	end
	return true
end

-- How many classes present in the group already get this job's blessing from this paladin.
local function ObservedScore(observed, palGUID, job)
	local seen = observed and observed[palGUID]
	if not seen then
		return 0
	end
	local score = 0
	for class, code in pairs(job) do
		if ns.Roster.classCount[class] and seen[class] == code then
			score = score + 1
		end
	end
	return score
end

-- Builds a fresh plan from the paladins in the group. shared: true for the Auto Plan button.
function Plan:AutoPlan(shared)
	local R = ns.Roster
	local old = self:Get()
	local plan = NewPlan(shared)
	local pals = R.paladins
	local caps = {}
	for _, p in ipairs(pals) do
		caps[p.guid] = R:Caps(p.guid)
		plan.pal[p.guid] = { b = {} }
	end
	local observed = ns.Scan and ns.Scan:Observed() or {}

	-- 0. A paladin who picked the tank role gets Kings, Devotion and Light, each where they can cast it.
	-- With two or more tanking paladins, the usual rules decide for everyone.
	local tank
	for _, p in ipairs(pals) do
		if p.tank then
			tank = (tank == nil) and p or false
		end
	end
	tank = tank or nil

	-- 1. Blessing jobs, most important first.
	local anyKings = false
	for _, p in ipairs(pals) do
		if caps[p.guid].bless.K then
			anyKings = true
		end
	end
	local jobs
	if anyKings then
		if #pals == 1 then
			jobs = { AllClasses("K") }
		elseif #pals == 2 then
			jobs = { AllClasses("K"), Split() }
		else
			jobs = { AllClasses("K"), OnClasses(ns.MIGHT_CLASSES, "M"), OnClasses(ns.WISDOM_CLASSES, "W") }
		end
	elseif #pals == 1 then
		jobs = { Split() }
	else
		jobs = { OnClasses(ns.MIGHT_CLASSES, "M"), OnClasses(ns.WISDOM_CLASSES, "W") }
	end

	local assigned, owner = {}, {}

	-- The tank's Kings comes before anything else (job 1 is Kings whenever someone can cast it).
	if tank and anyKings and caps[tank.guid].bless.K then
		owner[1], assigned[tank.guid] = tank.guid, true
	end

	-- What is already on people wins: match the strongest observed (job, paladin) pairs first.
	while true do
		local bestJob, bestPal, bestScore = nil, nil, 0
		for j, job in ipairs(jobs) do
			if not owner[j] then
				for _, p in ipairs(pals) do
					if not assigned[p.guid] and CanDo(caps[p.guid], job) then
						local score = ObservedScore(observed.bless, p.guid, job)
						if score > bestScore then
							bestJob, bestPal, bestScore = j, p.guid, score
						end
					end
				end
			end
		end
		if not bestJob then
			break
		end
		owner[bestJob], assigned[bestPal] = bestPal, true
	end

	-- Then the rules, job by job.
	for j, job in ipairs(jobs) do
		if not owner[j] then
			local pick
			-- Kings goes to someone with Greater Blessing of Kings if possible; otherwise highest level first.
			if j == 1 and anyKings then
				for _, p in ipairs(pals) do
					if not assigned[p.guid] and caps[p.guid].greater.K then
						pick = p.guid
						break
					end
				end
			end
			if not pick then
				for _, p in ipairs(pals) do
					if not assigned[p.guid] and CanDo(caps[p.guid], job) then
						pick = p.guid
						break
					end
				end
			end
			if not pick then
				-- A low-level paladin may know only part of the job (Might before Wisdom at level 14).
				for _, p in ipairs(pals) do
					if not assigned[p.guid] then
						for code in pairs(JobNeeds(job)) do
							if caps[p.guid].bless[code] then
								pick = p.guid
							end
						end
						if pick then
							break
						end
					end
				end
			end
			if pick then
				owner[j], assigned[pick] = pick, true
			end
		end
	end

	for j, job in ipairs(jobs) do
		local pick = owner[j]
		if pick then
			for class, code in pairs(job) do
				if caps[pick].bless[code] then
					plan.pal[pick].b[class] = code
				end
			end
		end
	end

	-- 2. Auras, party by party. Devotion, Retribution and Concentration only reach their own party, so every
	-- party with paladins gets Devotion first, then Retribution, then Concentration, each from one of its own
	-- paladins: the tank for Devotion, else one already running that aura, else one who isn't running another
	-- of the three that this party still needs, else anyone; among those, whoever can cast the fewest of the
	-- three, then the highest level. Paladins left over after that get a
	-- resistance aura (those reach the whole raid, one paladin each) only if one was already running: their
	-- own first, then one that a paladin gave up for a party aura. Otherwise resistance auras are by hand.
	local function Running(p)
		return observed.aura and observed.aura[p.guid]
	end
	local function Free(p, code)
		return not plan.pal[p.guid].aura and caps[p.guid].auras[code]
	end
	-- Of the free paladins in list who can cast code and pass ok, the one who can cast the fewest of the party
	-- auras still open (a low-level paladin may know only Devotion), then the first in roster order.
	local function Fewest(list, code, done, ok)
		local best, bestCount
		for _, p in ipairs(list) do
			if Free(p, code) and ok(p) then
				local count = 0
				for _, c in ipairs(ns.PARTY_AURAS) do
					if not done[c] and caps[p.guid].auras[c] then
						count = count + 1
					end
				end
				if not best or count < bestCount then
					best, bestCount = p, count
				end
			end
		end
		return best
	end
	local function Anyone()
		return true
	end
	local parties, partyOrder = {}, {}
	for _, p in ipairs(pals) do
		local g = p.subgroup or 1
		if not parties[g] then
			parties[g] = {}
			table.insert(partyOrder, g)
		end
		table.insert(parties[g], p)
	end
	for _, g in ipairs(partyOrder) do
		local list, done = parties[g], {}
		for _, code in ipairs(ns.PARTY_AURAS) do
			local pick
			if code == "D" and tank and (tank.subgroup or 1) == g and Free(tank, code) then
				pick = tank
			end
			for _, p in ipairs(list) do
				if not pick and Free(p, code) and Running(p) == code then
					pick = p
				end
			end
			pick = pick or Fewest(list, code, done, function(p)
				-- Not someone running another party aura this party still needs: they keep theirs.
				local running = Running(p)
				return not (running and ns.AURAS[running] and not ns.AURAS[running].raid and not done[running])
			end)
			pick = pick or Fewest(list, code, done, Anyone)
			if pick then
				plan.pal[pick.guid].aura = code
				done[code] = true
			end
		end
	end
	local raidTaken, givenUp = {}, {}
	for _, p in ipairs(pals) do
		local running = Running(p)
		if running and ns.AURAS[running] and ns.AURAS[running].raid then
			if Free(p, running) and not raidTaken[running] then
				plan.pal[p.guid].aura = running
				raidTaken[running] = true
			elseif plan.pal[p.guid].aura then
				table.insert(givenUp, running)
			end
		end
	end
	for _, code in ipairs(givenUp) do
		for _, p in ipairs(pals) do
			if not raidTaken[code] and Free(p, code) then
				plan.pal[p.guid].aura = code
				raidTaken[code] = true
			end
		end
	end

	-- 3. Judgements, one paladin each: the tank's Light first, then Wisdom, Light, Crusader in a raid;
	-- Crusader, Wisdom, Light in a party. Justice is never planned automatically (it can be picked by hand).
	local judgeOrder = IsInRaid() and ns.JUDGE_AUTO_RAID or ns.JUDGE_AUTO_PARTY
	local judgeTaken = {}
	if tank and caps[tank.guid].judge.L then
		judgeTaken.L = true
		plan.pal[tank.guid].judge = "L"
	end
	for _, p in ipairs(pals) do
		if not plan.pal[p.guid].judge then
			for _, code in ipairs(judgeOrder) do
				if not judgeTaken[code] and caps[p.guid].judge[code] then
					judgeTaken[code] = true
					plan.pal[p.guid].judge = code
					break
				end
			end
		end
	end

	-- 4. Exceptions survive when the player and the paladin are both still here.
	for _, e in ipairs(old.ex or {}) do
		if R:Member(e.player) and R:IsPaladin(e.pal) then
			table.insert(plan.ex, { player = e.player, pal = e.pal, b = e.b })
		end
	end

	return plan
end

-- Encoding for addon messages ---------------------------------------------------
-- P|1|time|author|guid:BBBBBBBBBAJ,...|player:index B,...|L   ("-" means none; L = leader and assistants only)

local VALID_B = { K = true, M = true, W = true }

function Plan:Encode(plan)
	local palList, index, parts = {}, {}, {}
	for guid in pairs(plan.pal) do
		table.insert(palList, guid)
	end
	table.sort(palList)
	for i, guid in ipairs(palList) do
		index[guid] = i
		local row = plan.pal[guid]
		local cells = {}
		for c, class in ipairs(ns.CLASSES) do
			cells[c] = row.b[class] or "-"
		end
		table.insert(parts, guid .. ":" .. table.concat(cells) .. (row.aura or "-") .. (row.judge or "-"))
	end
	local exParts = {}
	for _, e in ipairs(plan.ex) do
		if index[e.pal] then
			table.insert(exParts, e.player .. ":" .. index[e.pal] .. e.b)
		end
	end
	return table.concat({ "P", "1", tostring(plan.time or 0), plan.author or "-", table.concat(parts, ","),
		table.concat(exParts, ","), plan.lock and "L" or "-" }, "|")
end

function Plan:Decode(text)
	local kind, version, time, author, pals, exs, lock = strsplit("|", text)
	if kind ~= "P" or version ~= "1" or not tonumber(time) or not author or author == "-" then
		return nil
	end
	local plan = { v = 1, author = author, time = tonumber(time), shared = true, pal = {}, ex = {}, lock = lock == "L" or nil }
	local order = {}
	for entry in string.gmatch(pals or "", "[^,]+") do
		local guid, cells = entry:match("^(.-):(%S+)$")
		if not guid or #cells ~= #ns.CLASSES + 2 then
			return nil
		end
		local row = { b = {} }
		for c, class in ipairs(ns.CLASSES) do
			local code = cells:sub(c, c)
			if VALID_B[code] then
				row.b[class] = code
			end
		end
		local aura, judge = cells:sub(-2, -2), cells:sub(-1)
		row.aura = ns.AURAS[aura] and aura or nil
		row.judge = ns.JUDGEMENTS[judge] and judge or nil
		plan.pal[guid] = row
		table.insert(order, guid)
	end
	for entry in string.gmatch(exs or "", "[^,]+") do
		local player, i, code = entry:match("^(.-):(%d+)([KMW])$")
		local pal = player and order[tonumber(i)]
		if pal then
			table.insert(plan.ex, { player = player, pal = pal, b = code })
		end
	end
	return plan
end
