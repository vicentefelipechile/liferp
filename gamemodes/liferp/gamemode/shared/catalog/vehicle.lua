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

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function normalize(item)
    if item.vehicle_class == nil then item.vehicle_class = "" end
    if item.vehicle_script == nil then item.vehicle_script = "" end
    item.usable = nil
    item.use_health = nil
    item.use_armor = nil
    item.use_sound = nil
    item.place_class = nil
    item.max_owned = nil
    item.direct_purchase = nil
    item.weapon_class = nil
    item.weapon_batch = nil
    item.adapter = nil
    item.width = nil
    item.height = nil
    item.stackable = nil
    item.max_stack = nil
    item.container_cols = nil
    item.container_rows = nil
end

local function validate(item, ctx)
    if type(item.vehicle_class) ~= "string" or not item.vehicle_class:match("^[%a][%w_]*$") then
        ctx.fail("vehicle_class", "Vehicle class must be a valid entity class.")
    end
    if item.vehicle_script ~= nil and (type(item.vehicle_script) ~= "string" or #item.vehicle_script > 160) then
        ctx.fail("vehicle_script", "Vehicle script must be text up to 160 characters.")
    end
end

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
            vehicle_class = "", vehicle_script = "",
            sellable = false, sell_price = 0,
        }
    end,
    normalize = normalize,
    validate = validate,
    matchLegacy = function(item)
        return type(item.vehicle_class) == "string" and item.vehicle_class ~= ""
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
