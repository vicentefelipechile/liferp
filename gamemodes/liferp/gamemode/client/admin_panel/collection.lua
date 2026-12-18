-- =========================================================================================================
-- LifeRP / client/admin_panel/collection.lua
-- Collection resources tab of the admin panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Collection = LifeRP.Core.Extend("admin_panel").To("collection")
local Shared = Collection.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildCollection(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Resources", scroll, "icon16/box.png")
    local content = Shared.createContent(scroll, 900, 520)
    local title = UI.Label(content, "Collection resources on this map", "LifeRP.Subtitle", UI.Theme.text)
    title:SetPos(12, 8)
    title:SetSize(860, 24)
    local hint = UI.Label(content, "Places a gatherable node at your crosshair/aim. Quantity is max stock, duration is seconds per unit, respawn is seconds per replenished unit.", "DermaDefault", UI.Theme.muted)
    hint:SetPos(12, 32)
    hint:SetSize(860, 22)

    local items = {}
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do
        if item.enabled ~= false then items[#items + 1] = item end
    end
    local selectedItemId = items[1] and items[1].id or nil
    local combo = vgui.Create("DComboBox", content)
    combo:SetPos(12, 60)
    combo:SetSize(220, 28)
    for _, item in ipairs(items) do
        combo:AddChoice((item.name or item.id) .. " (" .. item.id .. ")", item.id)
        if item.id == selectedItemId then combo:ChooseOptionID(1) end
    end
    combo.OnSelect = function(_, _, value) selectedItemId = value end

    local function field(x, placeholder, default)
        local entry = UI.TextEntry(content)
        entry:SetPos(x, 60)
        entry:SetSize(90, 28)
        entry:SetPlaceholderText(placeholder)
        entry:SetText(tostring(default))
        return entry
    end
    local qty = field(244, "Quantity", 5)
    local duration = field(346, "Duration (s)", 3)
    local respawn = field(448, "Respawn (s)", 60)

    local place = UI.Button(content, "Place at aim", function()
        if not selectedItemId then UI.Notify("Select an item type.", "error") return end
        Core.Request("admin.collectionPlace", {
            itemId = selectedItemId,
            quantity = tonumber(qty:GetValue()),
            duration = tonumber(duration:GetValue()),
            respawn = tonumber(respawn:GetValue()),
        }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not place resource.", "error")
                return
            end
            UI.Notify("Resource placed: " .. tostring(result.data.itemName) .. ".", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    place:SetPos(552, 60)
    place:SetSize(140, 28)

    local refresh = UI.Button(content, "Refresh list", function()
        UI.OpenAdminPanel(true)
    end)
    refresh:SetPos(702, 60)
    refresh:SetSize(120, 28)

    local listTitle = UI.Label(content, "Active resources", "LifeRP.Subtitle", UI.Theme.text)
    listTitle:SetPos(12, 102)
    listTitle:SetSize(860, 24)
    local list = UI.Panel(content, 12, 132, 860, 320)
    local empty = UI.Label(list, "Loading...", "DermaDefault", UI.Theme.muted)
    empty:SetPos(8, 8)
    empty:SetSize(840, 22)
    Core.Request("collection.list", {}, function(result)
        if not IsValid(list) then return end
        for _, child in ipairs(list:GetChildren()) do child:Remove() end
        if not result.ok then
            local err = UI.Label(list, result.error and result.error.message or "Could not load resources.", "DermaDefault", UI.Theme.danger)
            err:SetPos(8, 8)
            err:SetSize(840, 22)
            return
        end
        local nodes = result.data and result.data.nodes or {}
        if #nodes == 0 then
            local none = UI.Label(list, "No resources placed on this map.", "DermaDefault", UI.Theme.muted)
            none:SetPos(8, 8)
            none:SetSize(840, 22)
            return
        end
        local nowTs = tonumber(result.data.serverTime) or os.time()
        for index, node in ipairs(nodes) do
            local row = UI.Panel(list, 6, 6 + (index - 1) * 52, 846, 46)
            local text = string.format("%s (%s) | %d/%d | %.1fs | respawn %ds%s",
                tostring(node.itemName or node.itemId), tostring(node.itemId), tonumber(node.remaining) or 0,
                tonumber(node.quantity) or 1, tonumber(node.duration) or 0, tonumber(node.respawn) or 0,
                (tonumber(node.remaining) or 0) <= 0 and string.format(" | next in %ds", math.max(1, (tonumber(node.availableAt) or nowTs) - nowTs)) or "")
            local label = UI.Label(row, text, "DermaDefault", UI.Theme.text)
            label:SetPos(8, 4)
            label:SetSize(690, 20)
            local posLabel = UI.Label(row, string.format("%.0f, %.0f, %.0f", tonumber(node.x) or 0, tonumber(node.y) or 0, tonumber(node.z) or 0), "LifeRP.Small", UI.Theme.muted)
            posLabel:SetPos(8, 24)
            posLabel:SetSize(300, 16)
            local remove = UI.Button(row, "Remove", function()
                Core.Request("admin.collectionRemove", { nodeId = node.id }, function(res)
                    if not res.ok then
                        UI.Notify(res.error and res.error.message or "Could not remove resource.", "error")
                        return
                    end
                    UI.Notify("Resource removed.", "success")
                    UI.OpenAdminPanel(true)
                end)
            end, "danger")
            remove:SetPos(750, 8)
            remove:SetSize(88, 28)
        end
        list:SetTall(math.max(40, 12 + #nodes * 52))
    end)
    content:SetTall(480)
    content.PerformLayout = function(self) self:SizeToChildren(false, true) end
end

Shared.buildCollection = buildCollection

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Collection.Start(function(ctx)
end)
