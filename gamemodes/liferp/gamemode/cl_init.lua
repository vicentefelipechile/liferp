-- =========================================================================================================
-- LifeRP / gamemodes/liferp/gamemode/cl_init.lua
-- Client bootstrap. Scripts are auto-discovered by shared/loader.lua.
-- =========================================================================================================

LifeRP = LifeRP or {}

include("shared.lua")
if LifeRP._clientIncluded then return end

include("shared/loader.lua")
local Loader = LifeRP.Internal.Loader
Loader.LoadShared("client")
Loader.LoadClient()
LifeRP.Core.Boot()
LifeRP._clientIncluded = true
