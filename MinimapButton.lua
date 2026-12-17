-- PallyBlessed: the minimap button. Left-click opens the planner, right-click the settings, drag it
-- around the edge of the minimap. Turned on and off in the settings or with "/pb minimap".

local ADDON, ns = ...

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local DEFAULT_ANGLE = 200   -- degrees, counter-clockwise from the right: a little below the left edge
local EDGE = 5              -- how far outside the minimap's edge the button sits

-- Puts the button at `angle` degrees around the minimap (round, or square when a minimap addon says so).
local function Place(b, angle)
	local rad = math.rad(angle)
	local x, y = math.cos(rad), math.sin(rad)
	local w = Minimap:GetWidth() / 2 + EDGE
	local h = Minimap:GetHeight() / 2 + EDGE
	local shape = _G.GetMinimapShape and _G.GetMinimapShape() or "ROUND"
	if shape == "SQUARE" then
		local d = math.max(math.abs(x), math.abs(y))
		x, y = x / d, y / d
	end
	b:ClearAllPoints()
	b:SetPoint("CENTER", Minimap, "CENTER", x * w, y * h)
end

local function Angle()
	return ns.db.minimapAngle or DEFAULT_ANGLE
end

-- While dragging: follow the cursor around the minimap.
local function Follow(b)
	local mx, my = Minimap:GetCenter()
	local scale = Minimap:GetEffectiveScale()
	local cx, cy = GetCursorPosition()
	cx, cy = cx / scale, cy / scale
	ns.db.minimapAngle = math.deg(math.atan2(cy - my, cx - mx)) % 360
	Place(b, ns.db.minimapAngle)
end

function MinimapButton:Create()
	if self.button or not Minimap then
		return
	end
	local b = CreateFrame("Button", "PallyBlessedMinimapButton", Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	-- The usual round minimap button: dark disc, spell icon, gold tracking ring.
	local modern = WOW_PROJECT_ID == WOW_PROJECT_MAINLINE
	local background = b:CreateTexture(nil, "BACKGROUND")
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(ns.BlessIcon("K", true))
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
	if modern then
		background:SetSize(24, 24)
		background:SetPoint("CENTER", b, "CENTER", 0, 0)
		icon:SetSize(18, 18)
		icon:SetPoint("CENTER", b, "CENTER", 0, 0)
		border:SetSize(50, 50)
	else
		background:SetSize(20, 20)
		background:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -5)
		icon:SetSize(17, 17)
		icon:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -6)
		border:SetSize(53, 53)
	end

	b:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			ns.Options:Toggle()
		else
			ns.Planner:Toggle()
		end
	end)
	b:SetScript("OnDragStart", function(self)
		-- A minimap button collector may have moved the button into its own bar; leave it there.
		if self:GetParent() ~= Minimap then
			return
		end
		GameTooltip_Hide()
		self:SetScript("OnUpdate", Follow)
	end)
	b:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(ns.TITLE, 0.95, 0.79, 0.30)
		GameTooltip:AddLine("Left-click: open the planner", 1, 1, 1)
		GameTooltip:AddLine("Right-click: settings", 1, 1, 1)
		GameTooltip:AddLine("Drag: move around the minimap", 0.7, 0.7, 0.7)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)

	self.button = b
	Place(b, Angle())
	self:Apply()
end

-- Shows or hides the button to match the setting.
function MinimapButton:Apply()
	local b = self.button
	if not b then
		return
	end
	b:SetShown(ns.db.settings.minimap and true or false)
end
