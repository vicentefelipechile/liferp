-- =========================================================================================================
-- Live News / lua/liferp_addons/live_news/server/register.lua
-- Registers the Live News catalog items through the public LifeRP Catalog API.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local ITEMS = {
    {
        id = "live_news_tv", name = "Live News TV", category = "Live News",
        description = "Place a TV that shows Live News channels.",
        model = "models/live_news/tv.mdl",
        width = 2, height = 2, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "", adapter = "",
        usable = "place", use_health = 0, use_armor = 0,
        use_sound = "ui/buttonclickrelease.wav",
        place_class = "live_news_tv", max_owned = 0, direct_purchase = false,
        sell_price = 100, sellable = true, purchasable = true, enabled = true, sort = 301,
        price = 200, quantity = 1, jobs = { "radio_host" },
    },
    {
        id = "live_news_screen", name = "Live News Big Screen TV", category = "Live News",
        description = "Place a big screen that shows Live News channels.",
        model = "models/live_news/screen.mdl",
        width = 2, height = 2, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "", adapter = "",
        usable = "place", use_health = 0, use_armor = 0,
        use_sound = "ui/buttonclickrelease.wav",
        place_class = "live_news_screen", max_owned = 0, direct_purchase = false,
        sell_price = 750, sellable = true, purchasable = true, enabled = true, sort = 302,
        price = 1500, quantity = 1, jobs = { "radio_host" },
    },
    {
        id = "live_news_wall_tv", name = "Live News Wall TV", category = "Live News",
        description = "Place a wall-mounted TV for Live News channels.",
        model = "models/live_news/wall_tv.mdl",
        width = 2, height = 2, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "", adapter = "",
        usable = "place", use_health = 0, use_armor = 0,
        use_sound = "ui/buttonclickrelease.wav",
        place_class = "live_news_wall_tv", max_owned = 0, direct_purchase = false,
        sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 303,
        price = 300, quantity = 1, jobs = { "radio_host" },
    },
    {
        id = "live_news_billboard", name = "Live News Billboard", category = "Live News",
        description = "Place a billboard that shows Live News channels.",
        model = "models/live_news/billboard.mdl",
        width = 2, height = 2, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "", adapter = "",
        usable = "place", use_health = 0, use_armor = 0,
        use_sound = "ui/buttonclickrelease.wav",
        place_class = "live_news_billboard", max_owned = 0, direct_purchase = false,
        sell_price = 2500, sellable = true, purchasable = true, enabled = true, sort = 304,
        price = 5000, quantity = 1, jobs = { "radio_host" },
    },
    {
        id = "live_news_operator", name = "Live News Camera Operator", category = "Live News",
        description = "Hire a camera operator who follows you with a live camera.",
        model = "models/player/Group01/male_05.mdl",
        width = 2, height = 2, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "", adapter = "",
        usable = "place", use_health = 0, use_armor = 0,
        use_sound = "ui/buttonclickrelease.wav",
        place_class = "live_news_operator", max_owned = 0, direct_purchase = false,
        sell_price = 500, sellable = true, purchasable = true, enabled = true, sort = 305,
        price = 1000, quantity = 1, jobs = { "radio_host" },
    },
}

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

LifeRP.Extensions.Ready(function()
    local result = LifeRP.Catalog.RegisterItems(Core.Console, "entity", ITEMS)
    if not result.ok then
        Core.Diagnostics.Report("LiveNews", "catalog_register_failed",
            result.error and result.error.message or "Could not register Live News items.")
        return
    end
    if result.data and result.data.registered then
        Core.Log("LiveNews", "Registered %d catalog items in revision %s.",
            result.data.count or 0, tostring(result.data.revision))
    end
end)
