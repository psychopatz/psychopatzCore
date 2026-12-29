-- Canonical lowercase session capability normalization & context resolution
-- attached directly to PsychopatzConversationChannel + PC_CapabilityCatalog.
-- Computed once per session, intersecting channel medium (in_person/radio)
-- with loaded-mod and actor capabilities (zero parallel capability service).
-- Kahlua2-safe Lua 5.1; <= 135 LOC.

local Caps = {}

local RADIO_BLOCKED_CAPS = {
    ["hoomans.companion_orders"] = true,
    ["hoomans.physical_orders"] = true,
    ["hoomans.command"] = true,
    ["pnc:gift.offer"] = true,
    physicalgift = true,
    physicaltrade = true,
    physicalexchange = true,
    physicalcontact = true,
    followorders = true,
    squadswitch = true,
}

local PHYSICAL_HOOMANS_CAPS = {
    ["hoomans.companion_orders"] = true,
    ["hoomans.physical_orders"] = true,
    ["hoomans.command"] = true,
}

function Caps.NormalizeCapabilities(rawCaps)
    local out = {}
    if type(rawCaps) ~= "table" then return out end
    local arrayCount = #rawCaps
    if arrayCount > 0 then
        for i = 1, arrayCount do
            local k = rawCaps[i]
            if type(k) == "string" and k ~= "" then
                out[string.lower(k)] = true
            end
        end
    end
    for k, v in pairs(rawCaps) do
        if type(k) == "string" and k ~= "" then
            if v == true then
                out[string.lower(k)] = true
            elseif v == false then
                out[string.lower(k)] = false
            end
        end
    end
    return out
end

function Caps.HasCapabilityInSet(capSet, capID)
    if type(capID) ~= "string" or capID == "" then return true end
    if type(capSet) ~= "table" then return false end
    if capSet[capID] == true then return true end
    local low = string.lower(capID)
    if capSet[low] == true then return true end
    for i = 1, #capSet do
        local item = capSet[i]
        if type(item) == "string" and (item == capID or string.lower(item) == low) then
            return true
        end
    end
    return false
end

local function isCompanionRole(ctx)
    if type(ctx) ~= "table" then return false end
    if ctx.isCompanion == true or ctx.colonist == true or ctx.recruited == true then return true end
    local role = string.lower(tostring(ctx.role or ctx.actorRole or ctx.tacticalClass or ""))
    if role == "companion" or role == "colonist" or role == "follower" then return true end
    local actor = type(ctx.actor) == "table" and ctx.actor or nil
    if actor then
        if actor.colonist == true or actor.recruited == true or actor.isCompanion == true then return true end
        local aRole = string.lower(tostring(actor.tacticalClass or actor.role or ""))
        if aRole == "companion" or aRole == "colonist" or aRole == "follower" then return true end
    end
    return false
end

local function isDTStandalone(ctx)
    if type(ctx) == "table" and (ctx.dtStandalone == true or ctx.profile == "dt_standalone") then
        return true
    end
    if rawget(_G, "PNC") == nil and rawget(_G, "DTCommon") ~= nil then
        return true
    end
    return false
end

function Caps.Attach(Channel)
    Channel.NormalizeCapabilities = Caps.NormalizeCapabilities
    Channel.HasCapabilityInSet = Caps.HasCapabilityInSet

    function Channel.ResolveForContext(ctx)
        ctx = type(ctx) == "table" and ctx or {}
        local resolved = Channel.Resolve(ctx)
        local medium = resolved.medium
        local standalone = isDTStandalone(ctx)
        local cacheKey = medium .. "|" .. (standalone and "dt" or "full")

        if type(ctx._resolvedCapabilities) == "table" and ctx._resolvedCapKey == cacheKey then
            return ctx._resolvedCapabilities, resolved
        end

        local out = { ["core.social"] = true, ["core.conversation"] = true }
        out["channel." .. medium] = true
        out[medium] = true

        for k, v in pairs(resolved.capabilities or {}) do
            if v == true then out[string.lower(tostring(k))] = true end
        end

        local actorCaps = type(ctx.actor) == "table" and ctx.actor.capabilities or nil
        if type(actorCaps) == "table" then
            for k, v in pairs(Caps.NormalizeCapabilities(actorCaps)) do
                if v == true then out[k] = true elseif v == false then out[k] = nil end
            end
        end
        if type(ctx.capabilities) == "table" then
            for k, v in pairs(Caps.NormalizeCapabilities(ctx.capabilities)) do
                if v == true then out[k] = true elseif v == false then out[k] = nil end
            end
        end

        if isCompanionRole(ctx) and not standalone and medium == "in_person" then
            out["hoomans.companion_orders"] = true
        end

        if standalone then
            for cap in pairs(PHYSICAL_HOOMANS_CAPS) do out[cap] = nil end
        end

        if medium == "radio" or resolved.isRemote == true then
            for cap in pairs(RADIO_BLOCKED_CAPS) do out[cap] = nil end
        end

        ctx._resolvedCapabilities = out
        ctx._resolvedCapKey = cacheKey
        return out, resolved
    end
end

return Caps
