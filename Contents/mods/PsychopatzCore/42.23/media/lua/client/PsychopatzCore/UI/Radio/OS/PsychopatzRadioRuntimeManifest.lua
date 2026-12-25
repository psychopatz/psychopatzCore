-- Core-owned modular radio manifest loader.
--
-- DeviceManifest.json is generated from the canonical pilot projects.  Lua
-- consumes that same data at runtime; it does not maintain a second atlas or
-- device catalog.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function compareConditionTiers(left, right)
    if left.minRatio ~= right.minRatio then
        return (left.minRatio or 0) > (right.minRatio or 0)
    end
    return tostring(left.id) < tostring(right.id)
end

local function compareById(left, right)
    return tostring(left.id) < tostring(right.id)
end

local function compareByFullType(left, right)
    return tostring(left.fullType) < tostring(right.fullType)
end

local function compareByScoreThenName(a, b)
    if a.score == b.score then return tostring(a.name) < tostring(b.name) end
    return (a.score or 0) < (b.score or 0)
end
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

local M = {
    schemaVersion = 2,
    manifestKind = "psychopatz_radio_runtime",
    path = "media/ui/Radio/DeviceManifest.json",
    devices = {},
    ui = {},
    byID = {},
    byFullType = {},
    loaded = false,
    error = nil,
}

local MAX_BYTES = 2 * 1024 * 1024

local function number(value, fallback)
    value = tonumber(value)
    return value ~= nil and value or fallback
end

local function rect(value)
    if type(value) ~= "table" then return nil end
    local x = value.x or value[1]
    local y = value.y or value[2]
    local w = value.w or value[3]
    local h = value.h or value[4]
    if tonumber(x) == nil or tonumber(y) == nil
        or tonumber(w) == nil or tonumber(h) == nil
        or tonumber(w) <= 0 or tonumber(h) <= 0
    then
        return nil
    end
    return {
        x = number(x, 0), y = number(y, 0),
        w = number(w, 0), h = number(h, 0),
    }
end

local function readManifest()
    if not getModFileReader then return nil, "mod_reader_unavailable" end
    local reader = getModFileReader("PsychopatzCore", M.path, false)
    if not reader or not reader.readLine then return nil, "manifest_missing" end
    local lines, size = {}, 0
    local line = reader:readLine()
    while line do
        size = size + #line + 1
        if size > MAX_BYTES then
            if reader.close then reader:close() end
            return nil, "manifest_too_large"
        end
        lines[#lines + 1] = line
        line = reader:readLine()
    end
    if reader.close then reader:close() end
    return table.concat(lines, "\n")
end

local function normalizeState(state)
    if type(state) == "string" then state = { image = state } end
    if type(state) ~= "table" or type(state.image) ~= "string"
        or state.image == ""
    then
        return nil
    end
    return {
        image = state.image,
        x = number(state.x, 0),
        y = number(state.y, 0),
        anchor = state.anchor,
    }
end

local function normalizeLayer(layer)
    return normalizeState(layer)
end

local function normalizeComponent(raw)
    if type(raw) ~= "table" or type(raw.id) ~= "string"
        or raw.id == ""
    then
        return nil
    end
    local hitbox = rect(raw.hitbox)
    if not hitbox then return nil end
    local states = {}
    for stateName, state in pairs(raw.states or {}) do
        local normalized = normalizeState(state)
        if normalized then states[tostring(stateName)] = normalized end
    end
    return {
        id = raw.id,
        kind = tostring(raw.kind or "momentary"),
        action = tostring(raw.action or raw.id),
        hitbox = hitbox,
        interactive = raw.interactive == true,
        visible = raw.visible ~= false,
        pivot = raw.pivot,
        detents = number(raw.detents, 0),
        states = states,
    }
end

local DEFAULT_CONTENT_BOUNDS = {
    ham_1            = { x = 205, y = 223, w = 1126, h = 801 },
    ham_2            = { x = 206, y = 212, w = 1124, h = 812 },
    ham_makeshift    = { x = 230, y = 150, w = 1075, h = 874 },
    manpack          = { x = 92,  y = 55,  w = 799,  h = 1389 },
    walkie_1         = { x = 180, y = 74,  w = 625,  h = 1361 },
    walkie_2         = { x = 257, y = 97,  w = 502,  h = 1329 },
    walkie_3         = { x = 248, y = 85,  w = 514,  h = 1354 },
    walkie_4         = { x = 260, y = 82,  w = 496,  h = 1354 },
    walkie_5         = { x = 267, y = 76,  w = 484,  h = 1383 },
    walkie_makeshift = { x = 207, y = 76,  w = 582,  h = 1402 },
}

local function normalizeDevice(raw)
    if type(raw) ~= "table" or type(raw.id) ~= "string"
        or type(raw.fullType) ~= "string"
    then
        return nil
    end
    local canvas = raw.canvas or {}
    local device = {
        id = raw.id,
        family = tostring(raw.family or "radio"),
        model = tostring(raw.model or raw.fullType),
        fullType = raw.fullType,
        theme = tostring(raw.theme or "green"),
        canvas = {
            width = number(canvas.width, 0),
            height = number(canvas.height, 0),
            origin = tostring(canvas.origin or "top_left"),
        },
        contentBounds = rect(raw.content_bounds) or DEFAULT_CONTENT_BOUNDS[tostring(raw.id or "")],
        lcd = {},
        chassis = {},
        shell = {},
        lcd_layers = {},
        conditionTiers = {},
        conditionOverlays = {},
        interaction = raw.interaction or {},
        components = {},
        interactiveComponents = {},
    }
    for _, key in ipairs({ "aperture", "backing", "content" }) do
        device.lcd[key] = rect((raw.lcd or {})[key])
    end
    for variant, source in pairs(raw.chassis or {}) do
        local normalized = normalizeLayer(source)
        if normalized then device.chassis[tostring(variant)] = normalized end
    end
    for variant, source in pairs(raw.shell or {}) do
        local shell = normalizeLayer(source)
        if shell then device.shell[tostring(variant)] = shell end
    end
    for _, layerName in ipairs({ "matte", "glass", "bezel_overlay" }) do
        local normalized = normalizeLayer((raw.lcd_layers or {})[layerName])
        if normalized then device.lcd_layers[layerName] = normalized end
    end
    for overlayID, source in pairs(raw.condition_overlays or {}) do
        local normalized = normalizeLayer(source)
        if normalized then
            if type(source) == "table" and type(source.layer) == "string" then
                normalized.layer = source.layer
            end
            if type(source) == "table" and type(source.slot) == "string" then
                normalized.slot = source.slot
            end
            device.conditionOverlays[tostring(overlayID)] = normalized
        end
    end
    for _, rawTier in ipairs(raw.condition_tiers or {}) do
        if type(rawTier) == "table" then
            local overlays = {}
            for _, overlayID in ipairs(rawTier.overlays or {}) do
                if type(overlayID) == "string" and overlayID ~= "" then
                    overlays[#overlays + 1] = overlayID
                end
            end
            device.conditionTiers[#device.conditionTiers + 1] = {
                id = tostring(rawTier.id or rawTier.variant or "pristine"),
                minRatio = math.max(0, math.min(1, number(rawTier.min_ratio, 0))),
                variant = tostring(rawTier.variant or rawTier.id or "pristine"),
                overlays = overlays,
            }
        end
    end
    PC_Util.sort(device.conditionTiers, compareConditionTiers)
    for _, rawComponent in ipairs(raw.components or {}) do
        local component = normalizeComponent(rawComponent)
        if component then
            device.components[#device.components + 1] = component
            if component.interactive then
                device.interactiveComponents[#device.interactiveComponents + 1] = component
            end
        end
    end
    PC_Util.sort(device.components, compareById)
    PC_Util.sort(device.interactiveComponents, compareById)
    return device
end

local function normalizeUI(raw)
    if type(raw) ~= "table" then return {} end
    local icons = raw.icons
    if type(icons) ~= "table" or type(icons.image) ~= "string"
        or icons.image == ""
    then
        return {}
    end
    local regions = {}
    for name, value in pairs(icons.regions or {}) do
        local normalized = rect(value)
        if normalized then regions[tostring(name)] = normalized end
    end
    return {
        icons = {
            image = icons.image,
            width = number(icons.width, 0),
            height = number(icons.height, 0),
            cell = number(icons.cell, 0),
            regions = regions,
        },
    }
end

local function indexDevices(document)
    M.devices, M.byID, M.byFullType = {}, {}, {}
    for _, rawDevice in ipairs(document.devices or {}) do
        local device = normalizeDevice(rawDevice)
        if device then
            M.devices[#M.devices + 1] = device
            M.byID[device.id] = device
            M.byFullType[device.fullType] = device
        end
    end
    PC_Util.sort(M.devices, compareByFullType)
end

function M.Load()
    if M.loaded then return M.error == nil, M.error end
    local text, readError = readManifest()
    if not text then
        M.error = readError or "manifest_unreadable"
        M.loaded = true
        print("[PsychopatzCore][RadioOS] runtime manifest unavailable: "
            .. tostring(M.error))
        return false, M.error
    end
    local document, parseError = Json.Decode(text, {
        maxString = MAX_BYTES,
        maxDepth = 24,
        maxCollection = 4096,
    })
    if type(document) ~= "table" then
        M.error = parseError or "manifest_invalid"
        M.loaded = true
        print("[PsychopatzCore][RadioOS] runtime manifest invalid: "
            .. tostring(M.error))
        return false, M.error
    end
    if tonumber(document.schema_version) ~= M.schemaVersion
        or document.manifest_kind ~= M.manifestKind
    then
        M.error = "manifest_schema_unsupported"
        M.loaded = true
        print("[PsychopatzCore][RadioOS] runtime manifest schema rejected")
        return false, M.error
    end
    M.ui = normalizeUI(document.ui)
    indexDevices(document)
    M.loaded = true
    M.error = nil
    local iconCount = 0
    if M.ui.icons then
        for _ in pairs(M.ui.icons.regions or {}) do iconCount = iconCount + 1 end
    end
    print("[PsychopatzCore][RadioOS] runtime manifest loaded: devices="
        .. tostring(#M.devices) .. " icons=" .. tostring(iconCount))
    return true
end

function M.GetDevice(value)
    M.Load()
    value = tostring(value or "")
    return M.byFullType[value] or M.byID[value]
end

function M.GetSkin(value)
    return M.GetDevice(value)
end

function M.GetIcon(value)
    M.Load()
    local icons = M.ui and M.ui.icons
    local name = tostring(value or "")
    if not icons or name == "" then return nil, nil end
    return icons.image, icons.regions[name]
end

function M.ResolveCondition(device, condition, conditionMax)
    local ratio = 1
    local cond = tonumber(condition)
    local maxCond = tonumber(conditionMax)
    if cond ~= nil and maxCond ~= nil and maxCond > 0 then
        ratio = math.max(0, math.min(1, cond / maxCond))
    end
    local tiers = type(device) == "table" and device.conditionTiers or nil
    local overlayMap = type(device) == "table" and device.conditionOverlays or {}
    if type(tiers) == "table" and #tiers > 0 then
        for _, tier in ipairs(tiers) do
            if ratio >= (tonumber(tier.minRatio) or 0) then
                local overlays = {}
                for _, overlayID in ipairs(tier.overlays or {}) do
                    local entry = overlayMap[overlayID]
                    if entry then overlays[#overlays + 1] = entry end
                end
                return tier.variant or "pristine", tier.id or "pristine", overlays, ratio
            end
        end
        local fallback = tiers[#tiers]
        return fallback.variant or "pristine", fallback.id or "pristine", {}, ratio
    end
    local variant = ratio < 0.65 and "worn" or "pristine"
    return variant, variant, {}, ratio
end

local function hashSeedUnit(seed, slotName)
    local h = math.abs(math.floor(tonumber(seed) or 1)) % 2147483647
    if h == 0 then h = 1337 end
    local label = tostring(slotName or "")
    for i = 1, #label do
        h = (h * 131 + string.byte(label, i)) % 2147483647
    end
    h = (h * 1103515245 + 12345) % 2147483647
    return (h % 10000) / 10000
end

function M.ResolveWear(device, condition, conditionMax, seed)
    local variant, tierID, tierOverlays, ratio = M.ResolveCondition(
        device, condition, conditionMax)
    local wear = math.max(0, math.min(1, 1 - ratio))
    local numericSeed = math.abs(math.floor(tonumber(seed) or 0))
    local slots = {
        chassis = false,
        glass = false,
        knobs = false,
        buttons = false,
    }
    if numericSeed > 0 then
        if wear <= 0.001 then
            variant = "pristine"
            tierID = "pristine"
        else
            -- Deterministic per-item degradation order: at 90% condition the
            -- first seeded slot shows wear, progressing step-by-step until
            -- 0% condition wears ALL 4 slots (chassis, knobs, buttons, glass).
            local order = {
                { name = "chassis", score = hashSeedUnit(numericSeed, "chassis") },
                { name = "knobs", score = hashSeedUnit(numericSeed, "knobs") },
                { name = "buttons", score = hashSeedUnit(numericSeed, "buttons") },
                { name = "glass", score = hashSeedUnit(numericSeed, "glass") },
            }
            PC_Util.sort(order, compareByScoreThenName)
            local thresholds = { 0.08, 0.30, 0.58, 0.85 }
            for idx = 1, #order do
                if wear >= thresholds[idx] then
                    slots[order[idx].name] = true
                end
            end
            if wear >= 0.99 then
                slots.chassis = true
                slots.knobs = true
                slots.buttons = true
                slots.glass = true
            end
            variant = (slots.chassis or wear >= 0.70) and "worn" or "pristine"
            tierID = variant
        end
    else
        local isWorn = variant == "worn"
        slots.chassis = isWorn
        slots.glass = isWorn
        slots.knobs = isWorn
        slots.buttons = isWorn
    end

    -- Collect active overlays: tier overlays + any seeded slot overlays (e.g. cracked glass).
    local overlays = {}
    local seen = {}
    for _, entry in ipairs(tierOverlays or {}) do
        if entry and entry.image and not seen[entry.image] then
            seen[entry.image] = true
            overlays[#overlays + 1] = entry
        end
    end
    local overlayMap = type(device) == "table" and device.conditionOverlays or {}
    local slotCandidates = {}
    for overlayID, entry in pairs(overlayMap) do
        local slot = entry.slot or (entry.layer == "lcd" and "glass" or "chassis")
        if slots[slot] then
            slotCandidates[slot] = slotCandidates[slot] or {}
            slotCandidates[slot][#slotCandidates[slot] + 1] = { id = overlayID, entry = entry }
        end
    end
    for slot, list in pairs(slotCandidates) do
        PC_Util.sort(list, compareById)
        local pick = 1
        if #list > 1 and numericSeed > 0 then
            pick = (math.floor(hashSeedUnit(numericSeed, slot .. "_pick") * #list) % #list) + 1
        end
        local chosen = list[pick] and list[pick].entry or nil
        if chosen and chosen.image and not seen[chosen.image] then
            seen[chosen.image] = true
            overlays[#overlays + 1] = chosen
        end
    end

    return {
        seed = numericSeed,
        ratio = ratio,
        wear = wear,
        variant = variant,
        tierID = tierID,
        slots = slots,
        overlays = overlays,
    }
end

function M.ListDevices()
    M.Load()
    local result = {}
    for index, device in ipairs(M.devices) do result[index] = device end
    return result
end

M.Load()

return M
