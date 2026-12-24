-- The minimap button and the Options window.

local _, ns = ...

local TITLE = "Malacor's Merry Devilsaur Tracker"
local CONFLICT_POPUP = "MALACORSMERRY_KEY_CONFLICT"

local window
local refreshers = {}

function ns.RefreshOptions()
	if window and window:IsShown() then
		for _, refresh in ipairs(refreshers) do
			refresh()
		end
	end
end

---------------------------------------------------------------------------
-- The Devilsaur key
---------------------------------------------------------------------------

local MODIFIERS = {
	LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true,
	LALT = true, RALT = true, LMETA = true, RMETA = true, UNKNOWN = true,
}

local function KeyText(key)
	return GetBindingText(key) or key
end

-- Saves to the game's own key bindings. nil removes the key.
local function SetKey(key)
	if InCombatLockdown() then
		ns.Print("Keys can't be changed in combat.")
		return
	end
	local old = { GetBindingKey(ns.KEY_COMMAND) }
	for _, oldKey in ipairs(old) do
		SetBinding(oldKey)
	end
	if key and not SetBindingClick(key, "MalacorsMerryTargetButton", "LeftButton") then
		for _, oldKey in ipairs(old) do
			SetBindingClick(oldKey, "MalacorsMerryTargetButton", "LeftButton")
		end
		ns.Print("The game won't let " .. KeyText(key) .. " be used.")
		return
	end
	SaveBindings(GetCurrentBindingSet())
	ns.RefreshTab()
	ns.Print(key and KeyText(key) .. " now targets and stars the closest Devilsaur." or "Devilsaur key removed.")
end

StaticPopupDialogs[CONFLICT_POPUP] = {
	text = "%s is already used for:\n\n%s\n\nUse it for Devilsaurs instead?",
	button1 = YES,
	button2 = NO,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	OnAccept = function(self, key)
		SetKey(key or self.data)
		ns.RefreshOptions()
	end,
}

local function RequestKey(key)
	local current = GetBindingAction(key)
	if current == ns.KEY_COMMAND then
		return
	end
	if current and current ~= "" then
		StaticPopup_Show(CONFLICT_POPUP, KeyText(key), GetBindingName(current) or current, key)
		return
	end
	SetKey(key)
end

local function CreateKeyButton(parent)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(170, 24)
	button:RegisterForClicks("AnyUp")
	-- Listening is on only while waiting for a key: a shown frame that listens
	-- to the keyboard keeps every key from the game.
	button:EnableKeyboard(false)
	local listening = false

	local function Refresh()
		local key = GetBindingKey(ns.KEY_COMMAND)
		button:SetText(listening and "Press a key..." or key and KeyText(key) or "Not set")
	end
	refreshers[#refreshers + 1] = Refresh

	local function Stop()
		listening = false
		button:SetScript("OnKeyDown", nil)
		button:EnableKeyboard(false)
		Refresh()
	end

	local function Take(key)
		if MODIFIERS[key] then
			return -- wait for the key it goes with
		end
		local combination = CreateKeyChordStringUsingMetaKeyState(key)
		Stop()
		if key ~= "ESCAPE" then
			RequestKey(combination)
			Refresh()
		end
	end

	button:SetScript("OnClick", function(_, mouseButton)
		if listening then
			local extra = mouseButton == "MiddleButton" and 3 or tonumber(mouseButton:match("^Button(%d+)$"))
			if extra then
				Take("BUTTON" .. extra)
			else
				Stop()
			end
		elseif InCombatLockdown() then
			ns.Print("Keys can't be changed in combat.")
		elseif mouseButton == "RightButton" then
			if GetBindingKey(ns.KEY_COMMAND) then
				SetKey(nil)
			end
			Refresh()
		elseif mouseButton == "LeftButton" then
			StaticPopup_Hide(CONFLICT_POPUP)
			listening = true
			button:SetScript("OnKeyDown", function(_, key) Take(key) end)
			button:EnableKeyboard(true)
			Refresh()
		end
	end)
	button:SetScript("OnHide", function()
		if listening then
			Stop()
		end
	end)
	button:RegisterEvent("PLAYER_REGEN_DISABLED")
	button:RegisterEvent("UPDATE_BINDINGS")
	button:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_REGEN_DISABLED" then
			StaticPopup_Hide(CONFLICT_POPUP)
			if listening then
				Stop()
			end
		else
			Refresh()
		end
	end)
	return button
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function Label(text, font, x, y)
	local label = window:CreateFontString(nil, "ARTWORK", font)
	label:SetPoint("TOPLEFT", x, y)
	label:SetText(text)
	return label
end

local function Button(text, width, x, y, onClick)
	local button = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
	button:SetSize(width, 24)
	button:SetPoint("TOPLEFT", x, y)
	button:SetText(text)
	button:SetScript("OnClick", onClick)
	return button
end

local function CheckBox(text, y, isChecked, onClick)
	local box = CreateFrame("CheckButton", nil, window, "UICheckButtonTemplate")
	box:SetSize(26, 26)
	box:SetPoint("TOPLEFT", 18, y)
	Label(text, "GameFontHighlight", 48, y - 7)
	box:SetScript("OnClick", function()
		onClick()
		ns.RefreshOptions()
	end)
	refreshers[#refreshers + 1] = function()
		box:SetChecked(isChecked())
	end
end

-- Shows the goblin line's number, and takes a typed one.
local function CreateLineBox()
	local box = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
	box:SetSize(30, 24)
	box:SetAutoFocus(false) -- or it would keep the keyboard from the game
	box:SetNumeric(true)
	box:SetMaxLetters(2)
	local function Refresh()
		if not box:HasFocus() then
			box:SetText(ns.SoundNumber() or "")
		end
	end
	refreshers[#refreshers + 1] = Refresh
	box:SetScript("OnEnterPressed", function()
		local number = tonumber(box:GetText())
		if number and number >= 1 and number <= ns.SOUND_COUNT then
			ns.SetSound(number)
		else
			ns.Print("Pick a number from 1 to " .. ns.SOUND_COUNT .. ".")
		end
		box:ClearFocus()
	end)
	box:SetScript("OnEscapePressed", box.ClearFocus)
	box:SetScript("OnEditFocusLost", Refresh)
	return box
end

local function ApplyMinimap()
	local icon = LibStub("LibDBIcon-1.0")
	if ns.GetDB().minimap.hide then
		icon:Hide("MalacorsMerryDevilsaurTracker")
	else
		icon:Show("MalacorsMerryDevilsaurTracker")
	end
end

local function CreateWindow()
	local db = ns.GetDB()
	window = CreateFrame("Frame", "MalacorsMerryOptionsFrame", UIParent, "BasicFrameTemplateWithInset")
	window:Hide()
	window:SetSize(400, 424)
	window:SetPoint("CENTER")
	window:SetFrameStrata("DIALOG")
	window:SetToplevel(true)
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window:SetMovable(true)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", window.StartMoving)
	window:SetScript("OnDragStop", window.StopMovingOrSizing)
	window:SetScript("OnShow", ns.RefreshOptions)
	UISpecialFrames[#UISpecialFrames + 1] = "MalacorsMerryOptionsFrame" -- Escape closes it

	local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOP", 0, -5)
	title:SetText(TITLE)

	Label("Devilsaur key", "GameFontNormal", 22, -40)
	CreateKeyButton(window):SetPoint("TOPLEFT", 200, -34)
	local hint = Label("Targets and stars the closest Devilsaur. Click, then press a key. Right-click removes it, Escape cancels.", "GameFontHighlightSmall", 22, -64)
	hint:SetWidth(356)
	hint:SetJustifyH("LEFT")

	CheckBox("TAB targets and stars too (experimental)", -98,
		function() return db.tabOn end, ns.ToggleTab)
	CheckBox("Play the goblin", -126,
		function() return not db.muted end, function() db.muted = not db.muted end)
	CheckBox("Holiday outfit", -154,
		function() return not db.holidayOff end, function()
			db.holidayOff = not db.holidayOff
			ns.ApplyOutfit()
		end)
	CheckBox("Minimap button (/merry options also opens this)", -182,
		function() return not db.minimap.hide end, function()
			db.minimap.hide = not db.minimap.hide
			ApplyMinimap()
		end)

	CheckBox("Unlock the orc, then drag him where you want", -210,
		ns.IsMoving, ns.ToggleMove)

	Label("Goblin line", "GameFontNormal", 22, -250)
	CreateLineBox():SetPoint("TOPLEFT", 244, -244)
	Label("of " .. ns.SOUND_COUNT, "GameFontHighlight", 280, -250)
	local function Step(by)
		return function()
			ns.SetSound(((ns.SoundNumber() or 1) - 1 + by) % ns.SOUND_COUNT + 1)
			ns.RefreshOptions()
		end
	end
	Button("<", 30, 200, -244, Step(-1))
	Button(">", 30, 322, -244, Step(1))
	local lineHint = Label("Use the arrows, or type a number and press Enter. It plays the line and picks it.", "GameFontHighlightSmall", 22, -274)
	lineHint:SetWidth(356)
	lineHint:SetJustifyH("LEFT")

	Label("Listen to every line of a voice", "GameFontNormal", 22, -306)
	for i, voice in ipairs({ { "Cheerful", "zany" }, { "Gruff", "gruff" }, { "Guard", "guard" }, { "Female", "female" }, { "Stop", "stop" } }) do
		Button(voice[1], 68, 22 + (i - 1) * 72, -324, function() ns.HandleSounds(voice[2]) end)
	end

	Button("Show the orc", 116, 22, -366, function() ns.TestOrc(false) end)
	Button("Show King Mosh", 116, 142, -366, function() ns.TestOrc(true) end)
	Button("Debug report", 116, 262, -366, ns.ShowDebug)
	Label("The debug report and the line numbers appear in chat.", "GameFontHighlightSmall", 22, -396)
end

function ns.ToggleOptions()
	if not window then
		CreateWindow()
	end
	window:SetShown(not window:IsShown())
end

---------------------------------------------------------------------------
-- The minimap button
---------------------------------------------------------------------------

function ns.CreateMinimapButton()
	local db = ns.GetDB()
	db.minimap = db.minimap or {}
	local launcher = LibStub("LibDataBroker-1.1"):NewDataObject("MalacorsMerryDevilsaurTracker", {
		type = "launcher",
		label = TITLE,
		icon = ns.MEDIA .. "HappyOrc.png",
		OnClick = function(_, mouseButton)
			if mouseButton == "RightButton" then
				ns.ToggleOptions()
			else
				ns.TestOrc(false)
			end
		end,
		OnTooltipShow = function(tooltip)
			tooltip:AddLine(TITLE)
			tooltip:AddLine("Right-click: Options", 1, 1, 1)
			tooltip:AddLine("Left-click: show the orc", 1, 1, 1)
			tooltip:AddLine("Drag: move this button", 1, 1, 1)
		end,
	})
	LibStub("LibDBIcon-1.0"):Register("MalacorsMerryDevilsaurTracker", launcher, db.minimap)
end
