-- PallyBlessed: the Buff card. One secure button that pops up out of combat when one of your own
-- jobs needs doing, and casts the right spell on the right person with one plain click.
--
-- Combat rules: the spell and target are only set out of combat. A secure state handler hides the
-- card the moment combat starts (addon code may not hide a secure frame during combat); after
-- combat our own code decides again whether it should show.

local ADDON, ns = ...

local Card = {}
ns.Card = Card

local WIDTH, HEIGHT, ICON = 300, 56, 40
local GOLD = { 0.95, 0.79, 0.30 }

local function Plain(value)
	if ns.IsSecret(value) then
		return nil
	end
	return value
end

-- Picking what to cast --------------------------------------------------------

local function InRange(spell, unit)
	if not unit or Plain(UnitIsUnit(unit, "player")) then
		return true
	end
	local ok, inRange = pcall(C_Spell.IsSpellInRange, spell, unit)
	if not ok then
		return true
	end
	return Plain(inRange) ~= false
end

local function SymbolCount()
	local ok, count = pcall(C_Item.GetItemCount, ns.SYMBOL_OF_KINGS)
	return (ok and Plain(count)) or 0
end

local function ReagentEconomy()
	local id = ns.REAGENT_ECONOMY
	if ns.SpellKnown(id) then
		return true
	end
	local ok, known = pcall(C_SpellBook.IsSpellKnownOrInSpellBook, id)
	return ok and Plain(known) == true
end

-- Whether I can pay for a Greater Blessing: a Symbol of Kings in my bags, or no Symbol needed because of the
-- Reagent Economy legacy talent. The game's own "can this be cast" answer counts too (it includes reagents),
-- in case the talent doesn't show up as a known spell. Also returns the three parts, for /pb check.
function Card:GreaterPaid(spell)
	local symbols = SymbolCount()
	local talent = ReagentEconomy()
	local usable = false
	if spell then
		local ok, result = pcall(C_Spell.IsSpellUsable, spell)
		usable = ok and Plain(result) == true
	end
	return symbols > 0 or talent or usable, symbols, talent, usable
end

-- Highest rank I know that this level of target can take (spell level at most target level + 10).
local function RankFor(list, level)
	return ns.BestRank(list, level and (level + 10) or nil) or ns.BestRank(list)
end

-- Turns a list of members who need blessing `code` from me into an action, or nil when nobody is in range.
local function BlessAction(code, members, classRule, low)
	local b = ns.BLESS[code]
	local settings = ns.db.settings
	-- Two or more of the class, or just one with "Even for one player" (longer with Permanence).
	local useGreater = classRule and settings.useGreater and #members >= (settings.alwaysGreater and 1 or 2)
		and ns.Known(b.greater)
	if useGreater then
		local lowest
		for _, entry in ipairs(members) do
			local lvl = entry.m.level or 60
			lowest = lowest and math.min(lowest, lvl) or lvl
		end
		local spell = RankFor(b.greater, lowest)
		if spell and Card:GreaterPaid(spell) then
			for _, entry in ipairs(members) do
				if InRange(spell, entry.m.unit) then
					local class = entry.m.class
					local line = low
						and (ns.CLASS_PLURAL[class] .. ": running out")
						or (ns.CLASS_PLURAL[class] .. ": " .. #members .. " missing")
					return {
						spell = spell, unit = entry.m.unit, target = entry.m.name, icon = ns.SpellIcon(spell),
						title = b.greaterFull, line = line, expires = entry.expires, duration = entry.duration,
					}
				end
			end
		end
	end
	for _, entry in ipairs(members) do
		local spell = RankFor(b.ranks, entry.m.level)
		if spell and InRange(spell, entry.m.unit) then
			return {
				spell = spell, unit = entry.m.unit, target = entry.m.name, icon = ns.SpellIcon(spell),
				title = b.full, line = entry.m.name .. (low and ": running out" or ": missing"),
				expires = entry.expires, duration = entry.duration,
			}
		end
	end
	return nil
end

-- What the card should offer right now, or nil. Order: missing blessings, blessings running out, my aura. The
-- aura comes last so aura changes in the plan never hold up the blessings.
function Card:Pick()
	local R, S, P = ns.Roster, ns.Scan, ns.Plan
	local me = R.playerGUID
	if not R:IsPaladin(me) then
		return nil
	end
	-- Dead or a ghost: I can't cast anything, and my aura is off because I died.
	if Plain(UnitIsDeadOrGhost("player")) then
		return nil
	end
	local plan = P:Get()
	local row = plan.pal[me]

	local threshold = (ns.db.settings.remindMinutes or 5) * 60
	local now = GetTime()
	local missing, low = {}, {}   -- key "code:class" or "code:ex" -> list of { m, expires, duration }
	local order = {}
	for _, m in ipairs(R.members) do
		local status = S.status[m.guid]
		if status and not S.away[m.guid] then
			for code, pal in pairs(P:Needs(m.guid)) do
				if pal == me then
					local classRule = row and row.b[m.class] == code
					local key = code .. ":" .. (classRule and m.class or ("ex:" .. m.guid))
					local s = status[code]
					if not s then
						if not missing[key] then
							missing[key] = { code = code, classRule = classRule, list = {} }
							table.insert(order, missing[key])
						end
						table.insert(missing[key].list, { m = m })
					elseif s.expires > 0 and s.expires - now < threshold then
						low[key] = low[key] or { code = code, classRule = classRule, list = {}, soonest = s.expires }
						table.insert(low[key].list, { m = m, expires = s.expires, duration = s.duration })
						low[key].soonest = math.min(low[key].soonest, s.expires)
					end
				end
			end
		end
	end

	-- Biggest group of missing players first (one Greater Blessing covers the most people).
	table.sort(order, function(a, b)
		return #a.list > #b.list
	end)
	for _, group in ipairs(order) do
		local action = BlessAction(group.code, group.list, group.classRule, false)
		if action then
			return action
		end
	end

	local lows = {}
	for _, group in pairs(low) do
		table.sort(group.list, function(a, b)
			return a.expires < b.expires
		end)
		table.insert(lows, group)
	end
	table.sort(lows, function(a, b)
		return a.soonest < b.soonest
	end)
	for _, group in ipairs(lows) do
		local action = BlessAction(group.code, group.list, group.classRule, true)
		if action then
			return action
		end
	end

	if row and row.aura and ns.AURAS[row.aura] then
		local a = ns.AURAS[row.aura]
		local spell = ns.BestRank(a.ranks)
		if spell and S:MyAuraActive(row.aura) == false then
			return { spell = spell, icon = ns.SpellIcon(spell), title = a.full, line = "Your aura is off" }
		end
	end

	return nil
end

-- The frame -------------------------------------------------------------------

local function SavePosition(f)
	local point, _, relPoint, x, y = f:GetPoint(1)
	ns.db.card = { point = point, relPoint = relPoint, x = x, y = y }
end

local function ApplyPosition(f)
	local pos = ns.db.card
	f:ClearAllPoints()
	if pos and pos.point then
		f:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
	else
		f:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
	end
end

-- Changes the card's size without moving its top-left corner. Returns false when the card has no
-- place on screen yet (the caller then positions it the normal way).
local function SetScaleInPlace(f, scale)
	local left, top = f:GetLeft(), f:GetTop()
	if not (left and top) then
		return false
	end
	local old = f:GetScale()
	f:SetScale(scale)
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / scale, top * old / scale)
	return true
end

-- The resize grip in the bottom-right corner. It shows while the mouse is over the card (and while
-- the card is out for moving); dragging it makes the whole card bigger or smaller, from 75 to 150 %.
local SCALE_MIN, SCALE_MAX = 0.75, 1.5

local function ShowGrip(f, show)
	local grip = f.grip
	if show and not ns.db.settings.lockCard and not InCombatLockdown() then
		grip:Show()
	elseif not Card.sizing then
		grip:Hide()
	end
end

local function AddResizeGrip(f)
	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3)
	grip:SetFrameLevel(f:GetFrameLevel() + 10)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:Hide()

	local Stop
	local function Track()
		if InCombatLockdown() then
			Stop()
			return
		end
		local ui = UIParent:GetEffectiveScale()
		local cursorX = GetCursorPosition() / ui
		local scale = (cursorX - Card.sizing.left) / WIDTH
		scale = math.max(SCALE_MIN, math.min(SCALE_MAX, scale))
		f:SetScale(scale)
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", Card.sizing.left / scale, Card.sizing.top / scale)
	end

	Stop = function()
		if not Card.sizing then
			return
		end
		Card.sizing = nil
		grip:SetScript("OnUpdate", nil)
		ns.db.settings.cardScale = math.floor(f:GetScale() * 100 + 0.5)
		SavePosition(f)
		if not f:IsMouseOver() then
			ShowGrip(f, false)
		end
	end

	grip:SetScript("OnMouseDown", function(_, button)
		if button ~= "LeftButton" or InCombatLockdown() or ns.db.settings.lockCard then
			return
		end
		local left, top = f:GetLeft(), f:GetTop()
		if not (left and top) then
			return
		end
		local scale = f:GetScale()
		-- Left and top edges in UIParent units; they stay put while the card grows or shrinks.
		Card.sizing = { left = left * scale, top = top * scale }
		grip:SetScript("OnUpdate", Track)
	end)
	grip:SetScript("OnMouseUp", Stop)
	grip:SetScript("OnHide", Stop)
	grip:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Drag to resize", 1, 1, 1)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", function()
		GameTooltip_Hide()
		if not f:IsMouseOver() then
			ShowGrip(f, false)
		end
	end)
	f.grip = grip
end

function Card:Create()
	if self.frame then
		return
	end
	if InCombatLockdown() then
		self.createAfterCombat = true
		return
	end
	local f = CreateFrame("Button", "PallyBlessedCard", UIParent,
		"SecureActionButtonTemplate, SecureHandlerStateTemplate, BackdropTemplate")
	f:SetSize(WIDTH, HEIGHT)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:RegisterForClicks("LeftButtonUp")
	f:RegisterForDrag("LeftButton")
	f:SetAttribute("type", "spell")
	-- Forever casts action buttons on key down by default; this button only hears the mouse coming
	-- up, so it must act on the up press or a click does nothing.
	f:SetAttribute("useOnKeyDown", false)

	-- Hide the instant combat starts, inside the secure environment.
	f:SetAttribute("_onstate-pbcombat", [[
		if newstate == 1 or newstate == "1" then
			self:Hide()
		end
	]])
	RegisterStateDriver(f, "pbcombat", "[combat] 1; 0")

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
	title:SetPoint("TOPLEFT", glow, "TOPRIGHT", 10, -4)
	title:SetPoint("RIGHT", f, "RIGHT", -10, 0)
	title:SetJustifyH("LEFT")
	f.title = title

	local line = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	line:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
	line:SetPoint("RIGHT", f, "RIGHT", -10, 0)
	line:SetJustifyH("LEFT")
	f.line = line

	local bar = CreateFrame("StatusBar", nil, f)
	bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	bar:SetStatusBarColor(0.88, 0.48, 0.56)
	bar:SetMinMaxValues(0, 1)
	bar:SetHeight(3)
	bar:SetPoint("BOTTOMLEFT", glow, "BOTTOMRIGHT", 10, 2)
	bar:SetPoint("RIGHT", f, "RIGHT", -10, 0)
	f.bar = bar

	ns.Decorate(f, "card")
	AddResizeGrip(f)

	local pulse = glow:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.35)
	fade:SetToAlpha(1)
	fade:SetDuration(0.45)
	f.pulse = pulse

	f:SetScript("OnDragStart", function(self)
		if not ns.db.settings.lockCard and not InCombatLockdown() then
			self:StartMoving()
		end
	end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SavePosition(self)
	end)
	f:SetScript("OnEnter", function(self)
		ShowGrip(self, true)
		local action = Card.action
		if not action then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetSpellByID(action.spell)
		if action.target then
			GameTooltip:AddLine("Click to cast on " .. action.target, 1, 1, 1)
		end
		if not ns.db.settings.lockCard then
			GameTooltip:AddLine("Drag to move, or drag the bottom-right corner to resize", 0.7, 0.7, 0.7)
		end
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", function(self)
		GameTooltip_Hide()
		if not (self.grip:IsShown() and self.grip:IsMouseOver()) then
			ShowGrip(self, false)
		end
	end)
	f:HookScript("PostClick", function()
		ns.Debounce("card-after-click", 0.6, function()
			Card:Refresh()
		end)
	end)

	local elapsed = 0
	f:SetScript("OnUpdate", function(self, dt)
		elapsed = elapsed + dt
		if elapsed < 0.25 then
			return
		end
		elapsed = 0
		Card:UpdateTimer()
	end)

	f:Hide()
	self.frame = f
	self:ApplySettings()
end

-- Size and place from the settings. A size change keeps the card's top-left corner where it is.
function Card:ApplySettings()
	local f = self.frame
	if not f or InCombatLockdown() or self.sizing then
		return
	end
	local scale = (ns.db.settings.cardScale or 100) / 100
	if self.placed and math.abs(f:GetScale() - scale) > 0.001 and SetScaleInPlace(f, scale) then
		SavePosition(f)
	elseif not self.placed or math.abs(f:GetScale() - scale) > 0.001 then
		f:SetScale(scale)
		ApplyPosition(f)
		self.placed = true
	end
	if ns.db.settings.lockCard then
		ShowGrip(f, false)
	end
end

-- "/pb reset": back to the default spot (the size stays).
function Card:ResetPosition()
	ns.db.card = nil
	self.placed = false
	self:ApplySettings()
end

function Card:UpdateTimer()
	local f, action = self.frame, self.action
	if not (f and action) then
		return
	end
	if action.expires and action.expires > 0 then
		local left = action.expires - GetTime()
		f.line:SetText(action.line .. "  |cfff2c94c" .. ns.FormatTime(left) .. "|r")
		local duration = (action.duration and action.duration > 0) and action.duration or 3600
		f.bar:SetValue(math.max(0, math.min(1, left / duration)))
	else
		f.line:SetText(action.line)
		f.bar:SetValue(0)
	end
end

local function Flash(f)
	if not ns.db.settings.flash then
		f.glow:SetAlpha(0.35)
		return
	end
	f.pulse:Stop()
	f.pulse:Play()
	C_Timer.After(2.7, function()
		f.pulse:Stop()
		f.glow:SetAlpha(0.35)
	end)
end

-- Re-picks the action and shows or hides the card. Out of combat only.
function Card:Refresh()
	local f = self.frame
	if not f or InCombatLockdown() or self.moving then
		return
	end
	local action = self:Pick()
	if not action then
		self.action = nil
		f:SetAttribute("spell", nil)
		f:SetAttribute("unit", nil)
		ShowGrip(f, false)
		f:Hide()
		return
	end
	f:SetAttribute("spell", action.spell)
	f:SetAttribute("unit", action.unit)
	f.icon:SetTexture(action.icon)
	f.title:SetText(action.title)
	self.action = action
	self:UpdateTimer()
	if not f:IsShown() then
		ShowGrip(f, false)
		f:Show()
		Flash(f)
	end
end

-- "/pb card": shows the card for 15 seconds with no spell on it, so it can be dragged into place.
function Card:ShowForMoving()
	local f = self.frame
	if not f or InCombatLockdown() then
		return
	end
	self.moving = true
	self.action = nil
	f:SetAttribute("spell", nil)
	f:SetAttribute("unit", nil)
	f.icon:SetTexture(ns.BlessIcon("K", true))
	f.title:SetText(ns.TITLE)
	f.line:SetText("Drag to move, or drag the corner to resize")
	f.bar:SetValue(0)
	f:Show()
	ShowGrip(f, true)
	Flash(f)
	C_Timer.After(15, function()
		self.moving = false
		if not f:IsMouseOver() then
			ShowGrip(f, false)
		end
		if not InCombatLockdown() then
			self:Refresh()
		end
	end)
end

function Card:OnCombatStart()
	-- PLAYER_REGEN_DISABLED fires just before the lockdown, so hiding here is still allowed.
	if self.frame and not InCombatLockdown() then
		self.frame:Hide()
	end
end
