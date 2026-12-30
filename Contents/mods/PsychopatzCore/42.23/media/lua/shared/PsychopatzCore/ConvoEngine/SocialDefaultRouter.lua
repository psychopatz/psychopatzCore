-- Declarative Core default router for everyday/human-lexicon social intents.
-- Maps (intent, subject/topic/speechAct) -> { poolID, branch } so adopters
-- (ProjectHoomans, DynamicTrading) resolve Core social intents automatically
-- without duplicating per-intent if/elseif chains.
-- Kahlua2-safe Lua 5.1; pure data table, zero OnTick polling, zero closures.

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Router = PsychopatzCore.ConvoEngine.SocialDefaultRouter or {}
PsychopatzCore.ConvoEngine.SocialDefaultRouter = Router

Router.VERSION = 1

local ROUTE_REGISTRY = PC_Registry.New("ConvoEngine.SocialDefaultRoutes", {
    keyField = "key",
    ownerField = "owner",
    priorityField = "priority",
    defaultPriority = 50,
})
Router._registry = ROUTE_REGISTRY

function Router.RegisterRoute(key, spec)
    if type(key) ~= "string" or key == "" or type(spec) ~= "table" then return false end
    if type(spec.poolID) ~= "string" or spec.poolID == "" then return false end
    return ROUTE_REGISTRY:Register(key, {
        key = key,
        poolID = spec.poolID,
        branch = spec.branch or "SOCIAL_ACKNOWLEDGED",
        owner = spec.owner or "PsychopatzCore",
        priority = tonumber(spec.priority) or 50,
    }, {
        owner = spec.owner or "PsychopatzCore",
        priority = tonumber(spec.priority) or 50,
    })
end

function Router.UnregisterRoute(key)
    if type(key) ~= "string" or key == "" then return false end
    return ROUTE_REGISTRY:Unregister(key)
end

-- Canonical routes keyed by exact compound keys ("INTENT:SUBJECT", "ACT:SPEECHACT", "INTENT").
local BUILTIN_ROUTES = {
    -- Empathy / Comfort
    ["COMFORT:EMPATHY"]         = { poolID = "core.social.empathy",        branch = "SOCIAL_EMPATHY" },
    ["COMFORT"]                 = { poolID = "core.social.empathy",        branch = "SOCIAL_EMPATHY" },
    -- Humor / Jokes
    ["JOKE:HUMOR"]              = { poolID = "core.social.humor",          branch = "SOCIAL_HUMOR" },
    ["JOKE"]                    = { poolID = "core.social.humor",          branch = "SOCIAL_HUMOR" },
    -- Planning & Advice
    ["QUESTION:PLANNING"]       = { poolID = "core.social.planning",       branch = "SOCIAL_PLANNING" },
    ["QUESTION:ADVICE"]         = { poolID = "core.social.planning",       branch = "SOCIAL_PLANNING" },
    -- Knox world events & threats
    ["QUESTION:WORLD_EVENT"]    = { poolID = "core.social.world_event",    branch = "SOCIAL_WORLD_EVENT" },
    ["QUESTION:THREAT"]         = { poolID = "core.social.world_event",    branch = "SOCIAL_WORLD_EVENT" },
    -- Backstory & family
    ["QUESTION:BACKSTORY"]      = { poolID = "core.social.backstory",      branch = "SOCIAL_BACKSTORY" },
    ["QUESTION:FAMILY"]         = { poolID = "core.social.backstory",      branch = "SOCIAL_BACKSTORY" },
    -- Wellbeing check-in
    ["QUESTION:WELLBEING"]      = { poolID = "core.social.wellbeing",      branch = "SOCIAL_WELLBEING" },
    -- Discourse repair ("never mind", "forget it", "change the subject")
    ["INFORM:REPAIR"]           = { poolID = "core.social.repair",         branch = "SOCIAL_REPAIR" },
    ["ACT:DISCOURSE_REPAIR"]    = { poolID = "core.social.repair",         branch = "SOCIAL_REPAIR" },
    ["ACT:REPAIR"]              = { poolID = "core.social.repair",         branch = "SOCIAL_REPAIR" },
    -- Role inquiries ("who leads this place?", "where's the doc?", "where's the trader?")
    ["QUESTION:ROLE_INQUIRY"]   = { poolID = "core.social.role_inquiry",   branch = "SOCIAL_ROLE_INQUIRY" },
    ["QUESTION:LEADER"]         = { poolID = "core.social.role_inquiry",   branch = "SOCIAL_ROLE_INQUIRY" },
    ["QUESTION:MEDIC"]          = { poolID = "core.social.role_inquiry",   branch = "SOCIAL_ROLE_INQUIRY" },
    ["QUESTION:TRADER"]         = { poolID = "core.social.role_inquiry",   branch = "SOCIAL_ROLE_INQUIRY" },
    ["QUESTION:GUARDS"]         = { poolID = "core.social.role_inquiry",   branch = "SOCIAL_ROLE_INQUIRY" },
    -- Emotion / state sharing ("i'm burnt out", "feeling paranoid", "i'm freaking out")
    ["INFORM:EMOTION_STATE"]    = { poolID = "core.social.emotion_state",  branch = "SOCIAL_EMOTION_STATE" },
    ["INFORM:FATIGUE"]          = { poolID = "core.social.emotion_state",  branch = "SOCIAL_EMOTION_STATE" },
    ["INFORM:FOOD"]             = { poolID = "core.social.emotion_state",  branch = "SOCIAL_EMOTION_STATE" },
    ["INFORM:FEAR"]             = { poolID = "core.social.emotion_state",  branch = "SOCIAL_EMOTION_STATE" },
    -- K2 Survival lore, promises, combat praise & danger warnings
    ["QUESTION:SURVIVAL_DURATION"] = { poolID = "core.social.survival_duration", branch = "SOCIAL_SURVIVAL_LORE" },
    ["QUESTION:OTHER_SURVIVORS"]   = { poolID = "core.social.other_survivors",   branch = "SOCIAL_SURVIVAL_LORE" },
    ["QUESTION:TOWN_HISTORY"]      = { poolID = "core.social.town_history",      branch = "SOCIAL_SURVIVAL_LORE" },
    ["QUESTION:SEASON_OUTLOOK"]    = { poolID = "core.social.season_outlook",    branch = "SOCIAL_SURVIVAL_LORE" },
    ["INFORM:PROMISE_HELP"]        = { poolID = "core.social.promise_help",      branch = "SOCIAL_PROMISE_HELP" },
    ["COMPLIMENT:PRAISE_COMBAT"]   = { poolID = "core.social.praise_combat",     branch = "SOCIAL_PRAISE_COMBAT" },
    ["INFORM:WARN_DANGER"]         = { poolID = "core.social.warn_danger",       branch = "SOCIAL_WARN_DANGER" },
    -- K6-2 Distilled Affective Fallback & Survival Affordances
    ["AFFECT:GRIEF"]            = { poolID = "core.social.affect.grief",     branch = "AFFECTIVE_FALLBACK" },
    ["AFFECT:FEAR"]             = { poolID = "core.social.affect.fear",      branch = "AFFECTIVE_FALLBACK" },
    ["AFFECT:ANGER"]            = { poolID = "core.social.affect.anger",     branch = "AFFECTIVE_FALLBACK" },
    ["AFFECT:GRATITUDE"]        = { poolID = "core.social.affect.gratitude", branch = "AFFECTIVE_FALLBACK" },
    ["AFFECT:WARMTH"]           = { poolID = "core.social.affect.warmth",    branch = "AFFECTIVE_FALLBACK" },
    ["AFFECT:RELIEF"]           = { poolID = "core.social.affect.relief",    branch = "AFFECTIVE_FALLBACK" },
    ["AFFECT:DESPAIR"]          = { poolID = "core.social.affect.despair",   branch = "AFFECTIVE_FALLBACK" },
    ["AFFECT:DEFIANCE"]         = { poolID = "core.social.affect.defiance",  branch = "AFFECTIVE_FALLBACK" },
    ["SURVIVAL_AFFORDANCE"]     = { poolID = "core.social.survival_affordance", branch = "SURVIVAL_AFFORDANCE" },
    -- E5 Closed 5-Act Conflict-Repair Loop
    ["DEESCALATE"]              = { poolID = "social.act.deescalate",        branch = "DEESCALATE_REQUESTED" },
    ["ACT:DEESCALATE"]          = { poolID = "social.act.deescalate",        branch = "DEESCALATE_REQUESTED" },
    ["WHY_MAD"]                 = { poolID = "social.act.why_mad",           branch = "GRIEVANCE_WHY_MAD" },
    ["QUESTION:WHY_MAD"]        = { poolID = "social.act.why_mad",           branch = "GRIEVANCE_WHY_MAD" },
    ["QUESTION:GRIEVANCE_REASON"] = { poolID = "social.act.why_mad",         branch = "GRIEVANCE_WHY_MAD" },
    ["HOW_TO_FIX"]              = { poolID = "social.act.how_to_fix",        branch = "GRIEVANCE_HOW_TO_FIX" },
    ["QUESTION:HOW_TO_FIX"]     = { poolID = "social.act.how_to_fix",        branch = "GRIEVANCE_HOW_TO_FIX" },
    ["QUESTION:GRIEVANCE_REMEDY"] = { poolID = "social.act.how_to_fix",      branch = "GRIEVANCE_HOW_TO_FIX" },
    ["PEACE_OFFERING"]          = { poolID = "social.act.peace_offering",    branch = "GIFT_SELECTION_REQUIRED" },
    ["OFFER:PEACE_OFFERING"]    = { poolID = "social.act.peace_offering",    branch = "GIFT_SELECTION_REQUIRED" },
    -- E7B Context-aware Backchannel, 1993 Knox Lore, Campfire Banter & Base Chores
    ["DISCOURSE_BACKCHANNEL"]           = { poolID = "core.social.backchannel", branch = "SOCIAL_BACKCHANNEL" },
    ["ACT:DISCOURSE_BACKCHANNEL"]       = { poolID = "core.social.backchannel", branch = "SOCIAL_BACKCHANNEL" },
    ["DISCOURSE_BACKCHANNEL:BACKCHANNEL"] = { poolID = "core.social.backchannel", branch = "SOCIAL_BACKCHANNEL" },
    ["QUESTION:KNOX_LORE"]              = { poolID = "core.social.knox_lore",   branch = "SOCIAL_KNOX_LORE" },
    ["INFORM:CAMPFIRE"]                 = { poolID = "core.social.campfire",    branch = "SOCIAL_CAMPFIRE" },
    ["QUESTION:BASE_CHORE"]             = { poolID = "core.social.base_chores", branch = "SOCIAL_BASE_CHORE" },
    ["REQUEST:BASE_CHORE"]              = { poolID = "core.social.base_chores", branch = "SOCIAL_BASE_CHORE" },
    ["QUESTION:ABOUT_YOU"]              = { poolID = "core.social.backstory",   branch = "SOCIAL_BACKSTORY" },
    -- Clarification, out-of-scope physical orders & OOD deflection
    ["ACTION_OUT_OF_SCOPE"]     = { poolID = "social.action.out_of_scope", branch = "ACTION_OUT_OF_SCOPE" },
    ["CLARIFY_DISAMBIGUATE"]    = { poolID = "social.clarify.disambiguate", branch = "CLARIFY_DISAMBIGUATE" },
    ["OOD"]                     = { poolID = "social.clarify.ood",          branch = "OOD_DEFLECT" },
}

for k, v in pairs(BUILTIN_ROUTES) do
    Router.RegisterRoute(k, v)
end

local function upperTrim(v)
    if v == nil then return nil end
    local s = string.upper((tostring(v):gsub("^%s+", ""):gsub("%s+$", "")))
    if s == "" then return nil end
    return s
end

local _poolsLoaded = false
local function ensurePoolsLoaded()
    local dlg = PsychopatzCore.ConvoEngine.Dialogue
    if _poolsLoaded and dlg then return dlg end
    if dlg and type(dlg.HasPool) == "function"
        and dlg.HasPool("core.social.empathy")
        and dlg.HasPool("social.clarify.ood")
        and dlg.HasPool("core.social.affect.grief")
        and dlg.HasPool("social.act.deescalate")
        and dlg.HasPool("core.social.backchannel")
        and dlg.HasPool("social.action.out_of_scope")
    then
        _poolsLoaded = true
        return dlg
    end
    pcall(require, "PsychopatzCore/Dialogue/Social/social_everyday")
    pcall(require, "PsychopatzCore/Dialogue/Social/social_clarify")
    pcall(require, "PsychopatzCore/Dialogue/Social/social_action_out_of_scope")
    pcall(require, "PsychopatzCore/Dialogue/Social/social_survival_lore")
    pcall(require, "PsychopatzCore/Dialogue/Social/social_affect_fallback")
    pcall(require, "PsychopatzCore/Dialogue/Social/social_conflict_repair")
    pcall(require, "PsychopatzCore/Dialogue/Social/social_knox_and_banter")
    _poolsLoaded = true
    return PsychopatzCore.ConvoEngine.Dialogue
end

local CONFLICT_POOLS = {
    ["social.act.deescalate"] = true,
    ["social.act.why_mad"] = true,
    ["social.act.how_to_fix"] = true,
    ["social.act.peace_offering"] = true,
}

local function enrichConflictRepair(route, ctx, tokens)
    if not CONFLICT_POOLS[route.poolID] then return ctx or {}, tokens or {}, route.branch end
    local useCtx, useTok = {}, {}
    if type(ctx) == "table" then for k, v in pairs(ctx) do useCtx[k] = v end end
    if type(tokens) == "table" then for k, v in pairs(tokens) do useTok[k] = v end end
    local chRaw = string.lower(tostring(useCtx.channel or useCtx.channelMedium or "in_person"))
    useCtx.channel = (chRaw == "radio") and "radio" or "in_person"

    local actor = useCtx.actor
    local actorID = useCtx.actorID or useCtx.npcID or (type(actor) == "table" and (actor.actorID or actor.id))
    local targetKey = useCtx.targetKey or "player:local"
    local gist = type(useCtx.gist) == "table" and useCtx.gist or nil
    if not gist and actorID then
        local mem = PsychopatzCore.ConvoEngine.SessionMemory
        if mem and type(mem.GetGist) == "function" then gist = mem.GetGist(actorID, targetKey) end
    end
    local ap = PsychopatzCore.SocialApology
    local top = nil
    if ap and type(ap.ResolveTopGrievance) == "function" then
        top = ap.ResolveTopGrievance(actor, useCtx.relationship, useCtx.socialState, targetKey)
    end
    local offID = (gist and gist.unresolvedOffense) or (top and top.id) or nil
    local offDef = (offID and ap and type(ap.GetOffense) == "function") and ap.GetOffense(offID) or nil
    local hasGrievance = (offID ~= nil)
    local unforgivable = (offID == "kin_harm") or (offDef and offDef.forgivable == false)
    useCtx.hasGrievance = hasGrievance
    if unforgivable then useCtx.topic = "apology_unforgivable" end

    if hasGrievance then
        local ref = (gist and gist.offenseRef) or (top and top.spokenRef) or (offDef and offDef.spokenRef) or "what you pulled earlier"
        if useTok["gist.offense_ref"] == nil or useTok["gist.offense_ref"] == "" then
            useTok["gist.offense_ref"] = ref
        end
        local cnt = tonumber(gist and gist.offenseCount) or 1
        if cnt >= 2 and (useTok["gist.offense_count_phrase"] == nil or useTok["gist.offense_count_phrase"] == "") then
            useTok["gist.offense_count_phrase"] = (cnt == 2) and "twice now" or (tostring(cnt) .. " times now")
        end
    end

    if route.poolID == "social.act.how_to_fix" then
        if unforgivable then
            useCtx.remedyKind = "unforgivable"
        elseif not hasGrievance then
            useCtx.remedyKind = "none"
        else
            local sev = (gist and gist.offenseSeverity) or (offDef and offDef.severity) or "moderate"
            local forg = 50
            local pers = PsychopatzCore.ActorPersonality
            if pers and type(pers.Resolve) == "function" then
                local prof = pers.Resolve(actor)
                if type(prof) == "table" and type(prof.axes) == "table" and tonumber(prof.axes.forgiveness) then
                    forg = tonumber(prof.axes.forgiveness)
                end
            end
            if sev == "severe" and (offID == "assault" or offID == "betrayal" or forg <= 45) then
                useCtx.remedyKind = "peace_offering"
            elseif sev == "severe" or sev == "moderate" then
                useCtx.remedyKind = "specific_apology"
            else
                useCtx.remedyKind = "give_space"
            end
        end
    end

    local branch = route.branch
    if route.poolID == "social.act.peace_offering" then
        branch = (useCtx.channel == "radio") and "PEACE_OFFERING_RADIO" or "GIFT_SELECTION_REQUIRED"
    end
    return useCtx, useTok, branch
end

function Router.Lookup(ir)
    if type(ir) ~= "table" then return nil end
    local intent = upperTrim(ir.intent)
    local subject = upperTrim(ir.subject)
    local topic = upperTrim(ir.topic or (type(ir.extensions) == "table" and ir.extensions.topic or nil))
    local speechAct = upperTrim(ir.speechAct)

    if intent and subject then
        local hit = ROUTE_REGISTRY:Get(intent .. ":" .. subject)
        if hit then return hit end
    end
    if intent and topic then
        local hit = ROUTE_REGISTRY:Get(intent .. ":" .. topic)
        if hit then return hit end
    end
    if speechAct then
        local hit = ROUTE_REGISTRY:Get("ACT:" .. speechAct)
        if hit then return hit end
    end
    if intent then
        local hit = ROUTE_REGISTRY:Get(intent)
        if hit then return hit end
    end
    return nil
end

function Router.Resolve(ir, ctx, opts)
    local route = Router.Lookup(ir)
    if not route then return nil end
    local dlg = ensurePoolsLoaded()
    if not dlg or type(dlg.Select) ~= "function" then return nil end
    opts = type(opts) == "table" and opts or {}
    local tokens = type(opts.tokens) == "table" and opts.tokens or (type(ctx) == "table" and ctx.tokens or {})
    local useCtx, useTok, branch = enrichConflictRepair(route, ctx, tokens)
    local salt = opts.salt or (type(ir) == "table" and tostring(ir.rawText or "") or "default")
    local text, variantID = dlg.Select(route.poolID, useCtx, useTok, salt)
    if type(text) ~= "string" or text == "" then return nil end
    return {
        text = text,
        poolID = route.poolID,
        variantID = variantID,
        branch = branch,
        source = "Core.SocialDefaultRouter",
    }
end

function Router.ResolveClarify(kind, ctx, opts)
    local key = (kind == "disambiguate") and "CLARIFY_DISAMBIGUATE" or "OOD"
    local route = ROUTE_REGISTRY:Get(key)
    if not route then return nil end
    local dlg = ensurePoolsLoaded()
    if not dlg or type(dlg.Select) ~= "function" then return nil end
    opts = type(opts) == "table" and opts or {}
    local tokens = type(opts.tokens) == "table" and opts.tokens or (type(ctx) == "table" and ctx.tokens or {})
    local text, variantID = dlg.Select(route.poolID, ctx or {}, tokens, opts.salt or key)
    if type(text) ~= "string" or text == "" then return nil end
    return {
        text = text,
        poolID = route.poolID,
        variantID = variantID,
        branch = route.branch,
        source = "Core.SocialDefaultRouter",
    }
end

function Router.ListRoutes()
    local out = {}
    local all = ROUTE_REGISTRY:List()
    for i = 1, #all do
        local v = all[i]
        out[v.key] = { poolID = v.poolID, branch = v.branch, owner = v.owner }
    end
    return out
end

return Router
