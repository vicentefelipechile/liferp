-- =========================================================================================================
-- LifeRP / client/menus/collection.lua
-- Resource collection work panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Collection = LifeRP.Core.Extend("menus").To("collection")
local Shared = Collection.Category().Shared
local collectionTimer


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function nearestBuyer(fromPos)
    local best, bestDistance
    for _, buyer in ipairs(UI.State.buyers or {}) do
        local distance = fromPos:Distance(Vector(buyer.x or 0, buyer.y or 0, buyer.z or 0))
        if not bestDistance or distance < bestDistance then
            best, bestDistance = buyer, distance
        end
    end
    return best
end
local function buildCollect(scroll)
    local content = Shared.makeScrollContent(scroll, 740, 320)
    local width = content:GetWide()
    local refresh
    refresh = UI.Button(content, "Refresh resources", function()
        Core.Request("collection.list", {}, function(result)
            if result.ok then
                UI.State.collectionNodes = result.data.nodes or {}
                UI.State.collectionMap = result.data.map
                UI.State.collectionServerTime = tonumber(result.data.serverTime) or os.time()
                UI.RefreshWorkPanel("collect")
            else
                UI.Notify(result.error and result.error.message or "Could not load resources.", "error")
            end
        end)
    end)
    refresh:SetPos(4, 4)
    refresh:SetSize(150, 30)

    local progress = UI.State.collectionProgress
    local progressNode = nil
    if progress then
        for _, node in ipairs(UI.State.collectionNodes or {}) do
            if node.id == progress.nodeId then progressNode = node break end
        end
    end
    local status = UI.Panel(content, 162, 4, width - 166, 30)
    status:SetTall(30)
    local cancel
    if progress then
        local label = UI.Label(status, "Collecting " .. tostring(progressNode and progressNode.itemName or progress.itemId), "DermaDefault", UI.Theme.text)
        label:SetPos(0, 0)
        label:SetSize(250, 16)
        local bar = UI.Panel(status, 0, 16, 220, 10)
        bar.Paint = function(_, w, h)
            surface.SetDrawColor(UI.Theme.border)
            surface.DrawRect(0, 0, w, h)
            local frac = math.Clamp((CurTime() - tonumber(progress.startedAt or CurTime())) / math.max(0.1, tonumber(progress.duration or 1)), 0, 1)
            surface.SetDrawColor(UI.Theme.accent)
            surface.DrawRect(0, 0, math.floor(w * frac), h)
        end
        cancel = UI.Button(status, "Cancel", function()
            if collectionTimer then timer.Remove(collectionTimer); collectionTimer = nil end
            Core.Request("collection.cancel", {}, function()
                UI.State.collectionProgress = nil
                UI.Notify("Collection cancelled.", "info")
                if IsValid(UI.MainFrame) then UI.RefreshWorkPanel("collect") end
            end)
        end)
        cancel:SetPos(230, 0)
        cancel:SetSize(80, 28)
    else
        local hint = UI.Label(status, "Walk near a resource and collect it on foot.", "DermaDefault", UI.Theme.muted)
        hint:SetPos(0, 4)
        hint:SetSize(width - 180, 22)
    end

    local nodes = UI.State.collectionNodes
    if UI.State.buyers == nil then
        Core.Request("economy.buyers", {}, function(result)
            if result.ok then
                UI.State.buyers = result.data.buyers or {}
                UI.State.buyersMap = result.data.map
                if result.data.firstIncome then UI.State.firstIncome = result.data.firstIncome end
                if IsValid(UI.MainFrame) and UI.CurrentMainTab == "collect" then UI.RefreshWorkPanel("collect") end
            end
        end)
    end
    if nodes == nil then
        local loading = UI.Label(content, "Loading resources...", "DermaDefault", UI.Theme.muted)
        loading:SetPos(8, 48)
        loading:SetSize(width - 16, 22)
        Core.Request("collection.list", {}, function(result)
            if result.ok then
                UI.State.collectionNodes = result.data.nodes or {}
                UI.State.collectionMap = result.data.map
                UI.State.collectionServerTime = tonumber(result.data.serverTime) or os.time()
                if IsValid(UI.MainFrame) then UI.RefreshWorkPanel("collect") end
            end
        end)
        return
    end
    if #nodes == 0 then
        local empty = UI.EmptyState(content, "No resources on this map", "An administrator can place resources from the admin panel.", width, 64)
        empty:SetPos(4, 48)
        return
    end

    local y = 44
    local nowTs = os.time()
    for _, node in ipairs(nodes) do
        local row = UI.Panel(content, 4, y, width - 12, 78)
        local name = UI.Label(row, string.format("%s   %d/%d available", node.itemName or node.itemId, node.remaining or 0, node.quantity or 1),
            "LifeRP.Subtitle", UI.Theme.text)
        name:SetPos(10, 6)
        name:SetSize(width - 160, 24)
        local pos = LocalPlayer() and LocalPlayer():GetPos() or Vector(0, 0, 0)
        local distance = math.floor(pos:Distance(Vector(node.x or 0, node.y or 0, node.z or 0)))
        local stateText
        if (node.remaining or 0) <= 0 then
            stateText = string.format("Depleted - next unit in %ds", math.max(1, (node.availableAt or nowTs) - nowTs))
        elseif node.refillAt then
            stateText = string.format("Collect %.1fs - next refill in %ds", tonumber(node.duration) or 1, math.max(1, node.refillAt - nowTs))
        else
            stateText = string.format("Collect %.1fs - full stock", tonumber(node.duration) or 1)
        end
        local details = UI.Label(row, stateText .. string.format("   |   %s away", Shared.directionText(pos, node)), "DermaDefault",
            (node.remaining or 0) <= 0 and UI.Theme.danger or UI.Theme.muted)
        details:SetPos(10, 32)
        details:SetSize(width - 160, 22)
        local nearest = nearestBuyer(pos)
        if nearest then
            local hint = UI.Label(row, "Sell at " .. tostring(nearest.name) .. ": " .. Shared.directionText(pos, nearest), "LifeRP.Small", UI.Theme.muted)
            hint:SetPos(10, 54)
            hint:SetSize(width - 160, 16)
        end
        local busy = progress ~= nil
        local btn = UI.Button(row, busy and (progress.nodeId == node.id and "Collecting" or "Busy") or "Collect", function()
            if UI.State.collectionProgress then return end
            Core.Request("collection.start", { nodeId = node.id }, function(result)
                if not result.ok then
                    UI.Notify(result.error and result.error.message or "Could not start collecting.", "error")
                    if IsValid(UI.MainFrame) then UI.RefreshWorkPanel("collect") end
                    return
                end
                UI.State.collectionProgress = {
                    active = true, nodeId = node.id, itemId = result.data.itemId,
                    startedAt = result.data.startedAt, duration = result.data.duration,
                }
                local duration = tonumber(result.data.duration) or 1
                local requestId = string.format("collect_%d_%d_%d", LocalPlayer():EntIndex(), os.time(), math.random(100000, 999999))
                UI.State.collectionRequestId = requestId
                if IsValid(UI.MainFrame) then UI.RefreshWorkPanel("collect") end
                collectionTimer = Collection.TimerSimple(duration + 0.05, function()
                    collectionTimer = nil
                    if UI.State.collectionRequestId ~= requestId then return end
                    Core.Request("collection.finish", { requestId = requestId }, function(finish)
                        UI.State.collectionProgress = nil
                        if finish.ok then
                            UI.Notify("Collected " .. tostring(finish.data.itemName) .. ".", "success")
                        else
                            UI.Notify(finish.error and finish.error.message or "Could not finish collecting.", "error")
                        end
                        if IsValid(UI.MainFrame) then UI.RefreshWorkPanel("collect") end
                    end)
                end)
            end)
        end, "primary")
        btn:SetPos(width - 138, 18)
        btn:SetSize(104, 32)
        btn:SetEnabled(not busy and (node.remaining or 0) > 0 and distance <= 140)
        if not busy and (node.remaining or 0) > 0 and distance > 140 then
            btn:SetText("Too far")
        end
        y = y + 86
    end
    content:SetTall(y + 8)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function directionText(fromPos, toPos)
    local dx = (toPos.x or 0) - fromPos.x
    local dy = (toPos.y or 0) - fromPos.y
    local distance = math.floor(fromPos:Distance(Vector(toPos.x or 0, toPos.y or 0, toPos.z or 0)))
    local angle = math.deg(math.atan2(dy, dx))
    local dirs = { "E", "NE", "N", "NW", "W", "SW", "S", "SE" }
    local index = math.floor(((angle + 360 + 22.5) % 360) / 45) + 1
    return string.format("%dm %s", distance, dirs[index] or "?")
end

Shared.directionText = directionText

Shared.buildCollect = buildCollect
-- =========================================================================================================
-- Registration
-- =========================================================================================================

Collection.Start(function(ctx)
    UI.RegisterWorkPanel("collect", { title = "Resource Node", build = Shared.buildCollect })
end)
