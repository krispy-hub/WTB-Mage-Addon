local ADDON_NAME, WTB = ...

WTB.version = "0.1.0"

local POPUP_TIMEOUT = 90 -- seconds before an unanswered popup moves on
local DEDUPE_WINDOW = 60 -- seconds before the same player can pop up again

local defaults = {
    enabled = true,
    sound = true,
    point = nil, -- saved popup position { point, relativePoint, x, y }
}

local queue = {}        -- pending requests, shown one at a time
local current = nil     -- request currently shown in the popup
local recent = {}       -- [playerName] = time of last popup, for dedupe
local popup = nil
local popupExpiresAt = 0

local COLORS = {
    bg = { 0.07, 0.05, 0.035, 0.97 },
    panel = { 0.04, 0.03, 0.02, 0.85 },
    gold = { 0.85, 0.64, 0.25, 1 },
    goldDim = { 0.45, 0.34, 0.16, 1 },
}

local function CopyDefaults(src, dst)
    for key, value in pairs(src) do
        if type(value) == "table" then
            if type(dst[key]) ~= "table" then dst[key] = {} end
            CopyDefaults(value, dst[key])
        elseif dst[key] == nil then
            dst[key] = value
        end
    end
end

local function Print(message)
    print("|cff69ccf0WTB Mage|r: " .. tostring(message))
end

local function IsMage()
    local _, classFile = UnitClass("player")
    return classFile == "MAGE"
end

local function ShortName(name)
    if not name then return "Unknown" end
    return (string.gsub(name, "%-.*$", ""))
end

-- Turns a message into padded lowercase words: "WTB port to IF!"
-- becomes " wtb port to if ", so whole-word checks are simple finds.
local function Normalize(message)
    local text = string.lower(message or "")
    text = string.gsub(text, "[^%a]", " ")
    text = string.gsub(text, "%s+", " ")
    return " " .. text .. " "
end

local function IsPortRequest(message)
    local text = Normalize(message)
    if not string.find(text, " wtb ", 1, true) then return false end
    if string.find(text, " port ", 1, true) then return true end
    if string.find(text, " ports ", 1, true) then return true end
    if string.find(text, " portal ", 1, true) then return true end
    return false
end

local DESTINATIONS = {
    { "stormwind", "Stormwind" }, { " sw ", "Stormwind" },
    { "ironforge", "Ironforge" }, { " to if ", "Ironforge" },
    { "darnassus", "Darnassus" }, { " darn ", "Darnassus" },
    { "exodar", "Exodar" },
    { "orgrimmar", "Orgrimmar" }, { " org ", "Orgrimmar" },
    { "thunder bluff", "Thunder Bluff" }, { " tb ", "Thunder Bluff" },
    { "undercity", "Undercity" }, { " uc ", "Undercity" },
    { "silvermoon", "Silvermoon" }, { " sm ", "Silvermoon" },
    { "shattrath", "Shattrath" }, { " shatt ", "Shattrath" },
    { "dalaran", "Dalaran" }, { " dal ", "Dalaran" },
}

local function FindDestination(message)
    local text = Normalize(message)
    for _, entry in ipairs(DESTINATIONS) do
        if string.find(text, entry[1], 1, true) then
            return entry[2]
        end
    end
    return nil
end

local function InvitePlayer(name)
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        C_PartyInfo.InviteUnit(name)
    elseif InviteUnit then
        InviteUnit(name)
    elseif InviteToGroup then
        InviteToGroup(name)
    else
        Print("Could not find the invite function. Invite " .. ShortName(name) .. " manually.")
        return false
    end
    return true
end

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

local ShowNext -- forward declaration

local function FinishCurrent()
    current = nil
    if popup then popup:Hide() end
    ShowNext()
end

local function BuildPopup()
    if popup then return popup end

    local frame = CreateFrame("Frame", "WTBMagePopup", UIParent)
    frame:SetSize(340, 190)
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint()
        if WTB.db then
            WTB.db.point = { point = point, relativePoint = relativePoint, x = x, y = y }
        end
    end)
    frame:SetScript("OnUpdate", function(self)
        if not current then return end
        local remaining = math.ceil(popupExpiresAt - GetTime())
        if remaining <= 0 then
            Print("Request from " .. ShortName(current.name) .. " expired.")
            FinishCurrent()
        elseif self.timerText then
            self.timerText:SetText("Expires in " .. remaining .. "s")
        end
    end)
    AddBackground(frame, COLORS.bg)
    AddBorder(frame, COLORS.gold)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", frame, "TOP", 0, -14)
    title:SetText("WTB Port")
    title:SetTextColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])

    local question = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    question:SetPoint("TOP", title, "BOTTOM", 0, -10)
    question:SetWidth(310)
    question:SetJustifyH("CENTER")
    frame.questionText = question

    local detail = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detail:SetPoint("TOP", question, "BOTTOM", 0, -8)
    detail:SetWidth(310)
    detail:SetJustifyH("CENTER")
    frame.detailText = detail

    local message = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    message:SetPoint("TOP", detail, "BOTTOM", 0, -6)
    message:SetWidth(310)
    message:SetJustifyH("CENTER")
    frame.messageText = message

    local inviteButton = CreateButton(frame, "Invite", 130, 28)
    inviteButton:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 24, 34)
    inviteButton:SetScript("OnClick", function()
        if not current then return end
        local name = current.name
        if InvitePlayer(name) then
            Print("Invited " .. ShortName(name) .. ".")
        end
        FinishCurrent()
    end)

    local dismissButton = CreateButton(frame, "Dismiss", 130, 28)
    dismissButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -24, 34)
    dismissButton:SetScript("OnClick", function()
        FinishCurrent()
    end)

    local timer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    timer:SetPoint("BOTTOM", frame, "BOTTOM", 0, 12)
    frame.timerText = timer

    local queueText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    queueText:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 12)
    frame.queueText = queueText

    frame:Hide()
    popup = frame
    return frame
end

local function PositionPopup(frame)
    frame:ClearAllPoints()
    local saved = WTB.db and WTB.db.point
    if saved and saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
    end
end

ShowNext = function()
    if current or #queue == 0 then return end
    current = table.remove(queue, 1)
    popupExpiresAt = GetTime() + POPUP_TIMEOUT

    local frame = BuildPopup()
    PositionPopup(frame)
    frame.questionText:SetText("Invite " .. ShortName(current.name) .. "?")

    local detail = current.channel or "Chat"
    if current.destination then
        detail = detail .. "  |  Port to " .. current.destination
    end
    frame.detailText:SetText(detail)
    frame.messageText:SetText('"' .. (current.message or "") .. '"')
    if #queue > 0 then
        frame.queueText:SetText(#queue .. " more waiting")
    else
        frame.queueText:SetText("")
    end
    frame.timerText:SetText("Expires in " .. POPUP_TIMEOUT .. "s")
    frame:Show()

    if WTB.db and WTB.db.sound then
        -- Ready-check style alert; pcall in case the sound id differs.
        pcall(PlaySound, 8959)
    end
end

local function QueueRequest(name, message, channel, force)
    if not name or name == "" then return end

    local now = GetTime()
    if not force and recent[name] and (now - recent[name]) < DEDUPE_WINDOW then return end
    for _, pending in ipairs(queue) do
        if pending.name == name then return end
    end
    if current and current.name == name then return end
    recent[name] = now

    table.insert(queue, {
        name = name,
        message = message,
        channel = channel,
        destination = FindDestination(message),
    })
    ShowNext()
    -- If a popup is already open, refresh its waiting count.
    if popup and popup:IsShown() and current then
        if #queue > 0 then
            popup.queueText:SetText(#queue .. " more waiting")
        else
            popup.queueText:SetText("")
        end
    end
end

local CHANNEL_LABELS = {
    CHAT_MSG_SAY = "Say",
    CHAT_MSG_YELL = "Yell",
    CHAT_MSG_WHISPER = "Whisper",
}

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("CHAT_MSG_SAY")
frame:RegisterEvent("CHAT_MSG_YELL")
frame:RegisterEvent("CHAT_MSG_CHANNEL")
frame:RegisterEvent("CHAT_MSG_WHISPER")
frame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4, _, _, _, _, _, _, _, arg12)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            WTBMageDB = WTBMageDB or {}
            CopyDefaults(defaults, WTBMageDB)
            WTB.db = WTBMageDB
        end
        return
    end

    if event == "PLAYER_LOGIN" then
        if IsMage() then
            Print("loaded. Watching chat for WTB port. Type /wtbmage for options.")
        else
            Print("loaded. Chat watching only runs on Mage characters. Type /wtbmage test to preview the popup.")
        end
        return
    end

    -- Chat events: arg1 = message, arg2 = author, arg4 = channel name,
    -- arg12 = author GUID.
    if not WTB.db or not WTB.db.enabled then return end
    if not IsMage() then return end
    if arg12 and UnitGUID and arg12 == UnitGUID("player") then return end
    if arg2 and ShortName(arg2) == UnitName("player") then return end
    if not IsPortRequest(arg1) then return end

    local channel = CHANNEL_LABELS[event]
    if event == "CHAT_MSG_CHANNEL" then
        channel = arg4 or "Channel"
        -- Channel names arrive like "2. Trade - City"; keep them readable.
        channel = string.gsub(channel, "^%d+%.%s*", "")
    end
    QueueRequest(arg2, arg1, channel)
end)

SLASH_WTBMAGE1 = "/wtbmage"
SLASH_WTBMAGE2 = "/wtbport"
SlashCmdList["WTBMAGE"] = function(input)
    local command = string.lower(string.gsub(input or "", "^%s*(.-)%s*$", "%1"))
    if command == "test" then
        QueueRequest("Testplayer", "WTB port to Ironforge, paying well", "Trade", true)
    elseif command == "on" then
        WTB.db.enabled = true
        Print("Chat watching is on.")
    elseif command == "off" then
        WTB.db.enabled = false
        Print("Chat watching is off.")
    elseif command == "sound on" then
        WTB.db.sound = true
        Print("Alert sound is on.")
    elseif command == "sound off" then
        WTB.db.sound = false
        Print("Alert sound is off.")
    elseif command == "reset" then
        WTB.db.point = nil
        if popup then PositionPopup(popup) end
        Print("Popup position reset.")
    else
        Print("Version " .. WTB.version
            .. ". Watching: " .. (WTB.db.enabled and "on" or "off")
            .. ", sound: " .. (WTB.db.sound and "on" or "off")
            .. ". Commands: test, on, off, sound on, sound off, reset.")
    end
end
