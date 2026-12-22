-- =========================================================================================================
-- LifeRP / client/radio/screens.lua
-- City screen drawing: live camera view, ad inset and rotating banners.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Screens = LifeRP.Core.Extend("radio").To("screens")
local Shared = Screens.Category().Shared

local RT_NAME = "liferp_radio_live"
local RT_SIZE = 512
local DRAW_RANGE = 1800
local AD_CACHE = {}
local LIVE_MAT

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function liveTarget()
    return GetRenderTarget(RT_NAME, RT_SIZE, RT_SIZE)
end

local function cameraEntity()
    local index = Shared.state and tonumber(Shared.state.cameraIndex)
    if not index then return nil end
    local ent = Entity(index)
    if IsValid(ent) then return ent end
    return nil
end

local function fetchAd(ad)
    if type(ad) ~= "table" or type(ad.url) ~= "string" or ad.url == "" then return nil end
    local cached = AD_CACHE[ad.id]
    if cached then return cached.material end
    AD_CACHE[ad.id] = { pending = true }
    http.Fetch(ad.url, function(body)
        local path = "liferp_radio/" .. tostring(ad.id) .. ".png"
        file.CreateDir("liferp_radio")
        file.Write(path, body or "")
        AD_CACHE[ad.id] = { material = Material("data/" .. path, "smooth noclamp") }
    end, function()
        AD_CACHE[ad.id] = { failed = true }
    end)
    return nil
end

local function drawAd(ad, x, y, w, h)
    surface.SetDrawColor(12, 12, 12, 255)
    surface.DrawRect(x, y, w, h)
    local material = fetchAd(ad)
    if material and not material:IsError() then
        surface.SetDrawColor(255, 255, 255, 255)
        surface.SetMaterial(material)
        surface.DrawTexturedRect(x + 4, y + 4, w - 8, h - 8)
        return
    end
    draw.SimpleText(ad and ad.title or "Ad", "DermaDefaultBold", x + w / 2, y + h / 2, Color(235, 235, 235), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function renderLive()
    local state = Shared.state or {}
    if state.enabled == false or state.live ~= true then return end
    local camera = cameraEntity()
    if not IsValid(camera) then return end
    local target = liveTarget()
    render.PushRenderTarget(target)
    render.Clear(8, 8, 8, 255)
    render.RenderView({
        origin = camera:GetPos() + camera:GetForward() * 8,
        angles = camera:GetAngles(),
        x = 0, y = 0, w = RT_SIZE, h = RT_SIZE,
        fov = 70,
        drawviewmodel = false,
        drawhud = false,
    })
    render.PopRenderTarget()
end

function Shared.DrawScreen(ent)
    if not IsValid(ent) then return end
    local player = LocalPlayer()
    if not IsValid(player) then return end
    if player:GetPos():Distance(ent:GetPos()) > DRAW_RANGE then return end

    local state = Shared.state or {}
    local pos = ent:GetPos() + ent:GetForward() * 8
    local ang = ent:GetAngles()
    ang:RotateAroundAxis(ang:Up(), 90)
    ang:RotateAroundAxis(ang:Forward(), 90)

    cam.Start3D2D(pos, ang, 0.12)
        local width, height = 420, 260
        surface.SetDrawColor(0, 0, 0, 255)
        surface.DrawRect(-width / 2, -height / 2, width, height)
        if state.enabled ~= false and state.live == true then
            local inset = state.currentAd and 110 or 0
            if not LIVE_MAT then
                LIVE_MAT = CreateMaterial("liferp_radio_live_mat", "UnlitGeneric", {
                    ["$basetexture"] = liveTarget():GetName(),
                    ["$nolod"] = 1,
                })
            end
            surface.SetDrawColor(255, 255, 255, 255)
            surface.SetMaterial(LIVE_MAT)
            surface.DrawTexturedRect(-width / 2, -height / 2, width - inset, height)
            if state.currentAd then
                drawAd(state.currentAd, width / 2 - inset, -height / 2, inset, height)
            end
        elseif state.enabled ~= false and state.currentAd then
            drawAd(state.currentAd, -width / 2, -height / 2, width, height)
        else
            draw.SimpleText("OFF AIR", "DermaLarge", 0, 0, Color(180, 180, 180), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
    cam.End3D2D()
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Screens.Start(function()
    Screens.Hook("PostDrawTranslucentRenderables", function()
        renderLive()
    end)
end)
