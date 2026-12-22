-- PallyBlessed: the planner. One grid: a row per paladin, a column per class, then aura and
-- judgement. The same builder fills the OneForAll page and the addon's own window.

local ADDON, ns = ...

local Planner = { instances = {} }
ns.Planner = Planner

-- The aura and judgement buttons leave room around their longest labels ("Shadow Resistance", "No judgement").
-- The name column also holds the line under the name ("Group 2, PallyBlessed, tank").
-- The whole grid stays under the 770 px OneForAll gives a plugin page.
local NAME_W, CELL_W, AURA_W, JUDGE_W = 136, 34, 150, 120
local ROW_H, HEAD_H = 34, 30
local CONTENT_W = 12 + NAME_W + CELL_W * 9 + AURA_W + JUDGE_W + 12
-- In our own window the planner starts lower and further in, clear of the sword's crossguard.
local WINDOW_PAD_X, WINDOW_PAD_Y = 20, 22
-- With the theme "None" there's no sword to clear: a little further left, so both sides have the same margin.
local PLAIN_PAD_X = 14
local GOLD = { 0.95, 0.79, 0.30 }
local GREY = { 0.55, 0.52, 0.45 }

local function Plain(value)
	if ns.IsSecret(value) then
		return nil
	end
	return value
end

local function ClassRGB(class)
	local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	if c then
		return c.r, c.g, c.b
	end
	return 1, 1, 1
end

local LOCKED_TEXT = "Only the raid leader and assistants can change this plan."

local function SmallButton(parent, text, width)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(text)
	-- Greyed-out buttons still show their tooltip, which says why.
	if b.SetMotionScriptsWhileDisabled then
		b:SetMotionScriptsWhileDisabled(true)
	end
	return b
end

-- A tooltip that only says why a greyed-out button can't be used.
local function LockedTip(b)
	b:SetScript("OnEnter", function(self)
		if not ns.Plan:CanEdit() then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(LOCKED_TEXT, 1, 1, 1, true)
			GameTooltip:Show()
		end
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
end

local function TimeAgo(t)
	local secs = GetServerTime() - (t or 0)
	if secs < 60 then
		return "just now"
	elseif secs < 3600 then
		return math.floor(secs / 60) .. " min ago"
	end
	return math.floor(secs / 3600) .. " h ago"
end

-- Next blessing when a square is clicked: Kings, Might, Wisdom, none (skipping what the paladin can't cast).
local CYCLE = { "K", "M", "W", false }
local function NextCode(current, caps)
	local start = 1
	for i, code in ipairs(CYCLE) do
		if code == (current or false) then
			start = i
		end
	end
	for step = 1, #CYCLE do
		local code = CYCLE[(start + step - 1) % #CYCLE + 1]
		if code == false or caps.bless[code] then
			return code or nil
		end
	end
	return nil
end

-- Menus --------------------------------------------------------------------------

local function ChoiceMenu(owner, list, order, current, onPick)
	MenuUtil.CreateContextMenu(owner, function(_, root)
		local function IsSelected(code)
			return code == (current or "-")
		end
		local function SetSelected(code)
			onPick(code ~= "-" and code or nil)
		end
		for _, code in ipairs(order) do
			root:CreateRadio(list[code].name, IsSelected, SetSelected, code)
		end
		root:CreateRadio("None", IsSelected, SetSelected, "-")
	end)
end

local function ExceptionsMenu(owner)
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle("Add an exception")
		local members = {}
		for _, m in ipairs(ns.Roster.members) do
			table.insert(members, m)
		end
		table.sort(members, function(a, b)
			if a.class ~= b.class then
				return (ns.CLASS_INDEX[a.class] or 99) < (ns.CLASS_INDEX[b.class] or 99)
			end
			return a.name < b.name
		end)
		for _, m in ipairs(members) do
			local playerMenu = root:CreateButton(ns.ClassColored(m.name, m.class))
			for _, p in ipairs(ns.Roster.paladins) do
				local palMenu = playerMenu:CreateButton("from " .. p.name)
				local caps = ns.Roster:Caps(p.guid)
				for _, code in ipairs(ns.BLESSINGS) do
					if caps.bless[code] then
						palMenu:CreateButton(ns.BLESS[code].full, function()
							ns.Plan:AddException(m.guid, p.guid, code)
						end)
					end
				end
			end
		end
		local plan = ns.Plan:Get()
		if #plan.ex > 0 then
			root:CreateDivider()
			root:CreateTitle("Remove")
			for _, e in ipairs(plan.ex) do
				local player, pal = ns.Roster:Member(e.player), ns.Roster:Member(e.pal)
				if player and pal and ns.BLESS[e.b] then
					root:CreateButton(player.name .. ": " .. ns.BLESS[e.b].name .. " from " .. pal.name, function()
						ns.Plan:RemoveException(e.player, e.pal)
					end)
				end
			end
		end
	end)
end

-- Building one planner ----------------------------------------------------------

local function CreateSquare(row, class)
	local sq = CreateFrame("Button", nil, row, "BackdropTemplate")
	sq:SetSize(28, 28)
	sq:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
	sq:SetBackdropColor(0.16, 0.13, 0.09, 1)
	sq.icon = sq:CreateTexture(nil, "ARTWORK")
	sq.icon:SetPoint("TOPLEFT", 2, -2)
	sq.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	sq.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	sq.class = class
	if sq.SetMotionScriptsWhileDisabled then
		sq:SetMotionScriptsWhileDisabled(true)
	end
	sq:SetScript("OnClick", function(self)
		local caps = ns.Roster:Caps(self.pal)
		ns.Plan:SetCell(self.pal, self.class, NextCode(self.code, caps))
	end)
	sq:SetScript("OnEnter", function(self)
		local p = ns.Roster:Member(self.pal)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		local who = p and p.name or "?"
		if self.code then
			local name = ns.Plan:CanGreater(self.pal, self.code) and ns.BLESS[self.code].greaterFull or ns.BLESS[self.code].full
			GameTooltip:AddLine(who .. ": " .. name, 1, 1, 1)
		else
			GameTooltip:AddLine(who .. ": nothing", 1, 1, 1)
		end
		GameTooltip:AddLine("for " .. ns.CLASS_PLURAL[self.class], ClassRGB(self.class))
		if ns.Plan:CanEdit() then
			GameTooltip:AddLine("Click to change", 0.7, 0.7, 0.7)
		else
			GameTooltip:AddLine(LOCKED_TEXT, 0.7, 0.7, 0.7, true)
		end
		GameTooltip:Show()
	end)
	sq:SetScript("OnLeave", GameTooltip_Hide)
	return sq
end

local function CreateRow(inst, index)
	local row = CreateFrame("Frame", nil, inst.grid)
	row:SetSize(CONTENT_W - 24, ROW_H)
	row:SetPoint("TOPLEFT", inst.grid, "TOPLEFT", 0, -(HEAD_H + (index - 1) * ROW_H))

	local line = row:CreateTexture(nil, "BACKGROUND")
	line:SetColorTexture(0.17, 0.14, 0.09, 1)
	line:SetHeight(1)
	line:SetPoint("TOPLEFT")
	line:SetPoint("TOPRIGHT")

	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	row.name:SetPoint("TOPLEFT", 2, -4)
	row.name:SetWidth(NAME_W - 4)
	row.name:SetJustifyH("LEFT")
	row.tag = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.tag:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -1)
	row.tag:SetWidth(NAME_W - 4)
	row.tag:SetJustifyH("LEFT")
	row.tag:SetWordWrap(false)

	row.squares = {}
	for i, class in ipairs(ns.CLASSES) do
		local sq = CreateSquare(row, class)
		sq:SetPoint("LEFT", row, "LEFT", NAME_W + (i - 1) * CELL_W + 3, 0)
		row.squares[i] = sq
	end

	row.aura = SmallButton(row, "None", AURA_W - 8)
	row.aura:SetPoint("LEFT", row, "LEFT", NAME_W + 9 * CELL_W + 4, 0)
	LockedTip(row.aura)
	row.aura:SetScript("OnClick", function(self)
		local plan = ns.Plan:Get()
		local current = plan.pal[row.pal] and plan.pal[row.pal].aura
		ChoiceMenu(self, ns.AURAS, ns.AURA_ORDER, current, function(code)
			ns.Plan:SetAura(row.pal, code)
		end)
	end)

	row.judge = SmallButton(row, "None", JUDGE_W - 8)
	row.judge:SetPoint("LEFT", row.aura, "RIGHT", 8, 0)
	LockedTip(row.judge)
	row.judge:SetScript("OnClick", function(self)
		local plan = ns.Plan:Get()
		local current = plan.pal[row.pal] and plan.pal[row.pal].judge
		ChoiceMenu(self, ns.JUDGEMENTS, ns.JUDGE_ORDER, current, function(code)
			ns.Plan:SetJudge(row.pal, code)
		end)
	end)
	return row
end

-- "Arthas", "Arthas and Moonfur", or "4 Warriors and 2 Priests" when there are many.
local function WhoText(members)
	if #members <= 3 then
		local names = {}
		for _, m in ipairs(members) do
			table.insert(names, m.isPlayer and "you" or m.name)
		end
		return ns.JoinList(names)
	end
	local counts = {}
	for _, m in ipairs(members) do
		counts[m.class] = (counts[m.class] or 0) + 1
	end
	local parts = {}
	for _, class in ipairs(ns.CLASSES) do
		local n = counts[class]
		if n then
			table.insert(parts, n .. " " .. (n == 1 and ns.CLASS_LABEL[class] or ns.CLASS_PLURAL[class]))
		end
	end
	return ns.JoinList(parts)
end

-- What each paladin still has to cast, one line per paladin, "You" first.
local function MissingText()
	if not ns.Readable() then
		return "|cffa89a7cBuffs are hidden from addons right now (combat or a boss fight). This catches up afterwards.|r"
	end
	local summary = ns.Scan:Summary((ns.db.settings.remindMinutes or 5) * 60)
	local byPal, order = {}, {}
	local function Add(list, low)
		for _, entry in ipairs(list) do
			local m, pal = ns.Roster:Member(entry.guid), ns.Roster:Member(entry.pal)
			if m and pal then
				local t = byPal[pal.guid]
				if not t then
					t = { pal = pal, missing = {}, low = {} }
					byPal[pal.guid] = t
					table.insert(order, t)
				end
				local bucket = low and t.low or t.missing
				bucket[entry.code] = bucket[entry.code] or {}
				table.insert(bucket[entry.code], m)
			end
		end
	end
	Add(summary.missing, false)
	Add(summary.low, true)
	table.sort(order, function(a, b)
		if a.pal.isPlayer ~= b.pal.isPlayer then
			return a.pal.isPlayer
		end
		return a.pal.name < b.pal.name
	end)

	local lines = {}
	for _, t in ipairs(order) do
		local parts = {}
		for _, code in ipairs(ns.BLESSINGS) do
			if t.missing[code] then
				table.insert(parts, ns.BLESS[code].name .. " on " .. WhoText(t.missing[code]))
			end
		end
		for _, code in ipairs(ns.BLESSINGS) do
			if t.low[code] then
				table.insert(parts, "renew " .. ns.BLESS[code].name .. " on " .. WhoText(t.low[code]))
			end
		end
		local who = t.pal.isPlayer and "|cfff2c94cYou|r" or ns.ClassColored(t.pal.name, "PALADIN")
		table.insert(lines, who .. ": " .. table.concat(parts, ", ") .. ".")
	end
	if summary.away > 0 then
		table.insert(lines, "|cffa89a7c" .. summary.away .. " out of range, dead or offline.|r")
	end
	if #lines == 0 then
		return "|cff7fd07fEveryone has their blessings.|r"
	end
	return "|cffe07a5fStill to cast|r (your Buff card only shows your own part)\n" .. table.concat(lines, "\n")
end

local function ExceptionsText()
	local list = {}
	for _, e in ipairs(ns.Plan:Get().ex) do
		local player, pal = ns.Roster:Member(e.player), ns.Roster:Member(e.pal)
		if player and pal and ns.BLESS[e.b] then
			table.insert(list, ns.ClassColored(player.name, player.class) .. " gets " .. ns.BLESS[e.b].name .. " from " .. pal.name)
		end
	end
	if #list == 0 then
		return "|cffa89a7cExceptions: none. Use them for one player who needs something else, like a feral druid who wants Might.|r"
	end
	return "|cffa89a7cExceptions:|r " .. table.concat(list, ", ") .. "."
end

local function HeaderText()
	local R = ns.Roster
	local n, pals = #R.members, #R.paladins
	local group
	if IsInRaid() then
		group = "Raid of " .. n
	elseif IsInGroup() then
		group = "Party of " .. n
	else
		group = "Solo"
	end
	group = group .. ", " .. pals .. (pals == 1 and " paladin" or " paladins") .. "."
	local plan = ns.Plan:Get()
	local fits = false
	for _, p in ipairs(R.paladins) do
		if plan.pal[p.guid] then
			fits = true
		end
	end
	if not fits or not plan.shared then
		return group .. " No plan yet: press Auto Plan to make one."
	end
	local author = R:Member(plan.author)
	local text = group .. " Plan by " .. (author and author.name or "someone") .. ", " .. TimeAgo(plan.time) .. "."
	if ns.Plan:Locked() then
		text = text .. " Leader and assistants only."
	end
	return text
end

function Planner:Refresh(inst)
	if not inst.frame:IsVisible() then
		return
	end
	local R = ns.Roster
	local plan = ns.Plan:Get()
	inst.sub:SetText(HeaderText())
	local canEdit = ns.Plan:CanEdit()
	inst.auto:SetEnabled(canEdit)
	inst.clear:SetEnabled(canEdit)
	inst.editEx:SetEnabled(canEdit)

	for i, class in ipairs(ns.CLASSES) do
		local head = inst.heads[i]
		head.label:SetTextColor(ClassRGB(class))
		head.count:SetText(R.classCount[class] or 0)
	end

	-- In a raid, rows go by group (party auras only reach their own group), then in roster order.
	local shown = {}
	for index, p in ipairs(R.paladins) do
		shown[index] = p
	end
	local raid = IsInRaid()
	if raid then
		local rank = {}
		for index, p in ipairs(R.paladins) do
			rank[p] = index
		end
		table.sort(shown, function(a, b)
			if (a.subgroup or 1) ~= (b.subgroup or 1) then
				return (a.subgroup or 1) < (b.subgroup or 1)
			end
			return rank[a] < rank[b]
		end)
	end
	for index, p in ipairs(shown) do
		local row = inst.rows[index] or CreateRow(inst, index)
		inst.rows[index] = row
		row.pal = p.guid
		local hasAddon = R:HasAddon(p.guid)
		row.name:SetText(p.name)
		if hasAddon then
			row.name:SetTextColor(ClassRGB("PALADIN"))
		else
			row.name:SetTextColor(GREY[1], GREY[2], GREY[3])
		end
		row.tag:SetText((raid and ("Group " .. (p.subgroup or 1) .. ", ") or "")
			.. (p.isPlayer and "you" or (hasAddon and "PallyBlessed" or "no addon")) .. (p.tank and ", tank" or ""))
		local data = plan.pal[p.guid] or { b = {} }
		for i, class in ipairs(ns.CLASSES) do
			local sq = row.squares[i]
			sq.pal = p.guid
			sq.code = data.b[class]
			if sq.code then
				local greater = ns.Plan:CanGreater(p.guid, sq.code)
				sq.icon:SetTexture(ns.BlessIcon(sq.code, false))
				sq.icon:Show()
				if greater then
					sq:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
				else
					sq:SetBackdropBorderColor(0.24, 0.19, 0.13, 1)
				end
			else
				sq.icon:Hide()
				sq:SetBackdropBorderColor(0.24, 0.19, 0.13, 1)
			end
		end
		row.aura:SetText(data.aura and ns.AURAS[data.aura] and ns.AURAS[data.aura].name or "No aura")
		row.judge:SetText(data.judge and ns.JUDGEMENTS[data.judge] and ns.JUDGEMENTS[data.judge].name or "No judgement")
		row.aura:SetEnabled(canEdit)
		row.judge:SetEnabled(canEdit)
		for _, sq in ipairs(row.squares) do
			sq:SetEnabled(canEdit)
		end
		row:Show()
	end
	for index = #R.paladins + 1, #inst.rows do
		inst.rows[index]:Hide()
	end

	local gridHeight = HEAD_H + math.max(1, #R.paladins) * ROW_H
	inst.grid:SetHeight(gridHeight)
	inst.empty:SetShown(#R.paladins == 0)
	inst.missing:SetText(MissingText())
	inst.exceptions:SetText(ExceptionsText())

	-- Matches the anchors in Planner:Create: grid at -80, then missing, button, exceptions, legend.
	local height = 80 + gridHeight + 12 + inst.missing:GetStringHeight() + 10 + 22 + 6
		+ inst.exceptions:GetStringHeight() + 14 + inst.legend:GetStringHeight() + 16
	inst.height = height
	inst.frame:SetHeight(height)
	if inst.onResize then
		inst.onResize(height)
	end
end

function Planner:RefreshAll()
	for _, inst in ipairs(self.instances) do
		self:Refresh(inst)
	end
end

-- Builds the planner into parent (OneForAll's page frame or our own window).
-- x, y: where the planner starts inside parent (the window leaves room under the sword's crossguard).
-- Returns the planner's parts (inst.frame is the frame itself).
function Planner:Create(parent, onResize, x, y)
	local inst = { rows = {}, heads = {}, onResize = onResize }
	local f = CreateFrame("Frame", nil, parent)
	f:SetPoint("TOPLEFT", parent, "TOPLEFT", x or 0, y or 0)
	f:SetSize(CONTENT_W, 400)
	inst.frame = f

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 12, -12)
	title:SetText(ns.TITLE)
	inst.title = title

	inst.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	inst.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	inst.sub:SetTextColor(0.66, 0.60, 0.49)

	-- The two chat buttons sit together on the right; Auto Plan and Clear Plan sit on the left, by the grid.
	local whisper = SmallButton(f, "Whisper paladins", 130)
	whisper:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -12)
	whisper:SetScript("OnClick", function()
		ns.Chat:WhisperAll()
	end)
	local post = SmallButton(f, "Post to raid", 110)
	post:SetPoint("RIGHT", whisper, "LEFT", -6, 0)
	post:SetScript("OnClick", function()
		ns.Chat:Post()
	end)

	local auto = SmallButton(f, "Auto Plan", 100)
	auto:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -52)
	auto:SetScript("OnClick", function()
		ns.Plan:RunAuto()
	end)
	auto:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Auto Plan", 1, 1, 1)
		GameTooltip:AddLine("Fills in a plan from the paladins in your group and what is already on people. Nothing is posted to chat.", 0.8, 0.8, 0.8, true)
		if not ns.Plan:CanEdit() then
			GameTooltip:AddLine(LOCKED_TEXT, 1, 0.5, 0.5, true)
		end
		GameTooltip:Show()
	end)
	auto:SetScript("OnLeave", GameTooltip_Hide)
	inst.auto = auto

	local clear = SmallButton(f, "Clear Plan", 90)
	clear:SetPoint("LEFT", auto, "RIGHT", 6, 0)
	clear:SetScript("OnClick", function()
		ns.Plan:RunClear()
	end)
	clear:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Clear Plan", 1, 1, 1)
		GameTooltip:AddLine("Empties the plan, exceptions included, for you and every PallyBlessed user in your group. Nothing is posted to chat.", 0.8, 0.8, 0.8, true)
		if not ns.Plan:CanEdit() then
			GameTooltip:AddLine(LOCKED_TEXT, 1, 0.5, 0.5, true)
		end
		GameTooltip:Show()
	end)
	clear:SetScript("OnLeave", GameTooltip_Hide)
	inst.clear = clear

	-- Settings sit on their own, on the Auto Plan row, away from the two chat buttons.
	local settings = SmallButton(f, "Settings", 80)
	settings:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -52)
	settings:SetScript("OnClick", function()
		if Planner.window and Planner.window:IsShown() then
			Planner.window:Hide()
		end
		ns.Options:Open()
	end)

	local grid = CreateFrame("Frame", nil, f)
	grid:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -80)
	grid:SetSize(CONTENT_W - 24, HEAD_H + ROW_H)
	inst.grid = grid

	for i, class in ipairs(ns.CLASSES) do
		local head = CreateFrame("Frame", nil, grid)
		head:SetSize(CELL_W, HEAD_H)
		head:SetPoint("TOPLEFT", grid, "TOPLEFT", NAME_W + (i - 1) * CELL_W, 0)
		head.label = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		head.label:SetPoint("TOP", 0, -2)
		head.label:SetText(ns.CLASS_SHORT[class])
		head.count = head:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		head.count:SetPoint("TOP", head.label, "BOTTOM", 0, -1)
		inst.heads[i] = head
	end
	local auraHead = grid:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	auraHead:SetPoint("TOPLEFT", grid, "TOPLEFT", NAME_W + 9 * CELL_W + 6, -8)
	auraHead:SetText("Aura")
	local judgeHead = grid:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	judgeHead:SetPoint("TOPLEFT", grid, "TOPLEFT", NAME_W + 9 * CELL_W + AURA_W + 6, -8)
	judgeHead:SetText("Judgement")

	inst.empty = grid:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	inst.empty:SetPoint("TOPLEFT", grid, "TOPLEFT", 2, -(HEAD_H + 8))
	inst.empty:SetText("No paladins in your group.")

	inst.missing = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	inst.missing:SetPoint("TOPLEFT", grid, "BOTTOMLEFT", 0, -12)
	inst.missing:SetWidth(CONTENT_W - 24)
	inst.missing:SetJustifyH("LEFT")

	local editEx = SmallButton(f, "Edit exceptions", 120)
	editEx:SetPoint("TOPLEFT", inst.missing, "BOTTOMLEFT", 0, -10)
	editEx:SetScript("OnClick", function(self)
		ExceptionsMenu(self)
	end)
	LockedTip(editEx)
	inst.editEx = editEx

	inst.exceptions = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	inst.exceptions:SetPoint("TOPLEFT", editEx, "BOTTOMLEFT", 0, -6)
	inst.exceptions:SetWidth(CONTENT_W - 24)
	inst.exceptions:SetJustifyH("LEFT")

	inst.legend = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	inst.legend:SetPoint("TOPLEFT", inst.exceptions, "BOTTOMLEFT", 0, -14)
	inst.legend:SetWidth(CONTENT_W - 24)
	inst.legend:SetJustifyH("LEFT")
	inst.legend:SetText("Click a square to change it. A gold border means that paladin can use the Greater Blessing for the whole class. Grey names don't have the addon; they get a whisper.")

	f:SetScript("OnShow", function()
		Planner:Refresh(inst)
	end)
	table.insert(self.instances, inst)
	self:Refresh(inst)
	return inst
end

-- The addon's own window ---------------------------------------------------------

function Planner:CreateWindow()
	if self.window then
		return self.window
	end
	local w = CreateFrame("Frame", "PallyBlessedWindow", UIParent, "BackdropTemplate")
	w:SetSize(CONTENT_W + WINDOW_PAD_X + 8, 300)
	w:SetFrameStrata("HIGH")
	w:SetClampedToScreen(true)
	w:SetMovable(true)
	w:EnableMouse(true)
	w:RegisterForDrag("LeftButton")
	w:SetScript("OnDragStart", w.StartMoving)
	w:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relPoint, x, y = self:GetPoint(1)
		ns.db.window = { point = point, relPoint = relPoint, x = x, y = y }
	end)
	local pos = ns.db.window
	if pos and pos.point then
		w:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
	else
		w:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	end

	w:Hide()
	table.insert(UISpecialFrames, "PallyBlessedWindow")
	local inst = self:Create(w, function(height)
		w:SetHeight(height + WINDOW_PAD_Y + 8)
	end, WINDOW_PAD_X, -WINDOW_PAD_Y)

	-- The theme's weapon rests across the top, grip out to the left; corner guards on the other corners. The
	-- standard window has the addon's name in its title bar, so there the heading says what this window is.
	ns.Decorate(w, "planner", function(plain)
		inst.title:SetText(plain and "Blessing plan" or ns.TITLE)
		inst.frame:SetPoint("TOPLEFT", w, "TOPLEFT", plain and PLAIN_PAD_X or WINDOW_PAD_X, -WINDOW_PAD_Y)
	end)
	self.window = w
	return w
end

function Planner:Toggle()
	local w = self:CreateWindow()
	w:SetShown(not w:IsShown())
end

function Planner:Reset()
	ns.db.window = nil
	if self.window then
		self.window:ClearAllPoints()
		self.window:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	end
end
