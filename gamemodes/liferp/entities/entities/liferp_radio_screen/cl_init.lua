-- =========================================================================================================
-- LifeRP / entities/liferp_radio_screen/cl_init.lua
-- Client city screen: live camera feed and rotating ads.
-- =========================================================================================================

include("shared.lua")

function ENT:Draw()
    self:DrawModel()
    local radio = LifeRP.Core.Extend("radio")
    if radio.Shared.DrawScreen then radio.Shared.DrawScreen(self) end
end
