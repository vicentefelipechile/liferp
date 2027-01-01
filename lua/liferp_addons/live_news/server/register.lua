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

local HOST_JOB = "radio_host"

local ITEMS = {
    {
        id = "live_news_camera", name = "News Camera", category = "Live News",
        description = "Live News camera weapon granted to the Radio Host job.",
        model = "models/live_news/camera.mdl",
        width = 2, height = 2, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "weapon_live_news", adapter = "swep",
        usable = "none", use_health = 0, use_armor = 0, use_sound = "",
        place_class = "", max_owned = 0, direct_purchase = false,
        sell_price = 0, sellable = false, purchasable = false, enabled = true, sort = 300,
        price = 0, quantity = 1, jobs = { HOST_JOB },
    },
    {
        id = "live_news_tv", name = "Live News TV", category = "Live News",
        description = "Place a TV that shows Live News channels.",
        model = "models/live_news/tv.mdl",
        width = 2, height = 2, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "", adapter = "",
        usable = "place", use_health = 0, use_armor = 0,
        use_sound = "ui/buttonclickrelease.wav",
        place_class = "live_news_tv", max_owned = 3, direct_purchase = false,
        sell_price = 100, sellable = true, purchasable = true, enabled = true, sort = 301,
        price = 200, quantity = 1, jobs = { HOST_JOB },
    },
    {
        id = "live_news_screen", name = "Live News Big Screen TV", category = "Live News",
        description = "Place a big screen that shows Live News channels.",
        model = "models/live_news/screen.mdl",
        width = 2, height = 2, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "", adapter = "",
        usable = "place", use_health = 0, use_armor = 0,
        use_sound = "ui/buttonclickrelease.wav",
        place_class = "live_news_screen", max_owned = 1, direct_purchase = false,
        sell_price = 750, sellable = true, purchasable = true, enabled = true, sort = 302,
        price = 1500, quantity = 1, jobs = { HOST_JOB },
    },
    {
        id = "live_news_wall_tv", name = "Live News Wall TV", category = "Live News",
        description = "Place a wall-mounted TV for Live News channels.",
        model = "models/live_news/wall_tv.mdl",
        width = 2, height = 2, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "", adapter = "",
        usable = "place", use_health = 0, use_armor = 0,
        use_sound = "ui/buttonclickrelease.wav",
        place_class = "live_news_wall_tv", max_owned = 3, direct_purchase = false,
        sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 303,
        price = 300, quantity = 1, jobs = { HOST_JOB },
    },
    {
        id = "live_news_billboard", name = "Live News Billboard", category = "Live News",
        description = "Place a billboard that shows Live News channels.",
        model = "models/live_news/billboard.mdl",
        width = 2, height = 2, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "", adapter = "",
        usable = "place", use_health = 0, use_armor = 0,
        use_sound = "ui/buttonclickrelease.wav",
        place_class = "live_news_billboard", max_owned = 1, direct_purchase = false,
        sell_price = 2500, sellable = true, purchasable = true, enabled = true, sort = 304,
        price = 5000, quantity = 1, jobs = { HOST_JOB },
    },
    {
        id = "live_news_operator", name = "Live News Camera Operator", category = "Live News",
        description = "Hire a camera operator who follows you with a live camera.",
        model = "models/player/Group01/male_05.mdl",
        width = 2, height = 2, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "", adapter = "",
        usable = "place", use_health = 0, use_armor = 0,
        use_sound = "ui/buttonclickrelease.wav",
        place_class = "live_news_operator", max_owned = 1, direct_purchase = false,
        sell_price = 500, sellable = true, purchasable = true, enabled = true, sort = 305,
        price = 1000, quantity = 1, jobs = { HOST_JOB },
    },
}

local CAMERA_WEAPON = "weapon_live_news"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function report(code, message)
    Core.Diagnostics.Report("LiveNews", code, message)
end

local function hasWeapon(job, class)
    for _, entry in ipairs(job.weapons or {}) do
        if entry == class then return true end
    end
    return false
end

-- The Radio Host job (and admin jobs) carry the news camera as a LifeRP job
-- weapon, so the loadout system gives it on spawn and strips it on job change.
local function ensureJobWeapon()
    local payload = LifeRP.Config.GetAll()
    local changed = false
    for _, job in ipairs(payload.jobs) do
        if job.id == HOST_JOB or job.admin == true then
            job.weapons = type(job.weapons) == "table" and job.weapons or {}
            if not hasWeapon(job, CAMERA_WEAPON) then
                job.weapons[#job.weapons + 1] = CAMERA_WEAPON
                changed = true
            end
        end
    end
    if not changed then return end
    local draft = LifeRP.Config.SaveDraft(Core.Console, payload, LifeRP.Config.GetRevision())
    if not draft.ok then
        report("job_weapon_draft_failed", draft.error and draft.error.message or "Could not save the job weapon draft.")
        return
    end
    local published = LifeRP.Config.Publish(Core.Console, draft.data.draftId, draft.data.baseRevision)
    if not published.ok then
        report("job_weapon_publish_failed", published.error and published.error.message or "Could not publish the job weapon.")
        return
    end
    Core.Log("LiveNews", "Added %s to the Radio Host and admin jobs at revision %s.",
        CAMERA_WEAPON, tostring(published.data.revision))
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

LifeRP.Extensions.Ready(function()
    local result = LifeRP.Catalog.RegisterItems(Core.Console, "entity", ITEMS)
    if not result.ok then
        report("catalog_register_failed",
            result.error and result.error.message or "Could not register Live News items.")
    elseif result.data and result.data.registered then
        Core.Log("LiveNews", "Registered %d catalog items in revision %s.",
            result.data.count or 0, tostring(result.data.revision))
    end
    ensureJobWeapon()
end)
