-- Mixed-Initiative Follow-Up Planner (RAM-only, 0 save bytes).
-- Appends at most 1 grounded proactive follow-up question every 3 turns,
-- strictly suppressed during combat, urgency, or low/exhausted patience.
-- Pushes the matching QUD expectation onto WorkingMemory so short player
-- replies flow naturally.
-- Kahlua2-safe Lua 5.1; zero closures, zero OnTick cost.

local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local MI = PsychopatzCore.ConvoEngine.MixedInitiative or {}
PsychopatzCore.ConvoEngine.MixedInitiative = MI

MI.VERSION = 1
MI.COOLDOWN_TURNS = 3

local FOLLOWUPS_BY_TOPIC = {
    survival_lore = {
        question = "How about you - holding up alright out here?",
        qud = { kind = "HEALTH_CHECK", topic = "wellbeing", ttlTurns = 2 },
    },
    emotion_state = {
        question = "Need to take five and catch your breath?",
        qud = { kind = "YES_NO", topic = "rest", ttlTurns = 2 },
    },
    stock_query = {
        question = "Want me to open up my pack so you can look?",
        qud = { kind = "PROPOSAL", topic = "trade", action = "TRADE_OPEN", ttlTurns = 2 },
    },
    medical = {
        question = "You got any scratches I should know about?",
        qud = { kind = "HEALTH_CHECK", topic = "medical", ttlTurns = 2 },
    },
}

local function isSuppressed(ctx)
    if type(ctx) ~= "table" then return false end
    if ctx.inCombat == true or ctx.urgent == true then return true end
    local patience = string.lower(tostring(ctx.patienceLevel or ""))
    if patience == "low" or patience == "exhausted" then return true end
    local sit = type(ctx.dialogueSituation) == "table" and ctx.dialogueSituation or nil
    if sit and sit.inCombat == true then return true end
    return false
end

-- Returns followUpQuestion string or nil. Mutates wm.lastProactiveTurn & pushes QUD when firing.
function MI.MaybeFollowUp(wm, ir, ctx)
    if type(wm) ~= "table" or type(ir) ~= "table" then return nil end
    if isSuppressed(ctx) then return nil end
    local turn = tonumber(wm.turnCount) or 0
    local last = tonumber(wm.lastProactiveTurn) or -99
    if (turn - last) < MI.COOLDOWN_TURNS then return nil end

    local topic = string.lower(tostring(ir.topic or ""))
    local spec = FOLLOWUPS_BY_TOPIC[topic]
    if not spec then return nil end

    wm.lastProactiveTurn = turn
    if type(WM.PushQUD) == "function" then
        WM.PushQUD(wm, spec.qud)
    end
    return spec.question
end

return MI
