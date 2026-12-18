-- =========================================================================================================
-- LifeRP / client/admin_panel/clandestine.lua
-- Restricted merchandise and clandestine points tab of the admin panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Clandestine = LifeRP.Core.Extend("admin_panel").To("clandestine")
local Shared = Clandestine.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildClandestineAdmin(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Clandestine", scroll, "icon16/user_suit.png")
    local content = Shared.createContent(scroll, 900, 620)
    local title = UI.Label(content, "Restricted merchandise and clandestine points", "LifeRP.Subtitle", UI.Theme.text)
    title:SetPos(12, 8); title:SetSize(860, 24)
    local hint = UI.Label(content, "Restricted goods are rejected by common commerce, player shops, trades and contracts. They can only be sold near a clandestine point by characters meeting the configured job requirements.", "DermaDefault", UI.Theme.muted)
    hint:SetPos(12, 32); hint:SetSize(860, 40)

    local items = {}
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do
        if item.enabled ~= false then items[#items + 1] = item end
    end
    local selectedItemId = items[1] and items[1].id or nil
    local itemCombo = vgui.Create("DComboBox", content)
    itemCombo:SetPos(12, 82); itemCombo:SetSize(180, 28)
    for index, item in ipairs(items) do
        itemCombo:AddChoice((item.name or item.id) .. " (" .. item.id .. ")", item.id)
        if index == 1 then itemCombo:ChooseOptionID(1) end
    end
    itemCombo.OnSelect = function(_, _, value) selectedItemId = value end

    local function field(x, w, placeholder, default)
        local entry = UI.TextEntry(content)
        entry:SetPos(x, 82); entry:SetSize(w, 28); entry:SetPlaceholderText(placeholder)
        if default then entry:SetText(default) end
        return entry
    end
    local priceEntry = field(202, 90, "Price", "100")
    local reqEntry = field(302, 180, "Required jobs (comma)")
    local labelEntry = field(492, 150, "Label")
    local saveGood = UI.Button(content, "Save restricted good", function()
        if not selectedItemId then UI.Notify("Select an item.", "error") return end
        local reqs = {}
        for part in string.gmatch(reqEntry:GetValue() or "", "[^,]+") do
            local job = part:match("^%s*(.-)%s*$")
            if job ~= "" then reqs[#reqs + 1] = job end
        end
        Core.Request("admin.restrictedGoodSave", { itemId = selectedItemId, price = tonumber(priceEntry:GetValue()),
            requirements = reqs, label = labelEntry:GetValue() }, function(result)
            if not result.ok then UI.Notify(result.error and result.error.message or "Could not save restricted good.", "error") return end
            UI.Notify("Restricted good saved.", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    saveGood:SetPos(652, 82); saveGood:SetSize(180, 28)

    local pointName = UI.TextEntry(content)
    pointName:SetPos(12, 122); pointName:SetSize(180, 28); pointName:SetPlaceholderText("Point name"); pointName:SetText("Punto clandestino")
    local placePoint = UI.Button(content, "Place clandestine point at aim", function()
        Core.Request("admin.clandestinePointPlace", { name = pointName:GetValue() }, function(result)
            if not result.ok then UI.Notify(result.error and result.error.message or "Could not place point.", "error") return end
            UI.Notify("Clandestine point placed.", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    placePoint:SetPos(202, 122); placePoint:SetSize(260, 28)

    local status = UI.Label(content, "Loading restricted goods and points...", "DermaDefault", UI.Theme.muted)
    status:SetPos(12, 162); status:SetSize(860, 20)
    local listPanel = UI.Panel(content, 12, 190, 860, 360, UI.Theme.border)
    local listScroll = UI.CreateScroll(listPanel)
    listScroll:SetPos(0, 0); listScroll:SetSize(860, 360)

    Core.Request("economy.clandestineInfo", {}, function(result)
        if not IsValid(listScroll) then return end
        if not result.ok then status:SetText(result.error and result.error.message or "Unavailable.") return end
        local info = result.data
        status:SetText(string.format("%d restricted good(s)  |  %d clandestine point(s) on this map  |  near: %s",
            #(info.goods or {}), #(info.points or {}), info.near and ("yes (range " .. tostring(info.range) .. "m)") or "no"))
        local canvas = listScroll:GetCanvas()
        local y = 8
        for _, good in ipairs(info.goods or {}) do
            local row = UI.Panel(canvas, 8, y, 840, 40, UI.Theme.border)
            local label = UI.Label(row, string.format("Restricted: %s (%s) | %s / unit | requires: %s",
                tostring(good.label or good.name), tostring(good.itemId), UI.Money(tonumber(good.price) or 0),
                #(good.requirements or {}) > 0 and table.concat(good.requirements, ", ") or "any job"),
                "DermaDefault", UI.Theme.text)
            label:SetPos(8, 10); label:SetSize(700, 20)
            local remove = UI.Button(row, "Remove", function()
                Core.Request("admin.restrictedGoodRemove", { itemId = good.itemId }, function(res)
                    if not res.ok then UI.Notify(res.error and res.error.message or "Could not remove.", "error") return end
                    UI.Notify("Restricted good removed.", "success"); UI.OpenAdminPanel(true)
                end)
            end, "danger")
            remove:SetPos(754, 6); remove:SetSize(78, 28)
            y = y + 46
        end
        for _, point in ipairs(info.points or {}) do
            local row = UI.Panel(canvas, 8, y, 840, 40, UI.Theme.border)
            local label = UI.Label(row, string.format("Clandestine point: %s (%s) | %.0f, %.0f, %.0f",
                tostring(point.name), tostring(point.id), tonumber(point.x) or 0, tonumber(point.y) or 0, tonumber(point.z) or 0),
                "DermaDefault", UI.Theme.text)
            label:SetPos(8, 10); label:SetSize(700, 20)
            local remove = UI.Button(row, "Remove", function()
                Core.Request("admin.clandestinePointRemove", { id = point.id }, function(res)
                    if not res.ok then UI.Notify(res.error and res.error.message or "Could not remove point.", "error") return end
                    UI.Notify("Clandestine point removed.", "success"); UI.OpenAdminPanel(true)
                end)
            end, "danger")
            remove:SetPos(754, 6); remove:SetSize(78, 28)
            y = y + 46
        end
        if #(info.goods or {}) == 0 and #(info.points or {}) == 0 then
            local none = UI.Label(canvas, "No restricted goods or clandestine points configured.", "DermaDefault", UI.Theme.muted)
            none:SetPos(10, 10); none:SetSize(800, 20)
            y = y + 30
        end
        canvas:SetTall(math.max(60, y + 8))
    end)
    content:SetTall(570)
    content.PerformLayout = function(self) self:SizeToChildren(false, true) end
end

Shared.buildClandestineAdmin = buildClandestineAdmin

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Clandestine.Start(function(ctx)
end)
