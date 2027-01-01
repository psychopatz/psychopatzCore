-- Live PAD -> PsychopatzFeeling -> PerformancePipeline resting mood synchronization.
-- Internal cohesive slice attached directly onto PsychopatzCore.Performance.Pipeline.
-- Maps canonical feelingFamily -> idle_aversive / idle_vulnerable / idle_positive / idle_calm
-- on live portraits & SquadStage panels on every emotional shift (zero OnTick polling).
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}
PsychopatzCore.Performance.Pipeline = PsychopatzCore.Performance.Pipeline or {}

local Pipeline = PsychopatzCore.Performance.Pipeline
local MoodSync = {}

local RESTING_STATE_BY_FAMILY = {
    positive = "idle_positive",
    vulnerable = "idle_vulnerable",
    aversive = "idle_aversive",
    baseline = "idle_calm",
}

local function getFeeling()
    local f = PsychopatzCore and PsychopatzCore.Feeling or nil
    if type(f) == "table" then return f end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
    return (ok and type(mod) == "table") and mod or nil
end

local function resolveFamily(actor, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local feelingMod = getFeeling()
    local family = ctx.feelingFamily
    local feeling = ctx.feeling
    local intensity = ctx.feelingIntensity
    if type(feeling) == "table" then
        family = family or feeling.feelingFamily or feeling.family
        intensity = intensity or feeling.feelingIntensity or feeling.intensity
        feeling = feeling.feeling or feeling.current or feeling.primary
    end
    if (type(family) ~= "string" or family == "") and type(feeling) == "string" and feeling ~= "" then
        if feelingMod and type(feelingMod.FamilyOf) == "function" then
            family = feelingMod.FamilyOf(feeling)
        end
    end
    if (type(family) ~= "string" or family == "") and actor ~= nil
        and feelingMod and type(feelingMod.Resolve) == "function"
    then
        local ok, res = pcall(feelingMod.Resolve, actor, ctx)
        if ok and type(res) == "table" then
            feeling = res.feeling or feeling
            family = res.feelingFamily or res.family or family
            intensity = res.feelingIntensity or res.intensity or intensity
        end
    end
    family = string.lower(tostring(family or "baseline"))
    if not RESTING_STATE_BY_FAMILY[family] then family = "baseline" end
    return family, tostring(feeling or "calm"), RESTING_STATE_BY_FAMILY[family], tostring(intensity or "moderate")
end

local function applyToPortrait(portrait, family, feeling, intensity)
    if type(portrait) == "table" and type(portrait.setRestingMood) == "function" then
        pcall(portrait.setRestingMood, portrait, family, feeling, intensity)
        return true
    end
    return false
end

function MoodSync.SyncRestingMood(target, actor, ctx)
    local family, feeling, restingState, intensity = resolveFamily(actor, ctx)
    local applied = false

    local view = target
    if not view then
        local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
        view = (conv and conv.instance)
            or (conv and type(conv.GetActiveHost) == "function" and conv.GetActiveHost())
            or nil
    end

    if type(view) == "table" then
        local host = view.host or view
        local actualView = view.view or view
        local overridePart = (host and host.activePortraitPart) or actualView.activePortraitPart or nil
        local mainPart = actualView.portraitPart or nil
        if overridePart and applyToPortrait(overridePart.portrait or overridePart, family, feeling, intensity) then
            applied = true
        end
        if mainPart and mainPart ~= overridePart and applyToPortrait(mainPart.portrait or mainPart, family, feeling, intensity) then
            applied = true
        end
        if applyToPortrait(view, family, feeling, intensity) then
            applied = true
        end
        local stage = actualView.squadStage or host.squadStage or nil
        local actorID = tostring((type(actor) == "table" and (actor.actorID or actor.id)) or actor or (type(ctx) == "table" and ctx.actorID) or "")
        if type(stage) == "table" and type(stage.slots) == "table" then
            for i = 1, #stage.slots do
                local slot = stage.slots[i]
                if type(slot) == "table" and (actorID == "" or tostring(slot.actorID or slot.id or "") == actorID) then
                    if applyToPortrait(slot.panel or slot.portrait, family, feeling, intensity) then
                        applied = true
                    end
                end
            end
        end
    end

    return {
        synced = applied,
        family = family,
        feeling = feeling,
        intensity = intensity,
        restingState = restingState,
    }
end

Pipeline.SyncRestingMood = MoodSync.SyncRestingMood
Pipeline.RESTING_MOOD_STATE_BY_FAMILY = RESTING_STATE_BY_FAMILY

return MoodSync
