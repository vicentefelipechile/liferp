-- =========================================================================================================
-- LifeRP / entities/liferp_donation_jar/cl_init.lua
-- Client donation jar: owner label and donation amount animation.
-- =========================================================================================================

include("shared.lua")

local DRAW_RANGE = 400
local ANIM_SPEED = 0.35
local ANIM_RISE = 80
local JAR_CLASS = "liferp_donation_jar"

local function catalogTitle()
    if not LifeRP or not LifeRP.Config or not LifeRP.Config.Get then return "" end
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do
        if type(item) == "table" and item.place_class == JAR_CLASS and type(item.name) == "string" and item.name ~= "" then
            return item.name
        end
    end
    return ""
end

function ENT:Initialize()
    self.donateAnims = {}
end

function ENT:Donated(amount)
    self.donateAnims = self.donateAnims or {}
    self.donateAnims[#self.donateAnims + 1] = {
        text = tostring(amount or ""),
        start = SysTime(),
    }
end

function ENT:Draw()
    self:DrawModel()

    local player = LocalPlayer()
    if not IsValid(player) then return end
    if player:GetPos():Distance(self:GetPos()) > DRAW_RANGE then return end

    local owner = self:GetOwnerName()
    if owner == "" then owner = "Unknown" end
    local title = self:GetJarTitle()
    if title == "" then title = catalogTitle() end
    local position = self:GetPos() + Vector(0, 0, 22)
    local angle = Angle(0, EyeAngles().y - 90, 90)

    cam.Start3D2D(position, angle, 0.08)
        surface.SetFont("DermaDefaultBold")
        local titleWidth, titleHeight = surface.GetTextSize(title)
        local ownerWidth = surface.GetTextSize(owner)
        surface.SetDrawColor(0, 0, 0, 180)
        surface.DrawRect(-titleWidth / 2 - 4, -titleHeight - 8, titleWidth + 8, titleHeight + 6)
        surface.SetTextColor(235, 235, 235, 255)
        surface.SetTextPos(-titleWidth / 2, -titleHeight - 5)
        surface.DrawText(title)
        surface.DrawRect(-ownerWidth / 2 - 4, 2, ownerWidth + 8, titleHeight + 6)
        surface.SetTextPos(-ownerWidth / 2, 5)
        surface.DrawText(owner)

        local now = SysTime()
        local kept = {}
        for _, anim in ipairs(self.donateAnims or {}) do
            local progress = (now - anim.start) * ANIM_SPEED
            if progress <= 1 then
                kept[#kept + 1] = anim
                local alpha = math.floor(255 * (1 - progress))
                surface.SetTextColor(80, 200, 90, alpha)
                local width = surface.GetTextSize(anim.text)
                surface.SetTextPos(-width / 2, -28 - progress * ANIM_RISE)
                surface.DrawText(anim.text)
            end
        end
        self.donateAnims = kept
    cam.End3D2D()
end
