-- PallyBlessed: start-up, game events and slash commands.

local ADDON, ns = ...

local frame = CreateFrame("Frame")
local wasGrouped = false

-- A saved plan outlives a reload or a quick relog, but not a longer break or leaving the group.
local PLAN_KEEP_SECONDS = 30 * 60
-- After login, how long to give the group to load before deciding it's gone.
local GROUP_CHECK_SECONDS = 10

local function InitDB()
	PallyBlessedDB = PallyBlessedDB or {}
	local db = PallyBlessedDB
	db.settings = db.settings or {}
	for key, value in pairs(ns.DEFAULTS) do
		if db.settings[key] == nil then
			db.settings[key] = value
		end
	end
	-- Plans are only ever made on request. Drop a plan a test version made by itself at login.
	if db.plan and not db.plan.shared then
		db.plan = nil
	end
	ns.db = db
end

-- At login: drop a plan left from a session that ended more than PLAN_KEEP_SECONDS ago. A plan saved
-- by an older version has no logout time and counts as old.
local function ForgetOldPlan()
	local db = ns.db
	if not db.plan then
		return
	end
	local away = db.lastSeen and (GetServerTime() - db.lastSeen)
	if not away or away > PLAN_KEEP_SECONDS then
		db.plan = nil
	end
end

-- At login: if we logged out in a group and are no longer in one (say the raid broke up meanwhile),
-- the plan goes, the same as leaving the group while online.
local function ForgetPlanIfGroupGone()
	if not ns.db.groupedAtLogout then
		return
	end
	C_Timer.After(GROUP_CHECK_SECONDS, function()
		if ns.db.plan and not IsInGroup() then
			ns.Plan:Clear()
		end
	end)
end

local function FullUpdate()
	ns.Roster:Update()
	ns.Scan:Full()
	ns.Card:Refresh()
end

-- Listeners between the addon's own parts ----------------------------------------

local function UpdateRebless()
	ns.Debounce("rebless", 0.5, function()
		ns.Rebless:Update()
	end)
end
ns.On("ROSTER", UpdateRebless)
ns.On("PLAN", UpdateRebless)
ns.On("SCAN", UpdateRebless)

ns.On("ROSTER", function()
	local grouped = IsInGroup()
	if grouped and not wasGrouped then
		-- Just joined a group: say hello and ask whether someone already has a plan.
		ns.Comm:Hello()
		ns.Comm:Ask()
	elseif wasGrouped and not grouped then
		-- Just left the group: its plan goes with it.
		ns.Plan:Clear()
	end
	wasGrouped = grouped
	ns.Scan:Full()
	ns.Planner:RefreshAll()
	ns.Card:Refresh()
end)

ns.On("PLAN", function(source)
	if source == "edit" or source == "auto" then
		ns.Debounce("send-plan", 1.5, function()
			ns.Comm:SendPlan()
		end)
	end
	ns.Planner:RefreshAll()
	ns.Card:Refresh()
end)

ns.On("SCAN", function()
	ns.Debounce("planner-scan", 0.2, function()
		ns.Planner:RefreshAll()
	end)
	ns.Card:Refresh()
end)

ns.On("HELLO", function()
	ns.Planner:RefreshAll()
end)

-- Game events -----------------------------------------------------------------------

local handlers = {}

function handlers.ADDON_LOADED(name)
	if name ~= ADDON then
		return
	end
	frame:UnregisterEvent("ADDON_LOADED")
	InitDB()
	ns.Comm:Register()
	ns.Options:Create()
	ns.Card:Create()
	ns.Rebless:Create()
end

function handlers.PLAYER_LOGIN()
	wasGrouped = false
	ForgetOldPlan()
	ForgetPlanIfGroupGone()
	ns.MinimapButton:Create()
	FullUpdate()
	DEFAULT_CHAT_FRAME:AddMessage("|cfff2c94c" .. ns.CHAT_TAG .. "|r v" .. ns.VERSION
		.. " by tovox. Type |cffffd200/pb|r to start.")
	-- One heartbeat: the card re-checks range every second, a full buff read every 5 seconds.
	local tick = 0
	C_Timer.NewTicker(1, function()
		if InCombatLockdown() then
			return
		end
		tick = tick + 1
		if tick % 5 == 0 then
			ns.Scan:Full()
		else
			ns.Card:Refresh()
		end
	end)
end

function handlers.PLAYER_ENTERING_WORLD()
	FullUpdate()
end

-- Fires on logout and on /reload, just before the saved variables are written.
function handlers.PLAYER_LOGOUT()
	ns.db.lastSeen = GetServerTime()
	ns.db.groupedAtLogout = IsInGroup() or nil
end

-- A new raid leader can change who may edit a locked plan.
function handlers.PARTY_LEADER_CHANGED()
	ns.Debounce("leader", 0.5, function()
		ns.Planner:RefreshAll()
	end)
end

function handlers.GROUP_ROSTER_UPDATE()
	ns.Debounce("roster", 0.5, function()
		ns.Roster:Update()
	end)
end

-- Someone picked a role (Auto Plan treats a tanking paladin differently).
handlers.PLAYER_ROLES_ASSIGNED = handlers.GROUP_ROSTER_UPDATE

function handlers.PLAYER_REGEN_DISABLED()
	ns.Card:OnCombatStart()
end

function handlers.PLAYER_REGEN_ENABLED()
	if ns.Card.createAfterCombat then
		ns.Card.createAfterCombat = false
		ns.Card:Create()
	end
	if ns.Rebless.createAfterCombat then
		ns.Rebless.createAfterCombat = false
		ns.Rebless:Create()
	end
	if ns.Roster.dirty then
		ns.Roster:Update()
	end
	ns.ApplyThemeAfterCombat()
	ns.Comm:Flush()
	ns.Requests:Flush()
	ns.Scan:Full()
	ns.Card:Refresh()
	ns.Rebless:Update()
	ns.Planner:RefreshAll()
end

-- I died, released, or came back: the card goes away at once, or shows what I need again. Releasing also fires
-- PLAYER_ALIVE, while I'm still a ghost; the card checks for that itself.
function handlers.PLAYER_DEAD()
	ns.Card:Refresh()
end

function handlers.PLAYER_ALIVE()
	ns.Scan:Full()
	ns.Card:Refresh()
end
handlers.PLAYER_UNGHOST = handlers.PLAYER_ALIVE

function handlers.ADDON_RESTRICTION_STATE_CHANGED()
	ns.Debounce("restriction", 1, function()
		ns.Comm:Flush()
		ns.Requests:Flush()
		ns.Scan:Full()
		ns.Planner:RefreshAll()
	end)
end

-- If the game blocks a call it blames on PallyBlessed, keep a record of which call, when and where
-- (the last 5, in the saved variables) and say so in chat once per call per session, so it can be
-- reported. The game's own popup names the addon but not the call.
local blockedSaid = {}
local function OnBlocked(kind, addon, fn)
	if ns.IsSecret(addon) or addon ~= ADDON then
		return
	end
	fn = ns.IsSecret(fn) and "?" or tostring(fn)
	local list = ns.db.blocked or {}
	table.insert(list, 1, {
		fn = fn,
		kind = kind,
		at = date("%Y-%m-%d %H:%M:%S"),
		zone = GetRealZoneText(),
		restrictions = table.concat(ns.ActiveRestrictions(), ", "),
	})
	list[6] = nil
	ns.db.blocked = list
	if not blockedSaid[fn] then
		blockedSaid[fn] = true
		ns.Print(("the game blocked %s. Please report this on the addon's page, with what you were doing."):format(fn))
	end
end

function handlers.ADDON_ACTION_FORBIDDEN(addon, fn)
	OnBlocked("forbidden", addon, fn)
end

function handlers.ADDON_ACTION_BLOCKED(addon, fn)
	OnBlocked("blocked", addon, fn)
end

function handlers.UNIT_AURA(unit)
	if ns.IsSecret(unit) or type(unit) ~= "string" then
		return
	end
	if unit == "player" or unit:match("^party%d$") or unit:match("^raid%d+$") then
		ns.Scan:Dirty(unit)
	end
end

function handlers.CHAT_MSG_ADDON(prefix, text, channel, sender)
	ns.Comm:OnMessage(prefix, text, channel, sender)
end

function handlers.CHAT_MSG_WHISPER(text, _, _, _, _, _, _, _, _, _, _, guid)
	ns.Requests:OnWhisper(text, guid)
end

local function SpellsChanged()
	ns.Roster:InvalidateCaps()
	ns.Debounce("spells", 2, function()
		ns.Comm:Hello()
		ns.Card:Refresh()
		ns.Planner:RefreshAll()
	end)
end
handlers.SPELLS_CHANGED = SpellsChanged
handlers.PLAYER_LEVEL_UP = SpellsChanged

function handlers.BAG_UPDATE_DELAYED()
	ns.Debounce("bags", 0.5, function()
		ns.Card:Refresh()
	end)
	-- Symbols of Kings decide whether Rebless can use a Greater Blessing ("Even for one player").
	UpdateRebless()
end

for event in pairs(handlers) do
	frame:RegisterEvent(event)
end
frame:SetScript("OnEvent", function(_, event, ...)
	-- Nothing but our own ADDON_LOADED may run before the saved variables are ready.
	if not ns.db and event ~= "ADDON_LOADED" then
		return
	end
	handlers[event](...)
end)

-- Slash commands ----------------------------------------------------------------------

SLASH_PALLYBLESSED1 = "/pallyblessed"
SLASH_PALLYBLESSED2 = "/pb"
SlashCmdList["PALLYBLESSED"] = function(msg)
	msg = strtrim(msg or ""):lower()
	if msg == "card" then
		ns.Card:ShowForMoving()
	elseif msg == "reset" then
		ns.Card:ResetPosition()
		ns.Planner:Reset()
		ns.Options:ResetPosition()
		ns.Print("the Buff card, the planner and the settings window are back in their default places.")
	elseif msg == "options" or msg == "settings" then
		ns.Options:Toggle()
	elseif msg == "check" or msg:sub(1, 6) == "check " then
		ns.Scan:Check(strtrim(msg:sub(7)))
	elseif msg == "minimap" then
		ns.Options:Set("minimap", not ns.db.settings.minimap)
		ns.Print(ns.db.settings.minimap and "the minimap button is shown." or "the minimap button is hidden. |cffffd200/pb minimap|r brings it back.")
	elseif msg == "help" then
		ns.Print("/pb opens the planner, /pb card shows the Buff card so you can move it, /pb reset puts the card and window back, /pb options opens the settings, /pb minimap shows or hides the minimap button, /pb check shows what PallyBlessed sees on your target.")
	else
		ns.Planner:Toggle()
	end
end
