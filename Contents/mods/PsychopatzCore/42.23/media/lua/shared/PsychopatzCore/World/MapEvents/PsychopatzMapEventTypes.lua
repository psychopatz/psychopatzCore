-- Self-Registering Unified Map Event Type Definition Registry (PsychopatzCore).
--
-- 1 file = 1 complete event definition across PsychopatzCore, ProjectHoomans,
-- DynamicTrading, and future map-event expansion mods:
--   - Map Tracker & Navigator defaults (icon, color, label, radius, arrival, ttl)
--   - Optional interactive radio hail conversation (flat choices or multi-node graph)
--   - Optional one-way radio scanner broadcast pack forwarding
--   - Optional server/world lifecycle hooks (world, onServerAction, onArrival)
--   - Built-in i18n text resolution & Validate / ValidateAll diagnostics
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local PCUtil = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
local Registry = PsychopatzCore.MapEventTypes or {}
PsychopatzCore.MapEventTypes = Registry

Registry._defs = Registry._defs or {}
Registry._aliases = Registry._aliases or {}
Registry._aliasCollisions = Registry._aliasCollisions or {}
Registry._builtinsLoaded = Registry._builtinsLoaded == true

local VALID_PIN_TRIGGERS = {
    choice = true,
    hail = true,
    intercept = true,
}

local FALLBACK_DEF = {
    id = "event",
    markerIcon = "raid.png",
    color = { r = 0.96, g = 0.38, b = 0.34, a = 1.0 },
    label = "Map Event",
    arrivalDistance = 18,
    unpinOnArrival = true,
    requiresRadio = false,
    pinTrigger = "choice",
}

local BUILTIN_DEFINITION_MODULES = {
    "PsychopatzCore/World/MapEvents/Definitions/MapEventType_Generic",
    "PsychopatzCore/World/MapEvents/Definitions/MapEventType_Ambient",
    "PsychopatzCore/World/MapEvents/Definitions/MapEventType_Ambush",
    "PsychopatzCore/World/MapEvents/Definitions/MapEventType_Trap",
    "PsychopatzCore/World/MapEvents/Definitions/MapEventType_SOS",
    "PsychopatzCore/World/MapEvents/Definitions/MapEventType_Loot",
    "PsychopatzCore/World/MapEvents/Definitions/MapEventType_Roadblock",
}

local function normalizeKey(v)
    local s = tostring(v or "")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return string.lower(s)
end

local function copyColor(c, fallback)
    local src = type(c) == "table" and c or fallback or FALLBACK_DEF.color
    return {
        r = tonumber(src.r) or 0.96,
        g = tonumber(src.g) or 0.38,
        b = tonumber(src.b) or 0.34,
        a = tonumber(src.a) or 1.0,
    }
end

-- Resolves either a plain string OR an i18n table { key = "UI_...", fallback = "..." }
-- and optionally interpolates {tokenName} placeholders.
function Registry.ResolveText(value, tokens)
    if value == nil then return nil end
    local text
    if type(value) == "table" then
        local key = value.key or value.textKey
        local fallback = value.fallback or value.textFallback or value.text
        if key and type(getTextOrNull) == "function" then
            local ok, localized = pcall(getTextOrNull, tostring(key))
            if ok and type(localized) == "string" and localized ~= "" then
                text = localized
            end
        end
        if not text then
            text = fallback ~= nil and tostring(fallback) or (key and tostring(key) or "")
        end
    else
        text = tostring(value)
    end
    if type(tokens) == "table" and text ~= "" then
        text = string.gsub(text, "{([%w_]+)}", function(tok)
            local repl = tokens[tok]
            if repl ~= nil then return tostring(repl) end
            return "{" .. tok .. "}"
        end)
    end
    return text
end

local function registerOptionalBroadcast(id, def)
    if type(def.broadcast) ~= "table" then return end
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.AllowsServerCode) == "function" and not role.AllowsServerCode() then
        return
    end
    local customRadio = PsychopatzCore and PsychopatzCore.CustomRadio or nil
    if not customRadio or type(customRadio.RegisterMessagePack) ~= "function" then
        return
    end
    local b = def.broadcast
    if type(b.messages) ~= "table" or #b.messages == 0 then return end
    local packID = tostring(b.packID or ("mapevent." .. id))
    pcall(customRadio.RegisterMessagePack, packID, {
        channel = b.channel,
        eventType = b.eventType or "discovery",
        priority = tonumber(b.priority) or 100,
        matches = b.matches,
        messages = b.messages,
    })
end

local function normalizeDefinition(id, raw)
    raw = type(raw) == "table" and raw or {}
    local pinTrigger = normalizeKey(raw.pinTrigger or "choice")
    if not VALID_PIN_TRIGGERS[pinTrigger] then
        pinTrigger = "choice"
    end
    local def = {
        id = id,
        markerIcon = tostring(raw.markerIcon or FALLBACK_DEF.markerIcon),
        color = copyColor(raw.color, FALLBACK_DEF.color),
        label = (raw.label ~= nil and raw.label ~= "") and raw.label or FALLBACK_DEF.label,
        subtitle = raw.subtitle,
        radius = (tonumber(raw.radius) ~= nil and tonumber(raw.radius) > 0) and tonumber(raw.radius) or nil,
        ttlHours = (tonumber(raw.ttlHours) ~= nil and tonumber(raw.ttlHours) > 0) and tonumber(raw.ttlHours) or nil,
        arrivalDistance = (tonumber(raw.arrivalDistance) ~= nil)
            and math.max(1, tonumber(raw.arrivalDistance))
            or FALLBACK_DEF.arrivalDistance,
        unpinOnArrival = raw.unpinOnArrival ~= false,
        requiresRadio = raw.requiresRadio == true,
        pinTrigger = pinTrigger,
        source = raw.source and tostring(raw.source) or nil,
        radio = type(raw.radio) == "table" and raw.radio or nil,
        broadcast = type(raw.broadcast) == "table" and raw.broadcast or nil,
        world = type(raw.world) == "table" and raw.world or nil,
        onServerAction = type(raw.onServerAction) == "function" and raw.onServerAction or nil,
        onArrival = type(raw.onArrival) == "function" and raw.onArrival or nil,
        _rawPinTrigger = raw.pinTrigger,
        _rawRadius = raw.radius,
        _rawTtlHours = raw.ttlHours,
        _rawMarkerIcon = raw.markerIcon,
        _rawColor = raw.color,
    }
    if type(raw.aliases) == "table" then
        local aliases = {}
        for i = 1, #raw.aliases do
            local alias = normalizeKey(raw.aliases[i])
            if alias ~= "" and alias ~= id then
                aliases[#aliases + 1] = alias
            end
        end
        if #aliases > 0 then
            def.aliases = aliases
        end
    end
    return def
end

function Registry.Register(eventType, def)
    local id = normalizeKey(eventType)
    if id == "" or type(def) ~= "table" then
        return false, "invalid_event_type_def"
    end
    local normalized = normalizeDefinition(id, def)
    Registry._defs[id] = normalized
    if type(normalized.aliases) == "table" then
        for i = 1, #normalized.aliases do
            local alias = normalized.aliases[i]
            local prev = Registry._aliases[alias]
            if prev and prev ~= id then
                Registry._aliasCollisions[alias] = { previous = prev, current = id }
            end
            Registry._aliases[alias] = id
        end
    end
    registerOptionalBroadcast(id, normalized)
    return true, normalized
end

function Registry.RegisterMany(defsMap)
    if type(defsMap) ~= "table" then return 0 end
    local count = 0
    for eventType, def in pairs(defsMap) do
        local ok = Registry.Register(eventType, def)
        if ok then count = count + 1 end
    end
    return count
end

function Registry.Unregister(eventType)
    local id = normalizeKey(eventType)
    if id == "" then return false end
    local existing = Registry._defs[id]
    if not existing then return false end
    Registry._defs[id] = nil
    for alias, target in pairs(Registry._aliases) do
        if target == id then
            Registry._aliases[alias] = nil
            Registry._aliasCollisions[alias] = nil
        end
    end
    return true
end

function Registry.EnsureBuiltinsLoaded()
    if Registry._builtinsLoaded then return true end
    Registry._builtinsLoaded = true
    for i = 1, #BUILTIN_DEFINITION_MODULES do
        pcall(require, BUILTIN_DEFINITION_MODULES[i])
    end
    return true
end

function Registry.ResolveID(eventType)
    Registry.EnsureBuiltinsLoaded()
    local key = normalizeKey(eventType)
    if key == "" then return nil end
    if Registry._defs[key] then return key end
    local aliased = Registry._aliases[key]
    if aliased and Registry._defs[aliased] then return aliased end
    return nil
end

function Registry.Has(eventType)
    return Registry.ResolveID(eventType) ~= nil
end

function Registry.Get(eventType)
    local resolved = Registry.ResolveID(eventType)
    if resolved then
        return Registry._defs[resolved]
    end
    return nil
end

function Registry.GetOrDefault(eventType)
    return Registry.Get(eventType) or Registry._defs["event"] or FALLBACK_DEF
end

function Registry.List()
    Registry.EnsureBuiltinsLoaded()
    local ids = {}
    for id in pairs(Registry._defs) do
        ids[#ids + 1] = id
    end
    PCUtil.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for i = 1, #ids do
        out[i] = Registry._defs[ids[i]]
    end
    return out
end

function Registry.Validate(eventType)
    local def = Registry.Get(eventType)
    local issues = {}
    if not def then
        issues[#issues + 1] = "event_type_not_found:" .. tostring(eventType)
        return { ok = false, id = tostring(eventType), issues = issues }
    end
    if type(def._rawMarkerIcon) ~= "string" or def._rawMarkerIcon == "" then
        issues[#issues + 1] = def.id .. ":missing_markerIcon"
    end
    if def._rawColor ~= nil and type(def._rawColor) ~= "table" then
        issues[#issues + 1] = def.id .. ":invalid_color"
    end
    if def._rawRadius ~= nil and (tonumber(def._rawRadius) == nil or tonumber(def._rawRadius) <= 0) then
        issues[#issues + 1] = def.id .. ":invalid_radius"
    end
    if def._rawTtlHours ~= nil and (tonumber(def._rawTtlHours) == nil or tonumber(def._rawTtlHours) <= 0) then
        issues[#issues + 1] = def.id .. ":invalid_ttlHours"
    end
    if def._rawPinTrigger ~= nil and not VALID_PIN_TRIGGERS[normalizeKey(def._rawPinTrigger)] then
        issues[#issues + 1] = def.id .. ":invalid_pinTrigger:" .. tostring(def._rawPinTrigger)
    end
    if type(def.aliases) == "table" then
        for i = 1, #def.aliases do
            local alias = def.aliases[i]
            local col = Registry._aliasCollisions[alias]
            if col and (col.current == def.id or col.previous == def.id) then
                issues[#issues + 1] = def.id .. ":alias_collision:" .. alias
                    .. "(" .. tostring(col.previous) .. " vs " .. tostring(col.current) .. ")"
            end
        end
    end
    if type(def.radio) == "table" and type(def.radio.nodes) == "table" then
        local startNode = tostring(def.radio.start or "landing")
        if type(def.radio.nodes[startNode]) ~= "table" then
            issues[#issues + 1] = def.id .. ":missing_start_node:" .. startNode
        end
        for nodeID, node in pairs(def.radio.nodes) do
            if type(node) == "table" and type(node.choices) == "table" then
                for i = 1, #node.choices do
                    local ch = node.choices[i]
                    if type(ch) == "table" and ch.next ~= nil then
                        local target = tostring(ch.next)
                        if type(def.radio.nodes[target]) ~= "table" then
                            issues[#issues + 1] = def.id .. ":broken_next:"
                                .. tostring(nodeID) .. "->" .. target
                        end
                    end
                end
            end
        end
    end
    return { ok = #issues == 0, id = def.id, issues = issues }
end

function Registry.ValidateAll()
    local defs = Registry.List()
    local allIssues = {}
    for i = 1, #defs do
        local res = Registry.Validate(defs[i].id)
        if not res.ok then
            for j = 1, #res.issues do
                allIssues[#allIssues + 1] = res.issues[j]
            end
        end
    end
    return { ok = #allIssues == 0, checked = #defs, issues = allIssues }
end

function Registry.ResetForTests()
    Registry._defs = {}
    Registry._aliases = {}
    Registry._aliasCollisions = {}
    Registry._builtinsLoaded = false
    return true
end

return Registry
