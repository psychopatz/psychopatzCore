-- Multi-turn Slot-Filling Forms with digression recovery (RAM-only, 0 save bytes).
-- Example: "go scavenge" -> StartForm(SCAVENGE, {"resource"}) -> "Food, meds, or ammo?"
--   -> digression "are you hurt?" (answers, sets digressed=true, keeps form alive)
--   -> "meds" -> AdvanceForm -> { complete = true, slots = { resource = "medical" } }
-- Kahlua2-safe Lua 5.1; zero OnTick polling, zero closures.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Forms = PsychopatzCore.ConvoEngine.NLU.ConvoForms or {}
PsychopatzCore.ConvoEngine.NLU.ConvoForms = Forms

Forms.VERSION = 1
Forms.DEFAULT_TTL = 3

local SLOT_LEXICONS = {
    resource = {
        food = "food", canned = "food", water = "water", drink = "water",
        meds = "medical", med = "medical", medical = "medical", bandage = "medical", bandages = "medical", pills = "medical",
        ammo = "ammo", bullets = "ammo", shells = "ammo", rounds = "ammo",
        tools = "tools", tool = "tools", hardware = "tools", nails = "tools",
        fuel = "fuel", gas = "fuel", gasoline = "fuel",
    },
    confirm = {
        yes = "yes", yeah = "yes", yep = "yes", sure = "yes", ok = "yes", okay = "yes",
        no = "no", nope = "no", nah = "no", cancel = "no",
    },
}

local SLOT_PROMPTS = {
    resource = "Food, meds, ammo, or tools?",
    confirm = "Should I go ahead with that?",
}

local function normLower(raw)
    if type(raw) ~= "string" then return "" end
    local s = string.lower(raw)
    s = string.gsub(s, "[^%w%s]", " ")
    s = string.gsub(s, "%s+", " ")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function matchSlotValue(slotName, rawLower)
    local lex = SLOT_LEXICONS[slotName]
    if not lex then return nil end
    for tok in string.gmatch(rawLower, "%S+") do
        if lex[tok] then return lex[tok] end
    end
    return nil
end

local function nextMissingSlot(form)
    local req = form.requiredSlots or {}
    local filled = form.filledSlots or {}
    for i = 1, #req do
        local name = req[i]
        if filled[name] == nil then return name end
    end
    return nil
end

function Forms.StartForm(wm, spec)
    if type(wm) ~= "table" or type(spec) ~= "table" then return nil end
    local req = {}
    if type(spec.requiredSlots) == "table" then
        for i = 1, #spec.requiredSlots do req[i] = tostring(spec.requiredSlots[i]) end
    end
    local filled = {}
    if type(spec.filledSlots) == "table" then
        for k, v in pairs(spec.filledSlots) do filled[k] = v end
    end
    local form = {
        intent = tostring(spec.intent or "REQUEST"),
        action = tostring(spec.action or ""),
        requiredSlots = req,
        filledSlots = filled,
        promptSlot = nil,
        ttlTurns = tonumber(spec.ttlTurns) or Forms.DEFAULT_TTL,
        digressed = false,
    }
    form.promptSlot = nextMissingSlot(form)
    wm.activeForm = form
    return form, SLOT_PROMPTS[form.promptSlot] or "What kind?"
end

function Forms.GetActiveForm(wm)
    if type(wm) ~= "table" or type(wm.activeForm) ~= "table" then return nil end
    if (tonumber(wm.activeForm.ttlTurns) or 0) <= 0 then
        wm.activeForm = nil
        return nil
    end
    return wm.activeForm
end

function Forms.ClearForm(wm)
    if type(wm) ~= "table" then return end
    wm.activeForm = nil
end

function Forms.PromptFor(form)
    if type(form) ~= "table" or not form.promptSlot then return nil end
    return SLOT_PROMPTS[form.promptSlot] or "Say which one?"
end

-- Advance the active form with rawText.
-- Returns:
--   { status = "complete", form = form, action = form.action, slots = form.filledSlots }
--   { status = "prompt",   form = form, slot = nextSlot, prompt = "..." }
--   { status = "digression", form = form, resumePrompt = "Still want me on that? ..." }
--   nil when no active form exists or TTL expired.
function Forms.AdvanceForm(wm, rawText, isDigression)
    local form = Forms.GetActiveForm(wm)
    if not form then return nil end
    local lower = normLower(rawText)

    if lower == "never mind" or lower == "forget it" or lower == "cancel" then
        Forms.ClearForm(wm)
        return { status = "cancelled", form = form }
    end

    local slotName = form.promptSlot or nextMissingSlot(form)
    if not slotName then
        Forms.ClearForm(wm)
        return { status = "complete", form = form, action = form.action, slots = form.filledSlots }
    end

    local matched = matchSlotValue(slotName, lower)
    if matched and not isDigression then
        form.filledSlots[slotName] = matched
        form.digressed = false
        form.ttlTurns = Forms.DEFAULT_TTL
        local nextSlot = nextMissingSlot(form)
        form.promptSlot = nextSlot
        if not nextSlot then
            Forms.ClearForm(wm)
            return { status = "complete", form = form, action = form.action, slots = form.filledSlots }
        end
        return { status = "prompt", form = form, slot = nextSlot, prompt = Forms.PromptFor(form) }
    end

    -- Digression or unmatched turn: decrement TTL and keep form alive for recovery.
    form.ttlTurns = (tonumber(form.ttlTurns) or Forms.DEFAULT_TTL) - 1
    if form.ttlTurns <= 0 then
        Forms.ClearForm(wm)
        return nil
    end
    form.digressed = true
    return {
        status = "digression",
        form = form,
        slot = slotName,
        resumePrompt = "Still want to sort that out? " .. (Forms.PromptFor(form) or ""),
    }
end

return Forms
