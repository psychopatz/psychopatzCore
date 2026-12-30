-- Layout constants, category normalization, persisted state, and row formatting for MapTrackingHub.
-- Loaded by PsychopatzMapTrackingHub_UI.lua; attaches helpers to Hub.Internal.

local Tracking = require "PsychopatzCore/World/PsychopatzMapTracking"
local Client = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.MapTrackingHub = PsychopatzCore.MapTrackingHub or {}
local Hub = PsychopatzCore.MapTrackingHub
local I = Hub.Internal or {}
Hub.Internal = I

I.DEFAULT_WIDTH = 420
I.MAX_VISIBLE_ROWS = 7
I.ROW_HEIGHT = 50
I.HEADER_HEIGHT = 64
I.FOOTER_HEIGHT = 46
I.PORTRAIT_SIZE = 36

I.CATEGORY_LABELS = {
    all = "ALL",
    colonist = "COLONISTS",
    trader = "TRADERS",
    survivor = "CONTACTS",
    settlement = "SETTLEMENTS",
    base = "SETTLEMENTS",
    place = "PLACES",
    waypoint = "PLACES",
    event = "EVENTS",
    ambush = "EVENTS",
    trap = "EVENTS",
    sos = "EVENTS",
    distress = "EVENTS",
    signal = "EVENTS",
    companion = "SQUAD",
    quest = "QUESTS",
    objective = "QUESTS",
}

local CATEGORY_ORDER = {
    all = 1,
    colonist = 2,
    trader = 3,
    survivor = 4,
    settlement = 5,
    place = 6,
    event = 7,
    quest = 8,
    companion = 9,
}

local CATEGORY_ICON_FILES = {
    settlement = "tent.png",
    base = "tent.png",
    place = "roadblock.png",
    waypoint = "roadblock.png",
    event = "raid.png",
    ambush = "raid.png",
    trap = "thief.png",
    sos = "defend.png",
    distress = "defend.png",
    signal = "raid.png",
    colonist = "crew.png",
    companion = "crew.png",
    trader = "loot.png",
    survivor = "friend.png",
    quest = "defend.png",
    objective = "defend.png",
}

local function normalizeTabCategory(cat)
    local c = string.lower(tostring(cat or "place"))
    if c == "base" then return "settlement" end
    if c == "waypoint" then return "place" end
    if c == "objective" then return "quest" end
    if c == "event" then return "event" end
    local evtReg = PsychopatzCore and PsychopatzCore.MapEventTypes or nil
    if evtReg and type(evtReg.Has) == "function" and evtReg.Has(c) then
        return "event"
    end
    if c == "ambush" or c == "trap" or c == "sos" or c == "distress" or c == "signal" then
        return "event"
    end
    if c == "" then return "place" end
    return c
end

local function compareCategories(a, b)
    local oa = CATEGORY_ORDER[a] or 50
    local ob = CATEGORY_ORDER[b] or 50
    if oa ~= ob then return oa < ob end
    return tostring(a) < tostring(b)
end

local function tr(key, fallback)
    local translation = PsychopatzCore and PsychopatzCore.Translation
    if translation and type(translation.GetKey) == "function" then
        local ok, value = pcall(translation.GetKey, key, fallback)
        if ok and type(value) == "string" and value ~= "" then return value end
    end
    return fallback or key
end

local function nowMs()
    if type(getTimestampMs) == "function" then
        local v = tonumber(getTimestampMs())
        if v then return v end
    end
    if type(getTimeInMillis) == "function" then
        local v = tonumber(getTimeInMillis())
        if v then return v end
    end
    return 0
end

local function currentPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function readPersistedState(player)
    local p = player or currentPlayer()
    if not p then return Hub._savedState end
    if Hub._hydratedPlayer == p and type(Hub._savedState) == "table" then
        return Hub._savedState
    end
    Hub._hydratedPlayer = p
    if type(p.getModData) == "function" then
        local ok, md = pcall(p.getModData, p)
        if ok and type(md) == "table" and type(md[Hub.MODDATA_KEY]) == "table" then
            local saved = md[Hub.MODDATA_KEY]
            Hub._savedState = {
                open = saved.open == true,
                x = tonumber(saved.x),
                y = tonumber(saved.y),
                category = type(saved.category) == "string" and saved.category or "all",
            }
            Hub._pinnedOpen = Hub._savedState.open == true
            return Hub._savedState
        end
    end
    Hub._savedState = { open = Hub._pinnedOpen == true, category = "all" }
    return Hub._savedState
end

local function savePersistedState(patch, player)
    local st = readPersistedState(player) or { open = false, category = "all" }
    if type(patch) == "table" then
        if patch.open ~= nil then st.open = patch.open == true end
        if tonumber(patch.x) ~= nil then st.x = math.floor(tonumber(patch.x)) end
        if tonumber(patch.y) ~= nil then st.y = math.floor(tonumber(patch.y)) end
        if type(patch.category) == "string" and patch.category ~= "" then
            st.category = patch.category
        end
    end
    Hub._savedState = st
    Hub._pinnedOpen = st.open == true
    local p = player or currentPlayer()
    if p and type(p.getModData) == "function" then
        local ok, md = pcall(p.getModData, p)
        if ok and type(md) == "table" then
            md[Hub.MODDATA_KEY] = {
                open = st.open == true,
                x = st.x,
                y = st.y,
                category = st.category,
            }
        end
    end
    return st
end

function Hub.IsPinnedOpen(player)
    local st = readPersistedState(player)
    return (st and st.open == true) or Hub._pinnedOpen == true
end

function Hub.SetPinnedOpen(open, player)
    savePersistedState({ open = open == true }, player)
    return Hub._pinnedOpen
end

local function resolvePortraitPanelClass()
    local ui = PsychopatzCore and PsychopatzCore.UI or nil
    if ui and type(ui.PortraitPanel) == "table" and type(ui.PortraitPanel.new) == "function" then
        return ui.PortraitPanel
    end
    local ok, loaded = pcall(require, "PsychopatzCore/UI/Components/PsychopatzPortraitPanel")
    if ok and type(loaded) == "table" and type(loaded.new) == "function" then
        return loaded
    end
    return nil
end

local function resolveCategoryIconTexture(row)
    if type(getTexture) ~= "function" then return nil end
    local meta = type(row.meta) == "table" and row.meta or nil
    local iconName = meta and meta.markerIcon or nil
    if not iconName then
        local evtReg = PsychopatzCore and PsychopatzCore.MapEventTypes or nil
        if evtReg and type(evtReg.Get) == "function" then
            local def = (meta and meta.eventType and evtReg.Get(meta.eventType))
                or evtReg.Get(row.category)
            if def and def.markerIcon then
                iconName = def.markerIcon
            end
        end
    end
    iconName = iconName
        or CATEGORY_ICON_FILES[tostring(row.category or "place")]
        or CATEGORY_ICON_FILES[normalizeTabCategory(row.category)]
        or "roadblock.png"
    return getTexture("media/ui/EventMarkers/" .. tostring(iconName))
end

local function focusPinOnMap(map, row)
    if type(row) ~= "table" then return false end
    Tracking.SetFocus(row.id)
    if row.kind == "actor" and row.actorID and Client and type(Client.SetSelected) == "function" then
        Client.SetSelected(row.actorID)
    end
    if map and map.mapAPI and tonumber(row.x) ~= nil and tonumber(row.y) ~= nil then
        if type(map.mapAPI.centerOn) == "function" then
            pcall(map.mapAPI.centerOn, map.mapAPI, tonumber(row.x), tonumber(row.y))
        end
    end
    return true
end

local function formatFreqText(khz)
    local n = tonumber(khz)
    if not n or n <= 0 then return nil end
    return string.format("%.1f MHz", n / 1000.0)
end

local function formatRemainingText(row)
    if row.expiresAtHours == nil then
        if row.isAutoManaged == true and row.category == "colonist" then
            return "LIVE"
        end
        return nil
    end
    local rem = tonumber(row.remainingHours)
    if rem == nil then return nil end
    local totalMins = math.max(1, math.floor(rem * 60 + 0.5))
    local hrs = math.floor(totalMins / 60)
    local mins = totalMins % 60
    if hrs > 0 then
        return string.format("%dh %02dm", hrs, mins)
    end
    return string.format("%dm", mins)
end

local function buildSubtitleLine(row)
    local parts = {}
    if row.status and tostring(row.status) ~= "" then
        parts[#parts + 1] = string.upper(tostring(row.status))
    elseif row.category and tostring(row.category) ~= "" then
        parts[#parts + 1] = string.upper(tostring(row.category))
    end
    local freq = formatFreqText(row.frequencyKhz)
    if freq then parts[#parts + 1] = freq end
    if row.bearing and row.distBand then
        if row.bearing == "HERE" then
            parts[#parts + 1] = "NEARBY"
        else
            parts[#parts + 1] = tostring(row.bearing) .. " " .. tostring(row.distBand)
        end
    elseif row.subtitle and tostring(row.subtitle) ~= "" then
        parts[#parts + 1] = tostring(row.subtitle)
    end
    local remText = formatRemainingText(row)
    if remText then parts[#parts + 1] = remText end
    return table.concat(parts, " | ")
end

local function resolveRadioBadge()
    local rds = PsychopatzCore and PsychopatzCore.RadioDeviceState or nil
    local p = currentPlayer()
    if not rds or not p or type(rds.FindActivePlayerDevice) ~= "function" then
        return nil, nil
    end
    local dev = rds.FindActivePlayerDevice(p)
    if not dev then
        return "RADIO: OFF", { r = 0.92, g = 0.36, b = 0.34 }
    end
    if type(rds.IsStationaryHam) == "function" and rds.IsStationaryHam(dev) then
        return "HAM: ON", { r = 0.22, g = 0.90, b = 1.00 }
    end
    if type(rds.GetActiveBaseRepeater) == "function" and rds.GetActiveBaseRepeater(p) ~= nil then
        return "HAM RELAY", { r = 0.22, g = 0.90, b = 1.00 }
    end
    return "RADIO: ON", { r = 0.32, g = 0.94, b = 0.56 }
end

I.normalizeTabCategory = normalizeTabCategory
I.compareCategories = compareCategories
I.tr = tr
I.nowMs = nowMs
I.currentPlayer = currentPlayer
I.readPersistedState = readPersistedState
I.savePersistedState = savePersistedState
I.resolvePortraitPanelClass = resolvePortraitPanelClass
I.resolveCategoryIconTexture = resolveCategoryIconTexture
I.focusPinOnMap = focusPinOnMap
I.buildSubtitleLine = buildSubtitleLine
I.resolveRadioBadge = resolveRadioBadge

return I
