-- =========================================================================================================
-- LifeRP / client/radio/panels.lua
-- Work panels for the station, portable radios and ad stands.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Panels = LifeRP.Core.Extend("radio").To("panels")

local STATUS_HEIGHT = 22
local TITLE_HEIGHT = 24
local BUTTON_WIDE = 200
local FEE_WIDTH = 120
local SAVE_WIDTH = 120
local KIOSK_WIDTH = 160
local QUESTION_WIDTH = 280
local CONTEST_FEE_WIDTH = 80
local START_WIDTH = 140
local JOIN_WIDTH = 160
local TOGGLE_WIDTH = 120
local PACK_WIDTH = 120
local RADIO_JOIN_WIDTH = 120
local SUBMIT_WIDTH = 180
local ALLOWED_HEIGHT = 36
local CONTEST_ROW_HEIGHT = 28

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function notifyFail(result, fallback)
    UI.Notify(result.error and result.error.message or fallback, "error")
end

local function dockLabel(parent, text, font, color, tall)
    local label = UI.Label(parent, text, font, color)
    label:Dock(TOP)
    label:SetTall(tall)
    label:DockMargin(0, 0, 0, UI.Spacing.xs)
    return label
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildStation(scroll)
    local content = UI.FillScroll(scroll)
    UI.Heading(content, "Radio Station", "Microphone, radios, ads, live screens and the call-in contest.")
    Core.Request("radio.stationState", {}, function(result)
        if not IsValid(content) then return end
        if not result.ok then
            notifyFail(result, "Could not open the station.")
            return
        end
        local data = result.data or {}
        dockLabel(content, data.isHost and "You are the radio host." or "Listen in, buy a radio or join a contest.",
            "DermaDefault", UI.Theme.muted, STATUS_HEIGHT)

        if data.isHost then
            local hostActions = UI.Toolbar(content)
            local place = UI.Button(hostActions, "Place station and camera", function()
                Core.Request("radio.placeStation", { requestId = UI.RequestId() }, function(placed)
                    if not placed.ok then return notifyFail(placed, "Could not place the station.") end
                    UI.Notify("Station ready.", "success")
                    UI.RefreshWorkPanel("radio_station")
                end)
            end)
            place:SetWide(BUTTON_WIDE)

            local mic = UI.Button(hostActions, data.micOn and "Turn microphone off" or "Turn microphone on", function()
                Core.Request("radio.toggleMic", { requestId = UI.RequestId() }, function(toggled)
                    if not toggled.ok then return notifyFail(toggled, "Could not switch the microphone.") end
                    UI.RefreshWorkPanel("radio_station")
                end)
            end, "primary")
            mic:SetWide(BUTTON_WIDE)

            local live = UI.Button(hostActions, data.live and "Stop live screens" or "Go live on screens", function()
                Core.Request("radio.toggleLive", { requestId = UI.RequestId() }, function(toggled)
                    if not toggled.ok then return notifyFail(toggled, "Could not switch the broadcast.") end
                    UI.RefreshWorkPanel("radio_station")
                end)
            end)
            live:SetWide(BUTTON_WIDE)

            local priceRow = UI.Toolbar(content)
            local adFee = UI.TextEntry(priceRow)
            adFee:SetWide(FEE_WIDTH)
            adFee:SetPlaceholderText("Ad fee")
            adFee:SetText(tostring(data.adFee or 0))
            local savePrices = UI.Button(priceRow, "Save ad fee", function()
                Core.Request("radio.setPrices", {
                    adFee = tonumber(adFee:GetValue()),
                    requestId = UI.RequestId(),
                }, function(saved)
                    if not saved.ok then return notifyFail(saved, "Could not save the ad fee.") end
                    UI.Notify("Ad fee saved.", "success")
                end)
            end)
            savePrices:SetWide(SAVE_WIDTH)

            dockLabel(content, "Buy radios from the F4 shop, then use them from your inventory.",
                "DermaDefault", UI.Theme.muted, STATUS_HEIGHT)

            local kioskRow = UI.Toolbar(content)
            local kiosk = UI.Button(kioskRow, "Place ad stand", function()
                Core.Request("radio.placeKiosk", { requestId = UI.RequestId() }, function(placed)
                    if not placed.ok then return notifyFail(placed, "Could not place the ad stand.") end
                    UI.Notify("Ad stand placed.", "success")
                end)
            end)
            kiosk:SetWide(KIOSK_WIDTH)

            local contestRow = UI.Toolbar(content)
            local question = UI.TextEntry(contestRow)
            question:SetWide(QUESTION_WIDTH)
            question:SetPlaceholderText("Contest question")
            local fee = UI.TextEntry(contestRow)
            fee:SetWide(CONTEST_FEE_WIDTH)
            fee:SetPlaceholderText("Fee")
            local start = UI.Button(contestRow, "Start contest", function()
                Core.Request("radio.startContest", {
                    question = question:GetValue(),
                    fee = tonumber(fee:GetValue()) or 0,
                    requestId = UI.RequestId(),
                }, function(started)
                    if not started.ok then return notifyFail(started, "Could not start the contest.") end
                    UI.RefreshWorkPanel("radio_station")
                end)
            end, "primary")
            start:SetWide(START_WIDTH)
        else
            dockLabel(content, "Buy a radio from the F4 shop, then use it from your inventory.",
                "DermaDefault", UI.Theme.muted, STATUS_HEIGHT)
        end

        local contest = data.contest
        if type(contest) == "table" and contest.open then
            dockLabel(content, "Contest: " .. tostring(contest.question or ""), "LifeRP.Subtitle", UI.Theme.text, TITLE_HEIGHT)
            if data.isHost then
                for _, entry in ipairs(contest.entries or {}) do
                    local row = UI.Button(content, "Pick " .. tostring(entry.name) .. ": " .. tostring(entry.answer), function()
                        Core.Request("radio.pickWinner", { winnerId = entry.characterId, requestId = UI.RequestId() }, function(picked)
                            if not picked.ok then return notifyFail(picked, "Could not pick a winner.") end
                            UI.RefreshWorkPanel("radio_station")
                        end)
                    end)
                    row:Dock(TOP)
                    row:SetTall(CONTEST_ROW_HEIGHT)
                    row:DockMargin(0, 0, 0, UI.Spacing.xs)
                end
                local cancelRow = UI.Toolbar(content)
                local cancel = UI.Button(cancelRow, "Cancel contest", function()
                    Core.Request("radio.cancelContest", { requestId = UI.RequestId() }, function(cancelled)
                        if not cancelled.ok then return notifyFail(cancelled, "Could not cancel.") end
                        UI.RefreshWorkPanel("radio_station")
                    end)
                end)
                cancel:SetWide(START_WIDTH)
            else
                local joinRow = UI.Toolbar(content)
                local answer = UI.TextEntry(joinRow)
                answer:SetWide(QUESTION_WIDTH)
                answer:SetPlaceholderText("Your answer")
                local join = UI.Button(joinRow, "Call in (" .. UI.Money(contest.fee or 0) .. ")", function()
                    Core.Request("radio.joinContest", { answer = answer:GetValue(), requestId = UI.RequestId() }, function(joined)
                        if not joined.ok then return notifyFail(joined, "Could not enter.") end
                        UI.Notify("You entered the contest.", "success")
                    end)
                end, "primary")
                join:SetWide(JOIN_WIDTH)
            end
        end
        content:InvalidateLayout(true)
    end)
end

local function buildRadio(scroll)
    local data = UI.WorkData or {}
    local content = UI.FillScroll(scroll)
    UI.Heading(content, "Radio", "Turn this set on to hear the host, or pack it up.")
    Core.Request("radio.radioState", { radioId = data.radioId }, function(result)
        if not IsValid(content) then return end
        if not result.ok then
            notifyFail(result, "Could not open the radio.")
            return
        end
        local radio = result.data or {}
        dockLabel(content, "Owner: " .. tostring(radio.ownerName or "Unknown"), "LifeRP.Subtitle", UI.Theme.text, TITLE_HEIGHT)
        dockLabel(content, radio.powered and "This radio is on." or "This radio is off.", "DermaDefault", UI.Theme.muted, STATUS_HEIGHT)
        if radio.isOwner then
            local actions = UI.Toolbar(content)
            local toggle = UI.Button(actions, radio.powered and "Turn off" or "Turn on", function()
                Core.Request("radio.toggleRadio", { radioId = radio.id, requestId = UI.RequestId() }, function(toggled)
                    if not toggled.ok then return notifyFail(toggled, "Could not switch the radio.") end
                    UI.RefreshWorkPanel("radio_set")
                end)
            end)
            toggle:SetWide(TOGGLE_WIDTH)
            local pack = UI.Button(actions, "Pack up", function()
                Core.Request("radio.packRadio", { radioId = radio.id, requestId = UI.RequestId() }, function(packed)
                    if not packed.ok then return notifyFail(packed, "Could not pack the radio.") end
                    if IsValid(UI.WorkFrame) then UI.WorkFrame:Close() end
                end)
            end)
            pack:SetWide(PACK_WIDTH)
        end
        local contest = radio.contest
        if type(contest) == "table" and contest.open then
            local joinRow = UI.Toolbar(content)
            local answer = UI.TextEntry(joinRow)
            answer:SetWide(QUESTION_WIDTH)
            answer:SetPlaceholderText("Contest answer")
            local join = UI.Button(joinRow, "Call in", function()
                Core.Request("radio.joinContest", { answer = answer:GetValue(), requestId = UI.RequestId() }, function(joined)
                    if not joined.ok then return notifyFail(joined, "Could not enter.") end
                    UI.Notify("You entered the contest.", "success")
                end)
            end, "primary")
            join:SetWide(RADIO_JOIN_WIDTH)
        end
        content:InvalidateLayout(true)
    end)
end

local function buildKiosk(scroll)
    local data = UI.WorkData or {}
    local content = UI.FillScroll(scroll)
    UI.Heading(content, "Ad Stand", "Submit a banner. Staff review it before it appears on the city screens.")
    Core.Request("radio.kioskState", { kioskId = data.kioskId }, function(result)
        if not IsValid(content) then return end
        if not result.ok then
            notifyFail(result, "Could not open the ad stand.")
            return
        end
        local kiosk = result.data or {}
        dockLabel(content, "Fee: " .. UI.Money(kiosk.adFee or 0) .. "   Your cash: " .. UI.Money(kiosk.cash or 0),
            "DermaDefault", UI.Theme.text, STATUS_HEIGHT)
        local title = UI.TextEntry(content)
        title:Dock(TOP)
        title:DockMargin(0, 0, 0, UI.Spacing.sm)
        title:SetPlaceholderText("Ad title")
        local url = UI.TextEntry(content)
        url:Dock(TOP)
        url:DockMargin(0, 0, 0, UI.Spacing.sm)
        local hosts = kiosk.imageHosts or {}
        url:SetPlaceholderText(#hosts > 0 and ("https://" .. tostring(hosts[1]) .. "/...") or "Allowed image host link")
        dockLabel(content, "Allowed image sites: " .. table.concat(hosts, ", "),
            "DermaDefault", UI.Theme.muted, ALLOWED_HEIGHT)
        local sendRow = UI.Toolbar(content)
        local send = UI.Button(sendRow, "Submit for review", function()
            Core.Request("radio.submitAd", {
                kioskId = kiosk.id,
                title = title:GetValue(),
                url = url:GetValue(),
                requestId = UI.RequestId(),
            }, function(submitted)
                if not submitted.ok then return notifyFail(submitted, "Could not submit the ad.") end
                UI.Notify("Ad sent for review.", "success")
            end)
        end, "primary")
        send:SetWide(SUBMIT_WIDTH)
        content:InvalidateLayout(true)
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Panels.Start(function()
    UI.RegisterWorkPanel("radio_station", { title = "Radio Station", build = buildStation })
    UI.RegisterWorkPanel("radio_set", { title = "Radio", build = buildRadio })
    UI.RegisterWorkPanel("radio_kiosk", { title = "Ad Stand", build = buildKiosk })
end)
