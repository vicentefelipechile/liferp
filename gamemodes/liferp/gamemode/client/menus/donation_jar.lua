-- =========================================================================================================
-- LifeRP / client/menus/donation_jar.lua
-- Donation jar work panel: donate an amount or review and clear owner history.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local DonationJar = LifeRP.Core.Extend("menus").To("donation_jar")
local Shared = DonationJar.Category().Shared

local JAR_CLASS = "liferp_donation_jar"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function catalogTitle()
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do
        if type(item) == "table" and item.place_class == JAR_CLASS and type(item.name) == "string" and item.name ~= "" then
            return item.name
        end
    end
    return JAR_CLASS
end

local function buildDonationJar(scroll)
    local data = UI.WorkData or {}
    local content = Shared.makeScrollContent(scroll, 740, 520)
    local width = content:GetWide()
    local title = catalogTitle()
    if UI.WorkPanels and UI.WorkPanels.donation_jar then
        UI.WorkPanels.donation_jar.title = title
    end
    UI.PageHeading(content, title, "Give cash to the jar owner, or review donations if this jar is yours.", width)

    local status = UI.Label(content, "Loading jar...", "DermaDefault", UI.Theme.muted)
    status:SetPos(8, 96)
    status:SetSize(width - 16, 22)

    Core.Request("economy.donationJarState", { jarId = data.jarId }, function(result)
        if not IsValid(content) then return end
        if IsValid(status) then status:Remove() end
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not open the donation jar.", "error")
            return
        end

        local jar = result.data or {}
        local owner = UI.Label(content, "Owner: " .. tostring(jar.ownerName or "Unknown"), "LifeRP.Subtitle", UI.Theme.text)
        owner:SetPos(8, 96)
        owner:SetSize(width - 16, 24)

        if jar.isOwner then
            local hint = UI.Label(content, "People donate straight into your wallet. You can clear this list whenever you want.",
                "DermaDefault", UI.Theme.muted)
            hint:SetPos(8, 124)
            hint:SetSize(width - 16, 22)
            local clear = UI.Button(content, "Clear history", function()
                Core.Request("economy.donationJarClear", { jarId = jar.id, requestId = UI.RequestId() }, function(cleared)
                    if not cleared.ok then
                        UI.Notify(cleared.error and cleared.error.message or "Could not clear the history.", "error")
                        return
                    end
                    UI.Notify("Donation history cleared.", "success")
                    UI.RefreshWorkPanel("donation_jar")
                end)
            end)
            clear:SetPos(8, 154)
            clear:SetSize(140, 32)
        else
            local cash = UI.Label(content, "Your cash: " .. UI.Money(jar.cash or 0), "DermaDefault", UI.Theme.text)
            cash:SetPos(8, 124)
            cash:SetSize(width - 16, 22)
            local amount = UI.TextEntry(content)
            amount:SetPos(8, 154)
            amount:SetSize(180, 32)
            amount:SetPlaceholderText("Amount")
            local donate = UI.Button(content, "Donate", function()
                local value = tonumber(amount:GetValue())
                if not value or value <= 0 or value ~= math.floor(value) then
                    UI.Notify("Enter a positive integer amount.", "error")
                    return
                end
                Core.Request("economy.donationJarDonate", {
                    jarId = jar.id, amount = value, requestId = UI.RequestId(),
                }, function(paid)
                    if not paid.ok then
                        UI.Notify(paid.error and paid.error.message or "Could not donate.", "error")
                        return
                    end
                    UI.Notify("You donated " .. UI.Money(paid.data.amount) .. ".", "success")
                    UI.RefreshWorkPanel("donation_jar")
                end)
            end, "primary")
            donate:SetPos(200, 154)
            donate:SetSize(120, 32)
        end

        local listTitle = UI.Label(content, "DONATIONS", "LifeRP.Small", UI.Theme.muted)
        listTitle:SetPos(8, 202)
        listTitle:SetSize(width - 16, 18)
        local y = 226
        local donations = jar.donations or {}
        if #donations == 0 then
            local empty = UI.Label(content, "No donations yet.", "DermaDefault", UI.Theme.muted)
            empty:SetPos(8, y)
            empty:SetSize(width - 16, 22)
            y = y + 28
        else
            for _, entry in ipairs(donations) do
                local row = UI.Label(content, string.format("%s  %s", tostring(entry.name or "Unknown"), UI.Money(entry.amount or 0)),
                    "DermaDefault", UI.Theme.text)
                row:SetPos(8, y)
                row:SetSize(width - 16, 20)
                y = y + 22
            end
        end
        content:SetTall(math.max(520, y + 16))
    end)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Shared.buildDonationJar = buildDonationJar

-- =========================================================================================================
-- Registration
-- =========================================================================================================

DonationJar.Start(function()
    UI.RegisterWorkPanel("donation_jar", { title = catalogTitle(), build = Shared.buildDonationJar })
    DonationJar.OnPush("economy.donationJarFx", function(payload)
        if type(payload) ~= "table" then return end
        local ent = Entity(tonumber(payload.entIndex) or -1)
        if IsValid(ent) and ent.Donated then
            ent:Donated(payload.label or payload.amount)
        end
    end)
end)
