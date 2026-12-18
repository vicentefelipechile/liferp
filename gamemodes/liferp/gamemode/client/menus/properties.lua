-- =========================================================================================================
-- LifeRP / client/menus/properties.lua
-- Properties tab content (F4 door list).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Properties = LifeRP.Core.Extend("menus").To("properties")
local Shared = Properties.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildProperties(scroll)
    local content = Shared.makeScrollContent(scroll, 740, 540)
    local width = content:GetWide()
    UI.PageHeading(content, "Properties", "Look at a door to buy it or change its lock. Use /access and /revokeaccess to manage access.", width)

    local actions = vgui.Create("DPanel", content)
    actions:SetPos(4, 90)
    actions:SetSize(width - 12, 42)
    actions.Paint = function() end

    local buy = UI.Button(actions, "Buy looked door", function()
        Core.Request("properties.buy", { requestId = UI.RequestId() }, function(result)
            if not result.ok then
                UI.Notify(result.error.message or "Could not buy the door.", "error")
                return
            end
            UI.Notify("Door purchased.", "success")
            UI.OpenMain("properties")
        end)
    end)
    buy:SetPos(0, 4)
    buy:SetSize(150, 30)

    local lock = UI.Button(actions, "Toggle lock", function()
        Core.Request("properties.toggleLock", { requestId = UI.RequestId() }, function(result)
            if not result.ok then
                UI.Notify(result.error.message or "Could not change the lock.", "error")
                return
            end
            UI.Notify(result.data.locked and "Door locked." or "Door unlocked.", "success")
            UI.OpenMain("properties")
        end)
    end)
    lock:SetPos(160, 4)
    lock:SetSize(120, 30)

    local refresh = UI.Button(actions, "Refresh list", function() UI.OpenMain("properties") end)
    refresh:SetPos(290, 4)
    refresh:SetSize(120, 30)

    local rent = UI.Button(actions, "Rent looked door", function()
        Core.Request("properties.rent", { requestId = UI.RequestId() }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not rent the door.", "error")
                return
            end
            UI.Notify(string.format("Rented for %s until %s.", UI.Money(tonumber(result.data.price) or 0),
                os.date("%H:%M:%S", tonumber(result.data.expiresAt) or os.time())), "success")
            UI.OpenMain("properties")
        end)
    end)
    rent:SetPos(420, 4)
    rent:SetSize(140, 30)

    local quoteLabel = UI.Label(content, "Look at a door and use Quote to see price, resale value and recipient before buying or selling.", "DermaDefault", UI.Theme.muted)
    quoteLabel:SetPos(4, 138)
    quoteLabel:SetSize(width - 16, 36)

    local function showQuote(data)
        if not IsValid(quoteLabel) then return end
        local rentalText = string.format(" | Rent: %s / %ds", UI.Money(tonumber(data.rentalPrice) or 100),
            tonumber(data.rentalDuration) or 3600)
        if data.rental and data.rental.expiresAt then
            rentalText = rentalText .. string.format(" (expires %s%s)", os.date("%H:%M:%S", tonumber(data.rental.expiresAt) or 0),
                data.rental.expired and ", expired" or "")
        end
        quoteLabel:SetText(string.format("Group: %d door(s) | Price: %s | Resale (%d%%): %s%s | Recipient: %s (%s) | %s",
            tonumber(data.doorCount) or 1, UI.Money(tonumber(data.price) or 0), tonumber(data.resalePercent) or 0,
            UI.Money(tonumber(data.resaleValue) or 0), rentalText, tostring(data.recipient and data.recipient.name or "No character"),
            tostring(data.recipient and data.recipient.steamid or "-"),
            data.owned and ("owned by " .. tostring(data.owner) .. (data.locked and " | locked" or " | unlocked")
                .. string.format(" | %d access", tonumber(data.accessCount) or 0)) or "unowned"))
    end

    local quoteButton = UI.Button(content, "Quote looked door", function()
        Core.Request("properties.quote", {}, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Look at a door first.", "error")
                return
            end
            showQuote(result.data)
        end)
    end)
    quoteButton:SetPos(4, 180)
    quoteButton:SetSize(150, 30)

    local sellButton = UI.Button(content, "Sell looked property", function()
        local quote = LifeRP.UI.State.propertyQuote
        local text = "Sell the looked property?"
        if quote and quote.owned then
            text = string.format("Sell %d door(s) for %s to %s?", tonumber(quote.doorCount) or 1,
                UI.Money(tonumber(quote.resaleValue) or 0), tostring(quote.recipient and quote.recipient.name or "your character"))
        end
        UI.ConfirmAction(content, text, function()
            Core.Request("properties.sell", { requestId = UI.RequestId() }, function(result)
                if not result.ok then
                    UI.Notify(result.error and result.error.message or "Could not sell the property.", "error")
                    return
                end
                UI.Notify(string.format("Property sold for %s.", UI.Money(tonumber(result.data.resaleValue) or 0)), "success")
                UI.OpenMain("properties")
            end)
        end)
    end, "danger")
    sellButton:SetPos(164, 180)
    sellButton:SetSize(150, 30)

    local targetCombo = vgui.Create("DComboBox", content)
    targetCombo:SetPos(324, 180)
    targetCombo:SetSize(190, 30)
    local targetSteam = nil
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply ~= LocalPlayer() then
            local sid = ply:SteamID64()
            if sid then
                targetCombo:AddChoice(ply:Nick(), sid)
                if not targetSteam then targetSteam = sid end
            end
        end
    end
    local function selectTarget(_, _, value) targetSteam = value end
    targetCombo.OnSelect = selectTarget

    local grantButton = UI.Button(content, "Grant access", function()
        if not targetSteam then UI.Notify("No other online player to grant access.", "error") return end
        Core.Request("properties.grantAccess", { targetSteam = targetSteam, requestId = UI.RequestId() }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not grant access.", "error")
                return
            end
            UI.Notify("Access granted.", "success")
            UI.OpenMain("properties")
        end)
    end)
    grantButton:SetPos(524, 180)
    grantButton:SetSize(100, 30)

    local revokeButton = UI.Button(content, "Revoke access", function()
        if not targetSteam then UI.Notify("No other online player to revoke access.", "error") return end
        Core.Request("properties.revokeAccess", { targetSteam = targetSteam, requestId = UI.RequestId() }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not revoke access.", "error")
                return
            end
            UI.Notify("Access revoked.", "success")
            UI.OpenMain("properties")
        end)
    end)
    revokeButton:SetPos(632, 180)
    revokeButton:SetSize(104, 30)

    Core.Request("properties.quote", {}, function(result)
        if result.ok and IsValid(quoteLabel) then
            LifeRP.UI.State.propertyQuote = result.data
            showQuote(result.data)
        end
    end)

    local list = UI.CreateScroll(content)
    list:SetPos(4, 220)
    list:SetSize(width - 12, 300)
    local loading = UI.Label(list, "Loading your properties...", "LifeRP.Body", UI.Theme.muted)
    loading:SetPos(8, 12)
    loading:SetSize(width - 40, 28)

    Core.Request("properties.list", {}, function(result)
        if not IsValid(list) then return end
        loading:Remove()
        if not result.ok then
            local label = UI.Label(list, result.error.message or "Could not load properties.", "DermaDefault", UI.Theme.danger)
            label:SetPos(8, 8)
            label:SetSize(width - 40, 48)
            return
        end
        if #result.data == 0 then
            UI.EmptyState(list, "No properties", "This account does not own any doors.", width - 12, 0)
            return
        end
        local y = 0
        for _, property in ipairs(result.data) do
            local row = vgui.Create("DPanel")
            list:AddItem(row)
            row:SetPos(0, y)
            row:SetSize(width - 28, 66)
            row.Paint = function(self, w, h)
                surface.SetDrawColor(UI.Theme.panelAlt)
                surface.DrawRect(0, 0, w, h)
                surface.SetDrawColor(UI.Theme.border)
                surface.DrawOutlinedRect(0, 0, w, h, 1)
            end
            local label = UI.Label(row, string.format("%s | %s | %s | %d access", property.map, property.entityKey,
                property.locked and "locked" or "unlocked", property.accessCount), "DermaDefault", UI.Theme.text)
            label:SetPos(10, 14)
            label:SetSize(width - 56, 44)
            y = y + 74
        end
    end)
end

Shared.buildProperties = buildProperties

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Properties.Start(function(ctx)
end)
