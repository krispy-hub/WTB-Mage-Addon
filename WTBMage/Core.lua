local ADDON_NAME, WTB = ...

WTB.version = "0.5.0"
WTB.debug = false
WTB.lastChat = nil -- diagnostics: last whisper/request the addon saw
WTB.POPUP_TIMEOUT = 20 -- seconds before an unanswered popup moves on
local DEDUPE_WINDOW = 60 -- seconds before the same player can pop up again
local RUNE_OF_PORTALS_ID = 17032
local MAX_LOG_ENTRIES = 500

local defaults = {
    enabled = true, -- master toggle for chat monitoring, popups, auto-invite
    sound = true,
    point = nil, -- saved popup position
    mainPoint = nil, -- saved main window position
    channels = {
        say = true,
        yell = true,
        general = true,
        trade = true,
        guild = false,
        party = false,
        raid = false,
        whisper = true,
        other = false, -- any other joined chat channel
    },
    autoInvite = false,
    autoInviteKeyword = "inv",
    announceChannel = "Say",
    reagentCost = 1800, -- copper, 18s until a vendor purchase or manual edit says otherwise
    totals = {
        portals = 0, -- copper earned from portal sales
        consumables = 0, -- copper earned from conjured water/food sales
        expenses = 0, -- copper spent on portal runes
    },
    log = {}, -- { time, kind, player, amount, detail }
}

WTB.queue = {}
WTB.current = nil
local recent = {}
local invitedCustomers = {} -- [shortName] = time we invited them from a popup/auto-invite
local lastPortalCast = nil -- { destination, time }
local pendingCast = nil -- { destination, runeCount }
local tradeState = nil
local merchantState = nil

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

function WTB.Print(message)
    print("|cff69ccf0WTB Mage|r: " .. tostring(message))
end

function WTB.IsSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

function WTB.PlayerClass()
    local localized, classFile, classID = UnitClass("player")
    if WTB.IsSecret(classFile) then classFile = nil end
    if WTB.IsSecret(localized) then localized = nil end
    return localized, classFile, classID
end

function WTB.IsMage()
    local localized, classFile, classID = WTB.PlayerClass()
    return classFile == "MAGE" or localized == "Mage" or classID == 8
end

-- WoW Forever names are First Surname, sometimes written First-Surname.
-- Preserve both parts; invites need the full name.
function WTB.ShortName(name)
    if not name or WTB.IsSecret(name) then return "Unknown" end
    return (string.gsub(name, "%-", " "))
end

-- Money helpers. All amounts are stored in copper.
function WTB.FormatMoney(copper)
    copper = math.floor(tonumber(copper) or 0)
    if copper == 0 then return "0g" end
    local sign = ""
    if copper < 0 then
        sign = "-"
        copper = -copper
    end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local coins = copper % 100
    local parts = {}
    if gold > 0 then table.insert(parts, gold .. "g") end
    if silver > 0 then table.insert(parts, silver .. "s") end
    if coins > 0 then table.insert(parts, coins .. "c") end
    return sign .. table.concat(parts, " ")
end

-- Same amount with coin icons, for display in the window and log.
-- Always shows gold, silver, and copper so the columns line up.
function WTB.FormatMoneyIcons(copper)
    copper = math.floor(tonumber(copper) or 0)
    local sign = ""
    if copper < 0 then
        sign = "-"
        copper = -copper
    end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local coins = copper % 100
    return sign
        .. gold .. "|TInterface\\MoneyFrame\\UI-GoldIcon:13:13|t "
        .. silver .. "|TInterface\\MoneyFrame\\UI-SilverIcon:13:13|t "
        .. coins .. "|TInterface\\MoneyFrame\\UI-CopperIcon:13:13|t"
end

-- Accepts "1g", "18s", "1g 50s", "1800c", or a plain number meaning silver.
function WTB.ParseMoney(text)
    if not text then return nil end
    text = string.lower(tostring(text))
    local gold = tonumber(string.match(text, "(%d+)%s*g")) or 0
    local silver = tonumber(string.match(text, "(%d+)%s*s")) or 0
    local copper = tonumber(string.match(text, "(%d+)%s*c")) or 0
    if gold == 0 and silver == 0 and copper == 0 then
        local plain = tonumber(string.match(text, "(%d+%.?%d*)"))
        if not plain then return nil end
        silver = plain
    end
    return math.floor(gold * 10000 + silver * 100 + copper)
end

function WTB.Totals()
    local totals = WTB.db.totals
    local gross = totals.portals + totals.consumables
    return {
        portals = totals.portals,
        consumables = totals.consumables,
        expenses = totals.expenses,
        gross = gross,
        net = gross - totals.expenses,
    }
end

local function RefreshUI()
    if WTB.UI and WTB.UI.RefreshMain then WTB.UI.RefreshMain() end
    if WTB.UI and WTB.UI.RefreshLog then WTB.UI.RefreshLog() end
end
WTB.RefreshUI = RefreshUI

function WTB.AddLog(kind, player, amount, detail)
    table.insert(WTB.db.log, {
        time = time(),
        kind = kind,
        player = player,
        amount = amount or 0,
        detail = detail or "",
    })
    while #WTB.db.log > MAX_LOG_ENTRIES do
        table.remove(WTB.db.log, 1)
    end
end

-- kind is "portals" or "consumables"
function WTB.RecordSale(kind, player, amount, detail)
    if not amount or amount <= 0 then return end
    WTB.db.totals[kind] = WTB.db.totals[kind] + amount
    WTB.AddLog(kind == "portals" and "portal_sale" or "consumable_sale", player, amount, detail)
    WTB.Print("Recorded " .. WTB.FormatMoney(amount) .. " from "
        .. WTB.ShortName(player) .. " (" .. (kind == "portals" and "portal" or "consumables") .. ").")
    RefreshUI()
end

function WTB.RecordExpense(amount, detail)
    if not amount or amount <= 0 then return end
    WTB.db.totals.expenses = WTB.db.totals.expenses + amount
    WTB.AddLog("expense", nil, amount, detail)
    RefreshUI()
end

function WTB.ResetData()
    WTB.db.totals.portals = 0
    WTB.db.totals.consumables = 0
    WTB.db.totals.expenses = 0
    WTB.db.log = {}
    WTB.Print("Totals and log reset.")
    RefreshUI()
end

function WTB.InvitePlayer(name)
    -- Try each invite API the client may provide. Some clients keep the old
    -- global, some only have the C_PartyInfo version, and a name with a
    -- realm suffix sometimes needs the short name instead.
    local attempts = {}
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        table.insert(attempts, C_PartyInfo.InviteUnit)
    end
    if InviteUnit then table.insert(attempts, InviteUnit) end
    if InviteToGroup then table.insert(attempts, InviteToGroup) end

    for _, inviteFunc in ipairs(attempts) do
        if pcall(inviteFunc, name) then
            invitedCustomers[WTB.ShortName(name)] = GetTime()
            return true
        end
        local short = WTB.ShortName(name)
        if short ~= name and pcall(inviteFunc, short) then
            invitedCustomers[short] = GetTime()
            return true
        end
    end
    WTB.Print("Invite failed for " .. WTB.ShortName(name)
        .. ". If you are in a group, you may need to be leader or assistant.")
    return false
end

-- Turns a message into padded lowercase words: "WTB port to IF!"
-- becomes " wtb port to if ", so whole-word checks are simple finds.
local function Normalize(message)
    local text = string.lower(message or "")
    text = string.gsub(text, "[^%a]", " ")
    text = string.gsub(text, "%s+", " ")
    return " " .. text .. " "
end
WTB.Normalize = Normalize

local function HasWord(text, words)
    for _, word in ipairs(words) do
        if string.find(text, " " .. word .. " ", 1, true) then return true end
    end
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

-- Returns "portal", "consumable", or nil.
-- Buyer combinations only, for example: wtb port, wtb tb, lf tb port,
-- lf uc port, wtb org, need port, looking for a portal, wtb water.
-- Buyer intent is wtb, lf, need, looking, or buying, plus a service word
-- (port, portal, water, food, conjured, bread) or a destination city.
-- Other mages advertising ports have no buyer intent, and seller words
-- (wts, selling, available, offering) never trigger it.
local BUYER_WORDS = { "wtb", "lf", "need", "looking", "buying" }
local SELLER_WORDS = { "wts", "selling", "sell", "available", "offering" }
local DESTINATION_WORDS = {
    "org", "orgrimmar", "tb", "uc", "undercity", "thunder", "bluff",
    "sw", "stormwind", "ironforge", "darnassus", "darn", "exodar",
    "silvermoon", "shattrath", "shatt", "dalaran", "dal",
}

local function ClassifyRequest(message)
    local text = Normalize(message)
    if not HasWord(text, BUYER_WORDS) then return nil end
    if HasWord(text, SELLER_WORDS) and not HasWord(text, { "wtb", "buying" }) then
        return nil
    end

    local wantsPort = HasWord(text, { "port", "ports", "portal", "portals" })
        or HasWord(text, DESTINATION_WORDS)
        or string.find(text, " to if ", 1, true) ~= nil
    if wantsPort then return "portal" end

    if HasWord(text, { "water", "food", "conjured", "bread" }) then
        return "consumable"
    end
    return nil
end
WTB.ClassifyRequest = ClassifyRequest

local function GuildZoneFor(name)
    if not (IsInGuild and IsInGuild()) then return nil end
    if not (GetNumGuildMembers and GetGuildRosterInfo) then return nil end
    local short = WTB.ShortName(name)
    for i = 1, GetNumGuildMembers() do
        local memberName, _, _, _, _, zone = GetGuildRosterInfo(i)
        if memberName and WTB.ShortName(memberName) == short and zone and zone ~= "" then
            return zone
        end
    end
    return nil
end

-- Best location we can know without an automated /who, which the client
-- does not allow addons to send. Channel names carry the city or zone,
-- for example "Trade - Orgrimmar" becomes "Orgrimmar (Trade)".
local function GuessLocation(event, channelName, author)
    if event == "CHAT_MSG_SAY" or event == "CHAT_MSG_YELL" then
        local zone = (GetRealZoneText and GetRealZoneText())
            or (GetZoneText and GetZoneText()) or "Nearby"
        if WTB.IsSecret(zone) then zone = "Nearby" end
        return zone .. " (" .. (event == "CHAT_MSG_SAY" and "Say" or "Yell") .. ")"
    end
    if event == "CHAT_MSG_CHANNEL" and channelName and not WTB.IsSecret(channelName) then
        local clean = string.gsub(channelName, "^%d+%.%s*", "")
        local channel, zone = string.match(clean, "^(.-)%s*%-%s*(.+)$")
        if channel and zone then
            -- Trade channels are named by language, for example
            -- "Trade - English", which says nothing about their city.
            local languages = {
                english = true, german = true, french = true, spanish = true,
                russian = true, portuguese = true, italian = true, korean = true,
            }
            if languages[string.lower(zone)] then
                return "Unknown city (" .. channel .. ")"
            end
            return zone .. " (" .. channel .. ")"
        end
        return clean
    end
    local guildZone = GuildZoneFor(author)
    if guildZone then return guildZone end
    if event == "CHAT_MSG_WHISPER" then return "Unknown (Whisper)" end
    return "Unknown"
end

-- /who lookup for the popup location. Addons cannot send /who from a chat
-- event, so this runs from the popup Who button click, which is a real
-- user action. The result updates the popup location when it arrives.
local pendingWho = nil

function WTB.RequestWho(name)
    if not name then return end
    pendingWho = WTB.ShortName(name)
    local sent = false
    if C_FriendList and C_FriendList.SetWhoToUi then
        pcall(C_FriendList.SetWhoToUi, true)
    elseif SetWhoToUI then
        pcall(SetWhoToUI, true)
    end
    if C_FriendList and C_FriendList.SendWho then
        sent = pcall(C_FriendList.SendWho, pendingWho)
    elseif SendWho then
        sent = pcall(SendWho, pendingWho)
    end
    if not sent then
        WTB.Print("Could not send /who automatically. Type /who " .. pendingWho .. " to check.")
        pendingWho = nil
    end
end

local function HandleWhoUpdate()
    if C_FriendList and C_FriendList.SetWhoToUi then
        pcall(C_FriendList.SetWhoToUi, false)
    elseif SetWhoToUI then
        pcall(SetWhoToUI, false)
    end
    if not pendingWho then return end

    local count = 0
    if C_FriendList and C_FriendList.GetNumWhoResults then
        count = C_FriendList.GetNumWhoResults() or 0
    elseif GetNumWhoResults then
        count = GetNumWhoResults() or 0
    end

    for i = 1, count do
        local name, zone
        if C_FriendList and C_FriendList.GetWhoInfo then
            local info = C_FriendList.GetWhoInfo(i)
            if type(info) == "table" then
                name = info.fullName or info.name
                zone = info.zone or info.area
            end
        end
        if not name and GetWhoInfo then
            local whoName, _, _, _, _, whoZone = GetWhoInfo(i)
            name, zone = whoName, whoZone
        end
        if name and zone and not WTB.IsSecret(name) and not WTB.IsSecret(zone) then
            local first = string.match(WTB.ShortName(name), "^(%S+)")
            local wantedFirst = string.match(pendingWho, "^(%S+)")
            if first and wantedFirst and string.lower(first) == string.lower(wantedFirst) then
                if WTB.current then
                    WTB.current.location = zone
                    if WTB.UI and WTB.UI.RefreshPopupLocation then
                        WTB.UI.RefreshPopupLocation()
                    end
                end
                pendingWho = nil
                return
            end
        end
    end
    pendingWho = nil
end

function WTB.ShowNext()
    if WTB.current or #WTB.queue == 0 then return end
    WTB.current = table.remove(WTB.queue, 1)
    WTB.current.expiresAt = GetTime() + WTB.POPUP_TIMEOUT
    if WTB.UI and WTB.UI.ShowPopup then WTB.UI.ShowPopup() end
end

function WTB.FinishCurrent()
    WTB.current = nil
    if WTB.UI and WTB.UI.HidePopup then WTB.UI.HidePopup() end
    WTB.ShowNext()
    if WTB.UI and WTB.UI.RefreshPopupQueue then WTB.UI.RefreshPopupQueue() end
end

function WTB.QueueRequest(request, force)
    if not request.name or request.name == "" then return end
    local now = GetTime()
    if not force and recent[request.name] and (now - recent[request.name]) < DEDUPE_WINDOW then
        return
    end
    for _, pending in ipairs(WTB.queue) do
        if pending.name == request.name then return end
    end
    if WTB.current and WTB.current.name == request.name then return end
    recent[request.name] = now
    if request.priority then
        table.insert(WTB.queue, 1, request)
    else
        table.insert(WTB.queue, request)
    end
    WTB.ShowNext()
    if WTB.UI and WTB.UI.RefreshPopupQueue then WTB.UI.RefreshPopupQueue() end
end

function WTB.Announce()
    local totals = WTB.Totals()
    local message = "WTB Mage: " .. WTB.FormatMoney(totals.net)
        .. " net profit (" .. WTB.FormatMoney(totals.portals) .. " from portals, "
        .. WTB.FormatMoney(totals.consumables) .. " from consumables)"
    local channel = WTB.db.announceChannel or "Say"

    if channel == "Say" then
        SendChatMessage(message, "SAY")
    elseif channel == "Yell" then
        SendChatMessage(message, "YELL")
    elseif channel == "Guild" then
        if IsInGuild and IsInGuild() then
            SendChatMessage(message, "GUILD")
        else
            WTB.Print("You are not in a guild.")
        end
    elseif channel == "Party" then
        if IsInGroup and IsInGroup() then
            SendChatMessage(message, "PARTY")
        else
            WTB.Print("You are not in a party.")
        end
    elseif channel == "Raid" then
        if IsInRaid and IsInRaid() then
            SendChatMessage(message, "RAID")
        else
            WTB.Print("You are not in a raid.")
        end
    elseif channel == "Trade" or channel == "General" then
        local wanted = string.lower(channel)
        local foundId = nil
        if GetChannelList then
            local list = { GetChannelList() }
            for i = 1, #list, 3 do
                local id, name = list[i], list[i + 1]
                if id and name and string.find(string.lower(name), wanted, 1, true) then
                    foundId = id
                    break
                end
            end
        end
        if foundId then
            SendChatMessage(message, "CHANNEL", nil, foundId)
        else
            WTB.Print("You are not in a " .. channel .. " channel right now.")
        end
    end
end

-- Trade tracking. A completed trade where the other player gave money is a
-- sale: consumables if conjured items were in our side of the trade,
-- otherwise a portal sale.
local function SnapshotTrade()
    if not tradeState then tradeState = {} end
    local partner = UnitName and UnitName("NPC")
    if partner then tradeState.partner = partner end
    tradeState.targetMoney = (GetTargetTradeMoney and GetTargetTradeMoney()) or 0
    tradeState.playerMoney = (GetPlayerTradeMoney and GetPlayerTradeMoney()) or 0
    tradeState.conjured = {}
    tradeState.itemsGiven = {}
    if GetTradePlayerItemInfo then
        for i = 1, 7 do
            local itemName, _, numItems = GetTradePlayerItemInfo(i)
            if itemName then
                local label = itemName
                if numItems and numItems > 1 then label = label .. " x" .. numItems end
                table.insert(tradeState.itemsGiven, label)
                if string.find(string.lower(itemName), "conjured", 1, true) then
                    table.insert(tradeState.conjured, label)
                end
            end
        end
    end
end

local function RecordCompletedTrade(state)
    if not state or not state.accepted then return end
    local net = (state.targetMoney or 0) - (state.playerMoney or 0)
    if net <= 0 then return end
    local partner = state.partner or "Unknown"
    -- Do not count unrelated gold trades (for example, a friend sending you
    -- gold) when monitoring is off and nothing ties the trade to a sale.
    local invitedAt = invitedCustomers[WTB.ShortName(partner)]
    local tiedToSale = (state.conjured and #state.conjured > 0)
        or (invitedAt and (GetTime() - invitedAt) < 1800)
        or (lastPortalCast and (GetTime() - lastPortalCast.time) < 600)
    if not WTB.db.enabled and not tiedToSale then return end
    if state.conjured and #state.conjured > 0 then
        WTB.RecordSale("consumables", partner, net,
            "Traded " .. table.concat(state.conjured, ", "))
    else
        local detail = "Trade"
        if invitedAt and (GetTime() - invitedAt) < 1800 then
            detail = "Trade after invite"
        end
        if lastPortalCast and (GetTime() - lastPortalCast.time) < 600 then
            detail = detail .. ", portal to " .. lastPortalCast.destination
        end
        if state.itemsGiven and #state.itemsGiven > 0 then
            detail = detail .. ", gave " .. table.concat(state.itemsGiven, ", ")
        end
        WTB.RecordSale("portals", partner, net, detail)
    end
end

local function RuneCount()
    if C_Item and C_Item.GetItemCount then
        return C_Item.GetItemCount(RUNE_OF_PORTALS_ID) or 0
    end
    if GetItemCount then
        return GetItemCount(RUNE_OF_PORTALS_ID) or 0
    end
    return 0
end

local function SpellName(spellID)
    if not spellID then return nil end
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(spellID)
        if info and info.name then return info.name end
    end
    if GetSpellInfo then
        return (GetSpellInfo(spellID))
    end
    return nil
end

local function PortalDestination(spellID)
    local name = SpellName(spellID)
    if not name then return nil end
    return string.match(name, "^Portal:%s*(.+)$")
end

local function After(delay, func)
    if C_Timer and C_Timer.After then
        C_Timer.After(delay, func)
    else
        func()
    end
end

-- When buying Rune of Portals from a vendor, remember what each one cost.
local function ScanMerchant()
    merchantState = { runeCount = RuneCount(), runePrice = nil }
    if not (GetMerchantNumItems and GetMerchantItemInfo) then return end
    for i = 1, GetMerchantNumItems() do
        local link = GetMerchantItemLink and GetMerchantItemLink(i)
        local itemID = link and tonumber(string.match(link, "item:(%d+)"))
        local itemName, _, price, quantity = GetMerchantItemInfo(i)
        if itemID == RUNE_OF_PORTALS_ID or itemName == "Rune of Portals" then
            quantity = quantity or 1
            if price and quantity > 0 then
                merchantState.runePrice = math.floor(price / quantity)
            end
        end
    end
end

local function CheckMerchantPurchase()
    if not merchantState then return end
    local count = RuneCount()
    if count > merchantState.runeCount and merchantState.runePrice then
        if WTB.db.reagentCost ~= merchantState.runePrice then
            WTB.db.reagentCost = merchantState.runePrice
            WTB.Print("Recorded Rune of Portals cost: "
                .. WTB.FormatMoney(merchantState.runePrice) .. " each.")
            RefreshUI()
        end
    end
    merchantState.runeCount = count
end

local CHANNEL_KEYS = {
    CHAT_MSG_SAY = "say",
    CHAT_MSG_YELL = "yell",
    CHAT_MSG_GUILD = "guild",
    CHAT_MSG_PARTY = "party",
    CHAT_MSG_PARTY_LEADER = "party",
    CHAT_MSG_RAID = "raid",
    CHAT_MSG_RAID_LEADER = "raid",
    CHAT_MSG_WHISPER = "whisper",
}

local CHANNEL_LABELS = {
    CHAT_MSG_SAY = "Say",
    CHAT_MSG_YELL = "Yell",
    CHAT_MSG_GUILD = "Guild",
    CHAT_MSG_PARTY = "Party",
    CHAT_MSG_PARTY_LEADER = "Party",
    CHAT_MSG_RAID = "Raid",
    CHAT_MSG_RAID_LEADER = "Raid",
    CHAT_MSG_WHISPER = "Whisper",
}

local function ChannelKeyFor(event, channelName)
    if event ~= "CHAT_MSG_CHANNEL" then
        return CHANNEL_KEYS[event], CHANNEL_LABELS[event]
    end
    local label = channelName or "Channel"
    label = string.gsub(label, "^%d+%.%s*", "")
    local lower = string.lower(label)
    if string.find(lower, "general", 1, true) then return "general", label end
    if string.find(lower, "trade", 1, true) then return "trade", label end
    return "other", label
end

local function NoteChat(result, event, message, author)
    WTB.lastChat = {
        result = result,
        event = event,
        message = message,
        author = author,
        time = time(),
    }
    if WTB.debug then
        WTB.Print("debug [" .. result .. "] " .. tostring(event) .. " "
            .. WTB.ShortName(author) .. ": " .. tostring(message))
    end
    if WTB.UI and WTB.UI.RefreshMain then WTB.UI.RefreshMain() end
end

local function HandleChat(event, message, author, channelName, authorGUID)
    if not WTB.db then return end
    -- In instances and other restricted areas chat arrives as secret
    -- values addons cannot read. Note it and stay silent there.
    if WTB.IsSecret(message) or WTB.IsSecret(author) then
        NoteChat("chat is secret here (instance or lockdown), cannot read it", event, "", "")
        return
    end
    if not message or not author then return end
    if authorGUID and not WTB.IsSecret(authorGUID) and UnitGUID
        and not WTB.IsSecret(UnitGUID("player"))
        and authorGUID == UnitGUID("player") then return end
    local playerName = UnitName and UnitName("player")
    if playerName and not WTB.IsSecret(playerName) then
        local authorFirst = string.match(WTB.ShortName(author), "^(%S+)")
        if authorFirst and authorFirst == playerName then return end
    end

    local key, label = ChannelKeyFor(event, channelName)
    local requestType = ClassifyRequest(message)
    local interesting = requestType ~= nil
        or event == "CHAT_MSG_WHISPER"
        or HasWord(Normalize(message), { "port", "ports", "portal", "portals", "water", "food" })

    if not WTB.db.enabled then
        if interesting then NoteChat("monitoring off", event, message, author) end
        return
    end

    -- Auto-invite on a whispered keyword, for example "inv". The game
    -- blocks addons from sending an invite straight from a whisper event,
    -- so this puts the invite popup up immediately at the front of the
    -- queue and one click on Invite sends it. Separate from the whisper
    -- channel toggle. "invite" also counts when the keyword is "inv".
    if event == "CHAT_MSG_WHISPER" and WTB.db.autoInvite then
        local keyword = Normalize(WTB.db.autoInviteKeyword or "")
        keyword = string.gsub(keyword, "^%s*(.-)%s*$", "%1")
        local text = Normalize(message)
        local matched = keyword ~= ""
            and (string.find(text, " " .. keyword .. " ", 1, true)
                or (keyword == "inv" and string.find(text, " invite ", 1, true)))
        if matched then
            NoteChat("auto-invite keyword matched, popup shown", event, message, author)
            WTB.QueueRequest({
                name = author,
                message = message,
                channel = label,
                requestType = "portal",
                location = GuessLocation(event, channelName, author),
                priority = true,
            }, true)
            return
        elseif interesting then
            NoteChat("whisper seen, keyword \"" .. keyword .. "\" not matched", event, message, author)
        end
    end

    if not key or not WTB.db.channels[key] then
        if interesting then
            NoteChat("channel " .. tostring(key) .. " toggle off", event, message, author)
        end
        return
    end

    if not requestType then
        if interesting then NoteChat("no request keywords matched", event, message, author) end
        return
    end
    NoteChat("popup queued (" .. requestType .. ")", event, message, author)

    WTB.QueueRequest({
        name = author,
        message = message,
        channel = label,
        requestType = requestType,
        destination = requestType == "portal" and FindDestination(message) or nil,
        location = GuessLocation(event, channelName, author),
    })
end

local frame = CreateFrame("Frame")
local events = {
    "ADDON_LOADED", "PLAYER_LOGIN",
    "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_GUILD",
    "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_CHANNEL", "CHAT_MSG_WHISPER",
    "TRADE_SHOW", "TRADE_CLOSED", "TRADE_ACCEPT_UPDATE",
    "TRADE_MONEY_CHANGED", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED",
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED",
    "MERCHANT_SHOW", "MERCHANT_CLOSED", "BAG_UPDATE",
    "WHO_LIST_UPDATE",
}
for _, event in ipairs(events) do
    frame:RegisterEvent(event)
end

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
        if WTB.IsMage() then
            WTB.Print("loaded. Type /wtb to open. Monitoring is "
                .. (WTB.db.enabled and "on" or "off") .. ".")
        else
            WTB.Print("loaded. Chat watching and sale tracking only run on Mage characters. Type /wtb to open.")
        end
        return
    end

    if string.sub(event, 1, 9) == "CHAT_MSG_" then
        HandleChat(event, arg1, arg2, arg4, arg12)
        return
    end

    if event == "WHO_LIST_UPDATE" then
        HandleWhoUpdate()
        return
    end

    if not WTB.IsMage() then return end

    if event == "TRADE_SHOW" then
        tradeState = {}
        SnapshotTrade()
    elseif event == "TRADE_MONEY_CHANGED"
        or event == "TRADE_PLAYER_ITEM_CHANGED"
        or event == "TRADE_TARGET_ITEM_CHANGED" then
        SnapshotTrade()
    elseif event == "TRADE_ACCEPT_UPDATE" then
        SnapshotTrade()
        if arg1 == 1 and arg2 == 1 and tradeState then
            tradeState.accepted = true
        end
    elseif event == "TRADE_CLOSED" then
        local state = tradeState
        tradeState = nil
        RecordCompletedTrade(state)
    elseif event == "UNIT_SPELLCAST_START" then
        if arg1 == "player" then
            local destination = PortalDestination(arg3)
            if destination then
                pendingCast = { destination = destination, runeCount = RuneCount() }
            end
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if arg1 == "player" then
            local destination = PortalDestination(arg3)
            if destination then
                lastPortalCast = { destination = destination, time = GetTime() }
                WTB.AddLog("portal_cast", nil, 0, "Portal to " .. destination)
                local cast = pendingCast
                pendingCast = nil
                After(0.3, function()
                    local usedRune = true
                    if cast and RuneCount() >= cast.runeCount then
                        -- Rune count did not drop, for example a talent
                        -- removed the reagent cost. No expense.
                        usedRune = false
                    end
                    -- Only charge the business for runes while monitoring
                    -- is on, so free guild/friend portals do not skew net.
                    if usedRune and WTB.db.enabled then
                        WTB.RecordExpense(WTB.db.reagentCost,
                            "Rune of Portals for portal to " .. destination)
                    end
                    RefreshUI()
                end)
            end
        end
    elseif event == "MERCHANT_SHOW" then
        ScanMerchant()
    elseif event == "MERCHANT_CLOSED" then
        merchantState = nil
    elseif event == "BAG_UPDATE" then
        CheckMerchantPurchase()
    end
end)

SLASH_WTBMAGE1 = "/wtb"
SLASH_WTBMAGE2 = "/wtbmage"
SLASH_WTBMAGE3 = "/wtbport"
SlashCmdList["WTBMAGE"] = function(input)
    local command = string.lower(string.gsub(input or "", "^%s*(.-)%s*$", "%1"))
    if command == "" then
        if WTB.UI and WTB.UI.ToggleMain then WTB.UI.ToggleMain() end
    elseif command == "test" then
        WTB.QueueRequest({
            name = "Testplayer",
            message = "WTB port to Ironforge, paying well",
            channel = "Trade - Ironforge",
            requestType = "portal",
            destination = "Ironforge",
            location = "Orgrimmar (Trade)",
        }, true)
    elseif command == "on" then
        WTB.db.enabled = true
        WTB.Print("Monitoring is on.")
        RefreshUI()
    elseif command == "off" then
        WTB.db.enabled = false
        WTB.Print("Monitoring is off.")
        RefreshUI()
    elseif command == "log" then
        if WTB.UI and WTB.UI.ToggleLog then WTB.UI.ToggleLog() end
    elseif command == "debug" then
        WTB.debug = not WTB.debug
        WTB.Print("Debug is " .. (WTB.debug and "on. Port, water, and whisper messages will print why they did or did not trigger." or "off."))
    elseif command == "status" then
        local _, classFile = UnitClass("player")
        local channelsOn = {}
        for key, isOn in pairs(WTB.db.channels) do
            if isOn then table.insert(channelsOn, key) end
        end
        table.sort(channelsOn)
        WTB.Print("Version " .. WTB.version
            .. ", class " .. tostring(classFile)
            .. ", monitoring " .. (WTB.db.enabled and "on" or "off")
            .. ", channels: " .. table.concat(channelsOn, ", ")
            .. ", auto-invite " .. (WTB.db.autoInvite and "on" or "off")
            .. " (keyword \"" .. tostring(WTB.db.autoInviteKeyword) .. "\")"
            .. ", sound " .. (WTB.db.sound and "on" or "off") .. ".")
    elseif command == "announce" then
        WTB.Announce()
    elseif string.sub(command, 1, 4) == "add " then
        -- /wtb add portal 1g   or   /wtb add consumables 50s
        local kind, amountText = string.match(command, "^add%s+(%a+)%s+(.+)$")
        local amount = WTB.ParseMoney(amountText)
        if (kind == "portal" or kind == "portals") and amount then
            WTB.RecordSale("portals", "Manual entry", amount, "Added with /wtb add")
        elseif (kind == "consumable" or kind == "consumables") and amount then
            WTB.RecordSale("consumables", "Manual entry", amount, "Added with /wtb add")
        else
            WTB.Print("Usage: /wtb add portal 1g, or /wtb add consumables 50s")
        end
    else
        WTB.Print("Version " .. WTB.version
            .. ". /wtb opens the window. Commands: test, on, off, log, status, debug, announce, add portal 1g, add consumables 50s.")
    end
end
