-- Malacor's Merry Devilsaur Tracker
-- Shows a happy orc and plays a goblin voice line when a living Devilsaur
-- comes into range in Un'Goro Crater. A key of your choice, or TAB if you turn
-- that on, targets the closest one and stars it. The Options window is in Options.lua.

local _, ns = ...

local MEDIA = "Interface\\AddOns\\MalacorsMerryDevilsaurTracker\\Media\\"
local UNGORO_MAP_ID = 1449
local KING_MOSH_ID = 6584

-- NPC IDs from Wowhead's WoW Forever database. Names are replaced by the
-- client's own as they are seen, for clients in other languages.
local DEVILSAURS = {
	[6498] = "Devilsaur",
	[6499] = "Ironhide Devilsaur",
	[6500] = "Tyrant Devilsaur",
	[KING_MOSH_ID] = "King Mosh",
}

local REALERT_SECONDS = 300 -- per creature
local SOUND_GAP_SECONDS = 10
local SHOW_SECONDS = 4
local FADE_SECONDS = 0.8
local AUDITION_GAP_SECONDS = 3.5
local TAB_MISS_SECONDS = 5 -- after a TAB press that found nothing, TAB is normal for this long
local TAB_REPEAT_SECONDS = 60 -- after a TAB press, the Devilsaurs in view don't take TAB again for this long
local KEY_HOLD_LIMIT = 2 -- a key that reads as held for longer is taken as stuck (Alt-Tab can do that)
local SIGHTING_SECONDS = 15 -- TAB stays ready this long after a sighting without a nameplate
local STAR = 1
local MACRO_LIMIT = 255 -- longest macro text the client runs
local KEY_COMMAND = "CLICK MalacorsMerryTargetButton:LeftButton" -- as in Bindings.xml

-- Goblin greeting files (FileDataIDs), in /merry sounds order.
local DEFAULT_SOUND = 550805
local SOUND_GROUPS = {
	{ key = "zany", label = "cheerful male", files = { 550805, 550813, 550819, 550806, 550820, 550809, 550818, 550817 } },
	{ key = "gruff", label = "gruff male", files = { 550785, 550781, 550784, 550778, 550786, 550773, 550782, 550772 } },
	{ key = "guard", label = "guard male", files = { 550793, 550789, 550803, 550802, 550801, 550790, 550799 } },
	{ key = "female", label = "female", files = { 550661, 550646, 550655, 550647, 550664, 550656, 550667, 550641, 550644, 550666, 550642, 550651 } },
}
local SOUNDS = {}
for _, group in ipairs(SOUND_GROUPS) do
	group.first = #SOUNDS + 1
	for _, file in ipairs(group.files) do
		SOUNDS[#SOUNDS + 1] = file
	end
	group.last = #SOUNDS
end

local db
local active = false
local lastAlert = {} -- [guid] = time of last alert
local lastSeenGUID, lastSeenName, lastSeenAt -- latest living Devilsaur, however it was noticed
local lastSoundAt
local soundHandle
local auditionRun = 0
local warnedNameplates = false

local function Print(message)
	print("|cff6ab03eMerry Devilsaur Tracker:|r " .. message)
end

-- The client can hide some unit values from addons; treat those as unknown.
local function Readable(value)
	if issecretvalue and issecretvalue(value) then
		return nil
	end
	return value
end

---------------------------------------------------------------------------
-- Sound
---------------------------------------------------------------------------

local function PlayFile(file)
	if soundHandle then
		StopSound(soundHandle)
		soundHandle = nil
	end
	local willPlay, handle = PlaySoundFile(file, "Master")
	if willPlay then
		soundHandle = handle
	end
	return willPlay
end

local function StopAudition()
	auditionRun = auditionRun + 1
end

local function Audition(first, last)
	StopAudition()
	local run = auditionRun
	local function Step(index)
		if run ~= auditionRun then
			return
		end
		if index > last then
			Print("Done. Type |cffffd100/merry sounds <number>|r to pick one.")
			return
		end
		Print("Goblin line " .. index .. (PlayFile(SOUNDS[index]) and "" or " (did not play; is game sound on?)"))
		C_Timer.After(AUDITION_GAP_SECONDS, function() Step(index + 1) end)
	end
	Step(first)
end

---------------------------------------------------------------------------
-- The happy orc
---------------------------------------------------------------------------

local orc = CreateFrame("Frame", "MalacorsMerryOrcFrame", UIParent)
orc:SetSize(160, 190)
orc:SetFrameStrata("HIGH")
orc:SetClampedToScreen(true)
orc:SetMovable(true)
orc:EnableMouse(false)
orc:RegisterForDrag("LeftButton")
orc:Hide()

orc.glow = orc:CreateTexture(nil, "BACKGROUND")
orc.glow:SetTexture(MEDIA .. "Glow.png")
orc.glow:SetVertexColor(1, 0.8, 0.2)

orc.face = orc:CreateTexture(nil, "ARTWORK")

-- The holiday picture has room around the orc for his hat and presents: how
-- much bigger it is than the plain one, and how far off-center his face sits.
local OUTFITS = {
	plain = { file = "HappyOrc.png", scale = 1, x = 0, y = 0 },
	holiday = { file = "HolidayOrc.png", scale = 1.25, x = 0.023, y = 0.148 },
}
local outfit = OUTFITS.holiday

local function ApplyOutfit()
	outfit = db.holidayOff and OUTFITS.plain or OUTFITS.holiday
	orc.face:SetTexture(MEDIA .. outfit.file)
end

orc.text = orc:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
orc.text:SetPoint("BOTTOM", orc, "BOTTOM", 0, 0)

local function ApplyPosition()
	orc:ClearAllPoints()
	local p = db.position
	if p then
		orc:SetPoint(p.point, UIParent, p.relativePoint, p.x, p.y)
	else
		orc:SetPoint("TOP", UIParent, "TOP", 0, -120)
	end
end

local function DrawFace(size, lift)
	orc.face:SetSize(size * outfit.scale, size * outfit.scale)
	orc.face:ClearAllPoints()
	orc.face:SetPoint("CENTER", orc, "CENTER", size * outfit.x, 15 + lift + size * outfit.y)
	orc.glow:SetSize(size * 1.7, size * 1.7)
	orc.glow:ClearAllPoints()
	orc.glow:SetPoint("CENTER", orc.face, "CENTER", 0, 0)
end

local function Animate(self, elapsed)
	self.elapsed = self.elapsed + elapsed
	local t = self.elapsed
	if t >= SHOW_SECONDS then
		self:SetScript("OnUpdate", nil)
		self:Hide()
		return
	end
	-- Pop in, then hop with shrinking bounces.
	local pop = math.min(t / 0.2, 1)
	local lift = math.abs(math.sin(t * 5)) * 24 * math.max(0, 1 - t / 2.5)
	DrawFace(self.faceSize * (0.3 + 0.7 * pop), lift)
	self:SetAlpha(math.min(1, (SHOW_SECONDS - t) / FADE_SECONDS))
end

local function ShowOrc(name, isKing)
	orc.faceSize = isKing and 190 or 144
	orc.text:SetText(name .. (isKing and "!!!" or "!"))
	if isKing then
		orc.text:SetTextColor(1, 0.82, 0)
	else
		orc.text:SetTextColor(0.55, 1, 0.35)
	end
	orc.glow:SetShown(isKing)
	if orc.moving then
		DrawFace(orc.faceSize, 0)
		return
	end
	orc.elapsed = 0
	DrawFace(orc.faceSize * 0.3, 0)
	orc:SetAlpha(1)
	orc:Show()
	orc:SetScript("OnUpdate", Animate)
end

local function SavePosition()
	orc:StopMovingOrSizing()
	local point, _, relativePoint, x, y = orc:GetPoint(1)
	db.position = { point = point, relativePoint = relativePoint, x = x, y = y }
end

orc:SetScript("OnDragStart", orc.StartMoving)
orc:SetScript("OnDragStop", SavePosition)

local function ToggleMove()
	if orc.moving then
		orc.moving = false
		SavePosition()
		orc:EnableMouse(false)
		orc:Hide()
		Print("Orc locked in place.")
		return
	end
	orc:SetScript("OnUpdate", nil)
	orc.moving = true
	orc.faceSize = 144
	DrawFace(orc.faceSize, 0)
	orc.glow:Hide()
	orc.text:SetText("Drag me!")
	orc.text:SetTextColor(1, 1, 1)
	orc:SetAlpha(1)
	orc:EnableMouse(true)
	orc:Show()
	Print("Drag the orc where you want it, then lock it in Options or with |cffffd100/merry move|r.")
end

---------------------------------------------------------------------------
-- Detection
---------------------------------------------------------------------------

local function Celebrate(npcID, name, now)
	ShowOrc(name, npcID == KING_MOSH_ID)
	if not db.muted and (not lastSoundAt or now - lastSoundAt >= SOUND_GAP_SECONDS) then
		lastSoundAt = now
		StopAudition()
		PlayFile(db.sound)
	end
end

-- Returns guid, npcID, name when the unit is a living Devilsaur.
local function GetDevilsaur(unit)
	local guid = Readable(UnitGUID(unit))
	if not guid then
		return
	end
	local unitType, _, _, _, _, id = strsplit("-", guid)
	if unitType ~= "Creature" then
		return -- also skips hunter pets, whose GUIDs start with "Pet"
	end
	local npcID = tonumber(id)
	local fallbackName = DEVILSAURS[npcID]
	if not fallbackName then
		return
	end
	local dead = UnitIsDead(unit)
	if issecretvalue and issecretvalue(dead) or dead then
		return
	end
	return guid, npcID, Readable(UnitName(unit)) or fallbackName
end

local function CheckUnit(unit)
	if not active or not unit then
		return
	end
	local guid, npcID, name = GetDevilsaur(unit)
	if not guid then
		return
	end
	local now = GetTime()
	lastSeenGUID, lastSeenName, lastSeenAt = guid, name, now
	DEVILSAURS[npcID] = name
	if lastAlert[guid] and now - lastAlert[guid] < REALERT_SECONDS then
		return
	end
	lastAlert[guid] = now
	Celebrate(npcID, name, now)
end

---------------------------------------------------------------------------
-- TAB: target the closest Devilsaur and star it
--
-- Off unless the player turns it on (db.tabOn).
--
-- TAB is borrowed with a temporary override, never rebound: only while a
-- living Devilsaur is around that hasn't had its TAB press yet, and for one
-- press. The rest of the time TAB does whatever the player has it bound to.
---------------------------------------------------------------------------

-- Targeting and marking are protected, so they must run from a secure button.
local tabButton = CreateFrame("Button", "MalacorsMerryTabButton", UIParent, "SecureActionButtonTemplate")
tabButton:SetSize(1, 1)
tabButton:SetPoint("CENTER")
tabButton:SetAlpha(0)
tabButton:EnableMouse(false)
tabButton:RegisterForClicks("AnyUp")
tabButton:SetAttribute("useOnKeyDown", false)
tabButton:SetAttribute("type1", "macro")

-- Bindings are locked in combat, except from a secure snippet like this one,
-- which hands TAB back right after the press.
SecureHandlerWrapScript(tabButton, "OnClick",
	CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate"),
	[[return nil, "release"]], [[self:ClearBindings()]])

local tabHeld = false
local tabYieldUntil = 0
local tabbed = {} -- [guid] = time of the TAB press that covered this Devilsaur
local keyHeldSince, keyCheckedAt
local keyRetryQueued = false
local refreshQueued = false
local lastPress = "none yet"

-- Estimated distance in yards; a large number when unknown.
local function GetDistance(unit)
	local ranges = LibStub and LibStub("LibRangeCheck-3.0", true)
	if ranges then
		local ok, low, high = pcall(ranges.GetRange, ranges, unit)
		if ok then
			low, high = Readable(low), Readable(high)
			if low or high then
				return ((low or 0) + (high or 100)) / 2
			end
		end
	end
	local ok, near = pcall(CheckInteractDistance, unit, 1) -- about 28 yards
	return ok and Readable(near) and 28 or 100
end

-- One TAB press covers every Devilsaur in view. Otherwise TAB would be taken
-- again as soon as it moved to another enemy, and could never cycle past.
local function IsCovered(guid)
	local at = tabbed[guid]
	if not at then
		return false
	end
	return GetTime() - at < TAB_REPEAT_SECONDS or guid == Readable(UnitGUID("target"))
end

-- Name of the closest living Devilsaur with a nameplate, by default leaving out
-- those that had their TAB press.
local function ClosestDevilsaurName(includeCovered)
	local bestName, bestDistance
	for i = 1, 40 do
		local unit = "nameplate" .. i
		if UnitExists(unit) then
			local guid, _, name = GetDevilsaur(unit)
			if guid and (includeCovered or not IsCovered(guid)) then
				local distance = GetDistance(unit)
				if not bestDistance or distance < bestDistance then
					bestName, bestDistance = name, distance
				end
			end
		end
	end
	return bestName
end

local function TabIsNormal()
	return GetBindingAction("TAB") == "TARGETNEARESTENEMY"
end

-- What TAB should look for: the closest with a nameplate, else a recent
-- sighting. A sighting may be out of reach by now, and a miss would swallow a
-- press of a custom binding, so that needs a nameplate.
local function WantedName()
	local name = ClosestDevilsaurName()
	if not name and lastSeenAt and GetTime() - lastSeenAt < SIGHTING_SECONDS
		and not IsCovered(lastSeenGUID) and TabIsNormal() then
		name = lastSeenName
	end
	return name
end

local function ReleaseTab()
	if tabHeld and not InCombatLockdown() then
		ClearOverrideBindings(tabButton)
		tabHeld = false
	end
end

-- This client won't target one particular nameplate, so target by name: the
-- game picks the nearest.
local function BuildTabMacro()
	local lines = {}
	local name = WantedName()
	if name then
		lines[1] = "/cleartarget"
		lines[2] = "/targetexact " .. name
		lines[3] = "/cleartarget [dead]"
		-- "!" sets the star without toggling off one that is already there.
		lines[4] = "/targetmarker [exists,harm,nodead] !" .. STAR
	end
	-- Nothing found (or only a corpse): do what an ordinary TAB would.
	if TabIsNormal() then
		lines[#lines + 1] = name and "/targetenemy [noexists]" or "/targetenemy"
	elseif name then
		-- A custom binding has no such stand-in: put the old target back.
		lines[#lines + 1] = "/targetlasttarget [noexists]"
		lines[#lines + 1] = "/cleartarget [dead,nohelp]" -- unless that is the corpse
	end
	return table.concat(lines, "\n"), name
end

-- A key release goes to whatever the key is bound to at that moment, so the
-- override must not change while TAB is down.
local function TabKeyIsDown()
	if not IsKeyDown("TAB") then
		keyHeldSince = nil
		return false
	end
	local now = GetTime()
	-- Checks run every 0.1 seconds during a hold; after a gap it's a new press.
	if not keyHeldSince or now - keyCheckedAt > 0.5 then
		keyHeldSince = now
	end
	keyCheckedAt = now
	return now - keyHeldSince < KEY_HOLD_LIMIT
end

local function TabIsWanted()
	return active and db.tabOn and GetTime() >= tabYieldUntil
		and GetBindingAction("TAB") ~= KEY_COMMAND -- TAB already is the Devilsaur key
		and WantedName() ~= nil
end

local function RefreshTab()
	if InCombatLockdown() then
		return
	end
	local wanted = TabIsWanted()
	if wanted == tabHeld then
		return
	end
	if TabKeyIsDown() then
		if not keyRetryQueued then
			keyRetryQueued = true
			C_Timer.After(0.1, function()
				keyRetryQueued = false
				RefreshTab()
			end)
		end
	elseif wanted then
		SetOverrideBindingClick(tabButton, true, "TAB", "MalacorsMerryTabButton", "LeftButton")
		tabHeld = true
	else
		ReleaseTab()
	end
end

---------------------------------------------------------------------------
-- The Devilsaur key: an ordinary key binding, chosen in Options or in the
-- game's own Keybindings screen, that clicks this secure button.
---------------------------------------------------------------------------

BINDING_HEADER_MALACORSMERRY = "Malacor's Merry Devilsaur Tracker"
_G["BINDING_NAME_" .. KEY_COMMAND] = "Target and star the closest Devilsaur"

local keyButton = CreateFrame("Button", "MalacorsMerryTargetButton", UIParent, "SecureActionButtonTemplate")
keyButton:SetSize(1, 1)
keyButton:SetPoint("CENTER")
keyButton:SetAlpha(0)
keyButton:EnableMouse(false)
keyButton:RegisterForClicks("AnyUp")
keyButton:SetAttribute("useOnKeyDown", false)
keyButton:SetAttribute("type1", "macro")

-- Tries every kind, the closest visible one first, so it also works without
-- nameplates and for one that turns up in the middle of a fight.
local function BuildKeyMacro()
	if not active then
		return ""
	end
	local first = ClosestDevilsaurName(true)
	local names = { first }
	for _, npcID in ipairs({ 6498, 6499, 6500, KING_MOSH_ID }) do
		if DEVILSAURS[npcID] ~= first then
			names[#names + 1] = DEVILSAURS[npcID]
		end
	end
	local macro
	repeat
		local lines = { "/cleartarget" }
		for i, name in ipairs(names) do
			lines[#lines + 1] = "/targetexact " .. (i > 1 and "[noexists][dead] " or "") .. name
		end
		lines[#lines + 1] = "/targetmarker [harm,nodead] !" .. STAR
		lines[#lines + 1] = "/targetlasttarget [noexists][dead]" -- nothing alive: keep the old target
		macro = table.concat(lines, "\n")
		names[#names] = nil -- only matters if the text was too long
	until #macro <= MACRO_LIMIT or #names == 0
	return macro
end

-- Also keeps a current macro ready for combat, when it can't be changed.
local function RefreshKey()
	if InCombatLockdown() then
		return
	end
	local macro = BuildKeyMacro()
	if keyButton:GetAttribute("macrotext1") ~= macro then
		keyButton:SetAttribute("macrotext1", macro)
	end
end

-- Runs just before combat locks bindings. If a Devilsaur is around, keep TAB
-- for one press, using a macro prepared now. A custom TAB binding is given
-- back instead, since the macro could not stand in for it.
local function PrepareForCombat()
	RefreshKey()
	RefreshTab()
	if not tabHeld or InCombatLockdown() then
		return
	end
	if TabIsNormal() and TabIsWanted() then
		tabButton:SetAttribute("macrotext1", (BuildTabMacro()))
	else
		ReleaseTab() -- even if TAB is down: there is no later chance
	end
end

-- Nameplate events come in bursts, and a removed plate lingers for a moment.
local function QueueRefreshTab()
	if refreshQueued then
		return
	end
	refreshQueued = true
	C_Timer.After(0, function()
		refreshQueued = false
		RefreshKey()
		RefreshTab()
		if tabHeld and not ClosestDevilsaurName() then
			C_Timer.After(SIGHTING_SECONDS, RefreshTab) -- let go when the sighting expires
		end
	end)
end

local pressedName
tabButton:SetScript("PreClick", function(self)
	if not InCombatLockdown() then
		local macro
		macro, pressedName = BuildTabMacro() -- current distances
		self:SetAttribute("macrotext1", macro)
	else
		pressedName = "prepared before combat"
	end
end)

-- Notes the result of a press. True if it found a Devilsaur.
local function AfterPress(lookedFor)
	local guid, _, name = GetDevilsaur("target")
	lastPress = "looked for " .. tostring(lookedFor) .. ", got " .. (name or "no Devilsaur")
		.. (InCombatLockdown() and " (in combat)" or "")
	if not guid then
		return false
	end
	local now = GetTime()
	tabbed[guid] = now
	if lastSeenGUID then
		tabbed[lastSeenGUID] = now
	end
	for i = 1, 40 do
		local inView = UnitExists("nameplate" .. i) and GetDevilsaur("nameplate" .. i)
		if inView then
			tabbed[inView] = now
		end
	end
	C_Timer.After(TAB_REPEAT_SECONDS + 0.1, RefreshTab)
	return true
end

tabButton:SetScript("PostClick", function()
	tabHeld = false -- the secure snippet has already released the binding
	if not AfterPress(pressedName) then
		-- Leave TAB normal for a while, so a miss can never trap it.
		tabYieldUntil = GetTime() + TAB_MISS_SECONDS
		C_Timer.After(TAB_MISS_SECONDS + 0.1, RefreshTab)
	end
end)

keyButton:SetScript("PreClick", RefreshKey)
keyButton:SetScript("PostClick", function()
	if active then
		AfterPress("any (Devilsaur key)")
		RefreshTab()
	end
end)

-- True or false, or nil while the game doesn't know the map.
local function InUngoro()
	if IsInInstance() then
		return false
	end
	local mapID = C_Map.GetBestMapForUnit("player")
	if not mapID then
		return nil
	end
	while mapID and mapID ~= 0 do
		if mapID == UNGORO_MAP_ID then
			return true
		end
		local info = C_Map.GetMapInfo(mapID)
		mapID = info and info.parentMapID
	end
	return false
end

local function NameplatesOn()
	return GetCVar("nameplateShowEnemies") == "1"
end

local events = CreateFrame("Frame")

local mapRetryQueued = false

local function UpdateZone()
	local inside = InUngoro()
	if inside == nil then
		-- Not the same as having left: keep things as they are and ask again.
		if not mapRetryQueued then
			mapRetryQueued = true
			C_Timer.After(2, function()
				mapRetryQueued = false
				UpdateZone()
			end)
		end
		return
	end
	if inside == active then
		return
	end
	active = inside
	if not inside then
		events:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
		events:UnregisterEvent("PLAYER_TARGET_CHANGED")
		events:UnregisterEvent("UPDATE_MOUSEOVER_UNIT")
		events:UnregisterEvent("NAME_PLATE_UNIT_REMOVED")
		wipe(lastAlert)
		wipe(tabbed)
		lastSeenGUID, lastSeenName, lastSeenAt = nil, nil, nil
		RefreshKey()
		RefreshTab()
		return
	end
	events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	events:RegisterEvent("PLAYER_TARGET_CHANGED")
	events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
	events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
	if not warnedNameplates and not NameplatesOn() then
		warnedNameplates = true
		Print("Enemy nameplates are off, so I can only spot Devilsaurs you target or mouse over.")
	end
	-- Anything already in view when we start listening.
	for i = 1, 40 do
		if UnitExists("nameplate" .. i) then
			CheckUnit("nameplate" .. i)
		end
	end
	CheckUnit("target")
	RefreshKey()
	RefreshTab()
end

events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, unit)
	if event == "PLAYER_LOGIN" then
		MalacorsMerryDevilsaurTrackerDB = MalacorsMerryDevilsaurTrackerDB or {}
		db = MalacorsMerryDevilsaurTrackerDB
		db.sound = db.sound or DEFAULT_SOUND
		ApplyPosition()
		ApplyOutfit()
		ns.CreateMinimapButton()
		self:RegisterEvent("PLAYER_ENTERING_WORLD")
		self:RegisterEvent("ZONE_CHANGED_NEW_AREA")
		self:RegisterEvent("ZONE_CHANGED")
		self:RegisterEvent("ZONE_CHANGED_INDOORS")
		self:RegisterEvent("PLAYER_REGEN_DISABLED")
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		UpdateZone()
	elseif event == "NAME_PLATE_UNIT_ADDED" then
		CheckUnit(unit)
		QueueRefreshTab()
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		QueueRefreshTab()
	elseif event == "PLAYER_REGEN_DISABLED" then
		PrepareForCombat()
	elseif event == "PLAYER_REGEN_ENABLED" then
		RefreshKey()
		RefreshTab()
	elseif event == "PLAYER_TARGET_CHANGED" then
		CheckUnit("target")
		QueueRefreshTab()
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		CheckUnit("mouseover")
		QueueRefreshTab()
	else
		UpdateZone()
		-- The map can lag behind the zone event, notably after loading screens.
		C_Timer.After(2, UpdateZone)
	end
end)

---------------------------------------------------------------------------
-- /merry
---------------------------------------------------------------------------

local function SoundNumber()
	for index, file in ipairs(SOUNDS) do
		if file == db.sound then
			return index
		end
	end
end

local function TestOrc(isKing)
	ShowOrc(isKing and DEVILSAURS[KING_MOSH_ID] or DEVILSAURS[6498], isKing)
	if not db.muted then
		StopAudition()
		PlayFile(db.sound)
	end
end

local function ToggleTab()
	db.tabOn = not db.tabOn
	RefreshTab() -- in combat this waits until the fight is over
end

-- What Options.lua needs.
ns.KEY_COMMAND = KEY_COMMAND
ns.MEDIA = MEDIA
ns.SOUND_COUNT = #SOUNDS
ns.Print = Print
ns.TestOrc = TestOrc
ns.ToggleMove = ToggleMove
ns.ToggleTab = ToggleTab
ns.ApplyOutfit = ApplyOutfit
ns.SoundNumber = SoundNumber
ns.RefreshTab = RefreshTab
function ns.GetDB()
	return db
end
function ns.SetSound(number)
	StopAudition()
	db.sound = SOUNDS[number]
	PlayFile(db.sound)
end
function ns.IsMoving()
	return orc.moving
end

local function HandleSounds(arg)
	local number = tonumber(arg)
	if number then
		if not SOUNDS[number] then
			Print("Pick a number from 1 to " .. #SOUNDS .. ".")
			return
		end
		ns.SetSound(number)
		Print("Goblin line " .. number .. " is now your Devilsaur sound.")
		return
	end
	if arg == "stop" then
		StopAudition()
		Print("Stopped.")
		return
	end
	for _, group in ipairs(SOUND_GROUPS) do
		if arg == group.key or (arg == "" and group.key == "zany") then
			Print("Playing the " .. group.label .. " goblin, lines " .. group.first .. " to " .. group.last .. ". Others: /merry sounds zany, gruff, guard or female. /merry sounds stop to end.")
			Audition(group.first, group.last)
			return
		end
	end
	Print("Try /merry sounds zany, gruff, guard, female, stop, or a number.")
end

local function ShowHelp()
	Print(active and "On the hunt in Un'Goro!" or "Resting until you reach Un'Goro Crater.")
	print("  Sound: " .. (db.muted and "muted" or "on") .. ", goblin line " .. (SoundNumber() or "?") .. ". Enemy nameplates: " .. (NameplatesOn() and "on" or "off (needed for automatic alerts)") .. ".")
	print("  |cffffd100/merry options|r - open Options (or right-click the minimap button)")
	print("  |cffffd100/merry test|r - show the alert (|cffffd100/merry test mosh|r for King Mosh)")
	print("  |cffffd100/merry sounds|r - listen to the goblin lines; add a number to pick one")
	print("  |cffffd100/merry move|r - move the orc, and again to lock it")
	print("  |cffffd100/merry mute|r - turn the sound on or off")
	print("  |cffffd100/merry tab|r - TAB targets and stars the closest Devilsaur (now " .. (db.tabOn and "on" or "off") .. ")")
	print("  |cffffd100/merry debug|r - details for a bug report")
end

-- Facts for a bug report.
local function ShowDebug()
	local plates, saurs = 0, 0
	for i = 1, 40 do
		if UnitExists("nameplate" .. i) then
			plates = plates + 1
			if GetDevilsaur("nameplate" .. i) then
				saurs = saurs + 1
			end
		end
	end
	Print("debug, version " .. tostring(C_AddOns.GetAddOnMetadata("MalacorsMerryDevilsaurTracker", "Version")))
	print("  Map " .. tostring(C_Map.GetBestMapForUnit("player")) .. ", tracking " .. tostring(active) .. ", in combat " .. tostring(InCombatLockdown()))
	print("  Enemy nameplates on: " .. tostring(NameplatesOn()) .. ", in view: " .. plates .. ", Devilsaurs: " .. saurs .. ", TAB would look for: " .. tostring(WantedName()))
	print("  TAB feature on: " .. tostring(db.tabOn or false) .. ", ready: " .. tostring(tabHeld) .. ", TAB does: " .. tostring(GetBindingAction("TAB", true)) .. ", normally: " .. tostring(GetBindingAction("TAB")))
	print("  Devilsaur key: " .. (GetBindingKey(KEY_COMMAND) or "not set"))
	print("  Last press: " .. lastPress)
end

ns.HandleSounds = HandleSounds
ns.ShowDebug = ShowDebug

SLASH_MALACORSMERRY1 = "/merry"
SlashCmdList["MALACORSMERRY"] = function(message)
	if not db then
		return
	end
	local command, arg = strtrim(message or ""):lower():match("^(%S*)%s*(.-)$")
	if command == "test" then
		TestOrc(arg == "mosh")
	elseif command == "options" or command == "config" then
		ns.ToggleOptions()
	elseif command == "sounds" or command == "sound" then
		HandleSounds(arg)
	elseif command == "move" then
		ToggleMove()
	elseif command == "mute" then
		db.muted = not db.muted
		Print(db.muted and "Sound muted." or "Sound on.")
	elseif command == "tab" then
		ToggleTab()
		Print(db.tabOn and "TAB targets and stars the closest Devilsaur when one is near." or "TAB is left alone.")
	elseif command == "debug" then
		ShowDebug()
	else
		ShowHelp()
	end
	ns.RefreshOptions()
end
