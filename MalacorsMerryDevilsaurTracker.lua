-- Malacor's Merry Devilsaur Tracker
-- Shows a happy orc and plays a goblin voice line when a living Devilsaur
-- comes into range in Un'Goro Crater. TAB targets the closest one and stars it.

local MEDIA = "Interface\\AddOns\\MalacorsMerryDevilsaurTracker\\Media\\"
local UNGORO_MAP_ID = 1449
local KING_MOSH_ID = 6584

-- NPC IDs from Wowhead's WoW Forever database.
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
local TAB_YIELD_SECONDS = 2 -- after a TAB press, TAB is normal for this long
local STAR = 1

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
orc.face:SetTexture(MEDIA .. "HappyOrc.png")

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
	orc.face:SetSize(size, size)
	orc.face:ClearAllPoints()
	orc.face:SetPoint("CENTER", orc, "CENTER", 0, 15 + lift)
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
	orc.faceSize = isKing and 190 or 128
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
	orc.faceSize = 128
	DrawFace(128, 0)
	orc.glow:Hide()
	orc.text:SetText("Drag me!")
	orc.text:SetTextColor(1, 1, 1)
	orc:SetAlpha(1)
	orc:EnableMouse(true)
	orc:Show()
	Print("Drag the orc where you want it, then type |cffffd100/merry move|r again.")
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
	if lastAlert[guid] and now - lastAlert[guid] < REALERT_SECONDS then
		return
	end
	lastAlert[guid] = now
	Celebrate(npcID, name, now)
end

---------------------------------------------------------------------------
-- TAB: target the closest Devilsaur and star it
--
-- TAB is borrowed with a temporary override, never rebound: only out of
-- combat, with a living Devilsaur in view that hasn't just been tabbed to.
-- The rest of the time TAB does whatever the player has it bound to.
---------------------------------------------------------------------------

-- Targeting and marking are protected, so they must run from a secure button.
local tabButton = CreateFrame("Button", "MalacorsMerryTabButton", UIParent, "SecureActionButtonTemplate")
tabButton:RegisterForClicks("AnyDown")
tabButton:SetAttribute("useOnKeyDown", true)
tabButton:SetAttribute("type", "macro")

local tabHeld = false
local tabYieldUntil = 0
local tabbedGUID
local refreshQueued = false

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

-- Name of the closest living Devilsaur with a nameplate.
local function ClosestDevilsaurName()
	local bestName, bestDistance
	for i = 1, 40 do
		local unit = "nameplate" .. i
		if UnitExists(unit) then
			local guid, _, name = GetDevilsaur(unit)
			if guid then
				local distance = GetDistance(unit)
				if not bestDistance or distance < bestDistance then
					bestName, bestDistance = name, distance
				end
			end
		end
	end
	return bestName
end

local function TargetIsDone()
	local guid = GetDevilsaur("target")
	if not guid then
		return false
	end
	if guid == tabbedGUID then
		return true
	end
	local mark = GetRaidTargetIndex("target")
	return issecretvalue and issecretvalue(mark) or mark == STAR
end

local function ReleaseTab()
	if tabHeld and not InCombatLockdown() then
		ClearOverrideBindings(tabButton)
		tabHeld = false
	end
end

local function RefreshTab()
	if InCombatLockdown() then
		return
	end
	local wanted = active and not db.tabOff and GetTime() >= tabYieldUntil
		and not TargetIsDone() and ClosestDevilsaurName() ~= nil
	if not wanted then
		ReleaseTab()
	elseif not tabHeld then
		SetOverrideBindingClick(tabButton, true, "TAB", "MalacorsMerryTabButton", "LeftButton")
		tabHeld = true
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
		RefreshTab()
	end)
end

-- Built on each press so it uses current distances. This client won't target
-- one particular nameplate, so target by name: the game picks the nearest.
local function BuildTabMacro()
	local lines = {}
	local name = ClosestDevilsaurName()
	if name then
		lines[1] = "/cleartarget"
		lines[2] = "/targetexact " .. name
		lines[3] = "/cleartarget [dead]"
		-- "!" sets the star without toggling off one that is already there.
		lines[4] = "/targetmarker [exists,harm,nodead] !" .. STAR
	end
	-- Nothing found (or only a corpse): do what an ordinary TAB would.
	if GetBindingAction("TAB") == "TARGETNEARESTENEMY" then
		lines[#lines + 1] = name and "/targetenemy [noexists]" or "/targetenemy"
	end
	return table.concat(lines, "\n")
end

tabButton:SetScript("PreClick", function(self)
	if not InCombatLockdown() then
		self:SetAttribute("macrotext", BuildTabMacro())
	end
end)

tabButton:SetScript("PostClick", function()
	tabbedGUID = GetDevilsaur("target")
	-- Hand TAB straight back, even if nothing was found, so it never sticks.
	tabYieldUntil = GetTime() + TAB_YIELD_SECONDS
	RefreshTab()
	C_Timer.After(TAB_YIELD_SECONDS + 0.1, RefreshTab)
end)

local function InUngoro()
	if IsInInstance() then
		return false
	end
	local mapID = C_Map.GetBestMapForUnit("player")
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

local function UpdateZone()
	local inside = InUngoro()
	if inside == active then
		return
	end
	active = inside
	if not inside then
		events:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
		events:UnregisterEvent("PLAYER_TARGET_CHANGED")
		events:UnregisterEvent("UPDATE_MOUSEOVER_UNIT")
		events:UnregisterEvent("NAME_PLATE_UNIT_REMOVED")
		events:UnregisterEvent("RAID_TARGET_UPDATE")
		wipe(lastAlert)
		tabbedGUID = nil
		RefreshTab()
		return
	end
	events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	events:RegisterEvent("PLAYER_TARGET_CHANGED")
	events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
	events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
	events:RegisterEvent("RAID_TARGET_UPDATE")
	if not warnedNameplates and not NameplatesOn() then
		warnedNameplates = true
		Print("Enemy nameplates are off, so I can only spot Devilsaurs you target or mouse over, and TAB won't pick them.")
	end
	-- Anything already in view when we start listening.
	for i = 1, 40 do
		if UnitExists("nameplate" .. i) then
			CheckUnit("nameplate" .. i)
		end
	end
	CheckUnit("target")
	RefreshTab()
end

events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, unit)
	if event == "PLAYER_LOGIN" then
		MalacorsMerryDevilsaurTrackerDB = MalacorsMerryDevilsaurTrackerDB or {}
		db = MalacorsMerryDevilsaurTrackerDB
		db.sound = db.sound or DEFAULT_SOUND
		ApplyPosition()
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
	elseif event == "NAME_PLATE_UNIT_REMOVED" or event == "RAID_TARGET_UPDATE" then
		QueueRefreshTab()
	elseif event == "PLAYER_REGEN_DISABLED" then
		ReleaseTab() -- fires just before bindings lock, so TAB is normal in combat
	elseif event == "PLAYER_REGEN_ENABLED" then
		RefreshTab()
	elseif event == "PLAYER_TARGET_CHANGED" then
		CheckUnit("target")
		QueueRefreshTab()
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		CheckUnit("mouseover")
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

local function HandleSounds(arg)
	local number = tonumber(arg)
	if number then
		if not SOUNDS[number] then
			Print("Pick a number from 1 to " .. #SOUNDS .. ".")
			return
		end
		StopAudition()
		db.sound = SOUNDS[number]
		PlayFile(db.sound)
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
	print("  |cffffd100/merry test|r - show the alert (|cffffd100/merry test mosh|r for King Mosh)")
	print("  |cffffd100/merry sounds|r - listen to the goblin lines; add a number to pick one")
	print("  |cffffd100/merry move|r - move the orc, and again to lock it")
	print("  |cffffd100/merry mute|r - turn the sound on or off")
	print("  |cffffd100/merry tab|r - TAB targets and stars the closest Devilsaur (now " .. (db.tabOff and "off" or "on") .. ")")
end

SLASH_MALACORSMERRY1 = "/merry"
SlashCmdList["MALACORSMERRY"] = function(message)
	if not db then
		return
	end
	local command, arg = strtrim(message or ""):lower():match("^(%S*)%s*(.-)$")
	if command == "test" then
		local isKing = arg == "mosh"
		ShowOrc(isKing and "King Mosh" or "Devilsaur", isKing)
		if not db.muted then
			StopAudition()
			PlayFile(db.sound)
		end
	elseif command == "sounds" or command == "sound" then
		HandleSounds(arg)
	elseif command == "move" then
		ToggleMove()
	elseif command == "mute" then
		db.muted = not db.muted
		Print(db.muted and "Sound muted." or "Sound on.")
	elseif command == "tab" then
		db.tabOff = not db.tabOff
		RefreshTab() -- in combat TAB is already normal; this applies afterwards
		Print(db.tabOff and "TAB is left alone." or "TAB targets and stars the closest Devilsaur when one is near.")
	else
		ShowHelp()
	end
end
