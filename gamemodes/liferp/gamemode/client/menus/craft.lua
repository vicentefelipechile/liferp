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


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildCraft(scroll)
    local content = Shared.makeScrollContent(scroll, 740, 560)
    local width = content:GetWide()
    UI.PageHeading(content, "Crafting", "Reserve materials, craft at the required station, pause when you leave and claim finished products once.", width)
    local craft = UI.State.craft
    local recipesPanel = UI.Panel(content, 4, 96, 420, 430, UI.Theme.border)
    local recipesTitle = UI.Label(recipesPanel, "RECIPES", "LifeRP.Subtitle", UI.Theme.accent)
    recipesTitle:SetPos(12, 8); recipesTitle:SetSize(260, 20)
    local refresh = UI.Button(recipesPanel, "Refresh", function() UI.RefreshWorkPanel("craft") end)
    refresh:SetPos(326, 6); refresh:SetSize(82, 26)
    local listScroll = UI.CreateScroll(recipesPanel)
    listScroll:SetPos(8, 40); listScroll:SetSize(404, 380)
    local craftPanel = UI.Panel(content, 436, 96, 300, 430, UI.Theme.border)
    local craftTitle = UI.Label(craftPanel, "ACTIVE CRAFT", "LifeRP.Subtitle", UI.Theme.accent)
    craftTitle:SetPos(12, 8); craftTitle:SetSize(276, 20)
    local craftInfo = UI.Label(craftPanel, "Select a recipe to start crafting.", "DermaDefault", UI.Theme.muted)
    craftInfo:SetPos(12, 38); craftInfo:SetSize(276, 100)
    local bar = UI.Panel(craftPanel, 12, 146, 276, 16, UI.Theme.border)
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
    claimButton:SetPos(12, 180); claimButton:SetSize(150, 34)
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
        local canvas = listScroll:GetCanvas()
        local y = 0
        if #(result.data.recipes or {}) == 0 then
            local none = UI.Label(canvas, "No recipes configured on this map yet.", "DermaDefault", UI.Theme.muted)
            none:SetPos(8, 8); none:SetSize(380, 20)
        end
        for _, recipe in ipairs(result.data.recipes or {}) do
            local row = UI.Panel(canvas, 0, y, 388, 104, UI.Theme.border)
            local ing, res = {}, {}
            for _, e in ipairs(recipe.ingredients or {}) do ing[#ing + 1] = string.format("%s x%d", tostring(e.name), tonumber(e.quantity) or 1) end
            for _, e in ipairs(recipe.results or {}) do res[#res + 1] = string.format("%s x%d", tostring(e.name), tonumber(e.quantity) or 1) end
            local name = UI.Label(row, string.format("%s  |  %s  |  %ds", tostring(recipe.name), tostring(recipe.stationName), tonumber(recipe.duration) or 0),
                "LifeRP.Body", UI.Theme.text)
            name:SetPos(10, 8); name:SetSize(300, 18)
            local detail = UI.Label(row, string.format("In: %s\nOut: %s\n%s", table.concat(ing, ", "), table.concat(res, ", "),
                #(recipe.requirements or {}) > 0 and ("Requires job: " .. table.concat(recipe.requirements, ", ")) or "No job requirement"),
                "LifeRP.Small", UI.Theme.muted)
            detail:SetPos(10, 28); detail:SetSize(280, 64)
            local start = UI.Button(row, "Start", function()
                Core.Request("economy.craftStart", { recipeId = recipe.id, requestId = UI.RequestId() }, function(res)
                    if not res.ok then UI.Notify(res.error and res.error.message or "Could not start craft.", "error") return end
                    UI.State.craft = res.data
                    UI.Notify("Crafting started.", "success")
                    UI.RefreshWorkPanel("craft")
                end)
            end, "primary")
            start:SetPos(300, 34); start:SetSize(78, 32)
            start:SetEnabled((UI.State.craft == nil) or (UI.State.craft.status ~= Enums.CraftStatus.CRAFTING and UI.State.craft.status ~= Enums.CraftStatus.CLAIMABLE))
            y = y + 112
        end
        canvas:SetTall(math.max(60, y + 8))
    end)
    content:SetTall(540)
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
