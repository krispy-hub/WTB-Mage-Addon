local _, WTB = ...

local UI = {}
WTB.UI = UI

local COLORS = {
    bg = { 0.07, 0.05, 0.035, 0.97 },
    panel = { 0.04, 0.03, 0.02, 0.85 },
    gold = { 0.85, 0.64, 0.25, 1 },
    goldDim = { 0.45, 0.34, 0.16, 1 },
}

local mainFrame = nil
local logFrame = nil
local popup = nil
local controls = {}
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

local function CreateWindow(name, width, height, title)
    local frame = CreateFrame("Frame", name, UIParent)
    frame:SetSize(width, height)
    frame:SetFrameStrata("DIALOG")
    AddBackground(frame, COLORS.bg)
    AddBorder(frame, COLORS.gold)

    local titleText = CreateLabel(frame, title, "GameFontNormalLarge")
    titleText:SetPoint("TOP", frame, "TOP", 0, -14)
    titleText:SetJustifyH("CENTER")
    titleText:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
    frame.titleText = titleText

    local close = CreateButton(frame, "X", 24, 24)
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -8)
    close:SetScript("OnClick", function() frame:Hide() end)

    if UISpecialFrames then
        table.insert(UISpecialFrames, name)
    end
    frame:Hide()
    return frame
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

-- Main window ------------------------------------------------------------

local ANNOUNCE_CHANNELS = { "Say", "Yell", "Guild", "Party", "Raid", "Trade", "General" }

local CHANNEL_TOGGLES = {
    { "say", "Say" }, { "yell", "Yell" },
    { "general", "General" }, { "trade", "Trade" },
    { "guild", "Guild" }, { "party", "Party" },
    { "raid", "Raid" }, { "whisper", "Whisper" },
    { "other", "Other channels" },
}

local function BuildMain()
    if mainFrame then return mainFrame end
    local frame = CreateWindow("WTBMageMainFrame", 380, 640, "WTB Mage")
    MakeDraggable(frame, "mainPoint")

    local y = -52
    local function Row(labelText, template, height)
        local label = CreateLabel(frame, labelText, template or "GameFontNormal")
        label:SetPoint("TOPLEFT", frame, "TOPLEFT", 24, y)
        local value = CreateLabel(frame, "", template or "GameFontHighlight")
        value:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -24, y)
        value:SetJustifyH("RIGHT")
        y = y - (height or 22)
        return value
    end

    controls.net = Row("Total net gold", "GameFontNormalLarge", 30)
    controls.gross = Row("Total gold", "GameFontNormal", 24)
    controls.portals = Row("    Portals")
    controls.consumables = Row("    Consumables")
    controls.expenses = Row("Total expenses", "GameFontNormal", 30)

    -- Rune cost
    local runeLabel = CreateLabel(frame, "Rune of Portals cost", "GameFontNormal")
    runeLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 24, y)
    controls.runeCost = CreateEditBox(frame, 70)
    controls.runeCost:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -96, y + 4)
    local runeSet = CreateButton(frame, "Set", 56, 24)
    runeSet:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -24, y + 4)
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
    y = y - 24
    local runeNote = CreateLabel(frame,
        "Updated automatically when you buy runes from a vendor.",
        "GameFontDisableSmall")
    runeNote:SetPoint("TOPLEFT", frame, "TOPLEFT", 24, y)
    y = y - 32

    -- Announce
    local announceLabel = CreateLabel(frame, "Announce earnings to", "GameFontNormal")
    announceLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 24, y)
    controls.announceDropdown = CreateFrame("Frame", "WTBMageAnnounceDropdown", frame, "UIDropDownMenuTemplate")
    controls.announceDropdown:SetPoint("TOPLEFT", frame, "TOPLEFT", 150, y + 6)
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
    y = y - 34
    local announceButton = CreateButton(frame, "Announce earnings", 180, 28)
    announceButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 24, y)
    announceButton:SetScript("OnClick", function() WTB.Announce() end)
    y = y - 42

    -- Monitoring toggles
    controls.enabled = CreateCheckbox(frame, "Monitor chat for requests", function(checked)
        WTB.db.enabled = checked
        WTB.Print("Monitoring is " .. (checked and "on" or "off") .. ".")
    end)
    controls.enabled:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, y)
    y = y - 30

    controls.channelChecks = {}
    local columnX = { 36, 200 }
    for index, entry in ipairs(CHANNEL_TOGGLES) do
        local key, label = entry[1], entry[2]
        local check = CreateCheckbox(frame, label, function(checked)
            WTB.db.channels[key] = checked
        end)
        local column = (index - 1) % 2 + 1
        local row = math.floor((index - 1) / 2)
        check:SetPoint("TOPLEFT", frame, "TOPLEFT", columnX[column], y - row * 26)
        controls.channelChecks[key] = check
    end
    y = y - math.ceil(#CHANNEL_TOGGLES / 2) * 26 - 8

    controls.sound = CreateCheckbox(frame, "Popup alert sound", function(checked)
        WTB.db.sound = checked
    end)
    controls.sound:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, y)
    y = y - 34

    -- Auto-invite
    controls.autoInvite = CreateCheckbox(frame, "Auto-invite on whispered keyword", function(checked)
        WTB.db.autoInvite = checked
        WTB.Print("Auto-invite is " .. (checked and "on" or "off") .. ".")
    end)
    controls.autoInvite:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, y)
    y = y - 30
    local keywordLabel = CreateLabel(frame, "Keyword", "GameFontNormal")
    keywordLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 48, y)
    controls.keyword = CreateEditBox(frame, 110)
    controls.keyword:SetPoint("TOPLEFT", frame, "TOPLEFT", 130, y + 4)
    local keywordSet = CreateButton(frame, "Set", 56, 24)
    keywordSet:SetPoint("TOPLEFT", frame, "TOPLEFT", 252, y + 4)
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
    y = y - 42

    -- Bottom buttons
    local logButton = CreateButton(frame, "View log", 110, 28)
    logButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 24, y)
    logButton:SetScript("OnClick", function() UI.ToggleLog() end)

    local testButton = CreateButton(frame, "Test popup", 110, 28)
    testButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 142, y)
    testButton:SetScript("OnClick", function()
        WTB.QueueRequest({
            name = "Testplayer",
            message = "WTB port to Ironforge, paying well",
            channel = "Trade - Ironforge",
            requestType = "portal",
            destination = "Ironforge",
            location = "In a city (Trade chat)",
        }, true)
    end)

    controls.resetButton = CreateButton(frame, "Reset totals", 110, 28)
    controls.resetButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 260, y)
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

    mainFrame = frame
    return frame
end

function UI.RefreshMain()
    if not mainFrame or not WTB.db then return end
    local totals = WTB.Totals()
    controls.net:SetText(WTB.FormatMoney(totals.net))
    controls.gross:SetText(WTB.FormatMoney(totals.gross))
    controls.portals:SetText(WTB.FormatMoney(totals.portals))
    controls.consumables:SetText(WTB.FormatMoney(totals.consumables))
    controls.expenses:SetText(WTB.FormatMoney(totals.expenses))
    if not controls.runeCost:HasFocus() then
        controls.runeCost:SetText(WTB.FormatMoney(WTB.db.reagentCost))
    end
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
end

function UI.ToggleMain()
    local frame = BuildMain()
    if frame:IsShown() then
        frame:Hide()
    else
        PositionFrame(frame, "mainPoint", 0)
        UI.RefreshMain()
        frame:Show()
    end
end

-- Log window -------------------------------------------------------------

local LOG_LABELS = {
    portal_sale = "Portal sale",
    consumable_sale = "Consumables sale",
    expense = "Expense",
    portal_cast = "Portal cast",
}

local function BuildLog()
    if logFrame then return logFrame end
    local frame = CreateWindow("WTBMageLogFrame", 540, 440, "WTB Mage Log")
    MakeDraggable(frame, nil)

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -52)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -36, 20)

    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(470, 10)
    scroll:SetScrollChild(child)

    local text = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
    text:SetWidth(470)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    frame.logText = text
    frame.logChild = child

    logFrame = frame
    return frame
end

function UI.RefreshLog()
    if not logFrame or not WTB.db then return end
    local lines = {}
    for i = #WTB.db.log, 1, -1 do
        local entry = WTB.db.log[i]
        local when = date("%m/%d %H:%M", entry.time or time())
        local label = LOG_LABELS[entry.kind] or entry.kind or "Entry"
        local amount = ""
        if entry.amount and entry.amount > 0 then
            local sign = entry.kind == "expense" and "-" or "+"
            amount = "  " .. sign .. WTB.FormatMoney(entry.amount)
        end
        local who = entry.player and ("  " .. WTB.ShortName(entry.player)) or ""
        local detail = entry.detail and entry.detail ~= "" and ("  " .. entry.detail) or ""
        table.insert(lines, when .. "  " .. label .. amount .. who .. detail)
    end
    if #lines == 0 then
        lines = { "No transactions recorded yet. Completed trades and portal casts will appear here." }
    end
    local text = table.concat(lines, "\n")
    logFrame.logText:SetText(text)
    logFrame.logChild:SetHeight(math.max(10, #lines * 15))
end

function UI.ToggleLog()
    local frame = BuildLog()
    if frame:IsShown() then
        frame:Hide()
    else
        PositionFrame(frame, nil, 0)
        UI.RefreshLog()
        frame:Show()
    end
end

-- Invite popup -----------------------------------------------------------

local function BuildPopup()
    if popup then return popup end
    local frame = CreateWindow("WTBMagePopup", 360, 250, "WTB Port")
    MakeDraggable(frame, "point")

    local question = CreateLabel(frame, "", "GameFontNormal")
    question:SetPoint("TOP", frame, "TOP", 0, -48)
    question:SetWidth(330)
    question:SetJustifyH("CENTER")
    frame.questionText = question

    local detail = CreateLabel(frame, "", "GameFontHighlightSmall")
    detail:SetPoint("TOP", question, "BOTTOM", 0, -8)
    detail:SetWidth(330)
    detail:SetJustifyH("CENTER")
    frame.detailText = detail

    local location = CreateLabel(frame, "", "GameFontHighlightSmall")
    location:SetPoint("TOP", detail, "BOTTOM", 0, -4)
    location:SetWidth(330)
    location:SetJustifyH("CENTER")
    frame.locationText = location

    local message = CreateLabel(frame, "", "GameFontDisableSmall")
    message:SetPoint("TOP", location, "BOTTOM", 0, -6)
    message:SetWidth(330)
    message:SetJustifyH("CENTER")
    frame.messageText = message

    local inviteButton = CreateButton(frame, "Invite", 120, 30)
    inviteButton:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 20, 36)
    inviteButton:SetScript("OnClick", function()
        if not WTB.current then return end
        local name = WTB.current.name
        if WTB.InvitePlayer(name) then
            WTB.Print("Invited " .. WTB.ShortName(name) .. ".")
        end
        WTB.FinishCurrent()
    end)

    local whoButton = CreateButton(frame, "Who", 64, 30)
    whoButton:SetPoint("BOTTOM", frame, "BOTTOM", 0, 36)
    whoButton:SetScript("OnClick", function()
        if not WTB.current then return end
        -- Addons cannot send /who automatically, so put the command in the
        -- chat box ready to send with Enter.
        local command = "/who " .. WTB.ShortName(WTB.current.name)
        if ChatFrame_OpenChat then
            ChatFrame_OpenChat(command)
        else
            WTB.Print("Type " .. command .. " to check their location.")
        end
    end)

    local dismissButton = CreateButton(frame, "Dismiss", 120, 30)
    dismissButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -20, 36)
    dismissButton:SetScript("OnClick", function()
        WTB.FinishCurrent()
    end)

    local timer = CreateLabel(frame, "", "GameFontDisableSmall")
    timer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 12)
    frame.timerText = timer

    local queueText = CreateLabel(frame, "", "GameFontDisableSmall")
    queueText:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 12)
    queueText:SetJustifyH("RIGHT")
    frame.queueText = queueText

    frame:SetScript("OnUpdate", function(self)
        if not WTB.current then return end
        local remaining = math.ceil((WTB.current.expiresAt or 0) - GetTime())
        if remaining <= 0 then
            WTB.Print("Request from " .. WTB.ShortName(WTB.current.name) .. " expired.")
            WTB.FinishCurrent()
        else
            self.timerText:SetText("Expires in " .. remaining .. "s")
        end
    end)

    popup = frame
    return frame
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

    if request.requestType == "consumable" then
        frame.titleText:SetText("WTB Consumables")
    else
        frame.titleText:SetText("WTB Port")
    end
    frame.questionText:SetText("Invite " .. WTB.ShortName(request.name) .. "?")

    local detail = request.channel or "Chat"
    if request.destination then
        detail = detail .. "  |  Port to " .. request.destination
    end
    frame.detailText:SetText(detail)
    frame.locationText:SetText("Location: " .. (request.location or "Unknown"))
    frame.messageText:SetText('"' .. (request.message or "") .. '"')
    frame.timerText:SetText("Expires in " .. WTB.POPUP_TIMEOUT .. "s")
    frame:Show()
    UI.RefreshPopupQueue()

    if WTB.db and WTB.db.sound then
        pcall(PlaySound, 8959)
    end
end

function UI.HidePopup()
    if popup then popup:Hide() end
end
