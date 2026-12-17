-- PallyBlessed: a page in OneForAll's plugins tab, through OneForAll's documented API.
-- Only the planner goes there: OneForAll's window is not secure, so the Buff card stays separate.

local ADDON, ns = ...

local api = OneForAll_API
if not (api and api.version and api.version >= 1) then
	return
end
ns.OFA = api

local ok, err = api.RegisterPanel({
	addon = ns.TITLE,
	key = "pallyblessed_planner",
	label = ns.TITLE,
	desc = "Plan, post and check paladin blessings, auras and judgements.",
	icon = "Interface\\Icons\\Spell_Magic_GreaterBlessingofKings",
	create = function(panel)
		ns.Planner:Create(panel)
	end,
})
if not ok then
	ns.Print("couldn't add the OneForAll page: " .. tostring(err))
end
