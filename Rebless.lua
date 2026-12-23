-- PallyBlessed: Rebless. In combat, when someone in the group comes back to life (a battle res, a
-- soulstone), a secure button where the Buff card sits offers your planned blessing on them: left-click
-- casts it and moves on, right-click skips. Healers first.
--
-- Combat rules: addon code writes the attributes and state drivers out of combat only. In combat the
-- restricted environment does everything (watching, queueing, setting the spell and target, showing and
-- hiding); addon code only draws the text and icon, through CallMethod.
--
-- Hunters get no entry: Feign Death reads as death to secure code, so every Feign Death would pop the
-- button, and a click would swap their Greater Blessing for a single one.

local ADDON, ns = ...

local Rebless = {}
ns.Rebless = Rebless

local MAX_SLOT = 40          -- raid1 to raid40; in a party party1 to party4 and the player as 5
local SELF_AURA = 0          -- queue slot for my own aura
local SELF_BLESS = 50        -- queue slot for my own blessing on myself
local ICON = 40
local GOLD = { 0.95, 0.79, 0.30 }

local header, button
local registered = {}        -- slot -> unit token that has a state driver
local labels = {}            -- slot -> what the button says for it

local function Plain(value)
	if ns.IsSecret(value) then
		return nil
	end
	return value
end

-- Restricted snippets (the word for a Lua closure may not appear in them, not even in a comment).
-- The queue is three strings of slot numbers such as ",3,17,": my own entries, healers, everyone else.
-- cur is the slot the button offers now; a newcomer waits for the next click.

local INIT = [[
	qs, qh, qo, cur = ",", ",", ",", nil
	btn = self:GetFrameRef("btn")
]]

-- (slot, state): state is "dead", "alive" or "none" (no such unit). While I'm dead myself, nothing is offered.
local ON_UNIT = [[
	local i, state = ...
	local key = "st" .. i
	local last = self:GetAttribute(key)
	self:SetAttribute(key, state)
	local mine = self:GetAttribute("selfSlot")
	if i == mine and state == "dead" then
		qs, qh, qo, cur = ",", ",", ",", nil
		btn:Hide()
		return
	end
	if last ~= "dead" or state ~= "alive" then
		return
	end
	if i == mine then
		self:RunAttribute("enqueue", 0, "self")
		self:RunAttribute("enqueue", 50, "self")
	elseif PlayerInCombat() and self:GetAttribute("spell" .. i)
		and not (mine and self:GetAttribute("st" .. mine) == "dead") then
		self:RunAttribute("enqueue", i)
	end
]]

local ENQUEUE = [[
	local i, kind = ...
	i = tostring(i)
	local tag = "," .. i .. ","
	if cur == i or strfind(qs, tag, 1, true) or strfind(qh, tag, 1, true) or strfind(qo, tag, 1, true) then
		return
	end
	if kind == "self" then
		qs = qs .. i .. ","
	elseif self:GetAttribute("healer" .. i) then
		qh = qh .. i .. ","
	else
		qo = qo .. i .. ","
	end
	self:RunAttribute("show")
]]

-- Offers the next queued slot that still has a spell, or hides the button. Only in combat.
local SHOW = [[
	if cur then
		return
	end
	local combat = self:GetAttribute("state-combat")
	if combat ~= 1 and combat ~= "1" then
		btn:Hide()
		return
	end
	while true do
		local i = strmatch(qs, "^,(%d+),")
		if i then
			qs = strsub(qs, strlen(i) + 2)
		else
			i = strmatch(qh, "^,(%d+),")
			if i then
				qh = strsub(qh, strlen(i) + 2)
			else
				i = strmatch(qo, "^,(%d+),")
				if not i then
					btn:Hide()
					return
				end
				qo = strsub(qo, strlen(i) + 2)
			end
		end
		local spell = self:GetAttribute("spell" .. i)
		if spell then
			cur = i
			btn:SetAttribute("unit", self:GetAttribute("unit" .. i))
			btn:SetAttribute("spell", spell)
			btn:CallMethod("PBShowSlot", i)
			btn:Show()
			return
		end
	end
]]

local ADVANCE = [[
	cur = nil
	self:RunAttribute("show")
]]

-- Combat starts: offer what waits. Combat ends: the Buff card takes over, the queue goes.
local ON_COMBAT = [[
	if newstate == 1 or newstate == "1" then
		self:RunAttribute("show")
	else
		qs, qh, qo, cur = ",", ",", ",", nil
		btn:Hide()
	end
]]

-- On the button, run in the header's environment: right-click skips without casting; a left-click
-- casts (the button's own action), then moves on.
local PRE_CLICK = [[
	if button == "RightButton" then
		control:RunAttribute("advance")
		return false
	end
	return nil, "cast"
]]

local POST_CLICK = [[
	control:RunAttribute("advance")
]]

-- Out of combat: what to cast on whom ----------------------------------------------

local function SlotOf(m)
	local unit = m.unit
	if not unit then
		return nil
	end
	if unit == "player" then
		return 5
	end
	return tonumber(unit:match("^raid(%d+)$") or unit:match("^party(%d+)$"))
end

-- Highest rank I know that this level of target can take (spell level at most target level + 10).
local function RankFor(list, level)
	return ns.BestRank(list, level and (level + 10) or nil) or ns.BestRank(list)
end

-- The blessing my plan has me give this member, or nil.
local function MyCode(m, me)
	for code, pal in pairs(ns.Plan:Needs(m.guid)) do
		if pal == me then
			return code
		end
	end
	return nil
end

-- The spell for my blessing on m, and whether it's the Greater one. Greater when "Even for one player" is on
-- (with Use Greater Blessings), it's my class blessing for them, no exception of mine sits in their class
-- (the Greater would replace it), and I know it and can pay for it. Otherwise the single blessing.
local function BlessSpell(m, code, me)
	local s, b = ns.db.settings, ns.BLESS[code]
	local plan = ns.Plan:Get()
	local row = plan.pal[me]
	if s.useGreater and s.alwaysGreater and row and row.b[m.class] == code and ns.Known(b.greater) then
		local clash, lowest = false, nil
		for _, e in ipairs(plan.ex) do
			local x = e.pal == me and ns.Roster:Member(e.player)
			if x and x.class == m.class and e.b ~= code then
				clash = true
			end
		end
		for _, x in ipairs(ns.Roster.members) do
			if x.class == m.class then
				lowest = math.min(lowest or 60, x.level or 60)
			end
		end
		local spell = not clash and RankFor(b.greater, lowest)
		if spell and ns.Card:GreaterPaid(spell) then
			return spell, true
		end
	end
	return RankFor(b.ranks, m.level), false
end

local function IsHealer(unit)
	if not UnitGroupRolesAssigned then
		return false
	end
	local ok, role = pcall(UnitGroupRolesAssigned, unit)
	return ok and Plain(role) == "HEALER"
end

local function Set(key, value)
	if header:GetAttribute(key) ~= value then
		header:SetAttribute(key, value)
	end
end

-- Writes every slot's unit, spell and healer flag and keeps one state driver per group member.
-- Out of combat only; in combat it waits (Core calls it again after combat).
function Rebless:Update()
	if not header then
		return
	end
	if InCombatLockdown() then
		self.dirty = true
		return
	end
	self.dirty = false
	local R, S = ns.Roster, ns.Scan
	local me = R.playerGUID
	local on = ns.db.settings.rebless and IsInGroup() and me and R:IsPaladin(me)
	local want, selfSlot, meMember = {}, nil, nil
	wipe(labels)

	if on then
		for _, m in ipairs(R.members) do
			local slot = SlotOf(m)
			if slot and slot <= MAX_SLOT then
				want[slot] = m.unit
				local spell, code, healer, greater
				if m.isPlayer then
					selfSlot, meMember = slot, m
				elseif m.class ~= "HUNTER" then
					code = MyCode(m, me)
					if code then
						spell, greater = BlessSpell(m, code, me)
					end
					healer = IsHealer(m.unit)
				end
				Set("unit" .. slot, m.unit)
				Set("spell" .. slot, spell)
				Set("healer" .. slot, healer or nil)
				if spell then
					labels[slot] = { name = m.name, class = m.class, code = code, spell = spell, healer = healer,
						greater = greater }
				end
			end
		end
	end

	-- My own aura and blessing: only while they are off, so stale entries drop out.
	local auraSpell, blessSpell
	if meMember then
		local dead = Plain(UnitIsDeadOrGhost("player")) == true
		local row = ns.Plan:Get().pal[me]
		if row and row.aura and ns.AURAS[row.aura] and (dead or S:MyAuraActive(row.aura) == false) then
			auraSpell = ns.BestRank(ns.AURAS[row.aura].ranks)
			labels[SELF_AURA] = auraSpell and { aura = row.aura, spell = auraSpell }
		end
		local code = MyCode(meMember, me)
		local status = S.status[me]
		if code and (dead or not (status and status[code])) then
			local greater
			blessSpell, greater = BlessSpell(meMember, code, me)
			labels[SELF_BLESS] = blessSpell and { code = code, spell = blessSpell, self = true, greater = greater }
		end
	end
	Set("unit" .. SELF_AURA, "player")
	Set("spell" .. SELF_AURA, auraSpell)
	Set("unit" .. SELF_BLESS, "player")
	Set("spell" .. SELF_BLESS, blessSpell)
	Set("selfSlot", selfSlot)

	for slot = 1, MAX_SLOT do
		local token = want[slot]
		if registered[slot] ~= token then
			if registered[slot] then
				UnregisterStateDriver(header, "u" .. slot)
			end
			-- A fresh driver starts with no last state, so a reused slot can't look like a res.
			Set("st" .. slot, nil)
			if token then
				RegisterStateDriver(header, "u" .. slot,
					("[@%s,noexists] none; [@%s,dead] dead; alive"):format(token, token))
			end
			registered[slot] = token
		end
		if not token then
			Set("spell" .. slot, nil)
			Set("healer" .. slot, nil)
		end
	end
	if self.wasOn and not on then
		header:Execute(INIT)
		button:Hide()
	end
	self.wasOn = on and true or false
	self:Layout()
end

-- The look ---------------------------------------------------------------------------

-- Sits exactly on the Buff card: same spot, size and scale.
function Rebless:Layout()
	if not button or InCombatLockdown() then
		return
	end
	local cardFrame = ns.Card.frame
	button:ClearAllPoints()
	if cardFrame then
		button:SetScale(cardFrame:GetScale())
		button:SetSize(cardFrame:GetSize())
		button:SetPoint("TOPLEFT", cardFrame, "TOPLEFT")
	else
		button:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
	end
end

local function Flash(f)
	if not ns.db.settings.flash then
		return
	end
	f.pulse:Stop()
	f.pulse:Play()
	C_Timer.After(2.7, function()
		f.pulse:Stop()
		f.glow:SetAlpha(0.35)
	end)
end

-- Called from the restricted environment (CallMethod) when the button offers a new slot.
local function ShowSlot(f, slot)
	local l = labels[tonumber(slot)]
	if not l then
		f.title:SetText("Rebless")
		f.line:SetText("")
		f.icon:SetTexture(ns.BlessIcon("K"))
		return
	end
	f.icon:SetTexture(ns.SpellIcon(l.spell))
	if l.aura then
		f.title:SetText("You're back: your aura")
		f.line:SetText(ns.AURAS[l.aura].full)
	elseif l.self then
		f.title:SetText("You're back: bless yourself")
		f.line:SetText(l.greater and ns.BLESS[l.code].greaterFull or ns.BLESS[l.code].full)
	else
		f.title:SetText("Rebless " .. ns.ClassColored(l.name, l.class) .. (l.healer and " |cff9be7a0(healer)|r" or ""))
		f.line:SetText((l.greater and ns.BLESS[l.code].greaterFull or ns.BLESS[l.code].full)
			.. "   |cff9a9a9aright-click: skip|r")
	end
	pcall(PlaySound, SOUNDKIT and SOUNDKIT.READY_CHECK or 8960)
	Flash(f)
end

function Rebless:Create()
	if header then
		return
	end
	if InCombatLockdown() then
		self.createAfterCombat = true
		return
	end
	local f = CreateFrame("Button", "PallyBlessedRebless", UIParent, "SecureActionButtonTemplate, BackdropTemplate")
	f:SetSize(300, 56)
	f:SetFrameStrata("MEDIUM")
	f:SetFrameLevel(20)
	f:SetClampedToScreen(true)
	f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	f:SetAttribute("type", "spell")
	-- Act on the mouse coming up, as the Buff card does.
	f:SetAttribute("useOnKeyDown", false)

	local glow = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	glow:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
	glow:SetAlpha(0.35)
	f.glow = glow -- ns.Decorate gives it its size and place

	local icon = f:CreateTexture(nil, "ARTWORK")
	icon:SetSize(ICON, ICON)
	icon:SetPoint("CENTER", glow, "CENTER")
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	f.icon = icon

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", glow, "TOPRIGHT", 10, -6)
	title:SetPoint("RIGHT", f, "RIGHT", -10, 0)
	title:SetJustifyH("LEFT")
	f.title = title

	local line = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	line:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	line:SetPoint("RIGHT", f, "RIGHT", -10, 0)
	line:SetJustifyH("LEFT")
	f.line = line

	local pulse = glow:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.35)
	fade:SetToAlpha(1)
	fade:SetDuration(0.45)
	f.pulse = pulse

	f:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(ns.TITLE .. ": Rebless")
		GameTooltip:AddLine("Left-click casts it and moves to the next person. Right-click skips.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", GameTooltip_Hide)
	f.PBShowSlot = ShowSlot
	ns.Decorate(f, "card")
	f:Hide()
	button = f

	local h = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
	h:SetFrameRef("btn", f)
	h:SetAttribute("onUnit", ON_UNIT)
	h:SetAttribute("enqueue", ENQUEUE)
	h:SetAttribute("show", SHOW)
	h:SetAttribute("advance", ADVANCE)
	h:SetAttribute("_onstate-combat", ON_COMBAT)
	for slot = 1, MAX_SLOT do
		h:SetAttribute("_onstate-u" .. slot, ([[ self:RunAttribute("onUnit", %d, newstate) ]]):format(slot))
	end
	h:Execute(INIT)
	h:WrapScript(f, "OnClick", PRE_CLICK, POST_CLICK)
	RegisterStateDriver(h, "combat", "[combat] 1; 0")
	header = h
	self:Update()
end
