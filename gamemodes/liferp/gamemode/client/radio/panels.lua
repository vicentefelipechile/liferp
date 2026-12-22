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

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function contentOf(scroll, height)
    local width = scroll.ContentWidth or 740
    local content = vgui.Create("DPanel", scroll)
    content:SetSize(width, height)
    content.Paint = function() end
    scroll:AddItem(content)
    return content, width
end

local function notifyFail(result, fallback)
    UI.Notify(result.error and result.error.message or fallback, "error")
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildStation(scroll)
    local content, width = contentOf(scroll, 560)
    UI.PageHeading(content, "Radio Station", "Microphone, radios, ads, live screens and the call-in contest.", width)
    Core.Request("radio.stationState", {}, function(result)
        if not IsValid(content) then return end
        if not result.ok then
            notifyFail(result, "Could not open the station.")
            return
        end
        local data = result.data or {}
        local y = 88
        local status = UI.Label(content, data.isHost and "You are the radio host." or "Listen in, buy a radio or join a contest.",
            "DermaDefault", UI.Theme.muted)
        status:SetPos(8, y)
        status:SetSize(width - 16, 22)
        y = y + 28

        if data.isHost then
            local place = UI.Button(content, "Place station and camera", function()
                Core.Request("radio.placeStation", { requestId = UI.RequestId() }, function(placed)
                    if not placed.ok then return notifyFail(placed, "Could not place the station.") end
                    UI.Notify("Station ready.", "success")
                    UI.RefreshWorkPanel("radio_station")
                end)
            end)
            place:SetPos(8, y)
            place:SetSize(200, 32)

            local mic = UI.Button(content, data.micOn and "Turn microphone off" or "Turn microphone on", function()
                Core.Request("radio.toggleMic", { requestId = UI.RequestId() }, function(toggled)
                    if not toggled.ok then return notifyFail(toggled, "Could not switch the microphone.") end
                    UI.RefreshWorkPanel("radio_station")
                end)
            end, "primary")
            mic:SetPos(216, y)
            mic:SetSize(200, 32)

            local live = UI.Button(content, data.live and "Stop live screens" or "Go live on screens", function()
                Core.Request("radio.toggleLive", { requestId = UI.RequestId() }, function(toggled)
                    if not toggled.ok then return notifyFail(toggled, "Could not switch the broadcast.") end
                    UI.RefreshWorkPanel("radio_station")
                end)
            end)
            live:SetPos(424, y)
            live:SetSize(200, 32)
            y = y + 44

            local radioPrice = UI.TextEntry(content)
            radioPrice:SetPos(8, y)
            radioPrice:SetSize(120, 32)
            radioPrice:SetPlaceholderText("Radio price")
            radioPrice:SetText(tostring(data.radioPrice or 0))
            local adFee = UI.TextEntry(content)
            adFee:SetPos(136, y)
            adFee:SetSize(120, 32)
            adFee:SetPlaceholderText("Ad fee")
            adFee:SetText(tostring(data.adFee or 0))
            local savePrices = UI.Button(content, "Save prices", function()
                Core.Request("radio.setPrices", {
                    radioPrice = tonumber(radioPrice:GetValue()),
                    adFee = tonumber(adFee:GetValue()),
                    requestId = UI.RequestId(),
                }, function(saved)
                    if not saved.ok then return notifyFail(saved, "Could not save prices.") end
                    UI.Notify("Prices saved.", "success")
                end)
            end)
            savePrices:SetPos(264, y)
            savePrices:SetSize(120, 32)
            y = y + 44

            local sellPlace = UI.Button(content, "Sell radio here", function()
                Core.Request("radio.sellRadio", { placeNow = true, requestId = UI.RequestId() }, function(sold)
                    if not sold.ok then return notifyFail(sold, "Could not sell the radio.") end
                    UI.Notify("Radio placed for the buyer.", "success")
                end)
            end)
            sellPlace:SetPos(8, y)
            sellPlace:SetSize(160, 32)
            local sellBag = UI.Button(content, "Sell radio to bag", function()
                Core.Request("radio.sellRadio", { placeNow = false, requestId = UI.RequestId() }, function(sold)
                    if not sold.ok then return notifyFail(sold, "Could not sell the radio.") end
                    UI.Notify("Radio added to the bag.", "success")
                end)
            end)
            sellBag:SetPos(176, y)
            sellBag:SetSize(160, 32)
            local kiosk = UI.Button(content, "Place ad stand", function()
                Core.Request("radio.placeKiosk", { requestId = UI.RequestId() }, function(placed)
                    if not placed.ok then return notifyFail(placed, "Could not place the ad stand.") end
                    UI.Notify("Ad stand placed.", "success")
                end)
            end)
            kiosk:SetPos(344, y)
            kiosk:SetSize(160, 32)
            y = y + 48

            local question = UI.TextEntry(content)
            question:SetPos(8, y)
            question:SetSize(280, 32)
            question:SetPlaceholderText("Contest question")
            local fee = UI.TextEntry(content)
            fee:SetPos(296, y)
            fee:SetSize(80, 32)
            fee:SetPlaceholderText("Fee")
            local start = UI.Button(content, "Start contest", function()
                Core.Request("radio.startContest", {
                    question = question:GetValue(),
                    fee = tonumber(fee:GetValue()) or 0,
                    requestId = UI.RequestId(),
                }, function(started)
                    if not started.ok then return notifyFail(started, "Could not start the contest.") end
                    UI.RefreshWorkPanel("radio_station")
                end)
            end, "primary")
            start:SetPos(384, y)
            start:SetSize(140, 32)
            y = y + 44
        else
            local buy = UI.Button(content, "Buy a radio (" .. UI.Money(data.radioPrice or 0) .. ")", function()
                Core.Request("radio.sellRadio", { placeNow = false, requestId = UI.RequestId() }, function(sold)
                    if not sold.ok then return notifyFail(sold, "Could not buy the radio.") end
                    UI.Notify("Radio bought.", "success")
                end)
            end, "primary")
            buy:SetPos(8, y)
            buy:SetSize(220, 32)
            y = y + 44
        end

        local contest = data.contest
        if type(contest) == "table" and contest.open then
            local title = UI.Label(content, "Contest: " .. tostring(contest.question or ""), "LifeRP.Subtitle", UI.Theme.text)
            title:SetPos(8, y)
            title:SetSize(width - 16, 24)
            y = y + 28
            if data.isHost then
                for _, entry in ipairs(contest.entries or {}) do
                    local row = UI.Button(content, "Pick " .. tostring(entry.name) .. ": " .. tostring(entry.answer), function()
                        Core.Request("radio.pickWinner", { winnerId = entry.characterId, requestId = UI.RequestId() }, function(picked)
                            if not picked.ok then return notifyFail(picked, "Could not pick a winner.") end
                            UI.RefreshWorkPanel("radio_station")
                        end)
                    end)
                    row:SetPos(8, y)
                    row:SetSize(width - 24, 28)
                    y = y + 32
                end
                local cancel = UI.Button(content, "Cancel contest", function()
                    Core.Request("radio.cancelContest", { requestId = UI.RequestId() }, function(cancelled)
                        if not cancelled.ok then return notifyFail(cancelled, "Could not cancel.") end
                        UI.RefreshWorkPanel("radio_station")
                    end)
                end)
                cancel:SetPos(8, y)
                cancel:SetSize(140, 32)
                y = y + 40
            else
                local answer = UI.TextEntry(content)
                answer:SetPos(8, y)
                answer:SetSize(280, 32)
                answer:SetPlaceholderText("Your answer")
                local join = UI.Button(content, "Call in (" .. UI.Money(contest.fee or 0) .. ")", function()
                    Core.Request("radio.joinContest", { answer = answer:GetValue(), requestId = UI.RequestId() }, function(joined)
                        if not joined.ok then return notifyFail(joined, "Could not enter.") end
                        UI.Notify("You entered the contest.", "success")
                    end)
                end, "primary")
                join:SetPos(296, y)
                join:SetSize(160, 32)
                y = y + 44
            end
        end
        content:SetTall(math.max(560, y + 16))
    end)
end

local function buildRadio(scroll)
    local data = UI.WorkData or {}
    local content, width = contentOf(scroll, 360)
    UI.PageHeading(content, "Radio", "Turn this set on to hear the host, or pack it up.", width)
    Core.Request("radio.radioState", { radioId = data.radioId }, function(result)
        if not IsValid(content) then return end
        if not result.ok then
            notifyFail(result, "Could not open the radio.")
            return
        end
        local radio = result.data or {}
        local owner = UI.Label(content, "Owner: " .. tostring(radio.ownerName or "Unknown"), "LifeRP.Subtitle")
        owner:SetPos(8, 96)
        owner:SetSize(width - 16, 24)
        local power = UI.Label(content, radio.powered and "This radio is on." or "This radio is off.", "DermaDefault", UI.Theme.muted)
        power:SetPos(8, 124)
        power:SetSize(width - 16, 22)
        if radio.isOwner then
            local toggle = UI.Button(content, radio.powered and "Turn off" or "Turn on", function()
                Core.Request("radio.toggleRadio", { radioId = radio.id, requestId = UI.RequestId() }, function(toggled)
                    if not toggled.ok then return notifyFail(toggled, "Could not switch the radio.") end
                    UI.RefreshWorkPanel("radio_set")
                end)
            end)
            toggle:SetPos(8, 156)
            toggle:SetSize(120, 32)
            local pack = UI.Button(content, "Pack up", function()
                Core.Request("radio.packRadio", { radioId = radio.id, requestId = UI.RequestId() }, function(packed)
                    if not packed.ok then return notifyFail(packed, "Could not pack the radio.") end
                    if IsValid(UI.WorkFrame) then UI.WorkFrame:Close() end
                end)
            end)
            pack:SetPos(136, 156)
            pack:SetSize(120, 32)
        end
        local contest = radio.contest
        if type(contest) == "table" and contest.open then
            local answer = UI.TextEntry(content)
            answer:SetPos(8, 204)
            answer:SetSize(280, 32)
            answer:SetPlaceholderText("Contest answer")
            local join = UI.Button(content, "Call in", function()
                Core.Request("radio.joinContest", { answer = answer:GetValue(), requestId = UI.RequestId() }, function(joined)
                    if not joined.ok then return notifyFail(joined, "Could not enter.") end
                    UI.Notify("You entered the contest.", "success")
                end)
            end, "primary")
            join:SetPos(296, 204)
            join:SetSize(120, 32)
        end
    end)
end

local function buildKiosk(scroll)
    local data = UI.WorkData or {}
    local content, width = contentOf(scroll, 400)
    UI.PageHeading(content, "Ad Stand", "Submit a banner. Staff review it before it appears on the city screens.", width)
    Core.Request("radio.kioskState", { kioskId = data.kioskId }, function(result)
        if not IsValid(content) then return end
        if not result.ok then
            notifyFail(result, "Could not open the ad stand.")
            return
        end
        local kiosk = result.data or {}
        local fee = UI.Label(content, "Fee: " .. UI.Money(kiosk.adFee or 0) .. "   Your cash: " .. UI.Money(kiosk.cash or 0),
            "DermaDefault", UI.Theme.text)
        fee:SetPos(8, 96)
        fee:SetSize(width - 16, 22)
        local title = UI.TextEntry(content)
        title:SetPos(8, 128)
        title:SetSize(width - 24, 32)
        title:SetPlaceholderText("Ad title")
        local url = UI.TextEntry(content)
        url:SetPos(8, 168)
        url:SetSize(width - 24, 32)
        local hosts = kiosk.imageHosts or {}
        url:SetPlaceholderText(#hosts > 0 and ("https://" .. tostring(hosts[1]) .. "/...") or "Allowed image host link")
        local allowed = UI.Label(content, "Allowed image sites: " .. table.concat(hosts, ", "),
            "DermaDefault", UI.Theme.muted)
        allowed:SetPos(8, 204)
        allowed:SetSize(width - 16, 36)
        local send = UI.Button(content, "Submit for review", function()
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
        send:SetPos(8, 248)
        send:SetSize(180, 32)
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
