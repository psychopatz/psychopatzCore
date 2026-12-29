-- TopicRegistry_Shortcuts_Project: hub auto-hide, semanticKey dedup,
-- sorting, surface cap, and AuditShortcuts for TopicRegistry shortcuts.
-- Kahlua2-safe Lua 5.1 (PC_Util.sort with static comparator).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ConvoEngine = PsychopatzCore.ConvoEngine
local TopicRegistry = ConvoEngine.TopicRegistry
local Internal = TopicRegistry.Internal

local cleanString = Internal.CleanString
local normalizeSet = Internal.NormalizeSet

local META_LABEL_PATTERNS = {
    "^ask about ",
    "^ask if ",
    "^view ",
    "^open ",
    "^manage ",
    "^select ",
}

local function isFarewellRow(row)
    return row.isFarewell == true or row.band == "farewell" or row.close == true
end

local CHEERFUL_CHITCHAT_IDS = {
    ["question.whats_up"] = true, ["hub.whats_up"] = true, ["whats_up"] = true,
    ["hub.about_you"] = true, ["about_you"] = true, ["tell_joke"] = true,
    ["question.wellbeing"] = true, ["social.small_talk"] = true, ["i_hear_you"] = true,
}

local CHEERFUL_CHITCHAT_LABELS = {
    ["what's up?"] = true, ["whats up?"] = true, ["i hear you."] = true,
    ["how are you?"] = true, ["are you ok?"] = true, ["are you okay?"] = true,
    ["tell me a joke."] = true, ["tell me a joke"] = true, ["tell me about yourself."] = true,
}

local function resolveActiveGist(ctx)
    if type(ctx) ~= "table" then return nil end
    if type(ctx.gist) == "table" and ctx.gist.unresolvedOffense then return ctx.gist end
    local actorID = ctx.actorID or ctx.npcID or (type(ctx.actor) == "table" and (ctx.actor.actorID or ctx.actor.id))
    if not actorID then return nil end
    local mem = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.SessionMemory or nil
    if mem and type(mem.GetGist) == "function" then
        local g = mem.GetGist(actorID, ctx.targetKey or "player:local")
        if type(g) == "table" and g.unresolvedOffense then return g end
    end
    return nil
end

function TopicRegistry.HasUnresolvedGrievance(ctx)
    return resolveActiveGist(ctx) ~= nil
end

function TopicRegistry.IsCheerfulChitchatRow(row)
    if type(row) ~= "table" then return false end
    if isFarewellRow(row) or row.band == "urgent" then return false end
    local sk = string.upper(tostring(row.semanticKey or ""))
    if string.find(sk, "^REPAIR:") or string.find(sk, "^QUD:") or string.find(sk, "^HOOK:") then
        return false
    end
    local id = string.lower(tostring(row.id or row.topicID or ""))
    if CHEERFUL_CHITCHAT_IDS[id] then return true end
    local lbl = string.lower(tostring(row.label or row.text or ""))
    return CHEERFUL_CHITCHAT_LABELS[lbl] == true
end

local _kinRolesMod = nil
local function getKinRoles()
    if _kinRolesMod ~= nil then return _kinRolesMod or nil end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/EpistemicReference_KinRoles")
    _kinRolesMod = (ok and type(mod) == "table") and mod or false
    return _kinRolesMod or nil
end

function TopicRegistry.BuildGrievanceRepairChoices(ctx)
    local gist = resolveActiveGist(ctx)
    if not gist then return {} end
    local Apology = PsychopatzCore and PsychopatzCore.SocialApology or nil
    local offDef = (Apology and type(Apology.GetOffense) == "function")
        and Apology.GetOffense(gist.unresolvedOffense) or nil
    local apLabel = (offDef and offDef.label) or "Look, I crossed the line - I'm sorry."
    local apUtt = (offDef and offDef.utterance) or "Look, what I said was out of line - I'm sorry."
    if gist.unresolvedOffense == "profanity" then
        apLabel = "Sorry about my mouth earlier."
    end
    local backOffLabel = "Alright, I'll back off."
    local backOffUtt = "Alright, I'll back off and give you space."

    -- Bond-personalized 1st-person repair chips ("I'm sorry, Mom - I shouldn't have talked to you like that.").
    local kr = getKinRoles()
    local kinVoc = (kr and type(kr.ResolvePlayerVocativeForSpeaker) == "function")
        and kr.ResolvePlayerVocativeForSpeaker(ctx, ctx and (ctx.speakerActor or ctx.npcRecord or ctx.actor)) or nil
    if type(kinVoc) == "string" and kinVoc ~= "" then
        if gist.unresolvedOffense == "threat" then
            apLabel = "I'm sorry, " .. kinVoc .. " - I never should've threatened you."
            apUtt = apLabel
        else
            apLabel = "I'm sorry, " .. kinVoc .. " - I shouldn't have talked to you like that."
            apUtt = apLabel
        end
        backOffLabel = "Give me a minute to cool off, " .. kinVoc .. "."
        backOffUtt = "Give me a minute to cool off, " .. kinVoc .. " - I'll back off."
    end
    local apTopic = "apology_" .. tostring(gist.unresolvedOffense or "general")
    local rows = {
        {
            id = "repair.apologize_specific",
            label = apLabel,
            text = apLabel,
            utterance = apUtt,
            band = "urgent",
            salience = 98,
            variant = "warning",
            semanticKey = "REPAIR:APOLOGIZE",
            intent = "APOLOGIZE",
            speechAct = "APOLOGIZE",
            topic = apTopic,
            semanticFrame = { intent = "APOLOGIZE", speechAct = "APOLOGIZE", topic = apTopic },
        },
        {
            id = "repair.back_off",
            label = backOffLabel,
            text = backOffLabel,
            utterance = backOffUtt,
            band = "urgent",
            salience = 95,
            variant = "quiet",
            semanticKey = "REPAIR:BACK_OFF",
            intent = "DEESCALATE",
            speechAct = "DEESCALATE",
            topic = "deescalate",
            subject = "CONFLICT_REPAIR",
            semanticFrame = { intent = "DEESCALATE", speechAct = "DEESCALATE", topic = "deescalate", subject = "CONFLICT_REPAIR" },
        },
    }
    local ch = string.lower(tostring(ctx and (ctx.channel or ctx.channelMedium) or "in_person"))
    if gist.offenseSeverity == "severe" and ch ~= "radio" then
        rows[#rows + 1] = {
            id = "repair.peace_offering",
            label = "Let me make it up to you.",
            text = "Let me make it up to you.",
            utterance = "Let me make it up to you - I've got something you can use.",
            band = "urgent",
            salience = 92,
            variant = "primary",
            semanticKey = "REPAIR:PEACE_OFFERING",
            intent = "OFFER",
            speechAct = "OFFER",
            action = "GIFT",
            topic = "peace_offering",
            subject = "PEACE_OFFERING",
            semanticFrame = { intent = "OFFER", speechAct = "OFFER", action = "GIFT", topic = "peace_offering", subject = "PEACE_OFFERING" },
        }
    end
    return rows
end

TopicRegistry.RegisterShortcutProvider("core.grievance_repair", {
    owner = "PsychopatzCore",
    priority = 98,
    surfaces = { "root", "inline", "radio" },
    matches = function(ctx)
        return TopicRegistry.HasUnresolvedGrievance(ctx)
    end,
    collect = function(ctx)
        return TopicRegistry.BuildGrievanceRepairChoices(ctx)
    end,
})

local function bandRank(row)
    if isFarewellRow(row) then return 999 end
    local bands = TopicRegistry.BAND_ORDER or {}
    return bands[row.band] or 25
end

local function compareProjectedShortcuts(a, b)
    local fa = isFarewellRow(a) and 1 or 0
    local fb = isFarewellRow(b) and 1 or 0
    if fa ~= fb then return fa < fb end
    local ba = bandRank(a)
    local bb = bandRank(b)
    if ba ~= bb then return ba < bb end
    local sa = tonumber(a.salience) or 50
    local sb = tonumber(b.salience) or 50
    if sa ~= sb then return sa > sb end
    local oa = tonumber(a.order) or 50
    local ob = tonumber(b.order) or 50
    if oa ~= ob then return oa < ob end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function rowMatchesHub(row, activeHub, flattenHubs)
    local p = cleanString(row.parentHub)
    if flattenHubs then
        if row.opensHub and row.autoHideWhenEmpty ~= false and not row.isBack then
            return false
        end
        return true
    end
    if activeHub then
        return p == activeHub
    end
    return p == nil
end

function TopicRegistry.ProjectShortcuts(ctx, opts)
    ctx = type(ctx) == "table" and ctx or {}
    opts = type(opts) == "table" and opts or {}
    local surface = cleanString(opts.surface) or "root"
    if not TopicRegistry.VALID_SURFACES[surface] then surface = "root" end
    local activeHub = cleanString(opts.activeHub)
    local flattenHubs = (surface == "inline" or surface == "radio")
    local maxChoices = tonumber(opts.maxChoices) or (flattenHubs and 6 or 99)
    local ownerSet = normalizeSet(opts.owners)

    local collectAllVisible = Internal.CollectAllVisibleShortcuts
    local all = type(collectAllVisible) == "function"
        and collectAllVisible(ctx, opts, surface, ownerSet)
        or {}

    local childCountByHub = {}
    for i = 1, #all do
        local p = cleanString(all[i].parentHub)
        if p then
            childCountByHub[p] = (childCountByHub[p] or 0) + 1
        end
    end

    local autoExited, hubEmpty = false, false
    if activeHub and not flattenHubs and (childCountByHub[activeHub] or 0) == 0 then
        autoExited = true
        hubEmpty = true
        activeHub = nil
    end

    local hasGrievance = TopicRegistry.HasUnresolvedGrievance(ctx)
    local filtered = {}
    for i = 1, #all do
        local row = all[i]
        local hideEmptyHub = (not flattenHubs) and row.opensHub and row.autoHideWhenEmpty ~= false
            and (childCountByHub[row.opensHub] or 0) == 0
        local hideCheerful = hasGrievance and TopicRegistry.IsCheerfulChitchatRow(row)
        if not hideEmptyHub and not hideCheerful and rowMatchesHub(row, activeHub, flattenHubs) then
            filtered[#filtered + 1] = row
        end
    end

    PC_Util.sort(filtered, compareProjectedShortcuts)

    local deduped = {}
    local seenSem = {}
    for i = 1, #filtered do
        local row = filtered[i]
        local sk = cleanString(row.semanticKey)
        if sk then
            if not seenSem[sk] then
                seenSem[sk] = true
                deduped[#deduped + 1] = row
            end
        else
            deduped[#deduped + 1] = row
        end
    end

    local totalBeforeCap = #deduped
    if #deduped > maxChoices then
        local capped = {}
        local farewell = nil
        local limit = maxChoices
        for i = #deduped, 1, -1 do
            if isFarewellRow(deduped[i]) then
                farewell = deduped[i]
                limit = math.max(1, maxChoices - 1)
                break
            end
        end
        for i = 1, #deduped do
            if #capped >= limit then break end
            if not isFarewellRow(deduped[i]) then
                capped[#capped + 1] = deduped[i]
            end
        end
        if farewell then capped[#capped + 1] = farewell end
        deduped = capped
    end

    return deduped, {
        surface = surface,
        activeHub = activeHub,
        autoExited = autoExited,
        hubEmpty = hubEmpty,
        totalBeforeCap = totalBeforeCap,
    }
end

function TopicRegistry.AuditShortcuts(options)
    options = type(options) == "table" and options or {}
    local issues = {}
    local semBuckets = {}
    for id, rec in pairs(TopicRegistry.Topics) do
        local c = rec.choice
        if type(c) == "table" then
            if c.variant and not TopicRegistry.VALID_VARIANTS[c.variant] and c.variant ~= "chip" then
                issues[#issues + 1] = { severity = "error", kind = "invalid_variant", id = id, detail = tostring(c.variant) }
            end
            if rec.surfaces then
                for s in pairs(rec.surfaces) do
                    if not TopicRegistry.VALID_SURFACES[s] then
                        issues[#issues + 1] = { severity = "error", kind = "invalid_surface", id = id, detail = tostring(s) }
                    end
                end
            end
            local lbl = string.lower(tostring(c.label or c.text or ""))
            for pi = 1, #META_LABEL_PATTERNS do
                if string.find(lbl, META_LABEL_PATTERNS[pi]) ~= nil then
                    issues[#issues + 1] = { severity = "warning", kind = "meta_label_3p", id = id, detail = lbl }
                    break
                end
            end
            if rec.semanticKey then
                local bucket = tostring(rec.owner) .. "|" .. tostring(rec.parentHub or "root") .. "|" .. tostring(rec.semanticKey)
                if semBuckets[bucket] then
                    issues[#issues + 1] = {
                        severity = "error",
                        kind = "duplicate_semantic_key",
                        id = id,
                        detail = "collides with " .. tostring(semBuckets[bucket]) .. " key=" .. rec.semanticKey,
                    }
                else
                    semBuckets[bucket] = id
                end
            end
        end
    end
    local errs = 0
    for i = 1, #issues do
        if issues[i].severity == "error" then errs = errs + 1 end
    end
    return { ok = errs == 0, errorCount = errs, warningCount = #issues - errs, issues = issues }
end

return TopicRegistry
