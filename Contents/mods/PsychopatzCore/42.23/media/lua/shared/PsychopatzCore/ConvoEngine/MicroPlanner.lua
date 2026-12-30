-- MicroPlanner: 2-part compositional reply planner, Grievance Interruption Gate,
-- positive-gist callbacks, universal warm-tail stripper, and consistency guard.
-- Pure ASCII ('-'), 1993 Knox Country voice, 0 ModData bytes, Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local MicroPlanner = PsychopatzCore.ConvoEngine.MicroPlanner or {}
PsychopatzCore.ConvoEngine.MicroPlanner = MicroPlanner

MicroPlanner.VERSION = 3

local LEAD_INS = {
    APOLOGIZE = { positive = "All good.", baseline = "Fair enough.", vulnerable = "Okay... thanks.", aversive = "Save it." },
    THANK = { positive = "Anytime.", baseline = "Sure thing.", vulnerable = "Appreciate that.", aversive = "Whatever." },
    RESOLVE = { positive = "Right behind you.", baseline = "Works for me.", vulnerable = "Okay, let's hurry.", aversive = "Make it quick." },
    ACKNOWLEDGE = { positive = "Sounds good.", baseline = "Copy that.", vulnerable = "Alright.", aversive = "Fine." },
}

local NEVER_BLOCK_INTENTS = {
    APOLOGIZE = true, APOLOGY = true, GIFT = true, OFFER = true,
    DEESCALATE = true, WHY_MAD = true, HOW_TO_FIX = true, PEACE_OFFERING = true,
    COMMAND = true, ORDER = true, DIRECTIVE = true, REQUEST = true,
    MEDICAL = true, HEAL = true, FAREWELL = true, LEAVE = true,
    THREATEN = true, INSULT = true, VILE_HARASSMENT = true,
    HATE_SPEECH = true, HOSTILE_REMARK = true, MOCK = true,
    TRADE = true, BUY = true, SELL = true, BARTER = true,
    IDENTITY_CLAIM = true, INTRODUCE = true,
}

local FLAT_NEUTRAL_FALLBACKS = {
    ["understood."] = true, ["understood"] = true,
    ["okay."] = true, ["okay"] = true, ["ok."] = true, ["ok"] = true,
    ["hard to say right now."] = true, ["hard to say right now"] = true,
    ["i'll see what i can do."] = true, ["i'll see what i can do"] = true,
    ["noted."] = true, ["got it."] = true, ["alright."] = true,
    ["sure."] = true, ["fair enough."] = true, ["let me think about that."] = true,
}

local CASUAL_SMALL_TALK_PATTERNS = {
    "^are you ok", "^are you okay", "^are you alright",
    "^you ok%??$", "^you okay%??$", "^you alright%??$", "^you good%??$",
    "^how are you", "^how you doing", "^how you holding up", "^how'?s it going",
    "^what'?s up", "^whats up", "^tell me a joke", "^got a joke", "^know any jokes", "^nice weather",
}

local WELLBEING_OR_GREET_SUBJECTS = {
    WELLBEING = true, NPC_HEALTH_STATE = true, WHATS_UP = true, MOOD = true, SMALL_TALK = true,
}

local WARM_TAIL_SUFFIXES = {
    "how about you?", "how 'bout you?", "how bout you?", "what about you?", "and you?",
    "glad you asked.", "glad you asked!", "thanks for asking.", "thanks for asking!",
    "thanks for checking in.", "thanks for checking in!", "thanks for checking.",
    "appreciate you asking.", "appreciate you checking, though.", "appreciate you checking.",
    "nice to see you.", "good to see you.", "always nice to hear a friendly voice.", "good to hear from you.",
}

local function trim(s)
    return type(s) == "string" and (string.gsub(string.gsub(s, "^%s+", ""), "%s+$", "")) or ""
end
local function normLower(s) return string.lower(trim(tostring(s or ""))) end
local function countSentences(text)
    local count = 0
    for _ in string.gmatch(text, "[%.%!%?]+") do count = count + 1 end
    return count
end

local _dialogueMod, _grievanceLoaded, _repairLoaded, _atmosphereMod, _surfaceLexMod, _surfaceBuiltinsLoaded

local function getDialogue()
    if _dialogueMod == false then return nil end
    local dlg = _dialogueMod or (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue)
    if not dlg then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/Dialogue")
        dlg = (ok and type(loaded) == "table") and loaded or (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue) or false
    end
    _dialogueMod = dlg
    if not dlg then return nil end
    if _grievanceLoaded == nil then
        _grievanceLoaded = (type(dlg.HasPool) == "function" and dlg.HasPool("social.grievance.interrupt")) or (pcall(require, "PsychopatzCore/Dialogue/Social/social_grievance") == true)
    end
    if _repairLoaded == nil then
        _repairLoaded = (type(dlg.HasPool) == "function" and dlg.HasPool("social.act.deescalate")) or (pcall(require, "PsychopatzCore/Dialogue/Social/social_conflict_repair") == true)
    end
    return dlg
end

local function getAtmosphere()
    if _atmosphereMod ~= nil then return _atmosphereMod or nil end
    local atm = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoAtmosphere
    if not atm then
        local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere")
        atm = (ok and type(mod) == "table") and mod or false
    end
    _atmosphereMod = atm
    return atm or nil
end

local function getSurfaceLexicon()
    if _surfaceLexMod ~= nil then return _surfaceLexMod or nil end
    local lex = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.SurfaceLexicon
    if not lex then
        local okL, modL = pcall(require, "PsychopatzCore/ConvoEngine/SurfaceLexicon")
        lex = (okL and type(modL) == "table") and modL or false
    end
    _surfaceLexMod = lex
    return lex or nil
end

local function resolveGist(ctx)
    if type(ctx) ~= "table" then return nil end
    if type(ctx.gist) == "table" then return ctx.gist end
    local actorID = ctx.actorID or ctx.npcID or (type(ctx.actor) == "table" and (ctx.actor.actorID or ctx.actor.id))
    if not actorID then return nil end
    local mem = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.SessionMemory or nil
    if mem and type(mem.GetGist) == "function" then
        return mem.GetGist(actorID, ctx.targetKey or "player:local")
    end
    return nil
end

local function matchesCasualPhrase(rawText)
    local low = normLower(rawText)
    if low == "" then return false end
    low = string.gsub(low, "[%!%,]+$", "")
    for i = 1, #CASUAL_SMALL_TALK_PATTERNS do
        if string.find(low, CASUAL_SMALL_TALK_PATTERNS[i]) ~= nil then return true end
    end
    return false
end

function MicroPlanner.IsCasualSmallTalk(ir, rawText)
    if type(ir) == "table" then
        if ir.action ~= nil and tostring(ir.action) ~= "" then return false end
        local intent = string.upper(tostring(ir.intent or ""))
        local act = string.upper(tostring(ir.speechAct or ""))
        if NEVER_BLOCK_INTENTS[intent] or NEVER_BLOCK_INTENTS[act] then return false end
        if type(ir.socialLead) == "table" and NEVER_BLOCK_INTENTS[string.upper(tostring(ir.socialLead.act or ""))] then
            return false
        end
        local atm = getAtmosphere()
        if atm and type(atm.IsSmallTalkIntent) == "function" and atm.IsSmallTalkIntent(ir) then return true end
        local subj = string.upper(tostring(ir.subject or ""))
        if (intent == "QUESTION" or intent == "GREET" or intent == "JOKE") and WELLBEING_OR_GREET_SUBJECTS[subj] then
            return true
        end
        if intent == "GREET" or act == "GREET" or intent == "JOKE" or act == "JOKE" then return true end
    end
    return matchesCasualPhrase(rawText)
end

-- Grievance Interruption Gate: intercepts casual small talk ("are you ok?",
-- "what's up?", "tell me a joke") when an unresolved offense exists and V <= -25.
function MicroPlanner.EvaluateGrievanceGate(ir, ctx, tokens, rawText)
    ctx = type(ctx) == "table" and ctx or {}
    local gist = resolveGist(ctx)
    if type(gist) ~= "table" or not gist.unresolvedOffense then return nil end
    local padV = tonumber(ctx.padV)
    if padV == nil and type(ctx.pad) == "table" then padV = tonumber(ctx.pad.v) end
    local severeActive = (gist.offenseSeverity == "severe") or ((tonumber(gist.tension) or 0) >= 35)
    if (padV or 0) > -25 and not (padV == nil and severeActive) then return nil end
    if not MicroPlanner.IsCasualSmallTalk(ir, rawText) then return nil end

    local tok = type(tokens) == "table" and tokens or (type(ctx.tokens) == "table" and ctx.tokens or {})
    if gist.offenseRef and (tok["gist.offense_ref"] == nil or tok["gist.offense_ref"] == "") then
        tok["gist.offense_ref"] = gist.offenseRef
    end
    local dlg = getDialogue()
    local salt = tostring(ctx.actorID or ctx.npcID or "npc") .. ":" .. tostring(ctx.turnCount or 0) .. ":grievance"
    local line, vid = nil, nil
    if dlg and type(dlg.Select) == "function" then
        line, vid = dlg.Select("social.grievance.interrupt", ctx, tok, salt)
    end
    if type(line) ~= "string" or line == "" then
        local ref = tostring(tok["gist.offense_ref"] or gist.offenseRef or "what you just said")
        line = "Seriously? After " .. ref .. ", you're trying to make small talk?"
        vid = "grievance_int_fallback"
    end
    return {
        intercepted = true, reply = line, poolID = "social.grievance.interrupt",
        variantID = vid, branch = "GRIEVANCE_INTERRUPTION", offense = gist.unresolvedOffense,
    }
end

-- Positive Gist Callback: weaves recent helpful deeds into wellbeing/greeting check-ins.
function MicroPlanner.ApplyPositiveGistCallback(replyText, ir, ctx, tokens, rawText)
    ctx = type(ctx) == "table" and ctx or {}
    local gist = resolveGist(ctx)
    if type(gist) ~= "table" or not gist.lastGoodTurnTag or gist.unresolvedOffense ~= nil then return nil end
    local padV = tonumber(ctx.padV)
    if padV == nil and type(ctx.pad) == "table" then padV = tonumber(ctx.pad.v) end
    if (padV or 0) < 10 then return nil end

    local isCheckIn = matchesCasualPhrase(rawText)
    if not isCheckIn and type(ir) == "table" then
        local intent = string.upper(tostring(ir.intent or ""))
        local subj = string.upper(tostring(ir.subject or ""))
        isCheckIn = (WELLBEING_OR_GREET_SUBJECTS[subj] == true or intent == "GREET")
    end
    if not isCheckIn then return nil end

    local ref = tostring(gist.lastGoodTurnRef or "")
    if ref ~= "" and type(replyText) == "string" and string.find(string.lower(replyText), string.lower(ref), 1, true) then
        return nil
    end
    local tok = type(tokens) == "table" and tokens or (type(ctx.tokens) == "table" and ctx.tokens or {})
    if ref ~= "" and (tok["gist.good_deed_ref"] == nil or tok["gist.good_deed_ref"] == "") then
        tok["gist.good_deed_ref"] = ref
    end
    local dlg = getDialogue()
    local salt = tostring(ctx.actorID or ctx.npcID or "npc") .. ":" .. tostring(ctx.turnCount or 0) .. ":posgist"
    if dlg and type(dlg.Select) == "function" then
        local line, vid = dlg.Select("social.gist.positive_checkin", ctx, tok, salt)
        if type(line) == "string" and line ~= "" then
            return { applied = true, reply = line, poolID = "social.gist.positive_checkin", variantID = vid }
        end
    end
    return nil
end

-- Universal Fallback Tail-Stripper across all 1,003+ pools when aversive or V <= -15.
function MicroPlanner.StripWarmTails(replyText, ctx)
    local text = trim(tostring(replyText or ""))
    if text == "" then return text, false end
    ctx = type(ctx) == "table" and ctx or {}
    local padV = tonumber(ctx.padV)
    if padV == nil and type(ctx.pad) == "table" then padV = tonumber(ctx.pad.v) end
    local aversive = (padV ~= nil and padV <= -15)
        or string.lower(tostring(ctx.feelingFamily or "")) == "aversive"
        or ctx.annoyed == true or ctx.fed_up == true or ctx.hostile == true
    if not aversive then return text, false end

    local changed = false
    for _ = 1, 2 do
        local low = string.lower(text)
        local matchedLen = nil
        for i = 1, #WARM_TAIL_SUFFIXES do
            local suf = WARM_TAIL_SUFFIXES[i]
            if #low >= #suf and string.sub(low, #low - #suf + 1) == suf then
                matchedLen = #suf
                break
            end
        end
        if not matchedLen then break end
        local head = trim(string.gsub(trim(string.sub(text, 1, #text - matchedLen)), "[,;%-%s]+$", ""))
        if head ~= "" then
            local lastCh = string.sub(head, #head)
            if lastCh ~= "." and lastCh ~= "!" and lastCh ~= "?" then head = head .. "." end
            text = head
            changed = true
        else
            text = "I'm managing."
            changed = true
            break
        end
    end
    return text, changed
end

function MicroPlanner.Compose(coreText, opts)
    local core = trim(tostring(coreText or ""))
    if core == "" then return core end
    opts = type(opts) == "table" and opts or {}
    local lead = type(opts.socialLead) == "table" and opts.socialLead or nil
    if not lead or not lead.act or countSentences(core) >= 2 then return core end

    local family = string.lower(tostring(opts.feelingFamily or "baseline"))
    local bucket = LEAD_INS[string.upper(tostring(lead.act))]
    local phrase = bucket and (bucket[family] or bucket.baseline) or nil
    if not phrase or phrase == "" then return core end

    local phraseLow = string.lower(string.gsub(phrase, "[%.%!%?]+$", ""))
    if string.find(string.lower(core), phraseLow, 1, true) == 1 then return core end
    return phrase .. " " .. core
end

function MicroPlanner.GuardConsistency(replyText, ctx, decision)
    local text = trim(tostring(replyText or ""))
    if text == "" then return text, false end
    local low = string.lower(text)
    ctx = type(ctx) == "table" and ctx or {}
    decision = type(decision) == "table" and decision or {}

    local outcome = string.lower(tostring(decision.outcome or decision.status or ""))
    if outcome == "refused" or outcome == "denied" or outcome == "blocked" or decision.refused == true then
        if string.find(low, "^right behind you") or string.find(low, "^on it")
            or string.find(low, "^sure thing") or string.find(low, "^you got it")
            or string.find(low, "^copy that")
        then
            return "Can't do that right now.", true
        end
    end

    local bleeding = ctx.bleeding == true or ctx.isBleeding == true
    local injured = bleeding or (tonumber(ctx.health) ~= nil and tonumber(ctx.health) < 0.45)
    if injured then
        if string.find(low, "never felt better", 1, true) or string.find(low, "doing great", 1, true)
            or string.find(low, "feeling great", 1, true) or string.find(low, "i'm fine", 1, true)
            or string.find(low, "fit as a fiddle", 1, true)
        then
            return bleeding and "Not great - I'm bleeding here." or "Could be better. Hurt pretty bad.", true
        end
    end
    return text, false
end

-- Universal Aversive/Vulnerable Fallback Re-Voicing (E5):
-- Intercepts flat neutral fallbacks ("Understood.", "Okay.", "Hard to say right now.")
-- whenever the NPC is aversive or vulnerable and re-voices via SurfaceLexicon.
function MicroPlanner.RevoiceNeutralFallback(replyText, ctx, salt)
    local text = trim(tostring(replyText or ""))
    if text == "" or not FLAT_NEUTRAL_FALLBACKS[normLower(text)] then
        return text, false
    end
    ctx = type(ctx) == "table" and ctx or {}
    local fam = string.lower(tostring(ctx.feelingFamily or ""))
    local padV = tonumber(ctx.padV)
    if padV == nil and type(ctx.pad) == "table" then padV = tonumber(ctx.pad.v) end
    local gist = resolveGist(ctx)
    local isAversive = (fam == "aversive")
        or (padV ~= nil and padV <= -15)
        or ctx.annoyed == true or ctx.fed_up == true or ctx.hostile == true
        or tostring(ctx.stance or "") == "negative"
        or (type(gist) == "table" and gist.unresolvedOffense ~= nil)
    local isVulnerable = (not isAversive) and (
        fam == "vulnerable" or ctx.feeling == "fearful" or ctx.feeling == "sad"
        or ctx.feeling == "tired" or ctx.injured == true or ctx.bleeding == true
    )
    if not isAversive and not isVulnerable then return text, false end

    local lex = getSurfaceLexicon()
    if lex and _surfaceBuiltinsLoaded == nil then
        _surfaceBuiltinsLoaded = (type(lex.Has) == "function" and lex.Has("ack.aversive"))
            or (pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins") == true)
    end
    local key = isAversive and "ack.aversive" or "ack.vulnerable"
    local picked = (lex and type(lex.Pick) == "function")
        and lex.Pick(key, ctx, tostring(salt or ctx.turnCount or text)) or nil
    if type(picked) == "string" and picked ~= "" then
        return picked, true
    end
    return isAversive and "Whatever. Keep it moving." or "Yeah... alright.", true
end

local ComposeSlice = require "PsychopatzCore/ConvoEngine/MicroPlanner_Compose"
ComposeSlice.attach(MicroPlanner)

return MicroPlanner
