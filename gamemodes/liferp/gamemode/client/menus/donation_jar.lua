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
local ITEM_ID = "donation_jar"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function catalogTitle()
    for _, item in ipairs(LifeRP.Catalog.Items()) do
        if type(item) == "table" and item.id == ITEM_ID and type(item.name) == "string" and item.name ~= "" then
            return item.name
        end
    end
    return JAR_CLASS
end

local function buildDonationJar(scroll)
    local data = UI.WorkData or {}
    local content = Shared.makeScrollContent(scroll)
    local title = catalogTitle()
    if UI.WorkPanels and UI.WorkPanels.donation_jar then
        UI.WorkPanels.donation_jar.title = title
    end
    UI.Heading(content, title, "Give cash to the jar owner, or review donations if this jar is yours.")

    local status = UI.Label(content, "Loading jar...", "LifeRP.Body", UI.Theme.muted)
    status:Dock(TOP)
    status:SetTall(22)

    Core.Request("economy.donationJarState", { jarId = data.jarId }, function(result)
        if not IsValid(content) then return end
        if IsValid(status) then status:Remove() end
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not open the donation jar.", "error")
            return
        end

        local jar = result.data or {}
        local owner = UI.Label(content, "Owner: " .. tostring(jar.ownerName or "Unknown"), "LifeRP.Subtitle", UI.Theme.text)
        owner:Dock(TOP)
        owner:SetTall(24)

        if jar.isOwner then
            local hint = UI.Label(content, "People donate straight into your wallet. You can clear this list whenever you want.",
                "LifeRP.Body", UI.Theme.muted)
            hint:Dock(TOP)
            hint:SetTall(22)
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
            clear:Dock(TOP)
            clear:SetTall(32)
            clear:SetWide(140)
            clear:DockMargin(0, UI.Spacing.sm, 0, UI.Spacing.sm)
        else
            local cash = UI.Label(content, "Your cash: " .. UI.Money(jar.cash or 0), "LifeRP.Body", UI.Theme.text)
            cash:Dock(TOP)
            cash:SetTall(22)
            local donateRow = UI.Toolbar(content)
            local amount = UI.TextEntry(donateRow)
            amount:SetWide(180)
            amount:SetPlaceholderText("Amount")
            local donate = UI.Button(donateRow, "Donate", function()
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
            donate:SetWide(120)
        end

        local listTitle = UI.Label(content, "DONATIONS", "LifeRP.Small", UI.Theme.muted)
        listTitle:Dock(TOP)
        listTitle:SetTall(18)
        local donations = jar.donations or {}
        if #donations == 0 then
            local empty = UI.Label(content, "No donations yet.", "LifeRP.Body", UI.Theme.muted)
            empty:Dock(TOP)
            empty:SetTall(22)
        else
            for _, entry in ipairs(donations) do
                local row = UI.Label(content, string.format("%s  %s", tostring(entry.name or "Unknown"), UI.Money(entry.amount or 0)),
                    "LifeRP.Body", UI.Theme.text)
                row:Dock(TOP)
                row:SetTall(20)
            end
        end
        content:InvalidateLayout(true)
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
