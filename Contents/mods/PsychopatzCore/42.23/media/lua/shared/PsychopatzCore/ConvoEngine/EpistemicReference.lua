-- ConvoEngine: hand-written
-- Knowledge-gated actor name & Option A pronoun token builder owned by PsychopatzCore.
-- Prevents epistemic name bleed across ProjectHoomans NPCs and DynamicTrading traders.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Pronouns = require "PsychopatzCore/ConvoEngine/Pronouns"

local Ref = PsychopatzCore.ConvoEngine.EpistemicReference or {}
PsychopatzCore.ConvoEngine.EpistemicReference = Ref

Ref.VERSION = 1
Ref._providers = Ref._providers or {}

local PLACEHOLDER_NAMES = {
    ["STRANGER"] = true,
    ["UNKNOWN"] = true,
    ["UNKNOWN SURVIVOR"] = true,
    ["UNKNOWN NPC"] = true,
    ["SURVIVOR"] = true,
}

function Ref.RegisterKnowsNameProvider(id, fn)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Ref._providers[id] = fn
    return true
end

function Ref.FirstTokenName(raw)
    if raw == nil then return nil end
    local s = string.gsub(tostring(raw), "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    if s == "" or PLACEHOLDER_NAMES[string.upper(s)] then return nil end
    local first = string.match(s, "^(%S+)")
    if not first or PLACEHOLDER_NAMES[string.upper(first)] then return nil end
    return first
end

function Ref.KnowsName(observer, target)
    if not observer or not target then return false end
    if observer == target then return true end
    if type(observer) == "table" and type(target) == "table"
        and observer.id ~= nil and tostring(observer.id) == tostring(target.id)
    then
        return true
    end
    for _, fn in pairs(Ref._providers) do
        local ok, known = pcall(fn, observer, target)
        if ok and known == true then return true end
    end
    if type(observer) == "table" and type(target) == "table" and target.id ~= nil then
        local tid = tostring(target.id)
        if type(observer.knownActors) == "table" and observer.knownActors[tid] == true then
            return true
        end
        local rels = type(observer.relationships) == "table" and observer.relationships or nil
        local rel = rels and rels[tid] or nil
        if type(rel) == "table" and rel.knowsName == true then
            return true
        end
    end
    return false
end

function Ref.NameFor(observer, target, opts)
    opts = type(opts) == "table" and opts or {}
    if Ref.KnowsName(observer, target) then
        local raw = type(target) == "table" and (target.name or target.displayName or target.fullName) or nil
        local clean = Ref.FirstTokenName(raw)
        if clean then return clean, true end
    end
    if opts.role == "reference" then
        return tostring(opts.unknownReference or "stranger"), false
    end
    return tostring(opts.unknownAddress or "friend"), false
end

function Ref.BuildTokens(observer, target, prefix, opts)
    opts = type(opts) == "table" and opts or {}
    prefix = tostring(prefix or "target")
    local name, known = Ref.NameFor(observer, target, opts)
    local p = Pronouns.Build(target, opts)
    local gender = (p.he_she == "she" and "female") or (p.he_she == "he" and "male") or "neutral"
    return {
        [prefix .. ".name"] = name,
        [prefix .. ".known"] = known and "true" or "false",
        [prefix .. ".he_she"] = p.he_she,
        [prefix .. ".him_her"] = p.him_her,
        [prefix .. ".his_her"] = p.his_her,
        [prefix .. ".his_hers"] = p.his_hers,
        [prefix .. ".himself_herself"] = p.himself_herself,
        [prefix .. ".is_are"] = p.is_are,
        [prefix .. ".was_were"] = p.was_were,
        [prefix .. ".gender"] = gender,
    }, known
end

return Ref
