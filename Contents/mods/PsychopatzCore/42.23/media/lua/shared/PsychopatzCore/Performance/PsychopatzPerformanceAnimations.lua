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
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}

local Performance = PsychopatzCore.Performance
local Animations = Performance.Animations or {}
Performance.Animations = Animations

Animations.VERSION = 2
Animations.MAX_ACTORS = 64
Animations.HISTORY_SIZE = 2
Animations._entries = Animations._entries or {}
Animations._aliases = Animations._aliases or {}
Animations._pools = Animations._pools or {}
Animations._actorHistory = Animations._actorHistory or {}
Animations._actorHistoryOrder = Animations._actorHistoryOrder or {}
Animations._pickCounter = Animations._pickCounter or 0
Animations._subscribers = Animations._subscribers or {}
Animations._subscriberOrder = Animations._subscriberOrder or {}

local VALID_INTENSITIES = {
    mild = true,
    moderate = true,
    strong = true,
}

local ADJACENT_INTENSITIES = {
    mild = { moderate = true },
    moderate = { mild = true, strong = true },
    strong = { moderate = true },
}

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

local function compareStrings(a, b)
    return tostring(a) < tostring(b)
end

local function normalizeIntensity(value)
    local low = normalizeKey(value)
    if VALID_INTENSITIES[low] then return low end
    return nil
end

local function mergeTags(existing, incoming)
    local seen = {}
    local out = {}
    if type(existing) == "table" then
        for i = 1, #existing do
            local t = normalizeKey(existing[i])
            if t ~= "" and not seen[t] then
                seen[t] = true
                out[#out + 1] = t
            end
        end
    end
    if type(incoming) == "table" then
        for i = 1, #incoming do
            local t = normalizeKey(incoming[i])
            if t ~= "" and not seen[t] then
                seen[t] = true
                out[#out + 1] = t
            end
        end
    end
    return out
end

local function removeFromPool(poolID, entryID)
    if not poolID or poolID == "" then return end
    local pool = Animations._pools[poolID]
    if type(pool) ~= "table" then return end
    for i = #pool, 1, -1 do
        if pool[i] == entryID then
            table.remove(pool, i)
        end
    end
    if #pool == 0 then
        Animations._pools[poolID] = nil
    end
end

local function addToPool(poolID, entryID)
    if not poolID or poolID == "" then return end
    local pool = Animations._pools[poolID]
    if type(pool) ~= "table" then
        pool = {}
        Animations._pools[poolID] = pool
    end
    for i = 1, #pool do
        if pool[i] == entryID then return end
    end
    pool[#pool + 1] = entryID
    PC_Util.sort(pool, compareStrings)
end

local function recordActorHistory(actorKey, entryID)
    if actorKey == "" or entryID == "" then return end
    local hist = Animations._actorHistory[actorKey]
    if type(hist) ~= "table" then
        hist = {}
        Animations._actorHistory[actorKey] = hist
    end
    hist[#hist + 1] = entryID
    while #hist > Animations.HISTORY_SIZE do
        table.remove(hist, 1)
    end
    local order = Animations._actorHistoryOrder
    for i = 1, #order do
        if order[i] == actorKey then
            table.remove(order, i)
            break
        end
    end
    order[#order + 1] = actorKey
    while #order > Animations.MAX_ACTORS do
        local evict = table.remove(order, 1)
        if evict then Animations._actorHistory[evict] = nil end
    end
end

local function isInHistory(hist, entryID)
    if type(hist) ~= "table" then return false end
    for i = 1, #hist do
        if hist[i] == entryID then return true end
    end
    return false
end

local function hashSeed(str)
    local h = 5381
    for i = 1, #str do
        h = (h * 33 + string.byte(str, i)) % 2147483647
    end
    return h
end

local function chooseWeighted(list, seedStr)
    if #list == 0 then return nil end
    if #list == 1 then return list[1] end
    local total = 0
    for i = 1, #list do
        total = total + math.max(0.01, tonumber(list[i].weight) or 1)
    end
    local roll = 0
    if seedStr and seedStr ~= "" then
        roll = (hashSeed(seedStr) % 10000) / 10000.0 * total
    elseif ZombRand then
        roll = (ZombRand(10000) / 10000.0) * total
    else
        Animations._pickCounter = (Animations._pickCounter or 0) + 1
        roll = ((Animations._pickCounter * 2654435761) % 10000) / 10000.0 * total
    end
    local acc = 0
    for i = 1, #list do
        acc = acc + math.max(0.01, tonumber(list[i].weight) or 1)
        if roll <= acc then
            return list[i]
        end
    end
    return list[#list]
end

local function resolvePoolKey(poolID)
    local key = normalizeKey(poolID)
    if key == "" then return nil end
    if Animations._pools[key] and #Animations._pools[key] > 0 then
        return key
    end
    local emoKey = "emotion." .. key
    if Animations._pools[emoKey] and #Animations._pools[emoKey] > 0 then
        return emoKey
    end
    return nil
end

function Animations.ResetHistory()
    Animations._actorHistory = {}
    Animations._actorHistoryOrder = {}
    Animations._pickCounter = 0
end

-- Register or enrich an animation entry.
-- Re-registering an existing id merges `portrait`, `live`, `choreography`,
-- `aliases`, `pool`, `intensity`, `weight`, and `tags` so adopter packs
-- (e.g. ProjectHoomans) can attach live-body bump bindings onto Core portrait
-- expressions without duplicating entries.
function Animations.Register(id, spec)
    local key = normalizeKey(id)
    if key == "" or type(spec) ~= "table" then
        return false, "invalid_animation_spec"
    end
    local prev = Animations._entries[key]
    local prevPool = prev and prev.pool or nil
    local nextPool = spec.pool ~= nil and normalizeKey(spec.pool) or prevPool
    if nextPool == "" then nextPool = nil end
    local nextIntensity = spec.intensity ~= nil and normalizeIntensity(spec.intensity) or (prev and prev.intensity)
    local nextWeight = spec.weight ~= nil and (tonumber(spec.weight) or 1) or (prev and prev.weight) or 1

    local entry = {
        id = key,
        kind = tostring(spec.kind or (prev and prev.kind) or "solo"),
        label = spec.label or (prev and prev.label) or key,
        description = spec.description or (prev and prev.description) or "",
        durationMs = tonumber(spec.durationMs) or (prev and prev.durationMs) or 2200,
        voiceEvent = spec.voiceEvent ~= nil and spec.voiceEvent or (prev and prev.voiceEvent),
        pool = nextPool,
        intensity = nextIntensity,
        weight = nextWeight,
        tags = mergeTags(prev and prev.tags, spec.tags),
        aliases = mergeAliases(prev and prev.aliases, spec.aliases),
        portrait = mergeTable(prev and prev.portrait, spec.portrait),
        live = mergeTable(prev and prev.live, spec.live),
        player = mergeTable(prev and prev.player, spec.player),
        choreography = mergeTable(prev and prev.choreography, spec.choreography),
        facial = mergeTable(prev and prev.facial, spec.facial),
    }

    if prevPool and prevPool ~= nextPool then
        removeFromPool(prevPool, key)
    end
    if nextPool then
        addToPool(nextPool, key)
    end

    Animations._entries[key] = entry
    Animations._aliases[key] = key
    for i = 1, #entry.aliases do
        local alias = entry.aliases[i]
        local owner = Animations._aliases[alias]
        if owner == nil or owner == key or Animations._entries[owner] == nil then
            Animations._aliases[alias] = key
        end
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

function Animations.GetPool(poolID)
    local pKey = resolvePoolKey(poolID)
    if not pKey then return {} end
    local ids = Animations._pools[pKey] or {}
    local out = {}
    for i = 1, #ids do
        local e = Animations._entries[ids[i]]
        if e then out[#out + 1] = e end
    end
    return out
end

-- Pick a non-repeating variant from a registered pool (e.g. "emotion.angry" or "angry").
-- opts = { actorID, intensity = "mild"|"moderate"|"strong", requirePortrait, requireLive, seed }
function Animations.PickVariant(poolID, opts)
    opts = type(opts) == "table" and opts or {}
    local pKey = resolvePoolKey(poolID)
    if not pKey then return nil end

    local ids = Animations._pools[pKey] or {}
    local candidates = {}
    for i = 1, #ids do
        local entry = Animations._entries[ids[i]]
        if entry then
            local okPortrait = (opts.requirePortrait ~= true)
                or (type(entry.portrait) == "table" and type(entry.portrait.state) == "string" and entry.portrait.state ~= "")
            local okLive = (opts.requireLive ~= true)
                or (type(entry.live) == "table" and ((type(entry.live.bump) == "string" and entry.live.bump ~= "")
                    or (type(entry.live.sceneId) == "string" and entry.live.sceneId ~= "")))
            local okPlayer = (opts.requirePlayer ~= true)
                or (type(entry.player) == "table" and type(entry.player.style) == "string" and entry.player.style ~= "")
            if okPortrait and okLive and okPlayer then
                candidates[#candidates + 1] = entry
            end
        end
    end
    if #candidates == 0 then return nil end

    local actorKey = normalizeKey(opts.actorID or opts.actorId or "")
    local hist = actorKey ~= "" and Animations._actorHistory[actorKey] or nil
    local wantInt = normalizeIntensity(opts.intensity)
    local adjMap = wantInt and ADJACENT_INTENSITIES[wantInt] or nil

    local tierExactFresh = {}
    local tierAdjFresh = {}
    local tierAnyFresh = {}
    local tierNotLast = {}
    local lastPlayed = (type(hist) == "table" and #hist > 0) and hist[#hist] or nil

    for i = 1, #candidates do
        local c = candidates[i]
        local fresh = not isInHistory(hist, c.id)
        if fresh then
            tierAnyFresh[#tierAnyFresh + 1] = c
            if wantInt then
                if c.intensity == wantInt then
                    tierExactFresh[#tierExactFresh + 1] = c
                elseif adjMap and c.intensity and adjMap[c.intensity] then
                    tierAdjFresh[#tierAdjFresh + 1] = c
                end
            end
        end
        if lastPlayed == nil or c.id ~= lastPlayed then
            tierNotLast[#tierNotLast + 1] = c
        end
    end

    local chosenList
    if wantInt and #tierExactFresh > 0 then
        chosenList = tierExactFresh
    elseif wantInt and #tierAdjFresh > 0 then
        chosenList = tierAdjFresh
    elseif #tierAnyFresh > 0 then
        chosenList = tierAnyFresh
    elseif #tierNotLast > 0 then
        chosenList = tierNotLast
    else
        chosenList = candidates
    end

    local seedStr = nil
    if opts.seed ~= nil then
        seedStr = tostring(opts.seed) .. "|" .. actorKey .. "|" .. pKey
    end
    local picked = chooseWeighted(chosenList, seedStr)
    if picked and actorKey ~= "" then
        recordActorHistory(actorKey, picked.id)
    end
    return picked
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

function Animations.ResolvePlayer(idOrAlias, opts)
    local entry = Animations.Get(idOrAlias)
    if not entry then
        local pickOpts = copyShallow(opts) or {}
        pickOpts.requirePlayer = true
        entry = Animations.PickVariant(idOrAlias, pickOpts)
    end
    if not entry or type(entry.player) ~= "table" then return nil end
    local style = entry.player.style
    if type(style) ~= "string" or style == "" then return nil end
    return {
        id = entry.id,
        style = style,
        role = entry.player.role or "Solo",
        phase = entry.player.phase or "play",
        durationMs = tonumber(entry.player.durationMs) or entry.durationMs or 2200,
        voiceEvent = entry.voiceEvent,
        pool = entry.pool,
        intensity = entry.intensity,
    }
end

function Animations.ResolvePortrait(idOrAlias, opts)
    local entry = Animations.Get(idOrAlias)
    if not entry then
        local pickOpts = copyShallow(opts) or {}
        pickOpts.requirePortrait = true
        entry = Animations.PickVariant(idOrAlias, pickOpts)
    end
    if not entry or type(entry.portrait) ~= "table" then return nil end
    local state = entry.portrait.state
    if type(state) ~= "string" or state == "" then return nil end
    return {
        id = entry.id,
        state = state,
        weaponEmote = entry.portrait.weaponEmote,
        looped = entry.portrait.looped == true,
        durationMs = tonumber(entry.portrait.durationMs) or entry.durationMs or 2200,
        pool = entry.pool,
        intensity = entry.intensity,
        facial = entry.facial,
    }
end

function Animations.ResolveLive(idOrAlias, opts)
    local entry = Animations.Get(idOrAlias)
    if not entry then
        local pickOpts = copyShallow(opts) or {}
        pickOpts.requireLive = true
        entry = Animations.PickVariant(idOrAlias, pickOpts)
    end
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
        facial = entry.facial,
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

if Events and Events.OnResetLua then
    Events.OnResetLua.Add(Animations.ResetHistory)
end
if Events and Events.OnMainMenuEnter then
    Events.OnMainMenuEnter.Add(Animations.ResetHistory)
end

return Animations
