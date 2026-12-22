-- PallyBlessed: settings, in the addon's own window, in Esc > Options > AddOns and (when installed) as a OneForAll
-- settings page.

local ADDON, ns = ...

local Options = {}
ns.Options = Options

ns.DEFAULTS = {
	remindMinutes = 5,   -- the card pops up when one of your blessings has less than this left
	useGreater = true,   -- use Greater Blessings when two or more of a class need one
	alwaysGreater = false, -- with useGreater: a Greater Blessing even when only one of a class needs it
	flash = true,        -- the card flashes when it pops up
	cardScale = 100,     -- card size in percent
	lockCard = false,    -- stop the card from being dragged or resized
	minimap = true,      -- show the minimap button
	officersOnly = false, -- in raids, plans from the raid leader and assistants only (when I'm one of them)
	rebless = true,      -- in combat, a button offers your blessing on people brought back by a battle res
	theme = "ashbringer", -- the look of the planner and the Buff card (ns.THEMES)
	whispers = true,     -- group members can whisper "pb might" (wisdom, kings) to get that blessing
}

local LIMITS = {
	remindMinutes = { min = 1, max = 15, step = 1, format = "%d min" },
	cardScale = { min = 75, max = 150, step = 5, format = "%d %%" },
}

function Options:Changed()
	ns.ApplyTheme()
	ns.MinimapButton:Apply()
	ns.Card:ApplySettings()
	ns.Card:Refresh()
	ns.Rebless:Update()
	ns.Planner:RefreshAll()
	-- A change made elsewhere (/pb minimap, the OneForAll page) shows in the open settings window. A moment
	-- later, so a click in the window's own drop-down has finished first.
	if self.window and self.window:IsShown() then
		ns.Debounce("settingsWindow", 0.05, function()
			if self.window:IsShown() then
				self.refreshWindow()
			end
		end)
	end
end

function Options:Set(key, value)
	if key == "theme" and not ns.THEME_BY_KEY[value] then
		return
	end
	local limit = LIMITS[key]
	if limit then
		value = math.max(limit.min, math.min(limit.max, math.floor(value / limit.step + 0.5) * limit.step))
	end
	ns.db.settings[key] = value
	self:Changed()
	if key == "officersOnly" then
		ns.Plan:Restamp()
	end
end

-- Esc > Options > AddOns ---------------------------------------------------------

local TOGGLES = {
	{ key = "useGreater", label = "Use Greater Blessings",
		desc = "When two or more of a class need your blessing and you have a Symbol of Kings or Reagent Economy." },
	-- In the settings window and the Options page this sits beside "Use Greater Blessings", with its text as a tooltip.
	{ key = "alwaysGreater", label = "Greater Blessings even for one player", short = "Even for one player",
		beside = "useGreater",
		desc = "With Use Greater Blessings on, a Greater one even when just one of a class needs it. Longer with Permanence." },
	{ key = "flash", label = "Flash the Buff card", desc = "A short glow when the card pops up." },
	{ key = "lockCard", label = "Lock the Buff card in place",
		desc = "Stops the card from being dragged or resized by accident." },
	{ key = "rebless", label = "Rebless after a battle res",
		desc = "In combat, a button where the card sits blesses whoever is brought back. Healers first, right-click skips." },
	{ key = "officersOnly", label = "In raids, only the leader and assistants change the plan", general = true,
		desc = "When you lead or assist, every PallyBlessed in the raid takes plan changes only from the leader and assistants." },
	{ key = "whispers", label = "Take blessing requests by whisper", general = true,
		desc = "Group members whisper you \"pb might\", \"pb wisdom\" or \"pb kings\" to swap a blessing. They get a reply." },
	{ key = "minimap", label = "Show the minimap button", general = true,
		desc = "Left-click opens the planner, right-click these settings. Drag it around the minimap." },
}

local function Stepper(panel, anchor, key, label)
	local limit = LIMITS[key]
	local text = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	text:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -18)
	text:SetText(label)

	local minus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	minus:SetSize(26, 22)
	minus:SetPoint("LEFT", text, "LEFT", 300, 0)
	minus:SetText("-")

	local value = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	value:SetPoint("LEFT", minus, "RIGHT", 8, 0)
	value:SetWidth(60)

	local plus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	plus:SetSize(26, 22)
	plus:SetPoint("LEFT", value, "RIGHT", 8, 0)
	plus:SetText("+")

	local function Show()
		value:SetText(string.format(limit.format, ns.db.settings[key]))
	end
	minus:SetScript("OnClick", function()
		Options:Set(key, ns.db.settings[key] - limit.step)
		Show()
	end)
	plus:SetScript("OnClick", function()
		Options:Set(key, ns.db.settings[key] + limit.step)
		Show()
	end)
	return text, Show
end

-- The settings controls, built into a frame: the Options > AddOns page and the addon's own window get one each.
-- Returns the function that shows the current values, the last line, which ends the content, and the heading.
local function BuildPanel(panel)
	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText(ns.TITLE)

	local version = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 6, 1)
	version:SetText("v" .. ns.VERSION)

	local intro = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	intro:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
	intro:SetPoint("RIGHT", panel, "RIGHT", -24, 0)
	intro:SetJustifyH("LEFT")
	intro:SetText("Type |cffffd200/pb|r to open the planner. The Buff card pops up by itself out of combat when one of your blessings or your aura needs doing; click it to cast.")

	local checks = {}
	local anchor = intro
	local Refresh -- below; a click refreshes the page, so a toggle beside another greys out at once
	for i, opt in ipairs(TOGGLES) do
		local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
		if opt.beside then
			-- On the same row as the toggle it belongs to, its text as a tooltip, so the page doesn't grow.
			cb:SetPoint("LEFT", checks[opt.beside], "LEFT", 300, 0)
			if cb.SetMotionScriptsWhileDisabled then
				cb:SetMotionScriptsWhileDisabled(true)
			end
			cb:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:AddLine(opt.label, 1, 1, 1)
				GameTooltip:AddLine(opt.desc, 0.8, 0.8, 0.8, true)
				GameTooltip:Show()
			end)
			cb:SetScript("OnLeave", GameTooltip_Hide)
		elseif i == 1 then
			cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -2, -14)
		else
			cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -30, -4)
		end
		cb.Text:SetFontObject("GameFontNormal")
		cb.Text:SetText(opt.short or opt.label)
		cb:SetScript("OnClick", function(self)
			local checked = self:GetChecked() and true or false
			Options:Set(opt.key, checked)
			Refresh()
			PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		end)
		checks[opt.key] = cb
		if not opt.beside then
			local desc = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
			desc:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 30, 6)
			desc:SetPoint("RIGHT", panel, "RIGHT", -24, 0)
			desc:SetJustifyH("LEFT")
			desc:SetTextColor(0.75, 0.75, 0.75)
			desc:SetText(opt.desc)
			anchor = desc
		end
	end

	local spacer = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	spacer:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -28, 0)
	local remind, showRemind = Stepper(panel, spacer, "remindMinutes", "Remind me when a blessing has less than")
	local size, showSize = Stepper(panel, remind, "cardScale", "Buff card size")

	local look = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	look:SetPoint("TOPLEFT", size, "BOTTOMLEFT", 0, -22)
	look:SetText("Theme")
	local themes = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
	themes:SetWidth(180)
	themes:SetPoint("LEFT", look, "LEFT", 300, 0)
	themes:SetupMenu(function(_, root)
		local function IsSelected(key)
			return ns.Theme().key == key
		end
		local function SetSelected(key)
			Options:Set("theme", key)
		end
		for _, theme in ipairs(ns.THEMES) do
			root:CreateRadio(theme.name, IsSelected, SetSelected, theme.key)
		end
	end)

	local move = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	move:SetSize(160, 24)
	move:SetPoint("TOPLEFT", look, "BOTTOMLEFT", 0, -22)
	move:SetText("Move the Buff card")
	move:SetScript("OnClick", function()
		ns.Card:ShowForMoving()
	end)

	local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	open:SetSize(160, 24)
	open:SetPoint("LEFT", move, "RIGHT", 10, 0)
	open:SetText("Open the planner")
	open:SetScript("OnClick", function()
		-- From the addon's own window, the planner takes its place.
		if Options.window and panel:GetParent() == Options.window then
			Options.window:Hide()
		end
		ns.Planner:Toggle()
	end)

	local foot = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	foot:SetPoint("TOPLEFT", move, "BOTTOMLEFT", 0, -16)
	foot:SetPoint("RIGHT", panel, "RIGHT", -24, 0)
	foot:SetJustifyH("LEFT")
	foot:SetTextColor(0.75, 0.75, 0.75)
	foot:SetText("Slash commands: |cffffd200/pb|r planner, |cffffd200/pb card|r move the card, |cffffd200/pb reset|r reset positions, |cffffd200/pb options|r these settings, |cffffd200/pb minimap|r show or hide the minimap button.")

	function Refresh()
		for key, cb in pairs(checks) do
			cb:SetChecked(ns.db.settings[key])
		end
		-- A toggle that sits beside another one only counts while that one is on.
		for _, opt in ipairs(TOGGLES) do
			if opt.beside then
				local on = ns.db.settings[opt.beside] and true or false
				checks[opt.key]:SetEnabled(on)
				checks[opt.key].Text:SetFontObject(on and "GameFontNormal" or "GameFontDisable")
			end
		end
		showRemind()
		showSize()
		themes:GenerateMenu()
	end
	panel:SetScript("OnShow", Refresh)
	return Refresh, foot, title
end

-- The page in Esc > Options > AddOns, for people who look there.
function Options:Create()
	local panel = CreateFrame("Frame")
	panel.name = ns.TITLE
	local refresh = BuildPanel(panel)

	function panel.OnDefault()
		for key, value in pairs(ns.DEFAULTS) do
			ns.db.settings[key] = value
		end
		Options:Changed()
		refresh()
	end

	local category = Settings.RegisterCanvasLayoutCategory(panel, ns.TITLE)
	Settings.RegisterAddOnCategory(category)
	self.category = category
	self:RegisterOneForAll()
end

-- The addon's own settings window: what /pb options, the planner's Settings button and the minimap button open.
-- The game's Options window always brings up the game menu when it closes (it expects to be opened from there),
-- so the addon doesn't send people to it. Esc closes this one and you're straight back in the game.
local WINDOW_W = 600

local function PlaceWindow(w)
	w:ClearAllPoints()
	local pos = ns.db.settingsWindow
	if pos and pos.point then
		w:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
	else
		w:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	end
end

function Options:CreateWindow()
	if self.window then
		return self.window
	end
	local w = CreateFrame("Frame", "PallyBlessedSettings", UIParent, "BackdropTemplate")
	w:SetSize(WINDOW_W, 600)
	-- Above the planner and the OneForAll window, which can both open it.
	w:SetFrameStrata("DIALOG")
	w:SetClampedToScreen(true)
	w:SetMovable(true)
	w:EnableMouse(true)
	w:RegisterForDrag("LeftButton")
	w:SetScript("OnDragStart", w.StartMoving)
	w:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relPoint, x, y = self:GetPoint(1)
		ns.db.settingsWindow = { point = point, relPoint = relPoint, x = x, y = y }
	end)
	PlaceWindow(w)

	-- The title lands where the planner's does, clear of the theme's art.
	local panel = CreateFrame("Frame", nil, w)
	panel:SetPoint("TOPLEFT", w, "TOPLEFT", 16, -18)
	panel:SetPoint("RIGHT", w, "RIGHT", -16, 0)
	panel:SetHeight(560)
	local refresh, last, title = BuildPanel(panel)

	-- Same look as the planner window.
	ns.Decorate(w, "planner", function(plain)
		title:SetText(plain and "Settings" or ns.TITLE)
	end)

	-- The window fits its content once the texts have their size.
	local function Fit()
		local top, bottom = w:GetTop(), last:GetBottom()
		if top and bottom and top > bottom then
			w:SetHeight(top - bottom + 20)
		end
	end
	w:SetScript("OnShow", function()
		Fit()
		C_Timer.After(0, Fit)
	end)

	w:Hide()
	table.insert(UISpecialFrames, "PallyBlessedSettings")
	self.window, self.refreshWindow = w, refresh
	return w
end

function Options:Open()
	local w = self:CreateWindow()
	w:Show()
	w:Raise()
end

function Options:Toggle()
	local w = self:CreateWindow()
	if w:IsShown() then
		w:Hide()
	else
		self:Open()
	end
end

function Options:ResetPosition()
	ns.db.settingsWindow = nil
	if self.window then
		PlaceWindow(self.window)
	end
end

-- OneForAll settings page ----------------------------------------------------------

function Options:RegisterOneForAll()
	local api = ns.OFA or OneForAll_API
	if not (api and api.version and api.version >= 1) then
		return
	end
	local function Get(key)
		return function()
			return ns.db.settings[key]
		end
	end
	local function Set(key)
		return function(value)
			Options:Set(key, value)
		end
	end
	local rows = {
		{ type = "heading", text = "Buff card" },
	}
	for _, opt in ipairs(TOGGLES) do
		if not opt.general then
			table.insert(rows, { type = "toggle", label = opt.label, desc = opt.desc, get = Get(opt.key), set = Set(opt.key) })
		end
	end
	table.insert(rows, { type = "slider", label = "Remind me when less than", min = LIMITS.remindMinutes.min,
		max = LIMITS.remindMinutes.max, step = LIMITS.remindMinutes.step, format = LIMITS.remindMinutes.format,
		get = Get("remindMinutes"), set = Set("remindMinutes") })
	table.insert(rows, { type = "slider", label = "Buff card size", min = LIMITS.cardScale.min,
		max = LIMITS.cardScale.max, step = LIMITS.cardScale.step, format = LIMITS.cardScale.format,
		get = Get("cardScale"), set = Set("cardScale") })
	table.insert(rows, { type = "button", label = "Move the Buff card", text = "Show card", onClick = function()
		ns.Card:ShowForMoving()
	end })
	table.insert(rows, { type = "heading", text = "General" })
	local themeValues = {}
	for _, theme in ipairs(ns.THEMES) do
		table.insert(themeValues, { theme.key, theme.name })
	end
	table.insert(rows, { type = "dropdown", label = "Theme", desc = "The look of the planner and the Buff card.",
		values = themeValues, get = function()
			return ns.Theme().key
		end, set = Set("theme") })
	for _, opt in ipairs(TOGGLES) do
		if opt.general then
			table.insert(rows, { type = "toggle", label = opt.label, desc = opt.desc, get = Get(opt.key), set = Set(opt.key) })
		end
	end
	table.insert(rows, { type = "button", label = "Planner in its own window", text = "Open", onClick = function()
		ns.Planner:Toggle()
	end })
	local ok, err = api.RegisterPanel({
		addon = ns.TITLE,
		key = "pallyblessed_settings",
		-- Short, so it fits OneForAll's plugin list; the addon's name shows under it there.
		label = "PB Settings",
		desc = "Settings for the Buff card and its reminders.",
		icon = "Interface\\Icons\\INV_Misc_Gear_01",
		settings = rows,
	})
	if not ok then
		ns.Print("couldn't add the OneForAll settings page: " .. tostring(err))
	end
end
