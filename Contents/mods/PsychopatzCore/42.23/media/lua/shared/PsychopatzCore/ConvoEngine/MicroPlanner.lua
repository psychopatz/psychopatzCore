-- MicroPlanner: 2-part compositional reply planner and live-state contradiction guard.
-- Composes at most [optional tone-locked 2-5 word lead-in] + [grounded core] (<= 2 sentences).
-- Pure ASCII, 1993 Knox Country voice, 0 ModData bytes.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local MicroPlanner = PsychopatzCore.ConvoEngine.MicroPlanner or {}
PsychopatzCore.ConvoEngine.MicroPlanner = MicroPlanner

MicroPlanner.VERSION = 1

local LEAD_INS = {
    APOLOGIZE = {
        positive = "All good.",
        baseline = "Fair enough.",
        vulnerable = "Okay... thanks.",
        aversive = "Save it.",
    },
    THANK = {
        positive = "Anytime.",
        baseline = "Sure thing.",
        vulnerable = "Appreciate that.",
        aversive = "Whatever.",
    },
    RESOLVE = {
        positive = "Right behind you.",
        baseline = "Works for me.",
        vulnerable = "Okay, let's hurry.",
        aversive = "Make it quick.",
    },
    ACKNOWLEDGE = {
        positive = "Sounds good.",
        baseline = "Copy that.",
        vulnerable = "Alright.",
        aversive = "Fine.",
    },
}

local function trim(s)
    if type(s) ~= "string" then return "" end
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function countSentences(text)
    local count = 0
    for _ in string.gmatch(text, "[%.%!%?]+") do
        count = count + 1
    end
    return count
end

function MicroPlanner.Compose(coreText, opts)
    local core = trim(tostring(coreText or ""))
    if core == "" then return core end
    opts = type(opts) == "table" and opts or {}
    local lead = type(opts.socialLead) == "table" and opts.socialLead or nil
    if not lead or not lead.act then return core end

    -- Strictly cap at <= 2 sentences; never prepend onto an already multi-sentence reply.
    if countSentences(core) >= 2 then return core end

    local family = string.lower(tostring(opts.feelingFamily or "baseline"))
    local bucket = LEAD_INS[string.upper(tostring(lead.act))]
    local phrase = bucket and (bucket[family] or bucket.baseline) or nil
    if not phrase or phrase == "" then return core end

    -- Avoid duplicating identical lead-ins.
    local coreLow = string.lower(core)
    local phraseLow = string.lower(string.gsub(phrase, "[%.%!%?]+$", ""))
    if string.find(coreLow, phraseLow, 1, true) == 1 then
        return core
    end
    return phrase .. " " .. core
end

function MicroPlanner.GuardConsistency(replyText, ctx, decision)
    local text = trim(tostring(replyText or ""))
    if text == "" then return text, false end
    local low = string.lower(text)
    ctx = type(ctx) == "table" and ctx or {}
    decision = type(decision) == "table" and decision or {}

    -- 1. Never emit verbal agreement when policy refused a command.
    local outcome = string.lower(tostring(decision.outcome or decision.status or ""))
    if outcome == "refused" or outcome == "denied" or outcome == "blocked" or decision.refused == true then
        if string.find(low, "^right behind you")
            or string.find(low, "^on it")
            or string.find(low, "^sure thing")
            or string.find(low, "^you got it")
            or string.find(low, "^copy that")
        then
            return "Can't do that right now.", true
        end
    end

    -- 2. Never emit chipper health claims while actively bleeding or critically injured.
    local bleeding = ctx.bleeding == true or ctx.isBleeding == true
    local injured = bleeding or (tonumber(ctx.health) ~= nil and tonumber(ctx.health) < 0.45)
    if injured then
        if string.find(low, "never felt better", 1, true)
            or string.find(low, "doing great", 1, true)
            or string.find(low, "feeling great", 1, true)
            or string.find(low, "i'm fine", 1, true)
            or string.find(low, "fit as a fiddle", 1, true)
        then
            return bleeding and "Not great - I'm bleeding here." or "Could be better. Hurt pretty bad.", true
        end
    end

    return text, false
end

return MicroPlanner
