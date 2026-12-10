-- =========================================================================================================
-- LifeRP / gamemodes/liferp/init.lua
-- Server bootstrap. Client startup is handled by cl_init.lua.
-- =========================================================================================================

LifeRP = LifeRP or {}

AddCSLuaFile("shared.lua")
include("shared.lua")

function GM:PlayerLoadout(ply)
    return true
end

-- Sandbox must not provide free items or unowned scripted entities outside LifeRP's economy.
-- Only staff with the protection bypass may place installed scripted entities (e.g. a bank or vest prop).
function GM:PlayerGiveSWEP() return false end
function GM:PlayerSpawnSWEP() return false end
function GM:PlayerSpawnSENT(ply)
    local admin = LifeRP.Internal and LifeRP.Internal.Admin
    if admin and LifeRP.Enums and admin.Can(ply, LifeRP.Enums.Privilege.PROTECTION_BYPASS) then return true end
    return false
end
function GM:PlayerSpawnNPC() return false end
function GM:PlayerSpawnVehicle() return false end
function GM:PlayerSpawnEffect() return false end

-- Full bootstrap reinclusion must not replace live services or duplicate their resources.
if LifeRP._serverIncluded then return end

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local sharedFiles = {
    "shared/util.lua",
    "shared/enums.lua",
    "shared/grid.lua",
    "shared/admin.lua",
    "shared/core.lua",
    "shared/config_schema.lua",
}

local serverFiles = {
    "server/storage.lua",
    "server/admin.lua",
    "server/config.lua",
    "server/players.lua",
    "server/inventory.lua",
    "server/economy.lua",
    "server/jobs.lua",
    "server/properties.lua",
    "server/protection.lua",
    "server/police.lua",
    "server/chat.lua",
}

local clientFiles = {
    "client/config.lua",
    "client/theme.lua",
    "client/hud_styles.lua",
    "client/ui.lua",
    "client/inventory_panel.lua",
    "client/menus.lua",
    "client/character.lua",
    "client/admin_forms.lua",
    "client/admin_panel.lua",
}

if SERVER then
    for _, path in ipairs(sharedFiles) do AddCSLuaFile(path) end
    for _, path in ipairs(clientFiles) do AddCSLuaFile(path) end
    AddCSLuaFile("cl_init.lua")
end

for _, path in ipairs(sharedFiles) do
    include(path)
end

if SERVER then
    for _, path in ipairs(serverFiles) do
        include(path)
    end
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
end
