-- =========================================================================================================
-- LifeRP / entities/weapons/fesi_moneygiver/shared.lua
-- Money Giver tool (original de Fesiug, workshop 3140517730) integrado de forma nativa:
-- modelos Fesi y animaciones originales, backend economico propio de LifeRP
-- (economy.moneyGive / economy.moneyDrop / economy.chequeDrop). No es un arma de combate.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Money Giver"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = false
SWEP.AdminOnly = false
SWEP.LifeRPUtility = true

SWEP.Author = "Fesiug"
SWEP.Contact = ""
SWEP.Purpose = "Give money, drop money, write checks."
SWEP.Instructions = "PRIMARY ATTACK to give money.\nSECONDARY ATTACK to drop money or a check.\nRELOAD to change offer."

SWEP.Slot = 1
SWEP.ViewModel = "models/weapons/fesi_moneygiver4.mdl"
SWEP.ViewModelFOV = 75
SWEP.UseHands = true
SWEP.WorldModel = "models/weapons/fesi_moneygiver_wmodel1.mdl"
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = true

SWEP.m_WeaponDeploySpeed = 10

SWEP.Primary = { Ammo = "none", ClipSize = -1, DefaultClip = 0, Automatic = true }
SWEP.Secondary = { Ammo = "none", ClipSize = -1, DefaultClip = 0, Automatic = true }

local OFFER_FRAME

local function requestId()
	return LifeRP.UI.RequestId()
end

local function notifyResult(result, fallback)
	if not result then return end
	if result.ok then return end
	local message = result.error and result.error.message or fallback
	LifeRP.UI.Notify(message, "error")
end

function SWEP:SetupDataTables()
	self:NetworkVar("Float", 0, "Delay")
end

function SWEP:Initialize()
	self:SetHoldType("slam")
	self.LifeRPUtility = true
	self.Amount = self.Amount or 0
	self.CheckFor = self.CheckFor or NULL
end

function SWEP:GetVM()
	return self:GetOwner():GetViewModel()
end

function SWEP:EZAnim(seqname, rate)
	self:GetVM():SendViewModelMatchingSequence(self:GetVM():LookupSequence(seqname))
	self:GetVM():SetPlaybackRate(rate or 1)
end

function SWEP:PrimaryAttack()
	if self:GetDelay() > CurTime() then return true end
	self:EZAnim("fire")
	self:SetDelay(CurTime() + 1.5)
	if CLIENT and IsFirstTimePredicted() then
		local amount = math.floor(tonumber(self.Amount) or 0)
		if amount < 1 then
			LifeRP.UI.Notify("Press reload and set an amount first.", "warning")
			return true
		end
		LifeRP.Core.Request("economy.moneyGive", { amount = amount, requestId = requestId() }, function(result)
			notifyResult(result, "Could not give the money.")
		end)
	end
	return true
end

function SWEP:SecondaryAttack()
	if self:GetDelay() > CurTime() then return true end
	self:EZAnim("fire")
	self:SetDelay(CurTime() + 1.5)
	if CLIENT and IsFirstTimePredicted() then
		local amount = math.floor(tonumber(self.Amount) or 0)
		if amount < 1 then
			LifeRP.UI.Notify("Press reload and set an amount first.", "warning")
			return true
		end
		if IsValid(self.CheckFor) then
			LifeRP.Core.Request("economy.chequeDrop", {
				amount = amount,
				targetSteam = self.CheckFor:SteamID64(),
				requestId = requestId(),
			}, function(result)
				notifyResult(result, "Could not write the cheque.")
			end)
		else
			LifeRP.Core.Request("economy.moneyDrop", { amount = amount, requestId = requestId() }, function(result)
				notifyResult(result, "Could not drop the money.")
			end)
		end
	end
	return true
end

function SWEP:Think()
	-- Reload() repeats every tick while +reload is held; open the offer once per press.
	if CLIENT and IsFirstTimePredicted() and IsValid(self.Owner) and not self.Owner:KeyDown(IN_RELOAD) then
		self._reloadHeld = false
	end
end

function SWEP:Reload()
	if not CLIENT then return true end
	if not IsFirstTimePredicted() then return true end
	if self._reloadHeld then return true end
	self._reloadHeld = true
	if IsValid(OFFER_FRAME) then
		OFFER_FRAME:Remove()
		return true
	end

	local s = ScreenScaleH
	local frame = vgui.Create("DFrame")
	OFFER_FRAME = frame
	frame:SetSize(s(120), s(88))
	frame:SetTitle("Offer...")
	frame:SetIcon("icon16/money.png")
	frame:Center()
	frame:MakePopup()

	local amountLabel = vgui.Create("DLabel", frame)
	amountLabel:SetText("Amount to offer")
	amountLabel:SetTall(s(14))
	amountLabel:Dock(TOP)
	amountLabel:DockMargin(0, s(-4), 0, s(0))

	local money = vgui.Create("DNumberWang", frame)
	money:SetTall(s(14))
	money:Dock(TOP)
	money:DockMargin(0, 0, 0, s(4))
	money:SetInterval(100)
	money:SetMax(2 ^ 31)
	money:SetValue(self.Amount or 0)
	money.OnValueChanged = function(_, value)
		self.Amount = math.floor(tonumber(value) or 0)
	end
	money.OnEnter = function()
		frame:Remove()
	end

	local recipLabel = vgui.Create("DLabel", frame)
	recipLabel:SetText("Who to offer to (optional)")
	recipLabel:SetTall(s(14))
	recipLabel:Dock(TOP)
	recipLabel:DockMargin(0, s(0), 0, s(4))

	local combo = vgui.Create("DComboBox", frame)
	combo:SetTall(s(14))
	combo:Dock(TOP)
	combo:DockMargin(0, 0, 0, s(4))
	combo:AddChoice("*none*", NULL)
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
	close:SetTall(s(14))
	close:Dock(TOP)
	close:DockMargin(0, 0, 0, s(4))
	close.DoClick = function()
		frame:Remove()
	end
	return true
end

function SWEP:Deploy()
	if SERVER then self:CallOnClient("Deploy") end
	if CLIENT then
		self.Amount = 0
		self.CheckFor = NULL
	end
	self:EZAnim("draw", 1)
	self:SetHoldType("slam")
	return true
end

function SWEP:Holster()
	if SERVER then self:CallOnClient("Holster") end
	if CLIENT then
		self.Amount = 0
		self.CheckFor = NULL
		if IsValid(OFFER_FRAME) then OFFER_FRAME:Remove() end
	end
	return true
end

if CLIENT then
	local s = ScreenScaleH
	local function evenFontSize(value)
		return math.max(2, math.floor(value / 2 + 0.5) * 2)
	end
	surface.CreateFont("MG_1", {
		font = "Trebuchet MS",
		size = evenFontSize(s(24)),
	})
	surface.CreateFont("MG_2", {
		font = "Trebuchet MS",
		size = evenFontSize(s(12)),
	})

	function SWEP:DrawHUD()
		local amount = math.floor(tonumber(self.Amount) or 0)
		local currency = (LifeRP and LifeRP.Config and LifeRP.Config.Get("economy.currency")) or "$"
		local w, h = ScrW() / 2, ScrH() * 0.65
		local ctext = "OFFERING"
		if IsValid(self.CheckFor) then
			ctext = "OFFERING FOR " .. self.CheckFor:Nick()
		end
		draw.SimpleTextOutlined(ctext, "MG_2", w, h, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, s(1), color_black)
		draw.SimpleTextOutlined(currency .. tostring(amount):Comma(), "MG_1", w, h + s(10), color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, s(1), color_black)
		draw.SimpleTextOutlined("Press [ " .. input.LookupBinding("+attack"):upper() .. " ] to give", "MG_2", w, h + s(10 + 22), color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, s(1), color_black)
		draw.SimpleTextOutlined("Press [ " .. input.LookupBinding("+attack2"):upper() .. " ] to drop money or check", "MG_2", w, h + s(10 + 22 + 10), color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, s(1), color_black)
		draw.SimpleTextOutlined("Press [ " .. input.LookupBinding("+reload"):upper() .. " ] to change offer", "MG_2", w, h + s(10 + 22 + 10 + 10), color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, s(1), color_black)
	end
end
