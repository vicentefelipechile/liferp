-- =========================================================================================================
-- LifeRP / client/radio.lua
-- Radio category root: cached broadcast state for screens, camera and panels.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Radio = LifeRP.Core.Extend("radio")
local Shared = Radio.Shared

Shared.state = Shared.state or {
    enabled = true,
    micOn = false,
    live = false,
    cameraIndex = nil,
    currentAd = nil,
    contest = nil,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function applyState(payload)
    if type(payload) ~= "table" then return end
    Shared.state = payload
    Shared.live = payload.live == true
    Shared.micOn = payload.micOn == true
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Shared.applyState = applyState

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Radio.Init(function(ctx)
    ctx.SetService(Shared)
end)

Radio.Start(function()
    Radio.OnPush("radio.state", function(payload)
        applyState(payload)
    end)
    Radio.OnPush("radio.contest", function(payload)
        if type(payload) ~= "table" then return end
        UI.Notify("Radio contest: " .. tostring(payload.question or "Call in from a radio."), "info")
    end)
    Radio.OnPush("radio.adQueued", function()
        UI.Notify("A radio ad is waiting. Use /radioads to review it.", "info")
    end)
    Radio.Hook("HUDPaint", function()
        local state = Shared.state or {}
        if state.enabled == false or (not state.micOn and not state.live) then return end
        local text = state.live and "LIVE ON AIR" or "RADIO MIC ON"
        draw.SimpleText(text, "LifeRP.Small", ScrW() / 2, 28, Color(220, 70, 70), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end)
end)
