-- =========================================================================================================
-- LifeRP / gamemodes/liferp/gamemode/init.lua
-- Server bootstrap. Scripts are auto-discovered by shared/loader.lua.
-- =========================================================================================================

LifeRP = LifeRP or {}

AddCSLuaFile("shared.lua")
include("shared.lua")

function GM:PlayerLoadout(ply)
    return true
end

-- Sandbox must not provide free items or unowned scripted entities outside LifeRP's economy.
-- Only staff with the protection bypass may place installed scripted entities (e.g. a bank or vest prop).
local function staffSpawnBypass(ply)
    local admin = LifeRP.Internal.Admin
    return admin.Can(ply, LifeRP.Enums.Privilege.PROTECTION_BYPASS)
end
function GM:PlayerGiveSWEP(ply) return staffSpawnBypass(ply) end
function GM:PlayerSpawnSWEP(ply) return staffSpawnBypass(ply) end
function GM:PlayerSpawnSENT(ply) return staffSpawnBypass(ply) end
function GM:PlayerSpawnNPC(ply) return staffSpawnBypass(ply) end
function GM:PlayerSpawnVehicle(ply) return staffSpawnBypass(ply) end
function GM:PlayerSpawnEffect(ply) return staffSpawnBypass(ply) end

-- Full bootstrap reinclusion must not replace live services or duplicate their resources.
if LifeRP._serverIncluded then return end

AddCSLuaFile("shared/loader.lua")
AddCSLuaFile("cl_init.lua")

include("shared/loader.lua")
local Loader = LifeRP.Internal.Loader
Loader.LoadShared("server")
Loader.LoadServer()
LifeRP._serverIncluded = true

-- SQLite and the gamemode baseclass are not fully ready while this file is being
-- included. Boot after gamemode initialization, with a one-second fallback.
local booted = false
local function boot()
    if booted then return end
    booted = true
    LifeRP.Core.Boot()
end
hook.Add("Initialize", "LifeRP.Core.Boot", boot)
timer.Simple(1, boot)
