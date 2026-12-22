-- =========================================================================================================
-- LifeRP / tests/categories.lua
-- Isolated category access, visibility and price checks (no GMod engine).
-- =========================================================================================================

local Shared = LifeRP.Core.Extend("categories").Shared
local Schema = LifeRP.ConfigSchema

LifeRP.Config = {
    Get = function(key)
        if key == "categories" then return Schema.Defaults().categories end
        return nil
    end,
}

local items = Shared.Get("items")
assert(items and items.id == "items", "default items category must exist")
assert(Shared.CanAccess(items, { jobId = "citizen", rank = "user", playtimeMinutes = 0 }), "open category must be visible")
assert(Shared.Get("citizens") and Shared.Get("police") and Shared.Get("criminals") and Shared.Get("others"),
    "default job groups must exist")
assert(Shared.Get("weapons") and Shared.Get("weapons").weapons[1] == "pistol", "default weapons category must list defined weapons")
local listedJar = false
for _, entityId in ipairs(items.entities or {}) do
    assert(entityId ~= "dirty_money_bag", "the dirty money bag must stay out of the shop items category")
    if entityId == "donation_jar" then listedJar = true end
end
assert(listedJar, "the donation jar must be listed in the shop items category")
local listedRadio = false
for _, entityId in ipairs(items.entities or {}) do
    if entityId == "portable_radio" then listedRadio = true end
end
assert(listedRadio, "portable radios must be listed in the shop items category")
local defaults = Schema.Defaults()
for _, item in ipairs(defaults.items) do
    if item.id == "dirty_money_bag" or item.id == "pocket" then
        assert(item.purchasable == false, item.id .. " must not be purchasable")
    end
    if item.id == "portable_radio" then
        assert(item.purchasable == true, "portable radios must be purchasable in the shop")
    end
end
local others = Shared.Get("others")
local listedHost = false
for _, jobId in ipairs(others.member_jobs or {}) do
    if jobId == "radio_host" then listedHost = true end
end
assert(listedHost, "the radio host job must be listed in Others")

local vip = {
    id = "vip_weapons", name = "VIP Weapons", enabled = true,
    jobs = {}, ranks = { "vip" }, min_playtime_minutes = 0, price_percent = 80,
    weapons = { "pistol" }, member_jobs = {}, entities = {},
}
assert(not Shared.CanAccess(vip, { jobId = "citizen", rank = "user", playtimeMinutes = 10 }), "missing rank must hide the category")
assert(Shared.CanAccess(vip, { jobId = "citizen", rank = "vip", playtimeMinutes = 10 }), "matching rank must show the category")

local policeOnly = {
    id = "police_gear", name = "Police Gear", enabled = true,
    jobs = { "police" }, ranks = {}, min_playtime_minutes = 30, price_percent = 100,
    weapons = { "pistol" }, member_jobs = { "police" }, entities = {},
}
assert(not Shared.CanAccess(policeOnly, { jobId = "citizen", rank = "user", playtimeMinutes = 90 }), "wrong job must hide the category")
assert(not Shared.CanAccess(policeOnly, { jobId = "police", rank = "user", playtimeMinutes = 10 }), "short playtime must hide the category")
assert(Shared.CanAccess(policeOnly, { jobId = "police", rank = "user", playtimeMinutes = 30 }), "job and playtime must show the category")

assert(Shared.ResolvePrice(100000, vip) == 80000, "VIP category must apply the 20 percent discount")
assert(Shared.IsVisible("weapon", "pistol", { jobId = "citizen", rank = "user", playtimeMinutes = 0 }), "default pistol must stay visible")
assert(Shared.IsVisible("entity", "bread", { jobId = "citizen", rank = "user", playtimeMinutes = 0 }), "default bread must stay visible")
assert(Shared.IsVisible("entity", "donation_jar", { jobId = "citizen", rank = "user", playtimeMinutes = 0 }), "default donation jar must stay visible")
assert(Shared.IsVisible("job", "citizen", { jobId = "citizen", rank = "user", playtimeMinutes = 0 }), "default citizen job must stay visible")

local payload = Schema.Defaults()
payload.positions = { maps = { rp_chile = { spawn = { pos = { x = 0, y = 0, z = 0 }, ang = { p = 0, y = 0, r = 0 } } } } }
payload.doors = { overrides = {} }
local valid = Schema.Validate(payload)
assert(valid.ok, "default categories must validate: " .. tostring(valid.errors and valid.errors[1] and valid.errors[1].message))

local weaponsIndex
for index, category in ipairs(payload.categories) do
    if category.id == "weapons" then weaponsIndex = index break end
end
assert(weaponsIndex, "weapons category must be present after validation")
payload.categories[weaponsIndex].weapons = { "missing_weapon" }
local invalid = Schema.Validate(payload)
assert(not invalid.ok, "unknown category weapon must be rejected")

local mixed = Schema.Defaults()
mixed.positions = payload.positions
mixed.doors = payload.doors
for _, category in ipairs(mixed.categories) do
    if category.id == "weapons" then category.weapons = { "bread" } end
end
local mixedResult = Schema.Validate(mixed)
assert(not mixedResult.ok, "an entity cannot be listed as a weapon")

local reserved = Schema.Defaults()
reserved.positions = payload.positions
reserved.doors = payload.doors
reserved.categories[1].id = "uncategorized"
local reservedResult = Schema.Validate(reserved)
assert(not reservedResult.ok, "the fallback category id must stay reserved")

local bagOffer = Schema.Defaults()
bagOffer.positions = payload.positions
bagOffer.doors = payload.doors
bagOffer.offers[#bagOffer.offers + 1] = {
    id = "offer_dirty_bag", item_id = "dirty_money_bag", price = 1, quantity = 1, enabled = true, sort = 90,
}
local bagResult = Schema.Validate(bagOffer)
assert(not bagResult.ok, "an item marked not purchasable must not be offered in the shop")

print("[LifeRP] Isolated category checks passed.")
