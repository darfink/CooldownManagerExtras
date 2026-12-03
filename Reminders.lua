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
-- The row is an Edit Mode frame of its own ("Missing Buffs", LibEditMode): by default it
-- sits above Tracked Buffs. Drag it next to another frame to attach it there (the same drop
-- zones as our other frames), or anywhere to place it freely. In Edit Mode it shows every
-- reminder, so there is something to drag. Its placement is stored with Tracked Buffs'
-- settings (reminderAttach, reminderSide, ...), so layouts, profiles and sharing keep it.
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

local function Editing()
	return EditModeManagerFrame ~= nil and EditModeManagerFrame:IsShown() == true
end

local function CanRemind()
	if inCombat or InCombatLockdown() then
		return false
	end
	if Editing() then
		return false -- Edit Mode shows every tracked buff anyway (the row shows a preview)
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

-- Usable now: a reminder for a spell of yours you can't cast now (Shadowform after a
-- respec or in your other talent group) is grayed and quiet, like Blizzard's unlearned
-- spells. Buffs others give you (Fortitude on a warrior) always count. Told apart by:
--  * known now (IsPlayerSpell, ...): usable;
--  * Blizzard's Cooldown Manager lists it for you, not learned: not usable;
--  * this character knew it before (remembered per character): not usable;
--  * else it's someone else's buff: usable.
local function SpellKnown(spellID)
	local checks = { n = 3, C_SpellBook and C_SpellBook.IsSpellKnown, IsPlayerSpell, IsSpellKnown }
	local any = false
	for i = 1, checks.n do
		local check = checks[i]
		if type(check) == "function" then
			any = true
			local ok, known = pcall(check, spellID)
			if ok and Plain(known) and known == true then
				return true
			end
		end
	end
	return not any -- no way to ask: assume known
end

-- spellID -> isKnown, for the spells Blizzard's Cooldown Manager lists for you (all
-- categories, unlearned too). Rebuilt when your spells change.
local listed
local function Listed()
	if listed then
		return listed
	end
	listed = {}
	local api = C_CooldownViewer
	if not (api and api.GetCooldownViewerCategorySet and api.GetCooldownViewerCooldownInfo) then
		return listed
	end
	local categories = {}
	if Enum and Enum.CooldownViewerCategory then
		for _, category in pairs(Enum.CooldownViewerCategory) do
			if type(category) == "number" and category >= 0 then
				categories[#categories + 1] = category
			end
		end
	end
	local found = false
	for _, category in ipairs(categories) do
		local ok, ids = pcall(api.GetCooldownViewerCategorySet, category, true)
		if ok and Plain(ids) and type(ids) == "table" then
			for _, cooldownID in ipairs(ids) do
				local okInfo, info = pcall(api.GetCooldownViewerCooldownInfo, cooldownID)
				if okInfo and Plain(info) and type(info) == "table" and Plain(info.isKnown) then
					local function Note(id)
						if Plain(id) and type(id) == "number" then
							listed[id] = listed[id] or info.isKnown == true
						end
					end
					Note(info.spellID)
					Note(info.overrideSpellID)
					found = true
				end
			end
		end
	end
	local result = listed
	if not found then
		listed = nil -- (cooldown data not loaded yet: ask again next time)
	end
	return result
end

-- Spells this character knew, of those in the list.
local function KnewBefore()
	local char = CMP.Profiles and CMP.Profiles:Char(true)
	if not char then
		return {}
	end
	char.reminderSpells = char.reminderSpells or {}
	return char.reminderSpells
end

function Reminders:IsUsable(spellID)
	if SpellKnown(spellID) then
		KnewBefore()[spellID] = true
		return true
	end
	local isKnown = Listed()[spellID]
	if isKnown ~= nil then
		return isKnown
	end
	return not KnewBefore()[spellID]
end

function Reminders:SpellsChanged()
	listed = nil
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

local function Row()
	if not row then
		row = CreateFrame("Frame", nil, UIParent)
		row:SetSize(1, 1)
		row:SetClampedToScreen(true)
		row:Hide()
		Reminders.row = row
	end
	return row
end

-- Gap above Tracked Buffs when it has none of its own: one row gap of Tracked Buffs, between
-- the visible icons (UI units). Set by LayoutRow.
local autoGap = 0

local function Placement(field)
	return CMP:Get("BuffIcon", field)
end

function Reminders:Gap()
	local gap = Placement("reminderGap")
	return type(gap) == "number" and gap or autoGap
end

-- The frame it's attached to (an info, ours or another Edit Mode frame), or nil: placed freely.
function Reminders:Target()
	local key = Placement("reminderAttach")
	local target = key ~= "none" and CMP.Anchors and CMP.Anchors:ResolveTarget(key)
	if target and target.frame and target.frame ~= row then
		return target
	end
	return nil
end

-- Puts the row where its settings say. UI units -> the row's own units (it has Tracked
-- Buffs' scale).
function Reminders:Place()
	local frame = Row()
	local k = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
	local target = self:Target()
	frame:ClearAllPoints()
	if not target then
		local x, y = Placement("reminderX"), Placement("reminderY")
		if type(x) ~= "number" or type(y) ~= "number" then
			x, y = 0, 0
		end
		frame:SetPoint("CENTER", UIParent, "CENTER", CMP.Snap(x * k, frame), CMP.Snap(y * k, frame))
		return
	end
	local side, align = Placement("reminderSide"), Placement("reminderAlign")
	local point, relativePoint = CMP.Anchors.PointsFor(side, align)
	local gap, offset = self:Gap(), Placement("reminderOffset") or 0
	-- measured on the visible part of the target (the row's frame is its visible icons)
	local tTop, tBottom, tLeft, tRight = CMP.Anchors:VisibleInsets(target)
	local x, y
	if side == "BELOW" then
		x, y = offset, -gap + tBottom
	elseif side == "ABOVE" then
		x, y = offset, gap - tTop
	elseif side == "RIGHT" then
		x, y = gap - tRight, offset
	else
		x, y = -gap + tLeft, offset
	end
	if side == "BELOW" or side == "ABOVE" then
		x = x + ((align == "START" and tLeft) or (align == "END" and -tRight) or (tLeft - tRight) / 2)
	else
		y = y + ((align == "START" and -tTop) or (align == "END" and tBottom) or (tBottom - tTop) / 2)
	end
	frame:SetPoint(point, target.frame, relativePoint, CMP.Snap(x * k, frame), CMP.Snap(y * k, frame))
end

-- The row and its icons, placed like Tracked Buffs' own: same size, gaps and look.
function Reminders:LayoutRow(info, shown)
	local frame = Row()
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
	autoGap = (lineGap + 2 * edge) * frame:GetScale()
	if not self.dragging then
		self:Place()
	end
	frame:Show()
end

---------------------------------------------------------------------------
-- Edit Mode: the row as a frame of its own
---------------------------------------------------------------------------

local rowInfo = { key = "Reminders", kind = "reminders" } -- for Anchors' drop zones

-- A drop next to the frame it already sits on keeps its gap; elsewhere: the automatic gap
-- next to Tracked Buffs, touching next to anything else.
function rowInfo:CandidateGap(candidate)
	local key = candidate.target.key
	if key == Placement("reminderAttach") and candidate.side == Placement("reminderSide") then
		return Reminders:Gap()
	end
	return key == "BuffIcon" and autoGap or 0
end

local function SavePlacement(fields)
	for field, value in pairs(fields) do
		CMP:SetQuiet("BuffIcon", field, value)
	end
	if CMP.Session then
		CMP.Session:Touch("BuffIcon")
	end
end

local DEFAULTS = {
	reminderAttach = "BuffIcon", reminderSide = "ABOVE", reminderAlign = "CENTER",
	reminderGap = false, reminderOffset = 0, reminderX = false, reminderY = false,
}

function Reminders:ResetPlacement()
	for field in pairs(DEFAULTS) do
		CMP:SetQuiet("BuffIcon", field, nil)
	end
	SavePlacement({})
	self:Placed()
end

-- After a change: place it, redraw Edit Mode's lines and the dialog.
function Reminders:Placed()
	self:Place()
	if CMP.Overlay then
		CMP.Overlay:Refresh()
	end
	-- next frame: LibEditMode updates its X / Y boxes after calling back, with where the row
	-- was before we placed it
	C_Timer.After(0, function()
		pcall(CMP.LEM.RefreshFrameSettings, CMP.LEM, Row())
	end)
end

function Reminders:CancelDrag()
	self.dragging = false
	CMP.Anchors.dragging = nil
	pcall(Row().StopMovingOrSizing, Row())
	self:Placed()
end

-- Center of the row now, UI units from the center of the screen.
local function CenterNow()
	local frame = Row()
	local x, y = frame:GetCenter()
	local cx, cy = UIParent:GetCenter()
	if not x or not cx then
		return 0, 0
	end
	local k = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
	return math.floor(x * k - cx + 0.5), math.floor(y * k - cy + 0.5)
end

-- LibEditMode moved the row (a drag, the arrow keys, its X / Y boxes).
function Reminders:OnMoved()
	if self.dragging then
		-- a drag ended: near another frame's edge it attaches there, else it stays where it
		-- was let go
		self.dragging = false
		CMP.Anchors.dragging = nil
		-- ended by combat starting (LibEditMode stops the drag on PLAYER_REGEN_DISABLED), not
		-- by letting go: no drop, back to its spot
		local okMouse, held = Try(IsMouseButtonDown, "LeftButton")
		if inCombat or InCombatLockdown() or (okMouse and held == true) then
			self:Placed()
			return
		end
		local candidate = not IsShiftKeyDown() and CMP.Anchors:DropCandidate(rowInfo)
		if candidate then
			SavePlacement({
				reminderAttach = candidate.target.key, reminderSide = candidate.side,
				reminderAlign = candidate.align, reminderOffset = 0,
				reminderGap = rowInfo:CandidateGap(candidate) ~= autoGap and rowInfo:CandidateGap(candidate) or false,
			})
		else
			local wasAttached = self:Target() ~= nil
			local x, y = CenterNow()
			SavePlacement({ reminderAttach = "none", reminderX = x, reminderY = y })
			if wasAttached and CMP.Overlay then
				CMP.Overlay:Flash(Row(), "Detached")
			end
		end
		self:Placed()
		return
	end
	local target = self:Target()
	if not target then
		local x, y = CenterNow()
		SavePlacement({ reminderX = x, reminderY = y })
		self:Placed()
		return
	end
	-- attached: arrow keys change the gap and offset (how far it moved from its spot)
	local before = { CenterNow() }
	self:Place()
	local after = { CenterNow() }
	local dx, dy = before[1] - after[1], before[2] - after[2]
	local side = Placement("reminderSide")
	local gap, offset = self:Gap(), Placement("reminderOffset") or 0
	if side == "BELOW" then
		offset, gap = offset + dx, gap - dy
	elseif side == "ABOVE" then
		offset, gap = offset + dx, gap + dy
	elseif side == "RIGHT" then
		gap, offset = gap + dx, offset + dy
	else
		gap, offset = gap - dx, offset + dy
	end
	-- (within what the dialog and sharing allow)
	SavePlacement({
		reminderGap = math.max(-20, math.min(60, math.floor(gap + 0.5))),
		reminderOffset = math.max(-300, math.min(300, math.floor(offset + 0.5))),
	})
	self:Placed()
end

local function Option(text, value)
	return { text = text, value = value }
end

local SIDES = {
	{ "ABOVE", "Above", "left", "right" },
	{ "BELOW", "Below", "left", "right" },
	{ "LEFT", "Left of it", "top", "bottom" },
	{ "RIGHT", "Right of it", "top", "bottom" },
}

local function Set(field, value)
	SavePlacement({ [field] = value })
	Reminders:Placed()
end

function Reminders:DialogSettings()
	local Type = CMP.LEM.SettingType
	local function Detached()
		return Reminders:Target() == nil
	end
	return {
		{
			kind = Type.Dropdown,
			name = "Attach To",
			desc = "Keep the missing buffs next to another frame; they follow it when it moves.\n\n"
				.. "Easiest: drag them next to another frame and let go. Drag them away to place them anywhere. Hold Shift while you drag to move them without attaching.\n\n"
				.. "Arrow keys change the gap and offset.",
			default = DEFAULTS.reminderAttach,
			get = function() return Placement("reminderAttach") end,
			set = function(_, value)
				if value == "none" then
					local x, y = CenterNow()
					SavePlacement({ reminderAttach = "none", reminderX = x, reminderY = y })
				else
					SavePlacement({ reminderAttach = value, reminderOffset = 0, reminderGap = false })
				end
				Reminders:Placed()
			end,
			values = function()
				local values = { Option("Nothing (place anywhere)", "none") }
				for _, other in ipairs(CMP.frameInfos) do
					if other.frame then
						values[#values + 1] = Option(CMP:GetName(other.key), other.key)
					end
				end
				for _, other in ipairs(CMP.Anchors:ExternalTargets()) do
					values[#values + 1] = Option("|cffb0b0b0" .. CMP:GetName(other.key) .. "|r", other.key)
				end
				return values
			end,
			height = 320,
		},
		{
			kind = Type.Dropdown,
			name = "  Position",
			desc = "Which side of the other frame they sit on, and what lines up.",
			default = "ABOVE:CENTER",
			get = function() return Placement("reminderSide") .. ":" .. Placement("reminderAlign") end,
			set = function(_, value)
				local side, align = strsplit(":", value)
				SavePlacement({ reminderSide = side, reminderAlign = align })
				Reminders:Placed()
			end,
			generator = function(_, root, data)
				for i, entry in ipairs(SIDES) do
					if i > 1 then
						root:CreateDivider()
					end
					for _, choice in ipairs({ { "CENTER", "centered" }, { "START", entry[3] .. "-aligned" }, { "END", entry[4] .. "-aligned" } }) do
						local value = entry[1] .. ":" .. choice[1]
						root:CreateRadio(("%s, %s"):format(entry[2], choice[2]), function()
							return data.get() == value
						end, function()
							data.set(nil, value)
						end)
					end
				end
			end,
			hidden = Detached,
		},
		{
			kind = Type.Slider,
			name = "  Gap",
			desc = "Space between them and the other frame. Next to Tracked Buffs it starts at Tracked Buffs' own row gap.",
			default = 0,
			get = function() return math.floor(Reminders:Gap() + 0.5) end,
			set = function(_, value) Set("reminderGap", value) end,
			minValue = -20,
			maxValue = 60,
			valueStep = 1,
			hidden = Detached,
		},
		{
			kind = Type.Slider,
			name = "  Offset",
			desc = "Slide them along the edge they're attached to.",
			default = 0,
			get = function() return Placement("reminderOffset") or 0 end,
			set = function(_, value) Set("reminderOffset", value) end,
			minValue = -300,
			maxValue = 300,
			valueStep = 1,
			hidden = Detached,
		},
		{
			kind = Type.Checkbox,
			name = "Pulse",
			desc = "The red border of a missing buff pulses (here and in Tracked Buffs).",
			default = true,
			get = function() return Reminders:Pulses() end,
			set = function(_, value)
				CMP:Set("BuffIcon", "reminderPulse", value == true)
			end,
		},
	}
end

-- Registers the row with LibEditMode, once.
function Reminders:SetUpEditMode()
	if self.editModeReady or not (CMP.LEM and CMP.LEM.AddFrame) then
		return
	end
	self.editModeReady = true
	local frame = Row()
	local ok = pcall(CMP.LEM.AddFrame, CMP.LEM, frame, function()
		CMP.Safe(self.OnMoved, self)
	end, { point = "CENTER", x = 0.123, y = 0.123 }, "Missing Buffs") -- (a spot it never has, so
	-- Reset Position stays enabled; our ResetPosition below reattaches it instead)
	if not ok then
		return
	end
	pcall(CMP.LEM.AddFrameSettings, CMP.LEM, frame, self:DialogSettings())
	rowInfo.frame = frame
	local selection = CMP.LEM.frameSelections and CMP.LEM.frameSelections[frame]
	if selection then
		-- drop zones while it's dragged (Overlay draws them for Anchors.dragging)
		selection:HookScript("OnDragStart", function()
			if not InCombatLockdown() then
				self.dragging = true
				CMP.Anchors.dragging = rowInfo
			end
		end)
		-- LibEditMode ignores a drag stop in combat and leaves the row moving: stop it (our
		-- own frame), no drop
		selection:HookScript("OnDragStop", function()
			if self.dragging then
				self:CancelDrag()
			end
		end)
	end
	-- leaving Edit Mode mid-drag ends the drag without a drop
	CMP.LEM:RegisterCallback("exit", function()
		if self.dragging then
			self:CancelDrag()
		end
		self:Queue()
	end)
	CMP.LEM:RegisterCallback("enter", function()
		self:Queue()
	end)
	-- "Reset Position" in its dialog: back above Tracked Buffs
	local dialog = CMP.LEM.internal and CMP.LEM.internal.dialog
	if dialog and type(dialog.ResetPosition) == "function" then
		local reset = dialog.ResetPosition
		dialog.ResetPosition = function(dialogSelf, ...)
			if dialogSelf.selection and dialogSelf.selection.parent == frame then
				if not InCombatLockdown() then
					self:ResetPlacement()
				end
				return
			end
			return reset(dialogSelf, ...)
		end
	end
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
	if #list > 0 and Editing() and not (inCombat or InCombatLockdown()) then
		-- Edit Mode: every reminder (also those you can't use now), so the row can be placed
		for _, spellID in ipairs(list) do
			inRow[#inRow + 1] = { spellID = spellID }
		end
	elseif #list > 0 and CanRemind() then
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
			-- (an icon in Tracked Buffs: Blizzard shows only what you can use)
			local usable = self:IsUsable(spellID)
			if item then
				usable = true
				KnewBefore()[spellID] = true -- (remembered for when its icon is gone after a respec)
			end
			local ids = { spellID }
			if item then
				ids = ItemSpells(item, CMP:GetItemSpellID(item))
				ids[#ids + 1] = spellID
			end
			if usable and not OnPlayer(ids) then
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
	"UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "EDIT_MODE_LAYOUTS_UPDATED", "COOLDOWN_VIEWER_DATA_LOADED",
}

function Reminders:Start()
	if self.events then
		return
	end
	self.events = CreateFrame("Frame")
	CMP.Safe(self.SetUpEditMode, self)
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
		if event == "SPELLS_CHANGED" or event == "COOLDOWN_VIEWER_SPELL_OVERRIDE_UPDATED"
			or event == "COOLDOWN_VIEWER_DATA_LOADED" then
			self:SpellsChanged()
		end
		if event == "PLAYER_REGEN_DISABLED" then
			if self.dragging then
				self:CancelDrag()
			end
			-- combat: step back at once, before anything can lock our frames
			CMP.Safe(self.Update, self)
		else
			self:Queue()
		end
	end)
	self:Update()
end
