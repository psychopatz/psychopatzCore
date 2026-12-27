-- Single self-registering animation registry shared across PsychopatzCore
-- portraits, ProjectHoomans live bodies / Puppet Opera, DynamicTrading, and
-- third-party animation packs.
--
-- Drop-in definition files call `Animations.Register(id, spec)` to register or
-- enrich portrait, live-body, and paired-choreography bindings without editing
-- central whitelists. Late subscribers (e.g. PNC_AnimationScenes) receive an
-- automatic replay of already-registered entries.
-- Kahlua2 / Lua 5.1 safe, zero adopter references.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = PsychopatzCore.Performance or {}

local Performance = PsychopatzCore.Performance
local Animations = Performance.Animations or {}
Performance.Animations = Animations

Animations.VERSION = 1
Animations._entries = Animations._entries or {}
Animations._aliases = Animations._aliases or {}
Animations._subscribers = Animations._subscribers or {}
Animations._subscriberOrder = Animations._subscriberOrder or {}

local function normalizeKey(value)
    local s = string.lower(tostring(value or ""))
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function copyShallow(src)
    if type(src) ~= "table" then return nil end
    local out = {}
    for k, v in pairs(src) do
        out[k] = v
    end
    return out
end

local function mergeTable(base, patch)
    if type(patch) ~= "table" then return base end
    local out = copyShallow(base) or {}
    for k, v in pairs(patch) do
        out[k] = v
    end
    return out
end

local function mergeAliases(existing, incoming)
    local seen = {}
    local out = {}
    if type(existing) == "table" then
        for i = 1, #existing do
            local a = normalizeKey(existing[i])
            if a ~= "" and not seen[a] then
                seen[a] = true
                out[#out + 1] = a
            end
        end
    end
    if type(incoming) == "table" then
        for i = 1, #incoming do
            local a = normalizeKey(incoming[i])
            if a ~= "" and not seen[a] then
                seen[a] = true
                out[#out + 1] = a
            end
        end
    end
    return out
end

local function notifySubscribers(entry)
    local order = Animations._subscriberOrder
    local subs = Animations._subscribers
    for i = 1, #order do
        local token = order[i]
        local cb = subs[token]
        if type(cb) == "function" then
            PC_Util.safeBoundary("Performance.Animations.Subscriber", cb, entry)
        end
    end
end

local function compareEntries(a, b)
    return tostring(a.id) < tostring(b.id)
end

-- Register or enrich an animation entry.
-- Re-registering an existing id merges `portrait`, `live`, `choreography`, and
-- `aliases` so adopter packs (e.g. ProjectHoomans) can attach live-body bump
-- bindings onto Core portrait expressions without duplicating entries.
function Animations.Register(id, spec)
    local key = normalizeKey(id)
    if key == "" or type(spec) ~= "table" then
        return false, "invalid_animation_spec"
    end
    local prev = Animations._entries[key]
    local entry = {
        id = key,
        kind = tostring(spec.kind or (prev and prev.kind) or "solo"),
        label = spec.label or (prev and prev.label) or key,
        description = spec.description or (prev and prev.description) or "",
        durationMs = tonumber(spec.durationMs) or (prev and prev.durationMs) or 2200,
        voiceEvent = spec.voiceEvent ~= nil and spec.voiceEvent or (prev and prev.voiceEvent),
        aliases = mergeAliases(prev and prev.aliases, spec.aliases),
        portrait = mergeTable(prev and prev.portrait, spec.portrait),
        live = mergeTable(prev and prev.live, spec.live),
        choreography = mergeTable(prev and prev.choreography, spec.choreography),
    }

    Animations._entries[key] = entry
    Animations._aliases[key] = key
    for i = 1, #entry.aliases do
        Animations._aliases[entry.aliases[i]] = key
    end
    if entry.portrait and entry.portrait.state then
        local ps = normalizeKey(entry.portrait.state)
        if ps ~= "" and Animations._aliases[ps] == nil then
            Animations._aliases[ps] = key
        end
    end

    notifySubscribers(entry)
    return true, entry
end

function Animations.Get(idOrAlias)
    local key = normalizeKey(idOrAlias)
    if key == "" then return nil end
    local direct = Animations._entries[key]
    if direct then return direct end
    local target = Animations._aliases[key]
    if target then return Animations._entries[target] end
    return nil
end

function Animations.ResolvePortrait(idOrAlias)
    local entry = Animations.Get(idOrAlias)
    if not entry or type(entry.portrait) ~= "table" then return nil end
    local state = entry.portrait.state
    if type(state) ~= "string" or state == "" then return nil end
    return {
        id = entry.id,
        state = state,
        weaponEmote = entry.portrait.weaponEmote,
        looped = entry.portrait.looped == true,
        durationMs = tonumber(entry.portrait.durationMs) or entry.durationMs or 2200,
    }
end

function Animations.ResolveLive(idOrAlias)
    local entry = Animations.Get(idOrAlias)
    if not entry or type(entry.live) ~= "table" then return nil end
    local bump = entry.live.bump
    local sceneId = entry.live.sceneId
    if (type(bump) ~= "string" or bump == "")
        and (type(sceneId) ~= "string" or sceneId == "")
    then
        return nil
    end
    return {
        id = entry.id,
        bump = bump,
        sceneId = sceneId,
        category = entry.live.category or "social",
        pool = entry.live.pool,
        weight = tonumber(entry.live.weight) or 1,
        priority = tonumber(entry.live.priority) or 15,
        blocking = entry.live.blocking == true,
        repeatMode = entry.live.repeatMode or "once",
        keepManagedUseless = entry.live.keepManagedUseless == true,
        portraitState = entry.portrait and entry.portrait.state or nil,
        durationMs = tonumber(entry.live.durationMs) or entry.durationMs or 2200,
        label = entry.label,
        description = entry.description,
    }
end

function Animations.ResolveChoreography(idOrAlias)
    local entry = Animations.Get(idOrAlias)
    if not entry or type(entry.choreography) ~= "table" then return nil end
    local event = entry.choreography.event
    if type(event) ~= "string" or event == "" then return nil end
    return {
        id = entry.id,
        event = event,
        requiresPhysicalContact = entry.choreography.requiresPhysicalContact ~= false,
        durationMs = tonumber(entry.choreography.durationMs) or entry.durationMs or 2600,
    }
end

function Animations.List(filter)
    filter = type(filter) == "table" and filter or nil
    local out = {}
    for _, entry in pairs(Animations._entries) do
        local keep = true
        if filter then
            if filter.kind and entry.kind ~= filter.kind then keep = false end
            if filter.hasPortrait and not (entry.portrait and entry.portrait.state) then keep = false end
            if filter.hasLive and not (entry.live and (entry.live.bump or entry.live.sceneId)) then keep = false end
            if filter.hasChoreography and not (entry.choreography and entry.choreography.event) then keep = false end
        end
        if keep then
            out[#out + 1] = entry
        end
    end
    PC_Util.sort(out, compareEntries)
    return out
end

function Animations.Subscribe(ownerToken, callback)
    if ownerToken == nil or type(callback) ~= "function" then
        return false, "invalid_subscriber"
    end
    if Animations._subscribers[ownerToken] == nil then
        Animations._subscriberOrder[#Animations._subscriberOrder + 1] = ownerToken
    end
    Animations._subscribers[ownerToken] = callback
    -- Replay existing entries deterministically so load order never matters.
    local existing = Animations.List()
    for i = 1, #existing do
        PC_Util.safeBoundary("Performance.Animations.Replay", callback, existing[i])
    end
    return true
end

function Animations.Unsubscribe(ownerToken)
    if Animations._subscribers[ownerToken] == nil then return false end
    Animations._subscribers[ownerToken] = nil
    local order = Animations._subscriberOrder
    for i = #order, 1, -1 do
        if order[i] == ownerToken then
            table.remove(order, i)
        end
    end
    return true
end

-- Auto-load built-in Core drop-in definitions so both PZ runtime and headless
-- Lua tests always observe the canonical Core portrait gestures & emotions.
require "PsychopatzCore/Definitions/Animations/CoreGestures"
require "PsychopatzCore/Definitions/Animations/CoreEmotions"

return Animations
