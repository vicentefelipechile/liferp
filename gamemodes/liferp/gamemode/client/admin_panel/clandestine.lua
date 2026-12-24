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

local ITEM_WIDTH = 180
local PRICE_WIDTH = 90
local JOB_WIDTH = 160
local LABEL_WIDTH = 150
local SAVE_WIDTH = 120
local NAME_WIDTH = 180
local PLACE_WIDTH = 140
local REMOVE_WIDTH = 88
local ROW_HEIGHT = 56
local JOB_ROW = 36
local PICKER_HEIGHT = 52

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function jobName(jobId)
    for _, job in ipairs(LifeRP.Config.Get("jobs") or {}) do
        if job.id == jobId then return job.name or jobId end
    end
    return jobId
end

local function requirementsText(requirements)
    if not requirements or #requirements == 0 then return "Any job" end
    local names = {}
    for _, jobId in ipairs(requirements) do names[#names + 1] = jobName(jobId) end
    return table.concat(names, ", ")
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildClandestineAdmin(sheet)
    local scroll = UI.Scroll(sheet)
    sheet:AddSheet("Clandestine", scroll, "icon16/user_suit.png")
    local content = Shared.createContent(scroll)

    local items = {}
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do
        if item.enabled ~= false then items[#items + 1] = item end
    end
    local selectedItemId = items[1] and items[1].id or nil
    local selectedJobs = {}

    local goodsBar = UI.Toolbar(content)
    goodsBar:SetTall(PICKER_HEIGHT)
    local itemCombo = UI.ComboBox(goodsBar)
    itemCombo:SetWide(ITEM_WIDTH)
    for index, item in ipairs(items) do
        itemCombo:AddChoice(item.name or "Item", item.id)
        if index == 1 then itemCombo:ChooseOptionID(1) end
    end
    itemCombo.OnSelect = function(_, _, value) selectedItemId = value end

    local priceEntry = UI.TextEntry(goodsBar)
    priceEntry:SetWide(PRICE_WIDTH)
    priceEntry:SetPlaceholderText("Price")
    priceEntry:SetText("100")
    local labelEntry = UI.TextEntry(goodsBar)
    labelEntry:SetWide(LABEL_WIDTH)
    labelEntry:SetPlaceholderText("Display name")

    local jobBar = UI.Toolbar(content)
    local jobCombo = UI.ComboBox(jobBar)
    jobCombo:SetWide(JOB_WIDTH)
    local jobs = LifeRP.Config.Get("jobs") or {}
    local selectedJobId = jobs[1] and jobs[1].id or nil
    for index, job in ipairs(jobs) do
        jobCombo:AddChoice(job.name or "Job", job.id)
        if index == 1 then jobCombo:ChooseOptionID(1) end
    end
    jobCombo.OnSelect = function(_, _, value) selectedJobId = value end

    local jobHost = vgui.Create("DPanel", content)
    jobHost:Dock(TOP)
    jobHost.Paint = function() end
    jobHost.PerformLayout = function(self) self:SizeToChildren(false, true) end

    local function renderJobs()
        for _, child in ipairs(jobHost:GetChildren()) do child:Remove() end
        if #selectedJobs == 0 then
            local any = UI.Label(jobHost, "Any job can sell this.", "LifeRP.Body", UI.Theme.muted)
            any:Dock(TOP)
            any:SetTall(JOB_ROW)
            return
        end
        for index, jobId in ipairs(selectedJobs) do
            local row = UI.ItemRow(jobHost)
            row:SetTall(JOB_ROW)
            row:SetTitle(jobName(jobId))
            local remove = UI.Button(row, "Remove", function()
                table.remove(selectedJobs, index)
                renderJobs()
            end)
            row:AddAction(remove, REMOVE_WIDTH)
        end
    end
    renderJobs()

    local addJob = UI.Button(jobBar, "Add job", function()
        if not selectedJobId then return end
        for _, jobId in ipairs(selectedJobs) do
            if jobId == selectedJobId then return end
        end
        selectedJobs[#selectedJobs + 1] = selectedJobId
        renderJobs()
    end)
    addJob:SetWide(100)

    local saveGood = UI.Button(goodsBar, "Save", function()
        if not selectedItemId then UI.Notify("Select an item.", "error") return end
        Core.Request("admin.restrictedGoodSave", {
            itemId = selectedItemId,
            price = tonumber(priceEntry:GetValue()),
            requirements = selectedJobs,
            label = labelEntry:GetValue(),
        }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not save restricted good.", "error")
                return
            end
            UI.Notify("Restricted good saved.", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    saveGood:SetWide(SAVE_WIDTH)

    local pointBar = UI.Toolbar(content)
    local pointName = UI.TextEntry(pointBar)
    pointName:SetWide(NAME_WIDTH)
    pointName:SetPlaceholderText("Point name")
    pointName:SetText("Drop point")
    local placePoint = UI.Button(pointBar, "Place here", function()
        Core.Request("admin.clandestinePointPlace", { name = pointName:GetValue() }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not place point.", "error")
                return
            end
            UI.Notify("Point placed.", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    placePoint:SetWide(PLACE_WIDTH)

    local list = vgui.Create("DPanel", content)
    list:Dock(TOP)
    list.Paint = function() end
    list.PerformLayout = function(self) self:SizeToChildren(false, true) end

    Core.Request("economy.clandestineInfo", {}, function(result)
        if not IsValid(list) then return end
        if not result.ok then
            UI.Empty(list, "Unavailable", result.error and result.error.message or "")
            return
        end
        local info = result.data
        for _, good in ipairs(info.goods or {}) do
            local row = UI.ItemRow(list)
            row:SetTall(ROW_HEIGHT)
            row:SetTitle(tostring(good.label or good.name or "Good"))
            row:SetDetail(UI.Money(tonumber(good.price) or 0) .. "  ·  " .. requirementsText(good.requirements))
            local remove = UI.Button(row, "Remove", function()
                Core.Request("admin.restrictedGoodRemove", { itemId = good.itemId }, function(res)
                    if not res.ok then
                        UI.Notify(res.error and res.error.message or "Could not remove.", "error")
                        return
                    end
                    UI.OpenAdminPanel(true)
                end)
            end, "danger")
            row:AddAction(remove, REMOVE_WIDTH)
        end
        for _, point in ipairs(info.points or {}) do
            local row = UI.ItemRow(list)
            row:SetTall(ROW_HEIGHT)
            row:SetTitle(tostring(point.name or "Point"))
            row:SetDetail("Clandestine point")
            local remove = UI.Button(row, "Remove", function()
                Core.Request("admin.clandestinePointRemove", { id = point.id }, function(res)
                    if not res.ok then
                        UI.Notify(res.error and res.error.message or "Could not remove point.", "error")
                        return
                    end
                    UI.OpenAdminPanel(true)
                end)
            end, "danger")
            row:AddAction(remove, REMOVE_WIDTH)
        end
        if #(info.goods or {}) == 0 and #(info.points or {}) == 0 then
            UI.Empty(list, "Nothing configured", "Save a restricted good or place a point.")
        end
    end)
end

Shared.buildClandestineAdmin = buildClandestineAdmin

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Clandestine.Start(function(ctx)
end)
