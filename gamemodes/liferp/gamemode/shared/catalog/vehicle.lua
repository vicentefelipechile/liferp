-- =========================================================================================================
-- LifeRP / shared/catalog/vehicle.lua
-- Vehicle catalog category: vehicles spawned directly in the world when bought.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Vehicle = Core.Extend("catalog").To("vehicle")
local CatalogRoot = Core.Extend("catalog")
local Catalog = CatalogRoot.Shared

local SPAWN_DISTANCE = 120
local SPAWN_HEIGHT = 32

local DECLARATION = {
    id = "vehicle",
    order = 40,
    title = "Vehicles",
    adminTitle = "Vehicles",
    subtitle = "Buy vehicles",
    icon = "icon16/car.png",
    description = "Vehicle entities spawned beside the buyer.",
    toggleable = true,
    enabledKey = "catalog.vehicle.enabled",
    enabledDefault = true,
    toggleLabel = "Vehicles catalog enabled",
    toggleDescription = "Show the Vehicles tab in the F4 menu and the Vehicles catalog section.",
    defaultItems = {},
    fields = Catalog.ItemFields({
        { "vehicle_class", "Vehicle entity class", "string", nil, "Entity class spawned on purchase (for example prop_vehicle_jeep)." },
        { "vehicle_script", "Vehicle script (optional)", "string", nil, "Keyvalue vehiclescript passed to compatible vehicle classes." },
    }),
    newItem = function()
        return {
            category = "Vehicles",
            usable = "none",
            weapon_class = "",
            adapter = "",
            weapon_batch = false,
            vehicle_class = "",
            vehicle_script = "",
            container_cols = 0,
            container_rows = 0,
            stackable = false,
            max_stack = 1,
            sellable = false,
            sell_price = 0,
        }
    end,
    normalize = function(item)
        if item.width == nil then item.width = 1 end
        if item.height == nil then item.height = 1 end
        if item.stackable == nil then item.stackable = false end
        if item.max_stack == nil then item.max_stack = 1 end
        if item.container_cols == nil then item.container_cols = 0 end
        if item.container_rows == nil then item.container_rows = 0 end
        if item.usable == nil then item.usable = "none" end
        if item.category == nil then item.category = "Vehicles" end
    end,
    validate = function(item, ctx)
        if type(item.vehicle_class) ~= "string" or not item.vehicle_class:match("^[%a][%w_]*$") then
            ctx.fail("vehicle_class", "Vehicle class must be a valid entity class.")
        end
        if item.vehicle_script ~= nil and (type(item.vehicle_script) ~= "string" or #item.vehicle_script > 160) then
            ctx.fail("vehicle_script", "Vehicle script must be text up to 160 characters.")
        end
    end,
    needsBagSpace = function()
        return false
    end,
    deliver = function(ctx)
        local actor = ctx.actor
        local item = ctx.item
        local vehicle = ents.Create(item.vehicle_class)
        if not IsValid(vehicle) then
            error(U.Thrown("vehicle_spawn_failed", "Could not create the vehicle."), 0)
        end
        local position = actor:GetPos() + actor:GetAimVector() * SPAWN_DISTANCE + Vector(0, 0, SPAWN_HEIGHT)
        vehicle:SetPos(position)
        vehicle:SetAngles(Angle(0, actor:EyeAngles().y, 0))
        if type(item.model) == "string" and item.model ~= "" and util.IsValidModel(item.model) then
            vehicle:SetModel(item.model)
        end
        if type(item.vehicle_script) == "string" and item.vehicle_script ~= "" then
            vehicle:SetKeyValue("vehiclescript", item.vehicle_script)
        end
        vehicle:Spawn()
        vehicle:Activate()
        vehicle:SetCreator(actor)
        vehicle.LifeRPCharacterId = ctx.characterId
        return { vehicleClass = item.vehicle_class }
    end,
}

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Catalog.DeclareCategory(DECLARATION)

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Vehicle.Init(function(ctx)
    ctx.SetService(DECLARATION)
end)
