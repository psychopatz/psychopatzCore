-- Declarative Core default router for everyday/human-lexicon social intents.
-- Maps (intent, subject/topic/speechAct) -> { poolID, branch } so adopters
-- (ProjectHoomans, DynamicTrading) resolve Core social intents automatically
-- without duplicating per-intent if/elseif chains.
-- Kahlua2-safe Lua 5.1; pure data table, zero OnTick polling, zero closures.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Router = PsychopatzCore.ConvoEngine.SocialDefaultRouter or {}
PsychopatzCore.ConvoEngine.SocialDefaultRouter = Router

Router.VERSION = 1

-- Canonical routes keyed by exact compound keys ("INTENT:SUBJECT", "ACT:SPEECHACT", "INTENT").
local ROUTES_BY_KEY = {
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
    -- Clarification & OOD deflection
    ["CLARIFY_DISAMBIGUATE"]    = { poolID = "social.clarify.disambiguate", branch = "CLARIFY_DISAMBIGUATE" },
    ["OOD"]                     = { poolID = "social.clarify.ood",          branch = "OOD_DEFLECT" },
}

local function upperTrim(v)
    if v == nil then return nil end
    local s = string.upper((tostring(v):gsub("^%s+", ""):gsub("%s+$", "")))
    if s == "" then return nil end
    return s
end

local function ensurePoolsLoaded()
    local dlg = PsychopatzCore.ConvoEngine.Dialogue
    if dlg and type(dlg.HasPool) == "function"
        and dlg.HasPool("core.social.empathy")
        and dlg.HasPool("social.clarify.ood")
    then
        return dlg
    end
    pcall(require, "PsychopatzCore/Dialogue/Social/social_everyday")
    pcall(require, "PsychopatzCore/Dialogue/Social/social_clarify")
    return PsychopatzCore.ConvoEngine.Dialogue
end

function Router.Lookup(ir)
    if type(ir) ~= "table" then return nil end
    local intent = upperTrim(ir.intent)
    local subject = upperTrim(ir.subject)
    local topic = upperTrim(ir.topic)
    local speechAct = upperTrim(ir.speechAct)

    if intent and subject then
        local hit = ROUTES_BY_KEY[intent .. ":" .. subject]
        if hit then return hit end
    end
    if intent and topic then
        local hit = ROUTES_BY_KEY[intent .. ":" .. topic]
        if hit then return hit end
    end
    if speechAct then
        local hit = ROUTES_BY_KEY["ACT:" .. speechAct]
        if hit then return hit end
    end
    if intent then
        local hit = ROUTES_BY_KEY[intent]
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
    local salt = opts.salt or (type(ir) == "table" and tostring(ir.rawText or "") or "default")
    local text, variantID = dlg.Select(route.poolID, ctx or {}, tokens, salt)
    if type(text) ~= "string" or text == "" then return nil end
    return {
        text = text,
        poolID = route.poolID,
        variantID = variantID,
        branch = route.branch,
        source = "Core.SocialDefaultRouter",
    }
end

function Router.ResolveClarify(kind, ctx, opts)
    local key = (kind == "disambiguate") and "CLARIFY_DISAMBIGUATE" or "OOD"
    local route = ROUTES_BY_KEY[key]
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
    for k, v in pairs(ROUTES_BY_KEY) do
        out[k] = { poolID = v.poolID, branch = v.branch }
    end
    return out
end

return Router
