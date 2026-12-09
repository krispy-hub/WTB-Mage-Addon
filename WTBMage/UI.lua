local _, WTB = ...

local UI = {}
WTB.UI = UI

local COLORS = {
    bg = { 0.07, 0.05, 0.035, 0.97 },
    panel = { 0.10, 0.08, 0.05, 0.90 },
    gold = { 0.85, 0.64, 0.25, 1 },
    goldDim = { 0.45, 0.34, 0.16, 1 },
}

local mainFrame = nil
local popup = nil
local controls = {}
local pages = {}
local tabButtons = {}
local activeTab = "overview"
local resetArmedAt = 0

local function SetTextureColor(texture, color)
    texture:SetColorTexture(color[1], color[2], color[3], color[4])
end

local function AddBackground(parent, color)
    local bg = parent:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    SetTextureColor(bg, color)
    return bg
end

local function AddBorder(parent, color)
    local thickness = 2
    local edges = {
        { "TOPLEFT", "TOPRIGHT", 0, thickness },
        { "BOTTOMLEFT", "BOTTOMRIGHT", 0, thickness },
        { "TOPLEFT", "BOTTOMLEFT", thickness, 0 },
        { "TOPRIGHT", "BOTTOMRIGHT", thickness, 0 },
    }
    for _, edge in ipairs(edges) do
        local tex = parent:CreateTexture(nil, "BORDER")
        tex:SetPoint(edge[1], parent, edge[1], 0, 0)
        tex:SetPoint(edge[2], parent, edge[2], 0, 0)
        if edge[3] > 0 then tex:SetWidth(edge[3]) end
        if edge[4] > 0 then tex:SetHeight(edge[4]) end
        SetTextureColor(tex, color)
    end
end

local function AddDivider(parent, y)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, y)
    line:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, y)
    line:SetHeight(1)
    SetTextureColor(line, COLORS.goldDim)
    return line
end

local function CreateButton(parent, text, width, height)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, height)
    button:SetText(text)
    return button
end

local function CreateLabel(parent, text, template)
    local label = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
    label:SetText(text)
    label:SetJustifyH("LEFT")
    return label
end

local function SectionHeading(parent, text, y)
    local label = CreateLabel(parent, text, "GameFontNormal")
    label:SetPoint("TOPLEFT", parent, "TOPLEFT", 20, y)
    label:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
    return label
end

local function MakeDraggable(frame, savedKey)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint()
        if WTB.db and savedKey then
            WTB.db[savedKey] = { point = point, relativePoint = relativePoint, x = x, y = y }
        end
    end)
end

local function PositionFrame(frame, savedKey, defaultY)
    frame:ClearAllPoints()
    local saved = WTB.db and savedKey and WTB.db[savedKey]
    if saved and saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, defaultY or 0)
    end
end

local function CreateCheckbox(parent, label, onClick)
    local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    local text = CreateLabel(parent, label, "GameFontHighlight")
    text:SetPoint("LEFT", check, "RIGHT", 2, 0)
    check.label = text
    check:SetScript("OnClick", function(self)
        onClick(self:GetChecked() and true or false)
    end)
    return check
end

local function CreateEditBox(parent, width)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, 24)
    box:SetAutoFocus(false)
    box:SetFontObject("GameFontHighlight")
    return box
end

-- Main window with three pages: Overview (display only), Settings, Log.
-- The log is a page inside this window, so it can never hide behind it.

local ANNOUNCE_CHANNELS = { "Say", "Yell", "Guild", "Party", "Raid", "Trade", "General" }

local CHANNEL_TOGGLES = {
    { "say", "Say" }, { "yell", "Yell" },
    { "general", "General" }, { "trade", "Trade" },
    { "guild", "Guild" }, { "party", "Party" },
    { "raid", "Raid" }, { "whisper", "Whisper" },
    { "other", "Other channels" },
}

local TAB_HEIGHTS = { overview = 440, settings = 640, log = 560 }

local function ShowTab(tab)
    activeTab = tab
    if mainFrame and TAB_HEIGHTS[tab] and not (InCombatLockdown and InCombatLockdown()) then
        mainFrame:SetHeight(TAB_HEIGHTS[tab])
    end
    for name, page in pairs(pages) do
        if name == tab then page:Show() else page:Hide() end
    end
    for name, button in pairs(tabButtons) do
        if name == tab then button:LockHighlight() else button:UnlockHighlight() end
    end
    UI.RefreshMain()
    UI.RefreshLog()
end
UI.ShowTab = ShowTab

local function CreatePage(frame)
    local page = CreateFrame("Frame", nil, frame)
    page:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -92)
    page:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 16)
    AddBackground(page, COLORS.panel)
    AddBorder(page, COLORS.goldDim)
    page:Hide()
    return page
end

local function BuildOverview(page)
    local y = -28
    local function Row(labelText, template, height, indent)
        local label = CreateLabel(page, labelText, template or "GameFontNormal")
        label:SetPoint("TOPLEFT", page, "TOPLEFT", 24 + (indent or 0), y)
        local value = CreateLabel(page, "", template or "GameFontHighlight")
        value:SetPoint("TOPRIGHT", page, "TOPRIGHT", -24, y)
        value:SetJustifyH("RIGHT")
        y = y - (height or 26)
        return value
    end

    controls.net = Row("Total net gold", "GameFontNormalLarge", 40)
    AddDivider(page, y + 8)
    y = y - 12
    controls.gross = Row("Total gold", "GameFontNormal", 30)
    controls.portals = Row("Portals", "GameFontHighlight", 26, 24)
    controls.consumables = Row("Consumables", "GameFontHighlight", 26, 24)
    AddDivider(page, y + 4)
    y = y - 16
    controls.expenses = Row("Total expenses", "GameFontNormal", 36)

    SectionHeading(page, "Announce earnings", y)
    y = y - 34
    local announceLabel = CreateLabel(page, "Post to", "GameFontHighlight")
    announceLabel:SetPoint("TOPLEFT", page, "TOPLEFT", 24, y)
    controls.announceDropdown = CreateFrame("Frame", "WTBMageAnnounceDropdown", page, "UIDropDownMenuTemplate")
    controls.announceDropdown:SetPoint("TOPLEFT", page, "TOPLEFT", 84, y + 8)
    if UIDropDownMenu_SetWidth then UIDropDownMenu_SetWidth(controls.announceDropdown, 90) end
    if UIDropDownMenu_Initialize then
        UIDropDownMenu_Initialize(controls.announceDropdown, function(_, level)
            for _, channel in ipairs(ANNOUNCE_CHANNELS) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = channel
                info.checked = (WTB.db.announceChannel == channel)
                info.func = function()
                    WTB.db.announceChannel = channel
                    UIDropDownMenu_SetText(controls.announceDropdown, channel)
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end)
    end
    local announceButton = CreateButton(page, "Announce", 120, 28)
    announceButton:SetPoint("TOPRIGHT", page, "TOPRIGHT", -24, y + 2)
    announceButton:SetScript("OnClick", function() WTB.Announce() end)

    controls.status = CreateLabel(page, "", "GameFontDisableSmall")
    controls.status:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 24, 20)
    controls.status:SetWidth(360)
end

local function BuildSettings(page)
    local y = -24

    SectionHeading(page, "Monitoring", y)
    y = y - 30
    controls.enabled = CreateCheckbox(page, "Monitor chat for requests", function(checked)
        WTB.db.enabled = checked
        WTB.Print("Monitoring is " .. (checked and "on" or "off") .. ".")
    end)
    controls.enabled:SetPoint("TOPLEFT", page, "TOPLEFT", 20, y)
    y = y - 32

    controls.channelChecks = {}
    local columnX = { 36, 210 }
    for index, entry in ipairs(CHANNEL_TOGGLES) do
        local key, label = entry[1], entry[2]
        local check = CreateCheckbox(page, label, function(checked)
            WTB.db.channels[key] = checked
        end)
        local column = (index - 1) % 2 + 1
        local row = math.floor((index - 1) / 2)
        check:SetPoint("TOPLEFT", page, "TOPLEFT", columnX[column], y - row * 27)
        controls.channelChecks[key] = check
    end
    y = y - math.ceil(#CHANNEL_TOGGLES / 2) * 27 - 14

    controls.sound = CreateCheckbox(page, "Popup alert sound", function(checked)
        WTB.db.sound = checked
        if checked then pcall(PlaySound, 8959) end
    end)
    controls.sound:SetPoint("TOPLEFT", page, "TOPLEFT", 20, y)
    local soundNote = CreateLabel(page,
        "Plays the ready-check sound when a popup appears.",
        "GameFontDisableSmall")
    soundNote:SetPoint("TOPLEFT", page, "TOPLEFT", 48, y - 24)
    y = y - 62

    AddDivider(page, y + 10)
    SectionHeading(page, "Auto-invite", y)
    y = y - 30
    controls.autoInvite = CreateCheckbox(page, "Invite prompt on whispered keyword", function(checked)
        WTB.db.autoInvite = checked
        WTB.Print("Auto-invite is " .. (checked and "on" or "off")
            .. ". Keyword: \"" .. tostring(WTB.db.autoInviteKeyword) .. "\".")
    end)
    controls.autoInvite:SetPoint("TOPLEFT", page, "TOPLEFT", 20, y)
    y = y - 32
    local keywordLabel = CreateLabel(page, "Keyword", "GameFontHighlight")
    keywordLabel:SetPoint("TOPLEFT", page, "TOPLEFT", 48, y)
    controls.keyword = CreateEditBox(page, 110)
    controls.keyword:SetPoint("TOPLEFT", page, "TOPLEFT", 130, y + 4)
    local keywordSet = CreateButton(page, "Set", 56, 24)
    keywordSet:SetPoint("TOPLEFT", page, "TOPLEFT", 252, y + 4)
    local function SaveKeyword()
        local text = string.gsub(controls.keyword:GetText() or "", "^%s*(.-)%s*$", "%1")
        if text ~= "" then
            WTB.db.autoInviteKeyword = text
            WTB.Print("Auto-invite keyword set to \"" .. text .. "\".")
            controls.keyword:ClearFocus()
        end
    end
    keywordSet:SetScript("OnClick", SaveKeyword)
    controls.keyword:SetScript("OnEnterPressed", SaveKeyword)
    y = y - 48

    AddDivider(page, y + 10)
    SectionHeading(page, "Rune cost", y)
    y = y - 32
    local runeLabel = CreateLabel(page, "Rune of Portals", "GameFontHighlight")
    runeLabel:SetPoint("TOPLEFT", page, "TOPLEFT", 24, y)
    controls.runeCost = CreateEditBox(page, 70)
    controls.runeCost:SetPoint("TOPLEFT", page, "TOPLEFT", 150, y + 4)
    local runeSet = CreateButton(page, "Set", 56, 24)
    runeSet:SetPoint("TOPLEFT", page, "TOPLEFT", 232, y + 4)
    local function SaveRuneCost()
        local amount = WTB.ParseMoney(controls.runeCost:GetText())
        if amount then
            WTB.db.reagentCost = amount
            WTB.Print("Rune of Portals cost set to " .. WTB.FormatMoney(amount) .. " each.")
            controls.runeCost:ClearFocus()
            UI.RefreshMain()
        else
            WTB.Print("Enter a cost like 18s or 1g.")
        end
    end
    runeSet:SetScript("OnClick", SaveRuneCost)
    controls.runeCost:SetScript("OnEnterPressed", SaveRuneCost)
    local runeNote = CreateLabel(page,
        "Updated automatically when you buy runes from a vendor.",
        "GameFontDisableSmall")
    runeNote:SetPoint("TOPLEFT", page, "TOPLEFT", 24, y - 26)
    y = y - 62

    AddDivider(page, y + 10)
    local testButton = CreateButton(page, "Test popup", 120, 28)
    testButton:SetPoint("TOPLEFT", page, "TOPLEFT", 24, y)
    testButton:SetScript("OnClick", function()
        WTB.QueueRequest({
            name = "Testplayer",
            message = "WTB port to Ironforge, paying well",
            channel = "Trade - Ironforge",
            requestType = "portal",
            destination = "Ironforge",
            location = "Orgrimmar (Trade)",
        }, true)
    end)

    controls.resetButton = CreateButton(page, "Reset totals", 120, 28)
    controls.resetButton:SetPoint("TOPRIGHT", page, "TOPRIGHT", -24, y)
    controls.resetButton:SetScript("OnClick", function(self)
        if GetTime() - resetArmedAt < 5 then
            resetArmedAt = 0
            self:SetText("Reset totals")
            WTB.ResetData()
        else
            resetArmedAt = GetTime()
            self:SetText("Click again")
            WTB.Print("Click Reset again within 5 seconds to clear totals and the log.")
        end
    end)
end

local LOG_LABELS = {
    portal_sale = "Portal sale",
    consumable_sale = "Consumables sale",
    expense = "Expense",
    portal_cast = "Portal cast",
}

local function BuildLog(page)
    local scroll = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -34, 16)

    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(340, 10)
    scroll:SetScrollChild(child)

    local text = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
    text:SetWidth(340)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    page.logText = text
    page.logChild = child
end

local function BuildMain()
    if mainFrame then return mainFrame end
    local frame = CreateFrame("Frame", "WTBMageMainFrame", UIParent)
    frame:SetSize(440, 640)
    frame:SetFrameStrata("DIALOG")
    AddBackground(frame, COLORS.bg)
    AddBorder(frame, COLORS.gold)
    MakeDraggable(frame, "mainPoint")

    local title = CreateLabel(frame, "WTB Mage", "GameFontNormalLarge")
    title:SetPoint("TOP", frame, "TOP", 0, -14)
    title:SetJustifyH("CENTER")
    title:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])

    local close = CreateButton(frame, "X", 24, 24)
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -8)
    close:SetScript("OnClick", function() frame:Hide() end)
    if UISpecialFrames then
        table.insert(UISpecialFrames, "WTBMageMainFrame")
    end

    local tabs = {
        { "overview", "Overview" },
        { "settings", "Settings" },
        { "log", "Log" },
    }
    for index, entry in ipairs(tabs) do
        local key, label = entry[1], entry[2]
        local button = CreateButton(frame, label, 128, 28)
        button:SetPoint("TOPLEFT", frame, "TOPLEFT", 16 + (index - 1) * 136, -50)
        button:SetScript("OnClick", function() ShowTab(key) end)
        tabButtons[key] = button
    end

    pages.overview = CreatePage(frame)
    pages.settings = CreatePage(frame)
    pages.log = CreatePage(frame)
    BuildOverview(pages.overview)
    BuildSettings(pages.settings)
    BuildLog(pages.log)

    frame:Hide()
    mainFrame = frame
    ShowTab(activeTab)
    return frame
end

function UI.RefreshMain()
    if not mainFrame or not WTB.db then return end
    local totals = WTB.Totals()
    controls.net:SetText(WTB.FormatMoneyIcons(totals.net))
    controls.gross:SetText(WTB.FormatMoneyIcons(totals.gross))
    controls.portals:SetText(WTB.FormatMoneyIcons(totals.portals))
    controls.consumables:SetText(WTB.FormatMoneyIcons(totals.consumables))
    controls.expenses:SetText(WTB.FormatMoneyIcons(totals.expenses))
    if UIDropDownMenu_SetText and controls.announceDropdown then
        UIDropDownMenu_SetText(controls.announceDropdown, WTB.db.announceChannel or "Say")
    end
    controls.enabled:SetChecked(WTB.db.enabled)
    for key, check in pairs(controls.channelChecks) do
        check:SetChecked(WTB.db.channels[key])
    end
    controls.sound:SetChecked(WTB.db.sound)
    controls.autoInvite:SetChecked(WTB.db.autoInvite)
    if not controls.keyword:HasFocus() then
        controls.keyword:SetText(WTB.db.autoInviteKeyword or "inv")
    end
    if not controls.runeCost:HasFocus() then
        controls.runeCost:SetText(WTB.FormatMoney(WTB.db.reagentCost))
    end
    if controls.status then
        local localized, classFile = WTB.PlayerClass()
        local status = "Monitoring " .. (WTB.db.enabled and "ON" or "OFF")
            .. "  |  Class " .. tostring(classFile or localized or "?")
            .. "  |  Auto-invite " .. (WTB.db.autoInvite and "ON" or "OFF")
            .. " (\"" .. tostring(WTB.db.autoInviteKeyword) .. "\")"
        if WTB.lastChat then
            status = status .. "\nLast seen: " .. WTB.ShortName(WTB.lastChat.author)
                .. " \"" .. tostring(WTB.lastChat.message) .. "\" - "
                .. tostring(WTB.lastChat.result)
        else
            status = status .. "\nLast seen: nothing yet this session"
        end
        controls.status:SetText(status)
    end
end

function UI.RefreshLog()
    if not pages.log or not WTB.db then return end
    local lines = {}
    for i = #WTB.db.log, 1, -1 do
        local entry = WTB.db.log[i]
        local when = date("%m/%d %H:%M", entry.time or time())
        local label = LOG_LABELS[entry.kind] or entry.kind or "Entry"
        local amount = ""
        if entry.amount and entry.amount > 0 then
            local sign = entry.kind == "expense" and "-" or "+"
            amount = "  " .. sign .. WTB.FormatMoneyIcons(entry.amount)
        end
        local who = entry.player and ("  " .. WTB.ShortName(entry.player)) or ""
        local detail = entry.detail and entry.detail ~= "" and ("  " .. entry.detail) or ""
        table.insert(lines, when .. "  " .. label .. amount .. who .. detail)
    end
    if #lines == 0 then
        lines = { "No transactions recorded yet.", "Completed trades and portal casts will appear here." }
    end
    pages.log.logText:SetText(table.concat(lines, "\n"))
    pages.log.logChild:SetHeight(math.max(10, #lines * 15))
end

function UI.ToggleMain(tab)
    local frame = BuildMain()
    if frame:IsShown() and not tab then
        frame:Hide()
        return
    end
    PositionFrame(frame, "mainPoint", 0)
    if tab then ShowTab(tab) else UI.RefreshMain() end
    frame:Show()
end

function UI.ToggleLog()
    UI.ToggleMain("log")
end

-- Invite popup: name, location, what they said, Invite or Dismiss.

local function BuildPopup()
    if popup then return popup end
    local frame = CreateFrame("Frame", "WTBMagePopup", UIParent)
    frame:SetSize(320, 175)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    AddBackground(frame, COLORS.bg)
    AddBorder(frame, COLORS.gold)
    MakeDraggable(frame, "point")
    if UISpecialFrames then
        table.insert(UISpecialFrames, "WTBMagePopup")
    end

    local name = CreateLabel(frame, "", "GameFontNormalLarge")
    name:SetPoint("TOP", frame, "TOP", 0, -16)
    name:SetWidth(290)
    name:SetJustifyH("CENTER")
    frame.nameText = name

    local location = CreateLabel(frame, "", "GameFontHighlight")
    location:SetPoint("TOP", name, "BOTTOM", 0, -8)
    location:SetWidth(290)
    location:SetJustifyH("CENTER")
    frame.locationText = location

    local message = CreateLabel(frame, "", "GameFontHighlightSmall")
    message:SetPoint("TOP", location, "BOTTOM", 0, -10)
    message:SetWidth(280)
    message:SetJustifyH("CENTER")
    frame.messageText = message

    -- Secure macro button: the click itself runs "/invite Full Name",
    -- which the game allows, unlike an invite sent from a chat event.
    local inviteButton = CreateFrame("Button", "WTBMageInviteButton", frame,
        "SecureActionButtonTemplate, UIPanelButtonTemplate")
    inviteButton:SetSize(104, 28)
    inviteButton:SetText("Invite")
    inviteButton:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 30)
    inviteButton:RegisterForClicks("AnyUp", "AnyDown")
    inviteButton:SetAttribute("type", "macro")
    inviteButton:SetScript("PostClick", function()
        if not WTB.current then return end
        WTB.Print("Invited " .. WTB.ShortName(WTB.current.name) .. ".")
        WTB.FinishCurrent()
    end)
    frame.inviteButton = inviteButton

    local whoButton = CreateButton(frame, "Who", 64, 28)
    whoButton:SetPoint("BOTTOM", frame, "BOTTOM", 0, 30)
    whoButton:SetScript("OnClick", function()
        if WTB.current then WTB.RequestWho(WTB.current.name) end
    end)

    local dismissButton = CreateButton(frame, "Dismiss", 104, 28)
    dismissButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 30)
    dismissButton:SetScript("OnClick", function()
        WTB.FinishCurrent()
    end)

    local timer = CreateLabel(frame, "", "GameFontDisableSmall")
    timer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 10)
    frame.timerText = timer

    local queueText = CreateLabel(frame, "", "GameFontDisableSmall")
    queueText:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 10)
    queueText:SetJustifyH("RIGHT")
    frame.queueText = queueText

    frame:SetScript("OnUpdate", function(self)
        if not WTB.current then return end
        local remaining = math.ceil((WTB.current.expiresAt or 0) - GetTime())
        if remaining <= 0 then
            WTB.Print("Request from " .. WTB.ShortName(WTB.current.name) .. " expired.")
            WTB.FinishCurrent()
        else
            self.timerText:SetText(remaining .. "s")
        end
    end)

    frame:Hide()
    popup = frame
    return frame
end

function UI.RefreshPopupLocation()
    if not popup or not WTB.current then return end
    popup.locationText:SetText(WTB.current.location or "Unknown location")
end

function UI.RefreshPopupQueue()
    if not popup or not popup:IsShown() then return end
    if #WTB.queue > 0 then
        popup.queueText:SetText(#WTB.queue .. " more waiting")
    else
        popup.queueText:SetText("")
    end
end

function UI.ShowPopup()
    local request = WTB.current
    if not request then return end
    local frame = BuildPopup()
    PositionFrame(frame, "point", 160)
    frame.nameText:SetText(WTB.ShortName(request.name))
    if frame.inviteButton and not (InCombatLockdown and InCombatLockdown()) then
        frame.inviteButton:SetAttribute("macrotext",
            "/invite " .. WTB.ShortName(request.name))
    end
    frame.locationText:SetText(request.location or "Unknown location")
    frame.messageText:SetText('"' .. (request.message or "") .. '"')
    frame.timerText:SetText(WTB.POPUP_TIMEOUT .. "s")
    frame:Show()
    frame:Raise()
    UI.RefreshPopupQueue()

    if WTB.db and WTB.db.sound then
        pcall(PlaySound, 8959)
    end
end

function UI.HidePopup()
    if popup then popup:Hide() end
end
