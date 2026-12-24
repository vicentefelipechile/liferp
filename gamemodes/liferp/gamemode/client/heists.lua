-- =========================================================================================================
-- LifeRP / client/heists.lua
-- Client presentation for vault cash, raid alerts, police halo and the wash panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Heists = LifeRP.Core.Extend("heists")
local Shared = Heists.Shared

local HALO_COLOR = Color(255, 255, 255)
local RING_SEGMENTS = 36
local WASH_TITLE_HEIGHT = 24
local WASH_HINT_HEIGHT = 22
local WASH_BUTTON_WIDTH = 160

Shared.state = Shared.state or { vaults = {}, washers = {}, raids = {}, wanted = {} }
Shared.alert = Shared.alert or nil

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function isPolice()
    local job = UI.State and UI.State.job
    if not job or type(job.capabilities) ~= "table" then return false end
    for _, capability in ipairs(job.capabilities) do
        if capability == "police.arrest" then return true end
    end
    return false
end

local function drawLabel(ent, text)
    local position = ent:GetPos() + Vector(0, 0, 28)
    local angle = Angle(0, EyeAngles().y - 90, 90)
    cam.Start3D2D(position, angle, 0.08)
        surface.SetFont("DermaDefaultBold")
        local width, height = surface.GetTextSize(text)
        surface.SetDrawColor(0, 0, 0, 180)
        surface.DrawRect(-width / 2 - 4, -height / 2 - 3, width + 8, height + 6)
        surface.SetTextColor(235, 235, 235, 255)
        surface.SetTextPos(-width / 2, -height / 2)
        surface.DrawText(text)
    cam.End3D2D()
end

local function drawRadius(raid)
    local origin = Vector(raid.x or 0, raid.y or 0, (raid.z or 0) + 4)
    local radius = tonumber(raid.radius) or 400
    local last
    for index = 0, RING_SEGMENTS do
        local angle = (index / RING_SEGMENTS) * math.pi * 2
        local point = origin + Vector(math.cos(angle) * radius, math.sin(angle) * radius, 0)
        if last then render.DrawLine(last, point, Color(220, 60, 60), true) end
        last = point
    end
end

local function requestId()
    return string.format("wash.%d.%d", os.time(), math.random(100000, 999999))
end

local function buildWash(scroll)
    local content = UI.FillScroll(scroll)
    local title = UI.Label(content, "Wash dirty money bags from a bank heist.", "LifeRP.Subtitle", UI.Theme.text)
    title:Dock(TOP)
    title:SetTall(WASH_TITLE_HEIGHT)
    local hint = UI.Label(content, "Stand next to the washer. The payout uses the configured wash percent.", "DermaDefault", UI.Theme.muted)
    hint:Dock(TOP)
    hint:SetTall(WASH_HINT_HEIGHT)
    hint:DockMargin(0, UI.Spacing.xs, 0, UI.Spacing.md)
    local actions = UI.Toolbar(content)
    local wash = UI.Button(actions, "Wash bags", function()
        Core.Request("heists.wash", { requestId = requestId() }, function(result)
            if result.ok then
                UI.Notify("Dirty money washed.", "success")
            else
                UI.Notify(result.error and result.error.message or "Could not wash the bags.", "error")
            end
        end)
    end)
    wash:SetWide(WASH_BUTTON_WIDTH)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function applyState(data)
    if type(data) ~= "table" then return end
    Shared.state = data
    local holding = false
    for _, raid in ipairs(data.raids or {}) do
        if raid.phase == "hold" then holding = true break end
    end
    if not holding then Shared.alert = nil end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Heists.Start(function()
    Heists.OnPush("heists.state", applyState)

    Heists.OnPush("heists.alert", function(data)
        if type(data) ~= "table" then return end
        Shared.alert = data
        if isPolice() then
            UI.Notify("Bank alarm: a heist is in progress.", "warning")
        end
    end)

    Heists.Hook("InitPostEntity", function()
        Core.Request("heists.state", {}, function(result)
            if result.ok then applyState(result.data) end
        end)
    end)

    Heists.Hook("PostDrawTranslucentRenderables", function(drawingDepth, drawingSkybox)
        if drawingDepth or drawingSkybox then return end
        local player = LocalPlayer()
        if not IsValid(player) then return end
        for _, ent in ipairs(ents.GetAll()) do
            if IsValid(ent) and player:GetPos():Distance(ent:GetPos()) <= 500 then
                if ent:GetNWString("LifeRP.HeistVault", "") ~= "" then
                    local cash = ent:GetNWInt("LifeRP.HeistCash", 0)
                    local currency = UI.State and UI.State.currency or "$"
                    drawLabel(ent, "Vault " .. currency .. tostring(cash))
                elseif ent:GetNWString("LifeRP.HeistWasher", "") ~= "" then
                    drawLabel(ent, "Washer")
                end
            end
        end
        for _, raid in ipairs(Shared.state.raids or {}) do
            if raid.phase == "hold" or raid.phase == "join" then drawRadius(raid) end
        end
    end)

    Heists.Hook("PreDrawHalos", function()
        if not isPolice() then return end
        local targets = {}
        local now = CurTime()
        for _, raid in ipairs(Shared.state.raids or {}) do
            if (tonumber(raid.haloUntil) or 0) > now then
                for _, ent in ipairs(ents.GetAll()) do
                    if IsValid(ent) and ent:GetNWString("LifeRP.HeistVault", "") == raid.vaultId then
                        targets[#targets + 1] = ent
                    end
                end
            end
        end
        if Shared.alert and (tonumber(Shared.alert.haloUntil) or 0) > now then
            for _, ent in ipairs(ents.GetAll()) do
                if IsValid(ent) and ent:GetNWString("LifeRP.HeistVault", "") == Shared.alert.vaultId then
                    targets[#targets + 1] = ent
                end
            end
        end
        if #targets > 0 then halo.Add(targets, HALO_COLOR, 4, 4, 2, true, true) end
    end)

    Heists.Hook("HUDPaint", function()
        if not isPolice() then return end
        local active
        for _, raid in ipairs(Shared.state.raids or {}) do
            if raid.phase == "hold" then active = raid break end
        end
        if not active then
            Shared.alert = nil
            return
        end
        local text = "BANK HEIST IN PROGRESS"
        draw.SimpleText(text, "DermaLarge", ScrW() / 2, 48, Color(255, 230, 230), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
        local wanted = Shared.state.wanted or {}
        if #wanted > 0 then
            draw.SimpleText("Marked robbery suspects: " .. tostring(#wanted), "DermaDefaultBold",
                ScrW() / 2, 84, Color(255, 200, 120), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
        end
    end)

    UI.RegisterWorkPanel("wash", { title = "Money Washer", build = buildWash })
end)
