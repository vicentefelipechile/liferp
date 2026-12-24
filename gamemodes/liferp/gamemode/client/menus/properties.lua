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

local ROW_HEIGHT = 56
local ACTION_WIDTH = 88
local PLAYER_WIDTH = 180
local CHIP_GAP = 6

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function propertyTitle(property)
    local doors = tonumber(property.doorCount) or 1
    local lock = property.locked and "Locked" or "Unlocked"
    if doors > 1 then return string.format("%s  ·  %d doors", lock, doors) end
    return lock
end

local function otherPlayers()
    local list = {}
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply ~= LocalPlayer() and ply:SteamID64() then
            list[#list + 1] = ply
        end
    end
    return list
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildProperties(page)
    page:Clear()
    local selectedId = nil
    local targetSteam = nil

    local actions = UI.Toolbar(page)
    local buy = UI.Button(actions, "Buy", function()
        Core.Request("properties.buy", { requestId = UI.RequestId() }, function(result)
            if not result.ok then
                UI.Notify(result.error.message or "Could not buy the door.", "error")
                return
            end
            UI.Notify("Door purchased.", "success")
            Shared.buildProperties(page)
        end)
    end, "primary")
    buy:SetWide(ACTION_WIDTH)

    local rent = UI.Button(actions, "Rent", function()
        Core.Request("properties.rent", { requestId = UI.RequestId() }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not rent the door.", "error")
                return
            end
            UI.Notify("Door rented.", "success")
            Shared.buildProperties(page)
        end)
    end)
    rent:SetWide(ACTION_WIDTH)

    local guests = UI.Toolbar(page)
    guests:DockMargin(0, UI.Spacing.sm, 0, UI.Spacing.sm)
    local others = otherPlayers()
    if #others > 0 then
        local targetCombo = UI.ComboBox(guests)
        targetCombo:SetWide(PLAYER_WIDTH)
        for _, ply in ipairs(others) do
            local sid = ply:SteamID64()
            targetCombo:AddChoice(ply:Nick(), sid)
            if not targetSteam then
                targetSteam = sid
                targetCombo:SetValue(ply:Nick())
            end
        end
        targetCombo.OnSelect = function(_, _, _, data) targetSteam = data end

        local grantButton = UI.Button(guests, "Give keys", function()
            if not selectedId then UI.Notify("Choose a property first.", "error") return end
            if not targetSteam then UI.Notify("Choose a player first.", "error") return end
            Core.Request("properties.grantAccess", {
                targetSteam = targetSteam,
                propertyId = selectedId,
                requestId = UI.RequestId(),
            }, function(result)
                if not result.ok then
                    UI.Notify(result.error and result.error.message or "Could not grant access.", "error")
                    return
                end
                UI.Notify("Keys given.", "success")
                Shared.buildProperties(page)
            end)
        end)
        grantButton:SetWide(ACTION_WIDTH)

        local revokeButton = UI.Button(guests, "Take keys", function()
            if not selectedId then UI.Notify("Choose a property first.", "error") return end
            if not targetSteam then UI.Notify("Choose a player first.", "error") return end
            Core.Request("properties.revokeAccess", {
                targetSteam = targetSteam,
                propertyId = selectedId,
                requestId = UI.RequestId(),
            }, function(result)
                if not result.ok then
                    UI.Notify(result.error and result.error.message or "Could not revoke access.", "error")
                    return
                end
                UI.Notify("Keys taken.", "success")
                Shared.buildProperties(page)
            end)
        end)
        revokeButton:SetWide(ACTION_WIDTH)
    else
        guests:SetVisible(false)
        guests:SetTall(0)
    end

    local scroll = UI.Scroll(page)
    scroll:Dock(FILL)

    Core.Request("properties.list", {}, function(result)
        if not IsValid(scroll) then return end
        scroll:Clear()
        local content = Shared.makeScrollContent(scroll)
        if not result.ok then
            UI.Empty(content, "Could not load properties", "")
            return
        end
        if #result.data == 0 then
            UI.Empty(content, "No properties", "")
            return
        end
        local rows = {}
        local function paintSelection()
            for id, row in pairs(rows) do
                if IsValid(row) then
                    row:SetAccent(selectedId == id and UI.Theme.accent or UI.Theme.border)
                end
            end
        end
        for _, property in ipairs(result.data) do
            local row = UI.ItemRow(content)
            row:SetTall(ROW_HEIGHT)
            row:SetTitle(propertyTitle(property))
            row:SetDetail("")
            local chips = vgui.Create("DPanel", row:GetBody())
            chips:Dock(BOTTOM)
            chips:SetTall(22)
            chips.Paint = function() end
            local priceChip = UI.Chip(chips, UI.Money(property.price or 0), UI.Theme.panelAlt)
            priceChip:Dock(LEFT)
            priceChip:DockMargin(0, 0, CHIP_GAP, 0)
            local guestsChip = UI.Chip(chips, tostring(property.accessCount or 0) .. " guests", UI.Theme.panelAlt)
            guestsChip:Dock(LEFT)
            local lock = UI.Button(row, property.locked and "Unlock" or "Lock", function()
                Core.Request("properties.toggleLock", {
                    propertyId = property.id,
                    requestId = UI.RequestId(),
                }, function(lockResult)
                    if not lockResult.ok then
                        UI.Notify(lockResult.error.message or "Could not change the lock.", "error")
                        return
                    end
                    UI.Notify(lockResult.data.locked and "Door locked." or "Door unlocked.", "success")
                    Shared.buildProperties(page)
                end)
            end)
            row:AddAction(lock, ACTION_WIDTH)
            local sellButton = UI.Button(row, "Sell", function()
                UI.ConfirmAction(page, "Sell this property?", function()
                    Core.Request("properties.sell", {
                        propertyId = property.id,
                        requestId = UI.RequestId(),
                    }, function(sellResult)
                        if not sellResult.ok then
                            UI.Notify(sellResult.error and sellResult.error.message or "Could not sell the property.", "error")
                            return
                        end
                        UI.Notify(string.format("Sold for %s.", UI.Money(tonumber(sellResult.data.resaleValue) or 0)), "success")
                        Shared.buildProperties(page)
                    end)
                end, { confirm = "Sell", cancel = "No" })
            end, "danger")
            row:AddAction(sellButton, ACTION_WIDTH)
            row.OnMousePressed = function()
                selectedId = property.id
                paintSelection()
            end
            row:SetCursor("hand")
            rows[property.id] = row
            if not selectedId then selectedId = property.id end
        end
        paintSelection()
    end)
end

Shared.buildProperties = buildProperties

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Properties.Start(function(ctx)
end)
