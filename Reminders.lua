local _, ns = ...
local CMP = ns.CMP

-- Remind When Missing: buffs you want on you, shown when they aren't, out of combat.
--
-- The list (spell IDs) is a Tracked Buffs setting: "reminders". Add to it by right-clicking
-- a buff in Tracked Buffs, or with the + tile under "Remind When Missing" in the Tracked
-- Buffs section of Cooldown Settings (any buff, also ones you don't track).
--
-- A missing buff shows:
--  * in Tracked Buffs, when its icon shows there anyway (Tracked Buffs set to show inactive
--    buffs): that icon, grayed, with a red border;
--  * else in the reminders row above Tracked Buffs: our own icon, same look, red border.
-- Optionally the red border pulses.
--
-- Only out of combat and while you're alive: in combat the game hides buffs from add-ons.
-- Any source counts (a Fortitude from another priest), and for Blizzard's tracked buffs
-- also the spells it links to the buff.
--
-- Taint: Blizzard's icons only get our border (our own frame) and a gray icon texture, the
-- same things the square style already changes. The row and its icons are our own frames.

local Reminders = {}
CMP.Reminders = Reminders

Reminders.COLOR = { r = 0.90, g = 0.15, b = 0.15, a = 1 }

local function Plain(value)
	return not CMP.IsSecret(value) and value ~= nil -- secret check first
end

local function Try(fn, ...)
	if type(fn) ~= "function" then
		return false
	end
	return pcall(fn, ...)
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

function Reminders:List()
	local list = CMP:Get("BuffIcon", "reminders")
	return type(list) == "table" and list or {}
end

function Reminders:Has(spellID)
	for _, id in ipairs(self:List()) do
		if id == spellID then
			return true
		end
	end
	return false
end

local function Save(list)
	CMP:Set("BuffIcon", "reminders", #list > 0 and list or nil)
	if CMP.CustomSettings then
		CMP.CustomSettings:Refresh()
	end
	Reminders:Update()
end

Reminders.MAX = 50 -- what a shared setup keeps (Share.lua)

-- False if it's already there (or the list is full).
function Reminders:Add(spellID)
	if type(spellID) ~= "number" or self:Has(spellID) then
		return false
	end
	if #self:List() >= self.MAX then
		CMP:Print(("Remind When Missing holds up to %d buffs."):format(self.MAX))
		return false
	end
	local list = CMP.Copy(self:List())
	table.insert(list, spellID)
	Save(list)
	return true
end

function Reminders:Remove(spellID)
	local list = {}
	for _, id in ipairs(self:List()) do
		if id ~= spellID then
			list[#list + 1] = id
		end
	end
	Save(list)
end

function Reminders:Toggle(spellID)
	if self:Has(spellID) then
		self:Remove(spellID)
	else
		self:Add(spellID)
	end
end

---------------------------------------------------------------------------
-- What's missing
---------------------------------------------------------------------------

-- Missing buffs can be told now (out of combat, alive). PLAYER_REGEN_DISABLED comes just
-- before combat lockdown starts, so combat is also tracked from the events.
local inCombat = false

local function CanRemind()
	if inCombat or InCombatLockdown() then
		return false
	end
	if EditModeManagerFrame and EditModeManagerFrame:IsShown() then
		return false -- Edit Mode shows every tracked buff anyway
	end
	local ok, dead = Try(UnitIsDeadOrGhost, "player")
	return not (ok and Plain(dead) and dead == true)
end

local function ItemSpells(item, spellID)
	local ids = { spellID }
	local ok, info = pcall(item.GetCooldownInfo, item)
	if not ok or type(info) ~= "table" then
		return ids
	end
	local function Add(id)
		if Plain(id) and type(id) == "number" then
			ids[#ids + 1] = id
		end
	end
	Add(info.overrideSpellID)
	Add(info.linkedSpellID)
	if Plain(info.linkedSpellIDs) and type(info.linkedSpellIDs) == "table" then
		for _, id in ipairs(info.linkedSpellIDs) do
			Add(id)
		end
	end
	return ids
end

Reminders.ItemSpells = ItemSpells

-- Each rank of a spell has its own ID (Divine Spirit rank 1 and rank 4), and the group
-- version is the same buff on you (Prayer of Spirit). So buffs also match by name: a
-- reminder's own name, and the other one of its pair.
local PAIRS = {
	{ 1243, 21562 }, -- Power Word: Fortitude, Prayer of Fortitude
	{ 14752, 27681 }, -- Divine Spirit, Prayer of Spirit
	{ 976, 27683 }, -- Shadow Protection, Prayer of Shadow Protection
	{ 1459, 23028 }, -- Arcane Intellect, Arcane Brilliance
	{ 1126, 21849 }, -- Mark of the Wild, Gift of the Wild
	{ 19740, 25782 }, -- Blessing of Might, Greater Blessing of Might
	{ 19742, 25894 }, -- Blessing of Wisdom, Greater Blessing of Wisdom
	{ 20217, 25898 }, -- Blessing of Kings, Greater Blessing of Kings
	{ 1038, 25895 }, -- Blessing of Salvation, Greater Blessing of Salvation
	{ 19977, 25890 }, -- Blessing of Light, Greater Blessing of Light
	{ 20911, 25899 }, -- Blessing of Sanctuary, Greater Blessing of Sanctuary
}

local function SpellName(id)
	local ok, name = Try(C_Spell and C_Spell.GetSpellName, id)
	return ok and Plain(name) and type(name) == "string" and name ~= "" and name or nil
end

-- name -> the other name of its pair (names are the game's, in its language)
local partner, complete
local function Partner(name)
	if not complete then
		-- (again later if a name wasn't known yet)
		partner, complete = {}, true
		for _, pair in ipairs(PAIRS) do
			local a, b = SpellName(pair[1]), SpellName(pair[2])
			if a and b then
				partner[a], partner[b] = b, a
			else
				complete = false
			end
		end
	end
	return partner[name]
end

-- The names a buff of these spells can have on you.
local function BuffNames(ids)
	local names = {}
	for _, id in ipairs(ids) do
		local name = SpellName(id)
		if name then
			names[name] = true
			local other = Partner(name)
			if other then
				names[other] = true
			end
		end
	end
	return names
end
Reminders.BuffNames = BuffNames

-- The reminder (its ID in the list) for a Blizzard icon, by any of the icon's spells; or nil.
-- All reminders for it (a buff added by its base and its override ID has two), in list
-- order: the second result.
function Reminders:ForItem(item)
	local list = self:List()
	if #list == 0 then
		return nil, {}
	end
	local spellID = CMP:GetItemSpellID(item)
	if not spellID then
		return nil, {}
	end
	local ids = {}
	for _, id in ipairs(ItemSpells(item, spellID)) do
		ids[id] = true
	end
	local names = BuffNames(ItemSpells(item, spellID))
	local found = {}
	for _, id in ipairs(list) do
		if ids[id] or names[SpellName(id) or false] then
			found[#found + 1] = id
		end
	end
	return found[1], found
end

function Reminders:RemoveAll(ids)
	local drop = {}
	for _, id in ipairs(ids) do
		drop[id] = true
	end
	local list = {}
	for _, id in ipairs(self:List()) do
		if not drop[id] then
			list[#list + 1] = id
		end
	end
	Save(list)
end


-- One of these buffs is on you, from anyone, any rank. The lookup by spell ID may miss some
-- auras, so your auras are also searched one by one.
local function OnPlayer(ids)
	local wanted = {}
	local names = BuffNames(ids)
	for _, id in ipairs(ids) do
		wanted[id] = true
		local ok, aura = Try(C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID, id)
		if ok and (CMP.IsSecret(aura) or aura ~= nil) then
			return true
		end
	end
	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		for _, filter in ipairs({ "HELPFUL", "HARMFUL" }) do
			for index = 1, 255 do
				local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, "player", index, filter)
				if not ok or data == nil or CMP.IsSecret(data) or type(data) ~= "table" then
					break
				end
				local id, name = data.spellId, data.name
				if Plain(id) and wanted[id] then
					return true
				end
				if Plain(name) and type(name) == "string" and names[name] then
					return true
				end
			end
		end
	end
	return false
end

local function Shown(frame)
	local ok, shown = pcall(frame.IsShown, frame)
	return ok and Plain(shown) and shown == true
end

-- icon (Blizzard's or ours) -> spellID it's marked missing for. Blizzard reuses its icons
-- for other spells: a mark only counts while the icon still shows that spell.
local marks = setmetatable({}, { __mode = "k" })

function Reminders:IsMissing(item)
	local spellID = marks[item]
	return spellID ~= nil and CMP:GetItemSpellID(item) == spellID
end

function Reminders:Pulses()
	return CMP:Get("BuffIcon", "reminderPulse") == true
end

---------------------------------------------------------------------------
-- The row above Tracked Buffs
---------------------------------------------------------------------------

local row
local icons = {} -- our reminder icons (reused)

local function Row(info)
	if not row then
		row = CreateFrame("Frame", nil, UIParent)
		row:SetSize(1, 1)
		row:Hide()
		Reminders.row = row
	end
	return row
end

-- The row and its icons, placed like Tracked Buffs' own: same size, gaps and look.
function Reminders:LayoutRow(info, shown)
	local frame = Row(info)
	local viewer = info.frame
	if #shown == 0 or not viewer then
		frame:Hide()
		return
	end
	local okScale, viewerScale = pcall(viewer.GetEffectiveScale, viewer)
	if not okScale or not Plain(viewerScale) or viewerScale <= 0 then
		frame:Hide()
		return
	end
	frame:SetScale(viewerScale / UIParent:GetEffectiveScale())
	frame:SetFrameStrata(viewer:GetFrameStrata())
	for _, icon in ipairs(shown) do
		CMP.Safe(CMP.Custom.StyleIcon, CMP.Custom, info, icon)
	end
	local first = shown[1]
	local scale = first:GetScale()
	local width, height = first:GetWidth() * scale, first:GetHeight() * scale
	local edge = CMP.Layout:IconEdgeUnits(info) * scale
	-- gaps between icon frames, as Layout places them (the art's transparent edge included)
	local gap, lineGap = CMP.Layout:Gaps(info, false, scale, edge)
	-- the row's frame sits on the visible icons
	local total = #shown * width + (#shown - 1) * gap - 2 * edge
	frame:SetSize(math.max(total, 1), math.max(height - 2 * edge, 1))
	for i, icon in ipairs(shown) do
		local x = (i - 1) * (width + gap) - edge
		icon:ClearAllPoints()
		icon:SetPoint("TOPLEFT", frame, "TOPLEFT", CMP.Snap(x, frame) / scale, CMP.Snap(edge, frame) / scale)
	end
	-- above the visible icons of Tracked Buffs, one row gap away
	local inset = CMP.Layout:VisibleInset(info) / frame:GetScale()
	frame:ClearAllPoints()
	frame:SetPoint("BOTTOM", viewer, "TOP", 0, CMP.Snap(lineGap + 2 * edge - inset, frame))
	frame:Show()
end

---------------------------------------------------------------------------
-- Update
---------------------------------------------------------------------------

function Reminders:Update()
	local info = CMP.byKey.BuffIcon
	if not info or not info.frame then
		return
	end
	local list = self:List()
	local newMarks = {}
	local inRow = {} -- { spellID, icon }
	if #list > 0 and CanRemind() then
		local items, customs = {}, {}
		-- by each spell of the tracked buff (its base spell, override and linked buffs), so a
		-- reminder added by any of them finds it
		for item in pairs(CMP.Layout:Items(info.frame)) do
			local spellID = item.layoutIndex and item:GetParent() == info.frame and CMP:GetItemSpellID(item)
			if spellID then
				local ids = ItemSpells(item, spellID)
				for _, id in ipairs(ids) do
					items[id] = items[id] or item
				end
				-- and by name: a reminder of another rank (or the group version) finds it
				for name in pairs(BuffNames(ids)) do
					items[name] = items[name] or item
				end
			end
		end
		for _, frame in ipairs(CMP.Custom:Frames(info)) do
			if frame.entry and frame.entry.kind == "aura" then
				customs[frame.entry.id] = frame
			end
		end
		for _, spellID in ipairs(list) do
			local item, custom = items[spellID] or items[SpellName(spellID) or false], customs[spellID]
			local ids = { spellID }
			if item then
				ids = ItemSpells(item, CMP:GetItemSpellID(item))
				ids[#ids + 1] = spellID
			end
			if not OnPlayer(ids) then
				if item and Shown(item) then
					newMarks[item] = CMP:GetItemSpellID(item)
				elseif custom and Shown(custom) then
					newMarks[custom] = spellID
				else
					local okInfo, cooldownInfo = false, nil
					if item then
						okInfo, cooldownInfo = pcall(item.GetCooldownInfo, item)
					end
					local override = okInfo and type(cooldownInfo) == "table" and cooldownInfo.overrideSpellID
					inRow[#inRow + 1] = { spellID = spellID, icon = Plain(override) and override or nil }
				end
			end
		end
	end

	-- our row icons
	local shown = {}
	for i, wanted in ipairs(inRow) do
		local icon = icons[i]
		if not icon then
			icon = CMP.Custom.CreateIcon({ key = "BuffIcon", frame = Row(info), buffs = true })
			icon:SetParent(Row(info))
			icons[i] = icon
		end
		icon.entry = { kind = "aura", id = wanted.spellID }
		icon.cooldownInfo = { spellID = wanted.spellID, isCustom = true }
		icon.auraState = nil
		icon.isReminder = true
		icon.Icon:SetTexture(CMP.Custom:Texture({ kind = "spell", id = wanted.icon or wanted.spellID }))
		icon.Icon:SetDesaturated(true)
		icon.Cooldown:Clear()
		icon.countText:SetText("")
		icon:Show()
		newMarks[icon] = wanted.spellID
		shown[#shown + 1] = icon
	end
	for i = #inRow + 1, #icons do
		icons[i]:Hide()
		icons[i].entry = nil
	end

	-- marks: restyle what changed
	local changed = {}
	for frame, spellID in pairs(marks) do
		if newMarks[frame] ~= spellID then
			changed[frame] = true
		end
	end
	for frame, spellID in pairs(newMarks) do
		if marks[frame] ~= spellID then
			changed[frame] = true
		end
	end
	wipe(marks)
	for frame, spellID in pairs(newMarks) do
		marks[frame] = spellID
	end
	for frame in pairs(changed) do
		if not frame.isReminder then
			CMP.Safe(CMP.Skin.ApplyItem, CMP.Skin, info, frame)
		end
	end
	CMP.Safe(self.LayoutRow, self, info, shown)
end

-- Bursts of aura events: once, next frame.
function Reminders:Queue()
	if self.pending then
		return
	end
	self.pending = true
	C_Timer.After(0, function()
		self.pending = false
		CMP.Safe(self.Update, self)
	end)
end

local EVENTS = {
	"PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
	"PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "COOLDOWN_VIEWER_SPELL_OVERRIDE_UPDATED",
	"UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "EDIT_MODE_LAYOUTS_UPDATED",
}

function Reminders:Start()
	if self.events then
		return
	end
	self.events = CreateFrame("Frame")
	for _, event in ipairs(EVENTS) do
		pcall(self.events.RegisterEvent, self.events, event)
	end
	pcall(self.events.RegisterUnitEvent, self.events, "UNIT_AURA", "player")
	-- Edit Mode on / off, Tracked Buffs rescaled
	local editMode = EditModeManagerFrame
	if editMode and editMode.HookScript then
		editMode:HookScript("OnShow", function() self:Queue() end)
		editMode:HookScript("OnHide", function() self:Queue() end)
	end
	local info = CMP.byKey.BuffIcon
	if info and info.frame then
		CMP.HookMethod(info.frame, "SetScale", function() self:Queue() end)
	end
	self.events:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
			inCombat = event == "PLAYER_REGEN_DISABLED"
		end
		if event == "PLAYER_REGEN_DISABLED" then
			-- combat: step back at once, before anything can lock our frames
			CMP.Safe(self.Update, self)
		else
			self:Queue()
		end
	end)
	self:Update()
end
