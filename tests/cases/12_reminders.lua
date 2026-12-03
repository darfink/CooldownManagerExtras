-- Remind When Missing (Reminders.lua): buffs you want on you, shown when they aren't, out of
-- combat. In Tracked Buffs when its icon shows there, else in a row above Tracked Buffs.
local T = ...

local function unmanaged(H)
	H.viewers.BuffIcon.systemInfo.isInDefaultPosition = false
end

local function track(H, spellID, spec)
	H.spells[spellID] = H.spells[spellID] or { name = "Buff " .. spellID, texture = spellID * 10 }
	spec = spec or {}
	spec.spellID = spellID
	return H.viewers.BuffIcon:AddItem(spec)
end

-- our reminder icons shown in the row
local function rowIcons(H)
	local row = H.CMP.Reminders.row
	local result = {}
	if not row or not row:IsShown() then
		return result
	end
	for _, child in ipairs({ row:GetChildren() }) do
		if child:IsShown() and child.isReminder then
			result[#result + 1] = child
		end
	end
	table.sort(result, function(a, b) return a:GetLeft() < b:GetLeft() end)
	return result
end

-- the shown 4-edge border frame on a frame: r, g, b, frame
local function border(frame)
	for _, child in ipairs({ frame:GetChildren() }) do
		if child:GetObjectType() == "Frame" and child:IsShown() then
			local textures = {}
			for _, region in ipairs({ child:GetRegions() }) do
				if region:GetObjectType() == "Texture" then textures[#textures + 1] = region end
			end
			if #textures == 4 then
				local r, g, b = textures[1]:_colorTexture()
				return r, g, b, child
			end
		end
	end
end

local function isRed(frame)
	local r, g, b = border(frame)
	return r ~= nil and r > 0.8 and g < 0.3 and b < 0.3
end

local function pulsing(frame)
	local _, _, _, edges = border(frame)
	return edges ~= nil and edges.cmePulse ~= nil and edges.cmePulse:IsPlaying()
end

local function aurasChanged(H)
	H.fireEvent("UNIT_AURA", "player", { isFullUpdate = true })
	H.advance(0.1)
	H.flush()
end

local function give(H, spellID, extra)
	local aura = { spellId = spellID, isHelpful = true, duration = 600, expirationTime = H.now + 600 }
	for k, v in pairs(extra or {}) do aura[k] = v end
	aura = H.addAura("player", aura)
	aurasChanged(H)
	return aura
end

T.test("reminders: a missing buff whose icon Blizzard hides shows in a row above Tracked Buffs", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	local other = track(H, 100)
	local item = track(H, 700)
	item:Hide() -- inactive: Blizzard hides it
	CMP.Reminders:Add(700)
	H.flush()
	local icons = rowIcons(H)
	T.eq(#icons, 1, "one reminder")
	T.eq(icons[1].Icon:GetTexture(), 7000, "the buff's icon")
	T.truthy(icons[1].Icon:IsDesaturated(), "grayed")
	T.truthy(isRed(icons[1]), "red border")
	T.truthy(pulsing(icons[1]), "pulses by default")
	-- visible edges (Blizzard's icon art has a 2-unit transparent edge)
	T.truthy((icons[1]:GetBottom() + 2) - (other:GetTop() - 2) >= 1, "above Tracked Buffs, a gap between")
	T.near(icons[1]:GetCenter(), H.viewers.BuffIcon:GetCenter(), 0.5, "centered over Tracked Buffs")
	T.near(icons[1]:GetWidth() * icons[1]:GetEffectiveScale(), other:GetWidth() * other:GetEffectiveScale(), 0.01,
		"same size as Tracked Buffs' icons")
	T.falsy(isRed(item), "Blizzard's hidden icon untouched")
	-- the buff lands: gone
	local aura = give(H, 700)
	T.eq(#rowIcons(H), 0, "on you: no reminder")
	H.removeAura("player", aura.auraInstanceID)
	aurasChanged(H)
	T.eq(#rowIcons(H), 1, "gone again: back")
end)

T.test("reminders: none in combat (from the moment it starts) or while dead", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	CMP.Reminders:Add(700)
	H.spells[700] = { name = "Inner Fire" }
	H.flush()
	T.eq(#rowIcons(H), 1)
	-- PLAYER_REGEN_DISABLED comes before the lockdown starts
	H.fireEvent("PLAYER_REGEN_DISABLED")
	T.eq(#rowIcons(H), 0, "combat starting: gone at once")
	H.fireEvent("PLAYER_REGEN_ENABLED")
	H.advance(0.1)
	H.flush()
	T.eq(#rowIcons(H), 1, "back after combat")
	H.dead = true
	H.fireEvent("PLAYER_DEAD")
	H.advance(0.1)
	H.flush()
	T.eq(#rowIcons(H), 0, "not while dead")
	H.dead = false
end)

T.test("reminders: an icon Blizzard shows inactive gets the red border and gray instead", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	H.viewers.BuffIcon.hideWhenInactive = false
	local item = track(H, 700)
	CMP.Reminders:Add(700)
	H.flush()
	T.eq(#rowIcons(H), 0, "not in the row")
	T.truthy(isRed(item), "red border on Blizzard's icon")
	T.truthy(item.Icon:IsDesaturated(), "grayed")
	give(H, 700)
	T.falsy(isRed(item), "on you: border gone")
	T.falsy(item.Icon:IsDesaturated(), "and in color")
end)

T.test("reminders: a Blizzard icon reused for another spell loses the mark", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	H.viewers.BuffIcon.hideWhenInactive = false
	local item = track(H, 700)
	CMP.Reminders:Add(700)
	H.flush()
	T.truthy(isRed(item))
	item.cooldownInfo = { spellID = 100 }
	H.viewers.BuffIcon:RefreshData()
	T.falsy(isRed(item), "not on the other spell")
	T.falsy(item.Icon:IsDesaturated())
end)

T.test("reminders: any source counts, and the spells Blizzard links to the buff", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	local item = track(H, 700, { linkedSpellIDs = { 701 } })
	item:Hide()
	H.spells[21562] = { name = "Fortitude" }
	CMP.Reminders:Add(700)
	CMP.Reminders:Add(21562) -- not tracked at all
	H.flush()
	T.eq(#rowIcons(H), 2, "both missing")
	give(H, 701)
	give(H, 21562, { isFromPlayerOrPlayerPet = false })
	T.eq(#rowIcons(H), 0, "linked buff, and another player's Fortitude")
end)

T.test("reminders: a custom buff shown inactive in Tracked Buffs gets the border there", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	H.viewers.BuffIcon.hideWhenInactive = false
	track(H, 100)
	H.spells[600] = { name = "Shield" }
	CMP.Custom:Add("BuffIcon", { kind = "aura", id = 600 })
	-- learn the buff (your cast, out of combat)
	H.fireEvent("UNIT_SPELLCAST_SENT", "player", "", "guid", 600)
	H.fireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 600)
	local aura = give(H, 600, { duration = 10, expirationTime = H.now + 10, isFromPlayerOrPlayerPet = true })
	H.removeAura("player", aura.auraInstanceID)
	aurasChanged(H)
	H.advance(30)
	H.flush()
	CMP.Reminders:Add(600)
	H.flush()
	local custom = CMP.Custom:Frames(CMP.byKey.BuffIcon)[1]
	T.truthy(custom and custom:IsShown(), "our grayed icon in Tracked Buffs")
	T.truthy(isRed(custom), "red border on it")
	T.eq(#rowIcons(H), 0, "not twice")
end)

T.test("reminders: Pulse Reminders off: a steady border", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	CMP:Set("BuffIcon", "reminderPulse", false)
	CMP.Reminders:Add(700)
	H.spells[700] = { name = "Inner Fire" }
	H.flush()
	local icon = rowIcons(H)[1]
	T.truthy(isRed(icon))
	T.falsy(pulsing(icon))
end)

T.test("reminders: right-click a tracked buff in Cooldown Settings to toggle it", function(H, T)
	local CMP = H.CMP
	local _, sections = H.makeCooldownSettings({
		{ category = H.G.Enum.CooldownViewerCategory.Essential, spells = { 100 } },
		{ category = H.G.Enum.CooldownViewerCategory.TrackedBuff, spells = { 700 } },
	})
	local modify = H.menuModifiers.MENU_COOLDOWN_SETTINGS_ITEM
	local function menuFor(section)
		local root = H.newMenu()
		modify(section.itemPool.EnumerateActive()(), root)
		return root
	end
	T.falsy(menuFor(sections[1]):Find("Remind When Missing"), "not for cooldowns")
	local entry = menuFor(sections[2]):Find("Remind When Missing")
	T.truthy(entry, "for tracked buffs")
	T.falsy(entry.isSelected())
	entry.fn()
	T.truthy(CMP.Reminders:Has(700))
	T.truthy(entry.isSelected())
	entry.fn()
	T.falsy(CMP.Reminders:Has(700), "off again")
end)

T.test("reminders: Cooldown Settings lists them under Tracked Buffs, with a + tile", function(H, T)
	local CMP = H.CMP
	local window, sections = H.makeCooldownSettings({
		{ category = H.G.Enum.CooldownViewerCategory.TrackedBuff, spells = { 100 } },
	})
	CMP.CustomSettings:Start()
	window:RefreshLayout()
	local container = sections[1].Container
	local function reminderTiles()
		local result = {}
		for _, child in ipairs({ container:GetChildren() }) do
			if child.reminder and child:IsShown() then result[#result + 1] = child end
		end
		return result
	end
	local heightBefore = container:GetHeight()
	local tiles = reminderTiles()
	T.eq(#tiles, 1, "just the + tile")
	T.truthy(tiles[1].isAdd)
	T.truthy(container:GetHeight() > heightBefore - 0.01, "room for the row")
	-- + menu: buffs on you now, from anyone
	H.spells[21562] = { name = "Fortitude" }
	H.addAura("player", { spellId = 21562, name = "Fortitude", isHelpful = true, duration = 3600,
		expirationTime = H.now + 3600, isFromPlayerOrPlayerPet = false })
	tiles[1]:GetScript("OnMouseUp")(tiles[1], "LeftButton")
	local onYou = H.lastMenu:Find("Buffs on You Now")
	T.truthy(onYou:Find("Fortitude"))
	onYou:Find("Fortitude").fn()
	T.truthy(CMP.Reminders:Has(21562))
	tiles = reminderTiles()
	T.eq(#tiles, 2, "its tile and +")
	local tile
	for _, t in ipairs(tiles) do if not t.isAdd then tile = t end end
	T.eq(tile.spellID, 21562)
	T.truthy(tile:GetTop() < select(2, sections[1].itemPool.EnumerateActive()():GetCenter()), "under the tracked icons")
	tile:GetScript("OnMouseUp")(tile, "RightButton")
	H.lastMenu:Find(H.G.REMOVE or "Remove").fn()
	T.falsy(CMP.Reminders:Has(21562), "removed")
end)

T.test("reminders: the list and Pulse survive export / import", function(H, T)
	local CMP = H.CMP
	CMP.Reminders:Add(700)
	CMP.Reminders:Add(21562)
	T.falsy(CMP.Reminders:Add(700), "no duplicates")
	CMP:Set("BuffIcon", "reminderPulse", false)
	local ok, message = CMP.Share:Import(CMP.Share:Export(), "Copy", true)
	T.truthy(ok, tostring(message))
	local settings = CMP.db.profiles.Copy.frames.BuffIcon
	T.eq(#settings.reminders, 2)
	T.eq(settings.reminders[2], 21562)
	T.eq(settings.reminderPulse, false)
end)

T.test("reminders: Edit Mode shows every reminder in the row, to place it; Blizzard's icons stay unmarked", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	local item = track(H, 701)
	H.spells[700] = { name = "Inner Fire" }
	CMP.Reminders:Add(700)
	CMP.Reminders:Add(701)
	give(H, 700) -- on you: no reminder outside Edit Mode
	H.flush()
	T.truthy(isRed(item), "missing tracked buff marked")
	T.eq(#rowIcons(H), 0)
	H.G.EditModeManagerFrame:Show()
	H.advance(0.1)
	H.flush()
	T.eq(#rowIcons(H), 2, "Edit Mode: every reminder")
	T.falsy(isRed(item), "no marks on Blizzard's icons")
	H.G.EditModeManagerFrame:Hide()
	H.advance(0.1)
	H.flush()
	T.eq(#rowIcons(H), 0, "after: only what's missing (shown in Tracked Buffs)")
end)

local function editRow(H)
	H.enterEditMode()
	H.advance(0.1)
	H.flush()
	local row = H.CMP.Reminders.row
	return row, H.CMP.LEM.frameSelections[row]
end

-- drag the row with LibEditMode's selection so its top left lands at (left, top), UI units
local function dragRow(H, row, selection, left, top)
	H.fireScript(selection, "OnDragStart")
	local k = H.G.UIParent:GetEffectiveScale() / row:GetEffectiveScale()
	H.raw.ClearAllPoints(row)
	H.raw.SetPoint(row, "TOPLEFT", H.G.UIParent, "BOTTOMLEFT", left * k, top * k)
	H.fireScript(selection, "OnDragStop")
	H.advance(0.1)
	H.flush()
end

T.test("reminders: the row is an Edit Mode frame, attached above Tracked Buffs by default", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	CMP.Reminders:Add(700)
	local row, selection = editRow(H)
	T.truthy(selection, "registered with LibEditMode")
	T.eq(selection.system.GetSystemName(), "Missing Buffs")
	T.truthy(row:IsShown())
	local _, relativeTo, relativePoint = row:GetPoint(1)
	T.eq(relativeTo, H.viewers.BuffIcon, "attached to Tracked Buffs")
	T.eq(relativePoint, "TOP")
end)

T.test("reminders: drag the row anywhere: it stays there; next to a frame: it attaches", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	CMP.Reminders:Add(700)
	local row, selection = editRow(H)
	local scale = row:GetEffectiveScale() / H.G.UIParent:GetEffectiveScale()
	local width, height = row:GetWidth() * scale, row:GetHeight() * scale
	-- far from every frame
	dragRow(H, row, selection, 100, 700)
	T.eq(CMP:Get("BuffIcon", "reminderAttach"), "none", "placed freely")
	local _, relativeTo = row:GetPoint(1)
	T.eq(relativeTo, H.G.UIParent)
	local left = row:GetLeft() * scale
	T.near(left, 100, 1, "where it was let go")
	-- it stays there across updates
	CMP:Update()
	H.flush()
	T.near(row:GetLeft() * scale, 100, 1, "kept")
	-- right under the action bar's left edge
	local bar = H.actionBar
	local barLeft, barBottom = bar:GetLeft(), bar:GetBottom()
	dragRow(H, row, selection, barLeft, barBottom - 2)
	T.eq(CMP:Get("BuffIcon", "reminderAttach"), "frame:MainActionBar", "attached to the action bar")
	T.eq(CMP:Get("BuffIcon", "reminderSide"), "BELOW")
	T.eq(CMP:Get("BuffIcon", "reminderAlign"), "START")
	local _, target = row:GetPoint(1)
	T.eq(target, bar)
	T.near(row:GetTop() * scale, barBottom, 1, "touching its bottom")
	-- the action bar moves: it follows
	H.raw.ClearAllPoints(bar)
	H.raw.SetPoint(bar, "BOTTOM", H.G.UIParent, "BOTTOM", 0, 200)
	T.near(row:GetTop() * scale, bar:GetBottom(), 1, "follows")
	-- Reset Position: back above Tracked Buffs
	CMP.Reminders:ResetPlacement()
	H.flush()
	local _, back = row:GetPoint(1)
	T.eq(back, H.viewers.BuffIcon)
	T.eq(width > 0 and height > 0, true)
end)

T.test("reminders: the row's placement belongs to the layout and is shared", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	CMP.Reminders:Add(700)
	local row, selection = editRow(H)
	dragRow(H, row, selection, 100, 700)
	local ok, message = CMP.Share:Import(CMP.Share:Export(), "Copy", true)
	T.truthy(ok, tostring(message))
	local settings = CMP.db.profiles.Copy.frames.BuffIcon
	T.eq(settings.reminderAttach, "none", "shared")
	T.eq(type(settings.reminderX), "number")
	T.eq(type(settings.reminderY), "number")
end)

T.test("reminders: attached, the arrow keys change the gap", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	CMP.Reminders:Add(700)
	local row, selection = editRow(H)
	local gap = CMP.Reminders:Gap()
	-- LibEditMode moves it 1 up, then calls back
	local point, relativeTo, relativePoint, x, y = row:GetPoint(1)
	row:ClearAllPoints()
	row:SetPoint(point, relativeTo, relativePoint, x, y + 1 / (row:GetEffectiveScale() / H.G.UIParent:GetEffectiveScale()))
	CMP.Reminders:OnMoved()
	T.near(CMP.Reminders:Gap(), gap + 1, 0.6, "one more")
	local _, still = row:GetPoint(1)
	T.eq(still, H.viewers.BuffIcon, "still attached")
end)

T.test("reminders: added by a tracked buff's override ID, its linked buff on you counts", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	H.viewers.BuffIcon.hideWhenInactive = false
	local item = track(H, 700, { overrideSpellID = 701, linkedSpellIDs = { 702 } })
	H.spells[701] = { name = "Inner Fire (rank 2)" }
	CMP.Reminders:Add(701)
	H.flush()
	T.truthy(isRed(item), "missing: Blizzard's icon marked")
	give(H, 702)
	T.falsy(isRed(item), "linked buff on you")
	T.eq(#rowIcons(H), 0)
end)

T.test("reminders: an item dropped on the + tile isn't guessed into a buff; the list holds 50", function(H, T)
	local CMP = H.CMP
	local cleared = false
	_G.GetCursorInfo = function() if cleared then return nil end return "item", 5512 end
	_G.ClearCursor = function() cleared = true end
	local handled = CMP.CustomSettings:AcceptCursor("BuffIcon", true)
	T.truthy(handled)
	T.eq(#CMP.Reminders:List(), 0, "nothing added")
	for id = 1, 50 do H.spells[1000 + id] = { name = "B" .. id } CMP.Reminders:Add(1000 + id) end
	T.eq(#CMP.Reminders:List(), 50)
	T.falsy(CMP.Reminders:Add(2000), "full")
	T.eq(#CMP.Reminders:List(), 50)
end)

-- Cooldown Settings with Tracked Buffs and Not Displayed (and Essential): the window, its
-- sections, and helpers
local function buffWindow(H, extra)
	local enum = H.G.Enum.CooldownViewerCategory
	for _, id in ipairs({ 100, 700, 300, 21562, 999 }) do
		H.spells[id] = H.spells[id] or { name = "Spell " .. id, texture = id * 10 }
	end
	local window, sections = H.makeCooldownSettings({
		{ category = enum.Essential, spells = { 100 } },
		{ category = enum.TrackedBuff, spells = { 700 } },
		{ category = enum.HiddenPassive, spells = { 300, 21562 } },
	})
	H.CMP.CustomSettings:Start()
	window:RefreshLayout()
	local function item(spellID)
		for _, section in ipairs(sections) do
			for it in section.itemPool.EnumerateActive() do
				if it.spellID == spellID then return it, section end
			end
		end
	end
	local function zone()
		local container = sections[2].Container
		for _, child in ipairs({ container:GetChildren() }) do
			if child:IsShown() and child.isAdd and child.reminder then return child end
		end
	end
	local function inZone(frame)
		local add = zone()
		-- the row: below Tracked Buffs' icons, at the + tile's height or above it
		return frame:IsShown() and frame:GetBottom() >= add:GetBottom() - 0.01
			and frame:GetTop() <= add:GetTop() + 0.01
	end
	return window, sections, item, zone, inZone
end

T.test("reminders: in Cooldown Settings a buff shows in one place: Not Displayed's icon moves into the row", function(H, T)
	local CMP = H.CMP
	CMP.Reminders:Add(21562) -- in Not Displayed
	CMP.Reminders:Add(700) -- in Tracked Buffs
	CMP.Reminders:Add(999) -- not in the window
	local _, sections, item, add, inZone = buffWindow(H)
	local fort = item(21562)
	T.truthy(inZone(fort), "Blizzard's own icon, in the row")
	T.falsy(inZone(item(300)), "the others stay")
	local _, hiddenTop = sections[3].Container:GetLeft(), sections[3].Container:GetTop()
	T.near(item(300):GetTop(), hiddenTop, 0.01, "Not Displayed closes the gap")
	T.truthy(item(300):GetLeft() < sections[3].Container:GetLeft() + 1)
	-- Tracked Buffs' icon stays there, with a red corner mark
	T.falsy(inZone(item(700)))
	local marked = false
	for _, region in ipairs({ item(700):GetRegions() }) do
		if region:IsShown() and region:_colorTexture() and select(1, region:_colorTexture()) > 0.8 then marked = true end
	end
	T.truthy(marked, "red mark on the tracked one")
	-- the one not in the window: our tile; so the row is Fortitude, 999, +
	local ours = {}
	for _, child in ipairs({ sections[2].Container:GetChildren() }) do
		if child.reminder and child:IsShown() and not child.isAdd then ours[#ours + 1] = child.spellID end
	end
	T.eq(#ours, 1)
	T.eq(ours[1], 999)
	T.truthy(fort:GetLeft() < add():GetLeft(), "in list order, + last")
	-- removed: back in Not Displayed
	CMP.Reminders:Remove(21562)
	T.falsy(inZone(item(21562)))
	T.truthy(item(21562):GetTop() <= sections[3].Container:GetTop() + 0.01)
end)

T.test("reminders: drag a buff from Not Displayed onto the row; Blizzard changes nothing", function(H, T)
	local CMP = H.CMP
	local window, sections, item, add, inZone = buffWindow(H)
	local source = item(300)
	window:BeginOrderChange(source)
	-- over Tracked Buffs on the way (Blizzard would put it there on a drop)
	H.dragOver(sections[2])
	T.eq(window:GetReorderTargetItem(), item(700))
	-- onto the row: the dragged icon follows the cursor (invisible), its OnEnter targets it
	H.pointAt(add())
	H.reorderFrame()
	T.eq(source:GetAlpha(), 0)
	H.fireScript(source, "OnEnter")
	H.reorderFrame()
	T.eq(window:GetReorderTargetItem(), source, "dropping on itself: Blizzard does nothing")
	T.truthy(window.ReorderMarker.legal)
	window:EndOrderChange()
	T.eq(#H.drops, 0, "no category change")
	T.truthy(CMP.Reminders:Has(300))
	T.truthy(inZone(item(300)), "now in the row")
	T.eq(item(300):GetAlpha(), 1, "visible again")
end)

T.test("reminders: drag one out of the row to Tracked Buffs or Not Displayed; Blizzard moves it", function(H, T)
	local CMP = H.CMP
	CMP.Reminders:Add(21562)
	local window, sections, item, add, inZone = buffWindow(H)
	window:BeginOrderChange(item(21562))
	H.dragOver(item(700))
	window:EndOrderChange()
	T.eq(H.drops[1], "21562 to 2", "Blizzard put it in Tracked Buffs")
	T.falsy(CMP.Reminders:Has(21562), "not a reminder anymore")
	-- and from the row back to Not Displayed
	CMP.Reminders:Add(300)
	T.truthy(inZone(item(300)))
	window:BeginOrderChange(item(300))
	H.dragOver(sections[3])
	window:EndOrderChange()
	T.falsy(CMP.Reminders:Has(300))
	T.falsy(inZone(item(300)), "back in Not Displayed")
	-- dropped back on the row: stays
	CMP.Reminders:Add(300)
	window:BeginOrderChange(item(300))
	H.dragOver(sections[2])
	H.pointAt(add())
	H.reorderFrame()
	H.fireScript(item(300), "OnEnter")
	H.reorderFrame()
	window:EndOrderChange()
	T.truthy(CMP.Reminders:Has(300))
	T.eq(#H.drops, 1, "Blizzard moved only the first")
end)

T.test("reminders: a cooldown dragged onto the row is refused; a right-click cancels", function(H, T)
	local CMP = H.CMP
	local window, sections, item, add = buffWindow(H)
	local source = item(100)
	window:BeginOrderChange(source)
	H.pointAt(add())
	H.reorderFrame()
	H.fireScript(source, "OnEnter")
	H.reorderFrame()
	T.falsy(window.ReorderMarker.legal, "red marker")
	window:EndOrderChange()
	T.eq(#H.drops, 0)
	T.falsy(CMP.Reminders:Has(100))
	-- cancelled over the row: put back, nothing added
	source = item(300)
	local left = source:GetLeft()
	window:BeginOrderChange(source)
	H.pointAt(add())
	H.reorderFrame()
	window:CancelOrderChange()
	T.eq(source:GetAlpha(), 1)
	T.near(source:GetLeft(), left, 0.01)
	T.falsy(CMP.Reminders:Has(300))
	-- the next drag starts fresh
	window:BeginOrderChange(source)
	H.dragOver(item(700))
	window:EndOrderChange()
	T.eq(H.drops[1], "300 to 2")
	T.falsy(CMP.Reminders:Has(300))
end)

T.test("reminders: right-click a buff in Not Displayed or Tracked Bars to remind", function(H, T)
	local CMP = H.CMP
	local _, _, item = buffWindow(H)
	local modify = H.menuModifiers.MENU_COOLDOWN_SETTINGS_ITEM
	local root = H.newMenu()
	modify(item(300), root)
	local entry = root:Find("Remind When Missing")
	T.truthy(entry)
	entry.fn()
	T.truthy(CMP.Reminders:Has(300))
end)

T.test("reminders: a drop on the row counts only once Blizzard's target is the dragged icon", function(H, T)
	local CMP = H.CMP
	local window, sections, item, add = buffWindow(H)
	local source = item(300)
	window:BeginOrderChange(source)
	H.dragOver(sections[2]) -- target: Tracked Buffs
	-- released on the row the moment its OnEnter came, before Blizzard's next frame
	H.pointAt(add())
	H.reorderFrame()
	H.fireScript(source, "OnEnter")
	window:EndOrderChange()
	T.eq(H.drops[1], "300 to 2", "Blizzard used its old target")
	T.falsy(CMP.Reminders:Has(300), "so no reminder as well")
	-- the icon follows from just below the row already: on the row, it's the target
	source = item(21562)
	window:BeginOrderChange(source)
	H.dragOver(sections[2])
	H.pointAt(add())
	H.cursor.y = H.cursor.y - 50 * H.effectiveScale(add()) -- below the row, within its margin
	H.reorderFrame()
	T.eq(source:GetAlpha(), 0, "following")
	H.fireScript(source, "OnEnter")
	H.reorderFrame()
	H.pointAt(add())
	H.reorderFrame()
	window:EndOrderChange()
	T.eq(#H.drops, 1, "nothing more from Blizzard")
	T.truthy(CMP.Reminders:Has(21562))
end)

T.test("reminders: a drop Blizzard refuses keeps the reminder", function(H, T)
	local CMP = H.CMP
	CMP.Reminders:Add(21562)
	local window, _, item = buffWindow(H)
	H.rejectDrops = true
	window:BeginOrderChange(item(21562))
	H.dragOver(item(700))
	window:EndOrderChange()
	T.eq(H.drops[1], "refused")
	T.truthy(CMP.Reminders:Has(21562))
end)

T.test("reminders: Tracked Buffs collapsed, Not Displayed keeps its icons", function(H, T)
	local CMP = H.CMP
	CMP.Reminders:Add(300)
	local _, sections, item = buffWindow(H)
	sections[2]:SetCollapsed(true)
	local container = sections[3].Container
	T.near(item(300):GetLeft(), container:GetLeft(), 0.01, "back in its cell")
	T.near(item(21562):GetLeft(), item(300):GetRight() + 8, 0.01, "next to it, not on it")
	T.near(item(300):GetTop(), container:GetTop(), 0.01)
	sections[2]:SetCollapsed(false)
	T.near(item(21562):GetLeft(), container:GetLeft(), 0.01, "open again: 300 in the row")
end)

T.test("reminders: a buff added by its base and override IDs shows once", function(H, T)
	local CMP = H.CMP
	CMP.Reminders:Add(700)
	CMP.Reminders:Add(701)
	local window, sections, item = buffWindow(H)
	item(700).GetCooldownInfo = function() return { spellID = 700, overrideSpellID = 701 } end
	window:RefreshLayout()
	for _, child in ipairs({ sections[2].Container:GetChildren() }) do
		if child.reminder and child:IsShown() then
			T.truthy(child.isAdd, "no tile of ours for " .. tostring(child.spellID))
		end
	end
end)

T.test("reminders: the window rebuilt during a drag, no icon stays invisible", function(H, T)
	local window, sections, item, add = buffWindow(H)
	window:BeginOrderChange(item(300))
	H.pointAt(add())
	H.reorderFrame()
	T.eq(item(300):GetAlpha(), 0)
	window.dirty = true
	window:RefreshLayout()
	for _, section in ipairs(sections) do
		for it in section.itemPool.EnumerateActive() do
			T.truthy((it:GetAlpha() or 1) > 0, "visible: " .. tostring(it.spellID))
		end
	end
	window:CancelOrderChange()
end)

-- the icon following the cursor (invisible)
local function follower(sections)
	for _, section in ipairs(sections) do
		for it in section.itemPool.EnumerateActive() do
			if it:GetAlpha() == 0 then return it end
		end
	end
end

T.test("reminders: a buff dragged from Tracked Buffs onto the row: Blizzard moves it to Not Displayed, it shows in the row only", function(H, T)
	local CMP = H.CMP
	local window, sections, item, add, inZone = buffWindow(H)
	window:BeginOrderChange(item(700))
	H.pointAt(add())
	H.reorderFrame()
	local proxy = follower(sections)
	T.truthy(proxy, "an icon follows the cursor")
	T.eq(select(2, item(proxy.spellID)), sections[3], "one of Not Displayed")
	H.fireScript(proxy, "OnEnter")
	H.reorderFrame()
	window:EndOrderChange()
	T.eq(H.drops[1], "700 to 5", "Blizzard moved it to Not Displayed")
	T.truthy(CMP.Reminders:Has(700))
	T.truthy(inZone(item(700)), "in the row")
	T.eq(select(2, item(700)), sections[3])
	T.eq(follower(sections), nil, "all visible")
	-- refused by Blizzard: stays tracked, no reminder
	H.rejectDrops = true
	window:BeginOrderChange(item(100)) -- (a cooldown first: refused, then a fresh drag)
	window:CancelOrderChange()
	sections[2].section.spells = { 701 }
	H.spells[701] = { name = "Other" }
	window.dirty = true
	window:RefreshLayout()
	window:BeginOrderChange(item(701))
	H.pointAt(add())
	H.reorderFrame()
	H.fireScript(follower(sections), "OnEnter")
	H.reorderFrame()
	window:EndOrderChange()
	T.eq(H.drops[2], "refused")
	T.falsy(CMP.Reminders:Has(701))
end)

T.test("reminders: another rank, or the group version, of the buff counts", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	H.spells[14752] = { name = "Divine Spirit", texture = 1 }
	H.spells[14818] = { name = "Divine Spirit", texture = 1 } -- rank 2
	H.spells[27681] = { name = "Prayer of Spirit", texture = 2 }
	CMP.Reminders:Add(14752) -- added as rank 1
	H.flush()
	T.eq(#rowIcons(H), 1, "missing")
	local aura = give(H, 14818, { name = "Divine Spirit" })
	T.eq(#rowIcons(H), 0, "rank 2 on you")
	H.removeAura("player", aura.auraInstanceID)
	aurasChanged(H)
	T.eq(#rowIcons(H), 1)
	give(H, 27681, { name = "Prayer of Spirit" })
	T.eq(#rowIcons(H), 0, "Prayer of Spirit on you")
end)

T.test("reminders: a tracked buff of another rank is the one marked", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	H.spells[14752] = { name = "Divine Spirit", texture = 1 }
	local item = track(H, 14818)
	H.spells[14818].name = "Divine Spirit"
	CMP.Reminders:Add(14752)
	H.flush()
	T.eq(#rowIcons(H), 0, "not in the row")
	T.truthy(CMP.Reminders:IsMissing(item), "its tracked icon is marked")
end)

T.test("reminders: a spell of yours you don't have now (respec, other talent group) is quiet", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	H.spells[15473] = { name = "Shadowform" }
	CMP.Reminders:Add(15473)
	H.flush()
	T.eq(#rowIcons(H), 1, "known, missing: reminds")
	-- talents reset: the spell is gone
	H.spells[15473].known = false
	H.fireEvent("SPELLS_CHANGED")
	H.advance(0.1)
	H.flush()
	T.eq(#rowIcons(H), 0, "not known now: no reminder")
	T.truthy(CMP.Reminders:Has(15473), "still in the list")
	T.falsy(CMP.Reminders:IsUsable(15473))
	-- learned again
	H.spells[15473].known = true
	H.fireEvent("SPELLS_CHANGED")
	H.advance(0.1)
	H.flush()
	T.eq(#rowIcons(H), 1, "back")
end)

T.test("reminders: Blizzard lists it as not learned: quiet, even if never known here", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	H.spells[15473] = { name = "Shadowform", known = false }
	H.cooldownSets[H.G.Enum.CooldownViewerCategory.HiddenPassive] = { { spellID = 15473, isKnown = false } }
	CMP.Reminders:Add(15473)
	H.flush()
	T.eq(#rowIcons(H), 0, "an unlearned spell of yours")
end)

T.test("reminders: a buff others give you (never yours) always counts", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	H.spells[21562] = { name = "Prayer of Fortitude", known = false }
	CMP.Reminders:Add(21562)
	H.flush()
	T.eq(#rowIcons(H), 1, "reminds")
	T.truthy(CMP.Reminders:IsUsable(21562))
end)

T.test("reminders: Cooldown Settings grays a reminder you can't use now", function(H, T)
	local CMP = H.CMP
	local window, sections = H.makeCooldownSettings({
		{ category = H.G.Enum.CooldownViewerCategory.TrackedBuff, spells = { 100 } },
	})
	CMP.CustomSettings:Start()
	H.spells[15473] = { name = "Shadowform" }
	CMP.Reminders:Add(15473)
	H.spells[15473].known = false
	H.fireEvent("SPELLS_CHANGED")
	window:RefreshLayout()
	local tile
	for _, child in ipairs({ sections[1].Container:GetChildren() }) do
		if child.reminder and child:IsShown() and child.spellID == 15473 then tile = child end
	end
	T.truthy(tile, "its tile")
	T.truthy(tile.Icon:IsDesaturated(), "grayed")
end)

T.test("reminders: a tracked spell is remembered, so after a respec (its icon gone) it stays quiet", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	local item = track(H, 15473)
	CMP.Reminders:Add(15473)
	H.flush()
	T.truthy(isRed(item), "marked while tracked")
	-- respec: Blizzard drops the icon, the spell isn't known
	item:ClearCooldownID()
	item:Hide()
	H.spells[15473].known = false
	H.fireEvent("SPELLS_CHANGED")
	H.advance(0.1)
	H.flush()
	T.eq(#rowIcons(H), 0, "quiet")
end)

T.test("reminders: Edit Mode shows the row even when no reminder is usable now", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	H.spells[15473] = { name = "Shadowform" }
	CMP.Reminders:Add(15473)
	H.flush()
	H.spells[15473].known = false
	H.fireEvent("SPELLS_CHANGED")
	editRow(H)
	T.eq(#rowIcons(H), 1, "there to place")
end)

T.test("reminders: combat during a drag: no drop, the row goes back to its spot", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	CMP.Reminders:Add(700)
	local row, selection = editRow(H)
	H.fireScript(selection, "OnDragStart")
	H.raw.ClearAllPoints(row)
	H.raw.SetPoint(row, "TOPLEFT", H.G.UIParent, "BOTTOMLEFT", 100, 700)
	H.fireEvent("PLAYER_REGEN_DISABLED")
	H.flush()
	T.eq(CMP:Get("BuffIcon", "reminderAttach"), "BuffIcon", "still attached")
	T.falsy(CMP.Reminders.dragging)
	T.falsy(CMP.Anchors.dragging)
	local _, relativeTo = row:GetPoint(1)
	T.eq(relativeTo, H.viewers.BuffIcon, "back above Tracked Buffs")
	H.fireEvent("PLAYER_REGEN_ENABLED")
end)

T.test("reminders: arrow keys keep the gap within what sharing allows", function(H, T)
	local CMP = H.CMP
	unmanaged(H)
	track(H, 100)
	CMP.Reminders:Add(700)
	local row = editRow(H)
	CMP:SetQuiet("BuffIcon", "reminderGap", 60)
	CMP.Reminders:Place()
	local point, relativeTo, relativePoint, x, y = row:GetPoint(1)
	row:ClearAllPoints()
	row:SetPoint(point, relativeTo, relativePoint, x, y + 10 / (row:GetEffectiveScale() / H.G.UIParent:GetEffectiveScale()))
	CMP.Reminders:OnMoved()
	T.eq(CMP:Get("BuffIcon", "reminderGap"), 60)
end)
