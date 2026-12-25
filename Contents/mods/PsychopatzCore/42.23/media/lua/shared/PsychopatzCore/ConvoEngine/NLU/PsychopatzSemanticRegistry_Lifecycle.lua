-- PsychopatzSemanticRegistry_Lifecycle: pattern registration and unregister/owner teardown.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Normalizer = Semantics.Normalizer
local Registry = Semantics.Registry
local Internal = Registry.Internal
local normalizeAlias = Registry.NormalizeAlias
local copyValue = Internal.CopyValue
local bumpRevision = Internal.BumpRevision
local removeAlias = Internal.RemoveAlias

function Registry.RegisterPattern(definition)
    if type(definition) ~= "table"
        or type(definition.id) ~= "string"
        or definition.id == ""
        or type(definition.match) ~= "table"
    then
        return false, "invalid_pattern"
    end

    local pattern = copyValue(definition)
    pattern.priority = tonumber(pattern.priority) or 0
    pattern.confidence = tonumber(pattern.confidence) or 0.70
    local isNew = Registry.Patterns[pattern.id] == nil
    Registry.Patterns[pattern.id] = pattern
    if isNew then
        Registry.PatternOrder[#Registry.PatternOrder + 1] = pattern.id
    end
    Registry._patternsDirty = true
    bumpRevision()
    return true, pattern
end

function Registry.UnregisterConcept(id)
    local existing = Registry.Concepts[id]
    if not existing then return false, "concept_not_found" end

    for _, oldAlias in ipairs(existing.aliases or {}) do
        removeAlias(oldAlias, id)
    end
    Registry.Concepts[id] = nil

    for surface, vf in pairs(Registry.VerbForms) do
        if vf.concept == id then
            Registry.VerbForms[surface] = nil
        end
    end

    bumpRevision()
    return true
end

function Registry.UnregisterSpeechAct(id)
    if not Registry.SpeechActs[id] then return false, "speech_act_not_found" end
    Registry.SpeechActs[id] = nil
    bumpRevision()
    return true
end

function Registry.UnregisterPattern(id)
    if not Registry.Patterns[id] then return false, "pattern_not_found" end
    Registry.Patterns[id] = nil

    local newOrder = {}
    for index = 1, #Registry.PatternOrder do
        local pid = Registry.PatternOrder[index]
        if pid ~= id then
            newOrder[#newOrder + 1] = pid
        end
    end
    Registry.PatternOrder = newOrder
    Registry._patternsDirty = true
    bumpRevision()
    return true
end

function Registry.UnregisterVerbForm(surface)
    local norm = Semantics.Normalizer or Normalizer
    surface = norm.NormalizePhrase(surface)
    if not Registry.VerbForms[surface] then return false, "verb_form_not_found" end
    Registry.VerbForms[surface] = nil
    bumpRevision()
    return true
end

function Registry.UnregisterByOwner(owner)
    owner = tostring(owner or "")
    if owner == "" then return false, "owner_required" end
    local removed = 0

    local conceptIDs = {}
    for cid in pairs(Registry.Concepts) do conceptIDs[#conceptIDs + 1] = cid end
    for _, cid in ipairs(conceptIDs) do
        local c = Registry.Concepts[cid]
        if c and tostring(c.owner or "") == owner then
            Registry.UnregisterConcept(cid)
            removed = removed + 1
        elseif c and type(c.aliasOwners) == "table" then
            local kept = {}
            local dropped = 0
            for _, a in ipairs(c.aliases or {}) do
                if tostring(c.aliasOwners[a] or "") == owner then
                    local function dropOwnedKey(key)
                        local entries = Registry.Aliases[key]
                        if type(entries) == "table" then
                            local retained = {}
                            for _, entry in ipairs(entries) do
                                if not (entry.id == cid and tostring(entry.owner or "") == owner) then
                                    retained[#retained + 1] = entry
                                end
                            end
                            Registry.Aliases[key] = #retained > 0 and retained or nil
                        end
                    end
                    dropOwnedKey(a)
                    local expanded = normalizeAlias(a)
                    if expanded ~= "" and expanded ~= a then
                        dropOwnedKey(expanded)
                    end
                    c.aliasOwners[a] = nil
                    dropped = dropped + 1
                else
                    kept[#kept + 1] = a
                end
            end
            if dropped > 0 then
                c.aliases = kept
                removed = removed + dropped
                bumpRevision()
            end
        end
    end

    local patternIDs = {}
    for pid, p in pairs(Registry.Patterns) do
        if type(p) == "table" and tostring(p.owner or "") == owner then
            patternIDs[#patternIDs + 1] = pid
        end
    end
    for _, pid in ipairs(patternIDs) do
        Registry.UnregisterPattern(pid)
        removed = removed + 1
    end

    local actIDs = {}
    for aid, a in pairs(Registry.SpeechActs) do
        if type(a) == "table" and tostring(a.owner or "") == owner then
            actIDs[#actIDs + 1] = aid
        end
    end
    for _, aid in ipairs(actIDs) do
        Registry.UnregisterSpeechAct(aid)
        removed = removed + 1
    end

    for surface, vf in pairs(Registry.VerbForms) do
        if type(vf) == "table" and tostring(vf.owner or "") == owner then
            Registry.VerbForms[surface] = nil
            removed = removed + 1
        end
    end

    return true, removed
end
