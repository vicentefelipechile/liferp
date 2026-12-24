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

local FRAME_WIDTH = 820
local FRAME_HEIGHT = 590
local ROW_HEIGHT = 120
local PREVIEW_SIZE = 80
local ACTION_WIDTH = 100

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
    local frame = UI.Frame("Radio ads", FRAME_WIDTH, FRAME_HEIGHT)
    UI.RadioAdsFrame = frame
    local scroll = UI.Scroll(frame)
    scroll:Dock(FILL)
    local content = UI.FillScroll(scroll)
    UI.Heading(content, "Pending ads", "Approve a banner to rotate it on the city screens, or reject it to refund the fee.")

    Core.Request("radio.pendingAds", {}, function(result)
        if not IsValid(content) then return end
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not load ads.", "error")
            return
        end
        local pending = result.data and result.data.pending or {}
        if #pending == 0 then
            UI.Empty(content, "No ads are waiting.", "Pending banners show up here for review.")
        end
        for _, ad in ipairs(pending) do
            local row = UI.ItemRow(content)
            row:SetTall(ROW_HEIGHT)
            row:SetLeadWidth(PREVIEW_SIZE)
            row:SetTitle(tostring(ad.title or "Ad") .. "  ·  " .. tostring(ad.ownerName or "Unknown")
                .. "  ·  " .. UI.Money(ad.fee or 0))
            local image = vgui.Create("DPanel", row:GetLead())
            image:Dock(FILL)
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
            row:AddAction(approve, ACTION_WIDTH)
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
            row:AddAction(reject, ACTION_WIDTH)
        end
        content:InvalidateLayout(true)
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
