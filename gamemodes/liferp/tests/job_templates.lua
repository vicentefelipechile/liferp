-- =========================================================================================================
-- LifeRP / tests/job_templates.lua
-- Pure configuration validation for combinable job templates (no GMod engine).
-- =========================================================================================================

local Schema = LifeRP.ConfigSchema
local U = LifeRP.Internal.Util

local function basePayload()
    local payload = Schema.Defaults()
    payload.positions = { maps = { rp_chile = {
        spawn = { pos = { x = 0, y = 0, z = 0 }, ang = { p = 0, y = 0, r = 0 } },
    } } }
    payload.doors = { overrides = { rp_chile = { ["door_key_12345678"] = 300 } } }
    return payload
end

local function addJob(payload, job)
    payload.jobs[#payload.jobs + 1] = job
    return #payload.jobs
end

local function expectValid(payload, label)
    local result = Schema.Validate(payload)
    assert(result.ok, label .. " should validate: " .. tostring(result.errors and result.errors[1] and result.errors[1].message))
    return result.payload
end

local function expectInvalid(payload, keyPart, label)
    local result = Schema.Validate(payload)
    assert(not result.ok, label .. " should be rejected")
    local found = false
    for _, entry in ipairs(result.errors or {}) do
        if tostring(entry.key):find(keyPart, 1, true) then found = true break end
    end
    assert(found, label .. " error should mention " .. keyPart .. " (got " .. tostring(result.errors and result.errors[1] and result.errors[1].key) .. ")")
    return result
end

-- Builder is retired from the default catalog and sandbox.build is a common rule, not a job capability.
do
    local defaults = Schema.Defaults()
    local ids = {}
    for _, job in ipairs(defaults.jobs) do
        ids[job.id] = true
        assert(job.id ~= "builder", "builder must not exist in default jobs")
        for _, capability in ipairs(job.capabilities or {}) do
            assert(capability ~= "sandbox.build", "default jobs must not require sandbox.build")
        end
    end
    assert(not ids.builder and ids.citizen, "default catalog must keep citizen and drop builder")
    assert(ids.radio_host, "default catalog must include the radio host")
    for _, job in ipairs(defaults.jobs) do
        if job.id == "radio_host" then
            assert(job.max == 1, "radio host must be limited to one slot")
        end
    end
    local builderPayload = basePayload()
    local builderIndex = addJob(builderPayload, {
        id = "h051_builder", name = "Legacy Builder", description = "Should be rejected.",
        salary = 45, max = 1, sort = 95, color = { 200, 150, 60 }, enabled = true,
        capabilities = { "sandbox.build" },
    })
    local rejected = expectInvalid(builderPayload, "jobs[" .. builderIndex .. "].capabilities", "sandbox.build as job capability")
    assert(tostring(rejected.errors[1].message):find("common rule", 1, true), rejected.errors[1].message)
end

-- A combined job template referencing registered capabilities, items, map points, tools, doors and rewards.
local payload = basePayload()
local index = addJob(payload, {
    id = "h041_combined", name = "Combined Worker", description = "Combined template probe.",
    salary = 70, max = 2, sort = 90, color = { 100, 150, 200 }, enabled = false,
    capabilities = { "police.arrest", "players.heal" },
    requirements = { "bread" }, reward_items = { "bread", "medkit" },
    map_points = { "spawn" }, tools = { "spawner", "physgun" }, accesses = { "door_key_12345678" },
})
local normalized = expectValid(payload, "combined job")
assert(normalized.jobs[index].enabled == false)
assert(#normalized.jobs[index].capabilities == 2)
assert(normalized.jobs[index].requirements[1] == "bread")
assert(normalized.jobs[index].accesses[1] == "door_key_12345678")

-- Legacy jobs without enabled default to offered.
local legacy = basePayload()
legacy.jobs[1].enabled = nil
local normalizedLegacy = expectValid(legacy, "legacy job without enabled")
assert(normalizedLegacy.jobs[1].enabled == true)

local invalidCases = {
    { name = "unknown capability", key = "capabilities", mutate = function(job) job.capabilities = { "nope.cap" } end },
    { name = "unknown requirement item", key = "requirements", mutate = function(job) job.requirements = { "missing_item" } end },
    { name = "unknown reward item", key = "reward_items", mutate = function(job) job.reward_items = { "missing_reward" } end },
    { name = "unknown tool", key = "tools", mutate = function(job) job.tools = { "bogus_tool" } end },
    { name = "unknown map point", key = "map_points", mutate = function(job) job.map_points = { "missing_point" } end },
    { name = "unknown access", key = "accesses", mutate = function(job) job.accesses = { "missing_door" } end },
    { name = "duplicate requirement", key = "requirements", mutate = function(job) job.requirements = { "bread", "bread" } end },
    { name = "non-list requirement", key = "requirements", mutate = function(job) job.requirements = "bread" end },
    { name = "invalid enabled type", key = "enabled", mutate = function(job) job.enabled = "yes" end },
}
for _, case in ipairs(invalidCases) do
    local testPayload = basePayload()
    local jobIndex = addJob(testPayload, {
        id = "h041_invalid", name = "Invalid Worker", description = "Invalid template probe.",
        salary = 10, max = 1, sort = 91, color = { 100, 100, 100 }, enabled = true,
    })
    case.mutate(testPayload.jobs[jobIndex])
    local result = expectInvalid(testPayload, "jobs[" .. jobIndex .. "]." .. case.key, case.name)
    local message = result.errors[1] and result.errors[1].message or ""
    if case.name == "unknown access" then assert(message:find("Unknown access: missing_door", 1, true), message) end
    if case.name == "unknown requirement item" then assert(message:find("Unknown required item: missing_item", 1, true), message) end
    if case.name == "unknown tool" then assert(message:find("Unknown tool: bogus_tool", 1, true), message) end
end

print("[LifeRP] Isolated job template checks passed.")
