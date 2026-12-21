-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_money_giver/shared.lua
-- Default money tool: give cash, drop cash and write named cheques. Not a combat weapon.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Money Giver"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP"
SWEP.Spawnable = false
SWEP.AdminOnly = false
SWEP.LifeRPUtility = true

SWEP.Slot = 1
SWEP.SlotPos = 2
SWEP.HoldType = "slam"
SWEP.ViewModel = "models/weapons/c_slam.mdl"
SWEP.WorldModel = "models/weapons/w_slam.mdl"
SWEP.UseHands = true
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = true
SWEP.ViewModelFOV = 70

SWEP.Primary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = "none",
    Delay = 1,
}

SWEP.Secondary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = "none",
    Delay = 1,
}

local OFFER_FRAME

local function requestId()
    if LifeRP and LifeRP.UI and LifeRP.UI.RequestId then return LifeRP.UI.RequestId() end
    return string.format("mg_%d_%d", os.time(), math.random(100000, 999999))
end

local function notifyResult(result, fallback)
    if not result then return end
    if result.ok then return end
    local message = result.error and result.error.message or fallback
    if LifeRP and LifeRP.UI and LifeRP.UI.Notify then
        LifeRP.UI.Notify(message, "error")
    end
end

function SWEP:Initialize()
    self:SetHoldType("slam")
    self.LifeRPUtility = true
    self.Amount = self.Amount or 0
    self.CheckFor = self.CheckFor or NULL
end

function SWEP:Deploy()
    self:SetHoldType("slam")
    return true
end

function SWEP:Think()
    -- Reload() repeats every tick while +reload is held; open the offer once per press.
    if CLIENT and IsValid(self.Owner) and not self.Owner:KeyDown(IN_RELOAD) then
        self._lifeRPReloadHeld = false
    end
end

function SWEP:Holster()
    if CLIENT and IsValid(OFFER_FRAME) then OFFER_FRAME:Remove() end
    return true
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)
    if not CLIENT then return end
    if not IsFirstTimePredicted() then return end
    local amount = math.floor(tonumber(self.Amount) or 0)
    if amount < 1 then
        if LifeRP and LifeRP.UI and LifeRP.UI.Notify then
            LifeRP.UI.Notify("Press reload and set an amount first.", "warning")
        end
        return
    end
    LifeRP.Core.Request("economy.moneyGive", { amount = amount, requestId = requestId() }, function(result)
        notifyResult(result, "Could not give the money.")
    end)
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + self.Secondary.Delay)
    if not CLIENT then return end
    if not IsFirstTimePredicted() then return end
    local amount = math.floor(tonumber(self.Amount) or 0)
    if amount < 1 then
        if LifeRP and LifeRP.UI and LifeRP.UI.Notify then
            LifeRP.UI.Notify("Press reload and set an amount first.", "warning")
        end
        return
    end
    if IsValid(self.CheckFor) then
        LifeRP.Core.Request("economy.chequeDrop", {
            amount = amount,
            targetSteam = self.CheckFor:SteamID64(),
            requestId = requestId(),
        }, function(result)
            notifyResult(result, "Could not write the cheque.")
        end)
        return
    end
    LifeRP.Core.Request("economy.moneyDrop", { amount = amount, requestId = requestId() }, function(result)
        notifyResult(result, "Could not drop the money.")
    end)
end

function SWEP:Reload()
    if not CLIENT then return true end
    if not IsFirstTimePredicted() then return true end
    if self._lifeRPReloadHeld then return true end
    self._lifeRPReloadHeld = true
    if IsValid(OFFER_FRAME) then
        OFFER_FRAME:Remove()
        return true
    end

    local frame = vgui.Create("DFrame")
    OFFER_FRAME = frame
    frame:SetSize(280, 210)
    frame:SetTitle("Offer")
    frame:Center()
    frame:MakePopup()

    local amountLabel = vgui.Create("DLabel", frame)
    amountLabel:SetText("Amount to offer")
    amountLabel:Dock(TOP)
    amountLabel:DockMargin(8, 8, 8, 0)
    amountLabel:SetTextColor(color_white)

    local money = vgui.Create("DNumberWang", frame)
    money:Dock(TOP)
    money:DockMargin(8, 4, 8, 8)
    money:SetMinMax(0, 1000000000)
    money:SetInterval(100)
    money:SetValue(self.Amount or 0)
    money.OnValueChanged = function(_, value)
        self.Amount = math.floor(tonumber(value) or 0)
    end

    local whoLabel = vgui.Create("DLabel", frame)
    whoLabel:SetText("Cheque recipient (optional)")
    whoLabel:Dock(TOP)
    whoLabel:DockMargin(8, 0, 8, 0)
    whoLabel:SetTextColor(color_white)

    local combo = vgui.Create("DComboBox", frame)
    combo:Dock(TOP)
    combo:DockMargin(8, 4, 8, 8)
    combo:AddChoice("Nobody (drop cash)", NULL)
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply ~= LocalPlayer() then
            combo:AddChoice(ply:Nick(), ply)
        end
    end
    combo.OnSelect = function(_, _, _, data)
        self.CheckFor = data
    end

    local close = vgui.Create("DButton", frame)
    close:SetText("Close")
    close:Dock(TOP)
    close:DockMargin(8, 4, 8, 8)
    close.DoClick = function()
        frame:Remove()
    end
    return true
end

if CLIENT then
    function SWEP:DrawHUD()
        local amount = math.floor(tonumber(self.Amount) or 0)
        local currency = (LifeRP and LifeRP.Config and LifeRP.Config.Get and LifeRP.Config.Get("economy.currency")) or "$"
        local title = "OFFERING"
        if IsValid(self.CheckFor) then
            title = "CHEQUE FOR " .. self.CheckFor:Nick()
        end
        local w, h = ScrW() / 2, ScrH() * 0.65
        draw.SimpleTextOutlined(title, "DermaDefault", w, h, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, color_black)
        draw.SimpleTextOutlined(currency .. tostring(amount), "DermaLarge", w, h + 16, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, color_black)
        draw.SimpleTextOutlined("Left click: give to the player you look at", "DermaDefault", w, h + 52, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, color_black)
        draw.SimpleTextOutlined("Right click: drop cash or a cheque", "DermaDefault", w, h + 68, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, color_black)
        draw.SimpleTextOutlined("Reload: set amount and recipient", "DermaDefault", w, h + 84, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, color_black)
    end
end
