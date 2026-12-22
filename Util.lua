-- PallyBlessed: small shared helpers (event bus, secret-value guards, text).

local ADDON, ns = ...

-- Event bus between the addon's own files ------------------------------------

local handlers = {}

function ns.On(event, fn)
	handlers[event] = handlers[event] or {}
	table.insert(handlers[event], fn)
end

function ns.Fire(event, ...)
	local list = handlers[event]
	if not list then
		return
	end
	for _, fn in ipairs(list) do
		-- One broken listener must not stop the others; errors still reach the error handler.
		securecallfunction(fn, ...)
	end
end

-- Coalesce bursts of calls (events that fire many times in a row) into one.
local pending = {}
function ns.Debounce(key, delay, fn)
	if pending[key] then
		return
	end
	pending[key] = true
	C_Timer.After(delay, function()
		pending[key] = nil
		fn()
	end)
end

-- Secret values (WoW: Forever hides some data in combat and instances) -------

function ns.IsSecret(value)
	if issecretvalue then
		return issecretvalue(value) and true or false
	end
	return false
end

-- The addon restrictions that hide buffs. Not "Map": it is on in some open-world areas, and buffs read
-- fine there (seen in game with /pb check). Any value that is hidden anyway is caught per buff in Scan.
local RESTRICTIONS = { "Combat", "Encounter", "ChallengeMode", "PvPMatch" }

-- True when buffs on group members can be read: out of combat and none of the restrictions above.
function ns.Readable()
	if InCombatLockdown() then
		return false
	end
	local types = Enum and Enum.AddOnRestrictionType
	if types and C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive then
		for _, key in ipairs(RESTRICTIONS) do
			local t = types[key]
			if t ~= nil and C_RestrictedActions.IsAddOnRestrictionActive(t) then
				return false
			end
		end
	end
	return true
end

-- The names of every addon restriction that is on right now (all types, not only the ones above), plus
-- combat, sorted. For reports: /pb check and the blocked-call record.
function ns.ActiveRestrictions()
	local on = {}
	local types = Enum and Enum.AddOnRestrictionType
	if types and C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive then
		for key, value in pairs(types) do
			local ok, active = pcall(C_RestrictedActions.IsAddOnRestrictionActive, value)
			if ok and not ns.IsSecret(active) and active then
				table.insert(on, key)
			end
		end
	end
	table.sort(on)
	if InCombatLockdown() then
		table.insert(on, 1, "in combat")
	end
	return on
end

-- The look of our windows and buttons: the theme's weapon across the top, corner guards and border; or, with
-- the theme "None", the game's own standard frames ------------------------------------------

-- The corner art is drawn for the top left; the other corners mirror it.
local CORNER_COORDS = {
	TOPLEFT = { 0, 1, 0, 1, -1, 1 },
	TOPRIGHT = { 1, 0, 0, 1, 1, 1 },
	BOTTOMLEFT = { 0, 1, 1, 0, -1, -1 },
	BOTTOMRIGHT = { 1, 0, 1, 0, 1, -1 },
}

-- Per kind of frame ("planner" is both windows, "card" both buttons): corner size, how far the corners stick
-- out, which border colour, and the background.
local DECOR = {
	planner = { corner = 44, offset = 10, border = "border", back = { 0.08, 0.07, 0.05, 0.96 }, window = true },
	card = { corner = 26, offset = 7, border = "cardBorder", back = { 0.10, 0.08, 0.05, 0.92 } },
}
local FLAT = { bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 }
local TOOLTIP = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 },
}
local decorated = {}
local themeAfterCombat

function ns.Theme()
	local key = ns.db and ns.db.settings.theme
	return ns.THEME_BY_KEY[key] or ns.THEMES[1]
end

-- The game's standard window: stone background, metal border, the addon's name in the title bar. It sits at the
-- window's own frame level, so everything in the window is drawn on top of its background.
local function StandardPanel(frame)
	local panel = CreateFrame("Frame", nil, frame, "DefaultPanelTemplate")
	panel:SetAllPoints(frame)
	panel:SetFrameLevel(frame:GetFrameLevel())
	panel:SetTitle(ns.TITLE)
	return panel
end

local function ApplyPlain(frame, decor, kind)
	if kind.window then
		frame:SetBackdrop(nil)
		decor.panel = decor.panel or StandardPanel(frame)
		return
	end
	frame:SetBackdrop(TOOLTIP)
	frame:SetBackdropColor(0.09, 0.09, 0.19, 0.95)
	frame:SetBackdropBorderColor(1, 1, 1, 1)
end

local function ApplyArt(frame, decor, kind, theme)
	frame:SetBackdrop(FLAT)
	frame:SetBackdropColor(unpack(kind.back))
	local place = theme[decor.kind]
	local art = decor.art
	art:SetTexture(ns.MEDIA .. theme.art .. ".png")
	art:SetTexCoord(0, theme.crop, 0, 1)
	art:SetSize(place[1], place[1] / theme.aspect)
	art:ClearAllPoints()
	art:SetPoint("TOPLEFT", frame, "TOPLEFT", place[2], place[3])
	for corner, tex in pairs(decor.corners) do
		local c = CORNER_COORDS[corner]
		tex:SetTexture(ns.MEDIA .. theme.corner .. ".png")
		tex:SetSize(kind.corner, kind.corner)
		tex:SetTexCoord(c[1], c[2], c[3], c[4])
		tex:ClearAllPoints()
		tex:SetPoint(corner, frame, corner, c[5] * kind.offset, c[6] * kind.offset)
	end
	local border = theme[kind.border]
	frame:SetBackdropBorderColor(border[1], border[2], border[3], 1)
end

local function ApplyThemeTo(frame)
	local theme, decor = ns.Theme(), frame.pbDecor
	local kind = DECOR[decor.kind]
	local plain = theme.plain == true
	if plain then
		ApplyPlain(frame, decor, kind)
	else
		ApplyArt(frame, decor, kind, theme)
	end
	decor.art:SetShown(not plain)
	for _, tex in pairs(decor.corners) do
		tex:SetShown(not plain)
	end
	if decor.panel then
		decor.panel:SetShown(plain)
	end
	if decor.close then
		-- In the standard window, the size and place the game's own windows give it.
		decor.close:SetSize(plain and 28 or 24, plain and 28 or 24)
		decor.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", plain and 0 or -4, plain and 3 or -2)
	end
	if frame.glow then
		-- The glow behind a button's 40 px icon; the tooltip border is thicker, so there it's a little smaller.
		local size = plain and 44 or 48
		frame.glow:SetSize(size, size)
		frame.glow:SetPoint("LEFT", frame, "LEFT", (frame:GetHeight() - size) / 2, 0)
	end
	if decor.onTheme then
		decor.onTheme(plain)
	end
end

-- Gives a frame ("planner" or "card") the theme's look; it follows later theme changes. Windows also get their
-- close button. onTheme(plain), if given, runs after each change: plain is true for the theme without art.
function ns.Decorate(frame, kind, onTheme)
	local decor = { kind = kind, art = frame:CreateTexture(nil, "OVERLAY", nil, 6), corners = {}, onTheme = onTheme }
	for _, corner in ipairs({ "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
		decor.corners[corner] = frame:CreateTexture(nil, "OVERLAY", nil, 7)
	end
	if DECOR[kind].window then
		decor.close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	end
	frame.pbDecor = decor
	table.insert(decorated, frame)
	ApplyThemeTo(frame)
end

-- After the theme setting changes. The Buff card is a secure frame, so in combat this waits.
function ns.ApplyTheme()
	if InCombatLockdown() then
		themeAfterCombat = true
		return
	end
	themeAfterCombat = false
	for _, frame in ipairs(decorated) do
		ApplyThemeTo(frame)
	end
end

function ns.ApplyThemeAfterCombat()
	if themeAfterCombat then
		ns.ApplyTheme()
	end
end

-- Text ------------------------------------------------------------------------

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cfff2c94c" .. ns.TITLE .. "|r: " .. tostring(msg))
end

-- 75 -> "1:15", 4000 -> "1:06:40"
function ns.FormatTime(seconds)
	seconds = math.max(0, math.floor(seconds or 0))
	local h = math.floor(seconds / 3600)
	local m = math.floor((seconds % 3600) / 60)
	local s = seconds % 60
	if h > 0 then
		return string.format("%d:%02d:%02d", h, m, s)
	end
	return string.format("%d:%02d", m, s)
end

-- A name in its class colour, for UI text.
function ns.ClassColored(text, class)
	local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	if color and color.colorStr then
		return "|c" .. color.colorStr .. text .. "|r"
	end
	return text
end

-- Joins segments into chat lines that each start with prefix and stay within
-- maxLen bytes. A segment is never split unless it alone is too long.
function ns.SplitLines(prefix, segments, maxLen)
	local pieces = {}
	local room = maxLen - #prefix - 1
	for _, seg in ipairs(segments) do
		if #seg <= room then
			table.insert(pieces, seg)
		else
			local cur = ""
			for word in seg:gmatch("%S+") do
				if cur ~= "" and #cur + 1 + #word > room then
					table.insert(pieces, cur)
					cur = word
				else
					cur = (cur == "") and word or (cur .. " " .. word)
				end
			end
			if cur ~= "" then
				table.insert(pieces, cur)
			end
		end
	end

	local lines, cur = {}, nil
	for _, piece in ipairs(pieces) do
		if not cur then
			cur = prefix .. " " .. piece
		elseif #cur + 1 + #piece > maxLen then
			table.insert(lines, cur)
			cur = prefix .. " " .. piece
		else
			cur = cur .. " " .. piece
		end
	end
	if cur then
		table.insert(lines, cur)
	end
	return lines
end

-- "Warrior, Rogue and Paladin"
function ns.JoinList(items)
	local n = #items
	if n == 0 then
		return ""
	elseif n == 1 then
		return items[1]
	end
	return table.concat(items, ", ", 1, n - 1) .. " and " .. items[n]
end
