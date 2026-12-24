-- =========================================================================================================
-- LifeRP / client/menus/craft.lua
-- Crafting station work panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local Enums = LifeRP.Enums
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Craft = LifeRP.Core.Extend("menus").To("craft")
local Shared = Craft.Category().Shared

local COLUMN_HEIGHT = 430
local RECIPE_WIDTH = 420

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildCraft(scroll)
    local content = Shared.makeScrollContent(scroll)
    UI.Heading(content, "Crafting", "Reserve materials, craft at the required station, pause when you leave and claim finished products once.")
    local craft = UI.State.craft

    local columns = vgui.Create("DPanel", content)
    columns:Dock(TOP)
    columns:SetTall(COLUMN_HEIGHT)
    columns.Paint = function() end

    local recipesPanel = UI.Card(columns)
    recipesPanel:Dock(LEFT)
    recipesPanel:SetWide(RECIPE_WIDTH)
    recipesPanel:DockMargin(0, 0, UI.Spacing.sm, 0)
    local recipesHead = UI.Toolbar(recipesPanel)
    local recipesTitle = UI.Label(recipesHead, "RECIPES", "LifeRP.Subtitle", UI.Theme.accent)
    recipesTitle:Dock(FILL)
    local refresh = UI.Button(recipesHead, "Refresh", function() UI.RefreshWorkPanel("craft") end)
    refresh:Dock(RIGHT)
    refresh:SetWide(82)
    local listScroll = UI.Scroll(recipesPanel)
    listScroll:Dock(FILL)
    local recipeList = UI.FillScroll(listScroll)

    local craftPanel = UI.Card(columns)
    craftPanel:Dock(FILL)
    local craftTitle = UI.Label(craftPanel, "ACTIVE CRAFT", "LifeRP.Subtitle", UI.Theme.accent)
    craftTitle:Dock(TOP)
    craftTitle:SetTall(20)
    local craftInfo = UI.Label(craftPanel, "Select a recipe to start crafting.", "DermaDefault", UI.Theme.muted)
    craftInfo:Dock(TOP)
    craftInfo:SetTall(100)
    local bar = vgui.Create("DPanel", craftPanel)
    bar:Dock(TOP)
    bar:SetTall(16)
    bar:DockMargin(0, UI.Spacing.sm, 0, UI.Spacing.sm)
    bar.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.border); surface.DrawRect(0, 0, w, h)
        local current = LifeRP.UI.State.craft
        if current and tonumber(current.duration) and tonumber(current.duration) > 0 then
            local frac = math.Clamp(1 - (tonumber(current.remaining) or 0) / tonumber(current.duration), 0, 1)
            surface.SetDrawColor(UI.Theme.accent); surface.DrawRect(0, 0, math.floor(w * frac), h)
        end
    end
    local claimButton = UI.Button(craftPanel, "Claim product", function()
        Core.Request("economy.craftClaim", { requestId = UI.RequestId() }, function(res)
            if not res.ok then UI.Notify(res.error and res.error.message or "Could not claim product.", "error") return end
            UI.Notify("Crafted items claimed.", "success")
            UI.RefreshWorkPanel("craft")
        end)
    end, "primary")
    claimButton:Dock(TOP)
    claimButton:SetTall(34)
    claimButton:SetWide(150)
    claimButton:SetEnabled(craft and craft.status == Enums.CraftStatus.CLAIMABLE)

    if craft then
        local resultNames = {}
        for _, r in ipairs(craft.resultNames or {}) do resultNames[#resultNames + 1] = string.format("%s x%d", tostring(r.name), tonumber(r.quantity) or 1) end
        craftInfo:SetText(string.format("%s\nStation: %s | Status: %s%s\nRemaining: %ds / %ds\nOutput: %s",
            tostring(craft.recipeName), tostring(craft.stationName), string.upper(tostring(craft.status)),
            craft.status == Enums.CraftStatus.CRAFTING and (craft.paused and " (PAUSED - return to station)" or " (in progress)") or " (claim when space is free)",
            tonumber(craft.remaining) or 0, tonumber(craft.duration) or 0, table.concat(resultNames, ", ")))
        craftInfo:SetTextColor(craft.paused and UI.Theme.warning or UI.Theme.text)
    end

    Core.Request("economy.recipes", {}, function(result)
        if not IsValid(listScroll) then return end
        if not result.ok then
            craftInfo:SetText(result.error and result.error.message or "Recipes unavailable.")
            return
        end
        if UI.State.craft == nil and result.data.craft then UI.State.craft = result.data.craft end
        if #(result.data.recipes or {}) == 0 then
            local none = UI.Label(recipeList, "No recipes configured on this map yet.", "DermaDefault", UI.Theme.muted)
            none:Dock(TOP)
            none:SetTall(20)
        end
        for _, recipe in ipairs(result.data.recipes or {}) do
            local row = UI.ItemRow(recipeList)
            row:SetTall(104)
            local ing, res = {}, {}
            for _, e in ipairs(recipe.ingredients or {}) do ing[#ing + 1] = string.format("%s x%d", tostring(e.name), tonumber(e.quantity) or 1) end
            for _, e in ipairs(recipe.results or {}) do res[#res + 1] = string.format("%s x%d", tostring(e.name), tonumber(e.quantity) or 1) end
            row:SetTitle(string.format("%s  |  %s  |  %ds", tostring(recipe.name), tostring(recipe.stationName), tonumber(recipe.duration) or 0))
            row:SetDetail(string.format("In: %s\nOut: %s\n%s", table.concat(ing, ", "), table.concat(res, ", "),
                #(recipe.requirements or {}) > 0 and ("Requires job: " .. table.concat(recipe.requirements, ", ")) or "No job requirement"))
            local start = UI.Button(row, "Start", function()
                Core.Request("economy.craftStart", { recipeId = recipe.id, requestId = UI.RequestId() }, function(res)
                    if not res.ok then UI.Notify(res.error and res.error.message or "Could not start craft.", "error") return end
                    UI.State.craft = res.data
                    UI.Notify("Crafting started.", "success")
                    UI.RefreshWorkPanel("craft")
                end)
            end, "primary")
            row:AddAction(start, 78)
            start:SetEnabled((UI.State.craft == nil) or (UI.State.craft.status ~= Enums.CraftStatus.CRAFTING and UI.State.craft.status ~= Enums.CraftStatus.CLAIMABLE))
        end
    end)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================


Shared.buildCraft = buildCraft
-- =========================================================================================================
-- Registration
-- =========================================================================================================

Craft.Start(function(ctx)
    UI.RegisterWorkPanel("craft", { title = "Crafting Station", build = Shared.buildCraft })
end)
