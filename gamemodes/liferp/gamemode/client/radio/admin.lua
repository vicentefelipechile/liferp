-- =========================================================================================================
-- LifeRP / client/radio/admin.lua
-- Immediate staff menu to approve or reject pending radio ads.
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

local Admin = LifeRP.Core.Extend("radio").To("admin")

local PREVIEW = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function previewMaterial(ad, callback)
    if PREVIEW[ad.id] then
        callback(PREVIEW[ad.id])
        return
    end
    http.Fetch(ad.url, function(body)
        file.CreateDir("liferp_radio")
        local path = "liferp_radio/review_" .. tostring(ad.id) .. ".png"
        file.Write(path, body or "")
        PREVIEW[ad.id] = Material("data/" .. path, "smooth noclamp")
        callback(PREVIEW[ad.id])
    end, function()
        callback(nil)
    end)
end

local function openReview()
    if IsValid(UI.RadioAdsFrame) then UI.RadioAdsFrame:Remove() end
    local frame = UI.CreateFrame("Radio ads", 820, 590)
    UI.RadioAdsFrame = frame
    local scroll = UI.CreateScroll(frame)
    scroll:SetPos(12, 38)
    scroll:SetSize(796, 530)
    local content = vgui.Create("DPanel", scroll)
    content:SetSize(780, 520)
    content.Paint = function() end
    scroll:AddItem(content)
    UI.PageHeading(content, "Pending ads", "Approve a banner to rotate it on the city screens, or reject it to refund the fee.", 780)

    Core.Request("radio.pendingAds", {}, function(result)
        if not IsValid(content) then return end
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not load ads.", "error")
            return
        end
        local y = 88
        local pending = result.data and result.data.pending or {}
        if #pending == 0 then
            local empty = UI.Label(content, "No ads are waiting.", "DermaDefault", UI.Theme.muted)
            empty:SetPos(8, y)
            empty:SetSize(740, 22)
            y = y + 28
        end
        for _, ad in ipairs(pending) do
            local row = UI.Panel(content, 8, y, 760, 120)
            local title = UI.Label(row, tostring(ad.title or "Ad") .. "  ·  " .. tostring(ad.ownerName or "Unknown")
                .. "  ·  " .. UI.Money(ad.fee or 0), "LifeRP.Subtitle")
            title:SetPos(12, 8)
            title:SetSize(500, 22)
            local image = vgui.Create("DPanel", row)
            image:SetPos(12, 36)
            image:SetSize(80, 72)
            image.Paint = function(_, w, h)
                surface.SetDrawColor(20, 20, 20, 255)
                surface.DrawRect(0, 0, w, h)
                local material = PREVIEW[ad.id]
                if material and not material:IsError() then
                    surface.SetDrawColor(255, 255, 255, 255)
                    surface.SetMaterial(material)
                    surface.DrawTexturedRect(0, 0, w, h)
                end
            end
            previewMaterial(ad, function()
                if IsValid(image) then image:InvalidateLayout() end
            end)
            local approve = UI.Button(row, "Approve", function()
                Core.Request("radio.reviewAd", { adId = ad.id, approve = true, requestId = UI.RequestId() }, function(reviewed)
                    if not reviewed.ok then
                        UI.Notify(reviewed.error and reviewed.error.message or "Could not approve.", "error")
                        return
                    end
                    UI.Notify("Ad approved.", "success")
                    openReview()
                end)
            end, "primary")
            approve:SetPos(520, 44)
            approve:SetSize(100, 32)
            local reject = UI.Button(row, "Reject", function()
                Core.Request("radio.reviewAd", { adId = ad.id, approve = false, requestId = UI.RequestId() }, function(reviewed)
                    if not reviewed.ok then
                        UI.Notify(reviewed.error and reviewed.error.message or "Could not reject.", "error")
                        return
                    end
                    UI.Notify("Ad rejected and refunded.", "success")
                    openReview()
                end)
            end)
            reject:SetPos(628, 44)
            reject:SetSize(100, 32)
            y = y + 128
        end
        content:SetTall(math.max(520, y + 16))
    end)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Admin.Start(function()
    UI.RegisterMenu("radio_ads", openReview)
end)
