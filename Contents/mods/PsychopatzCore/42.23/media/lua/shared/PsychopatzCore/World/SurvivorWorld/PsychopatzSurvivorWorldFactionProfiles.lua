-- Provider-neutral faction profile registry.
--
-- Core owns the canonical faction profile, positional roster, role->actor
-- archetype mapping, and faction kit modifiers. Adopters attach namespaced
-- policy/behavior data via `Profiles.Extend(profileID, { extensions = ... })`
-- instead of maintaining duplicate faction tables.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local function _sortAsc(a, b) return tostring(a) < tostring(b) end
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

local Profiles = {
    MAX_PROFILES = 128,
    Entries = {},
    Revision = 0,
}

local function validID(value)
    return type(value) == "string"
        and #value > 0
        and #value <= 128
        and string.match(value, "^[%w_%-%.:]+$") ~= nil
end

local function normalizeRoles(value)
    if type(value) ~= "table" then return nil end
    local output = {}
    for role, enabled in pairs(value) do
        if type(role) == "string" and enabled == true then
            output[role] = true
        end
    end
    local hasRole = false
    for _ in pairs(output) do
        hasRole = true
        break
    end
    return hasRole and output or nil
end

local function normalizeRoster(value, roles, defaultRole)
    local out = {}
    if type(value) == "table" then
        for i = 1, math.min(#value, 32) do
            local r = Util.text(value[i], nil)
            if r and roles[r] == true then
                out[#out + 1] = r
            end
        end
    end
    if #out == 0 and defaultRole then
        out[1] = defaultRole
    end
    return out
end

local function normalizeRoleArchetypes(value)
    local out = {}
    if type(value) ~= "table" then return out end
    for role, target in pairs(value) do
        local roleKey = Util.text(role, nil)
        if roleKey then
            if type(target) == "string" then
                local id = Util.text(target, nil)
                if id then out[roleKey] = id end
            elseif type(target) == "table" then
                local list = {}
                for i = 1, #target do
                    local id = Util.text(target[i], nil)
                    if id then list[#list + 1] = id end
                end
                if #list > 0 then out[roleKey] = list end
            end
        end
    end
    return out
end

local function normalizeProfile(profileID, value)
    if not validID(profileID) then
        return nil, "faction_profile_id_invalid"
    end
    if type(value) ~= "table" then
        return nil, "faction_profile_definition_required"
    end

    local roles = normalizeRoles(value.allowedRoles or value.roles)
    if not roles then return nil, "faction_profile_roles_required" end

    local defaultRole = value.defaultRole
    if type(defaultRole) ~= "string" or not roles[defaultRole] then
        return nil, "faction_profile_default_role_invalid"
    end

    local extensions = type(value.extensions) == "table"
        and Util.clone(value.extensions) or {}
    if not Util.isSerializable(extensions) then
        return nil, "faction_profile_extensions_not_serializable"
    end

    local kitModifiers = type(value.kitModifiers) == "table"
        and Util.clone(value.kitModifiers) or nil
    if kitModifiers ~= nil and not Util.isSerializable(kitModifiers) then
        return nil, "faction_profile_kit_modifiers_not_serializable"
    end

    local output = {
        schemaVersion = 2,
        id = profileID,
        label = Util.text(value.label, profileID),
        description = Util.text(value.description, ""),
        sourceMod = Util.text(value.sourceMod, "PsychopatzCore"),
        allowedRoles = roles,
        defaultRole = defaultRole,
        roster = normalizeRoster(value.roster, roles, defaultRole),
        roleArchetypes = normalizeRoleArchetypes(value.roleArchetypes),
        defaultArchetypeID = Util.text(value.defaultArchetypeID, "general"),
        kitModifiers = kitModifiers,
        policyDefaults = Util.clone(value.policyDefaults or {}),
        capabilities = Util.clone(value.capabilities or {}),
        extensions = extensions,
    }
    if not Util.isSerializable(output) then
        return nil, "faction_profile_not_serializable"
    end
    return output
end

local function sameProfile(left, right)
    return Json.Fingerprint(Json.Encode(left))
        == Json.Fingerprint(Json.Encode(right))
end

local function countEntries()
    local count = 0
    for _ in pairs(Profiles.Entries) do count = count + 1 end
    return count
end

function Profiles.Register(profileID, value)
    local normalized, reason = normalizeProfile(profileID, value)
    if not normalized then return false, reason end

    local existing = Profiles.Entries[profileID]
    if existing then
        if sameProfile(existing, normalized) then
            return true, "already_registered"
        end
        return false, "faction_profile_id_conflict"
    end
    if countEntries() >= Profiles.MAX_PROFILES then
        return false, "faction_profile_capacity"
    end
    Profiles.Entries[profileID] = normalized
    Profiles.Revision = Profiles.Revision + 1
    return true, "registered"
end

function Profiles.Extend(profileID, patch)
    if not validID(profileID) then
        return false, "faction_profile_id_invalid"
    end
    local existing = Profiles.Entries[profileID]
    if not existing then
        return false, "faction_profile_not_found"
    end
    if type(patch) ~= "table" then
        return false, "faction_profile_patch_invalid"
    end

    local changed = false
    if type(patch.extensions) == "table" then
        existing.extensions = existing.extensions or {}
        for extKey, extVal in pairs(patch.extensions) do
            if not Util.isSerializable(extVal) then
                return false, "faction_profile_extensions_not_serializable"
            end
            local prev = existing.extensions[extKey]
            if not prev or not sameProfile(prev, extVal) then
                existing.extensions[extKey] = Util.clone(extVal)
                changed = true
            end
        end
    end
    if type(patch.capabilities) == "table" then
        existing.capabilities = existing.capabilities or {}
        for k, v in pairs(patch.capabilities) do
            if existing.capabilities[k] ~= v then
                existing.capabilities[k] = Util.clone(v)
                changed = true
            end
        end
    end
    if type(patch.kitModifiers) == "table" then
        if not Util.isSerializable(patch.kitModifiers) then
            return false, "faction_profile_kit_modifiers_not_serializable"
        end
        existing.kitModifiers = Util.clone(patch.kitModifiers)
        changed = true
    end
    if type(patch.roster) == "table" and #patch.roster > 0 then
        existing.roster = normalizeRoster(patch.roster, existing.allowedRoles, existing.defaultRole)
        changed = true
    end
    if type(patch.roleArchetypes) == "table" then
        existing.roleArchetypes = existing.roleArchetypes or {}
        for role, target in pairs(normalizeRoleArchetypes(patch.roleArchetypes)) do
            existing.roleArchetypes[role] = target
            changed = true
        end
    end
    if Util.text(patch.defaultArchetypeID, nil) ~= nil then
        existing.defaultArchetypeID = Util.text(patch.defaultArchetypeID, existing.defaultArchetypeID)
        changed = true
    end

    if changed then
        Profiles.Revision = Profiles.Revision + 1
        return true, "extended"
    end
    return true, "already_extended"
end

function Profiles.Unregister(profileID)
    if not validID(profileID) or not Profiles.Entries[profileID] then
        return false, "faction_profile_not_registered"
    end
    Profiles.Entries[profileID] = nil
    Profiles.Revision = Profiles.Revision + 1
    return true, "unregistered"
end

function Profiles.Get(profileID)
    if not validID(profileID) then return nil end
    local value = Profiles.Entries[profileID]
    return value and Util.clone(value) or nil
end

function Profiles.Exists(profileID)
    return validID(profileID) and Profiles.Entries[profileID] ~= nil
end

-- Decoupled resolver: maps (factionType, memberIndex, seed) -> (factionRole, actorArchetypeID).
-- Guarantees a real Actor Archetype ID is returned, never a faction ID.
function Profiles.ResolveMemberRoleAndArchetype(profileID, memberIndex, seed)
    memberIndex = math.max(1, math.floor(tonumber(memberIndex) or 1))
    local profile = validID(profileID) and Profiles.Entries[profileID] or nil
    if not profile then
        return (memberIndex == 1 and "leader" or "civilian"), "general"
    end
    local roster = profile.roster or {}
    local role = roster[memberIndex] or profile.defaultRole or "civilian"
    local mapping = profile.roleArchetypes and profile.roleArchetypes[role] or nil
    local archetypeID = nil
    if type(mapping) == "string" then
        archetypeID = mapping
    elseif type(mapping) == "table" and #mapping > 0 then
        local idx = (Util.hash(tostring(seed or profileID) .. ":role_arch:" .. tostring(memberIndex) .. ":" .. role) % #mapping) + 1
        archetypeID = mapping[idx]
    end
    archetypeID = Util.text(archetypeID, Util.text(profile.defaultArchetypeID, "general"))
    -- Hard decoupling guard: never return a faction profile ID as an actor archetype.
    if Profiles.Entries[archetypeID] ~= nil then
        archetypeID = "general"
    end
    return role, archetypeID
end

function Profiles.ValidateRosters(archetypeRegistry)
    local issues = {}
    if not archetypeRegistry or type(archetypeRegistry.Has) ~= "function" then
        return false, { "archetype_registry_required" }
    end
    local list = Profiles.List()
    for i = 1, #list do
        local p = list[i]
        if not archetypeRegistry:Has(p.defaultArchetypeID) then
            issues[#issues + 1] = "invalid_default_archetype:" .. p.id .. "=" .. tostring(p.defaultArchetypeID)
        end
        if Profiles.Entries[p.defaultArchetypeID] ~= nil then
            issues[#issues + 1] = "faction_id_used_as_archetype:" .. p.id .. "=" .. tostring(p.defaultArchetypeID)
        end
        for role, target in pairs(p.roleArchetypes or {}) do
            if type(target) == "string" then
                if not archetypeRegistry:Has(target) then
                    issues[#issues + 1] = "invalid_role_archetype:" .. p.id .. "." .. role .. "=" .. target
                end
            elseif type(target) == "table" then
                for j = 1, #target do
                    if not archetypeRegistry:Has(target[j]) then
                        issues[#issues + 1] = "invalid_role_archetype:" .. p.id .. "." .. role .. "=" .. tostring(target[j])
                    end
                end
            end
        end
    end
    return #issues == 0, issues
end

function Profiles.List()
    local ids = {}
    for profileID in pairs(Profiles.Entries) do
        ids[#ids + 1] = profileID
    end
    PCUtil.sort(ids, _sortAsc)

    local output = {}
    for index = 1, #ids do
        output[index] = Util.clone(Profiles.Entries[ids[index]])
    end
    return output
end

function Profiles.Count()
    return countEntries()
end

function Profiles.ResetForTests()
    Profiles.Entries = {}
    Profiles.Revision = Profiles.Revision + 1
end

return Profiles
