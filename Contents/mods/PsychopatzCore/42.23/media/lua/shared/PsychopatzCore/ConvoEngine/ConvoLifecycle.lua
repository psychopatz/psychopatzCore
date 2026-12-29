-- ConvoLifecycle: unified opening & farewell resolver for PsychopatzCore,
-- ProjectHoomans, DynamicTrading, and future addon mods.
-- Pure ASCII, 1993 Knox Country voice, 0 extra ModData save bytes.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local Lifecycle = ConvoEngine.ConvoLifecycle or {}
ConvoEngine.ConvoLifecycle = Lifecycle

Lifecycle.VERSION = 1
Lifecycle.QUICK_RESUME_HOURS = 2
Lifecycle.REUNION_HOURS = 72

local function getRepeatHistory()
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    if conv and type(conv.RepeatHistory) == "table" then return conv.RepeatHistory end
    local ok, mod = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
    return (ok and type(mod) == "table") and mod or nil
end

local function getConvoHooks()
    if ConvoEngine.ConvoHooks and type(ConvoEngine.ConvoHooks.Select) == "function" then
        return ConvoEngine.ConvoHooks
    end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")
    return (ok and type(mod) == "table") and mod or nil
end

local function getWorkingMemory()
    local nlu = ConvoEngine.NLU
    if nlu and type(nlu.WorkingMemory) == "table" then return nlu.WorkingMemory end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
    return (ok and type(mod) == "table") and mod or nil
end

local function resolveIds(actor, ctx)
    local charKey = (type(ctx) == "table" and (ctx.characterUUID or ctx.playerEntityKey or ctx.playerKey)) or "player:local"
    local actorID = (type(actor) == "table" and (actor.actorId or actor.id or actor.npcID))
        or (type(ctx) == "table" and (ctx.actorID or ctx.npcID or ctx.traderID))
        or "unknown"
    return tostring(charKey), tostring(actorID)
end

local function resolveChannel(ctx)
    if type(ctx) ~= "table" then return "in_person" end
    local ch = ctx.channel
    if type(ch) == "table" and ch.medium then return string.lower(tostring(ch.medium)) end
    if type(ch) == "string" and ch ~= "" then return string.lower(ch) end
    if ctx.isRadio == true or ctx.radio == true then return "radio" end
    return "in_person"
end

local function selectPoolLine(poolID, ctx)
    local dlg = ConvoEngine.Dialogue
    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool(poolID) then
        local text = dlg.Select(poolID, ctx or {})
        if type(text) == "string" and text ~= "" then return text end
    end
    return nil
end

function Lifecycle.ResolveOpening(actor, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local charKey, actorID = resolveIds(actor, ctx)
    local medium = resolveChannel(ctx)
    local nowH = ctx.worldAgeHours or ctx.now

    -- 1. Unseen urgent/recent ConvoHooks take priority.
    local hooksMod = getConvoHooks()
    if hooksMod and ctx.skipConvoHooks ~= true then
        local selected = hooksMod.Select(actor, ctx, { playerKey = charKey, maxHooks = 2 })
        if type(selected) == "table" and #selected > 0 then
            local top = selected[1]
            ctx.convoHooks = selected
            ctx.activeConvoHook = top
            local rh = getRepeatHistory()
            if rh and type(rh.Commit) == "function" and top.id then
                rh.Commit("hook:" .. tostring(top.id), { scope = "pair", maxUses = 1 }, {
                    characterUUID = charKey,
                    actorID = actorID,
                    worldAgeHours = nowH,
                }, "opened")
            end
            return {
                text = tostring(top.line or ""),
                source = "convo_hook",
                hook = top,
                hooks = selected,
                medium = medium,
            }
        end
    end

    -- 2. RepeatHistory time-gap greetings (< 2h quick resume, >= 72h reunion).
    local rh = getRepeatHistory()
    if rh and type(rh.GetLastVisitGapHours) == "function" then
        local gapH = rh.GetLastVisitGapHours(charKey, actorID, nowH)
        if gapH ~= nil then
            if gapH < Lifecycle.QUICK_RESUME_HOURS then
                local line = selectPoolLine("core.lifecycle.opening.quick_resume", ctx)
                    or (medium == "radio" and "Back on the channel? What did I miss?"
                        or "Back already? Forgot something?")
                return { text = line, source = "quick_resume", gapHours = gapH, medium = medium }
            elseif gapH >= Lifecycle.REUNION_HOURS then
                local line = selectPoolLine("core.lifecycle.opening.reunion", ctx)
                    or (medium == "radio" and "Haven't heard your voice in days. Good to know you're still breathing."
                        or "Been a few days - glad to see you're still in one piece.")
                return { text = line, source = "reunion", gapHours = gapH, medium = medium }
            end
        end
    end

    -- 3. Standard channel/feeling/bond/worldEra opening.
    local poolLine = selectPoolLine(
        medium == "radio" and "core.lifecycle.opening.radio" or "core.lifecycle.opening.default",
        ctx
    )
    local ff = string.lower(tostring(ctx.feelingFamily or "baseline"))
    local text = poolLine
    if not text then
        if medium == "radio" then
            text = (ff == "aversive") and "Yeah, I hear you. Make it quick."
                or "Copy, I'm on the line. What's going on?"
        elseif ff == "aversive" then
            text = "What do you want?"
        elseif ff == "positive" then
            text = "Hey, good to see you. What's on your mind?"
        elseif ff == "vulnerable" then
            text = "Hey... didn't mean to zone out. What's up?"
        else
            text = "Hey. What can I do for you?"
        end
    end
    return { text = text, source = "standard", medium = medium }
end

function Lifecycle.ResolveFarewell(actor, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local charKey, actorID = resolveIds(actor, ctx)
    local medium = resolveChannel(ctx)
    local reason = string.lower(tostring(ctx.closeReason or "user_goodbye"))
    local nowH = ctx.worldAgeHours or ctx.now

    -- Suppress double-farewell if this session already emitted one.
    if ctx.farewellEmitted == true then
        return { text = nil, suppressed = true, closeReason = reason, medium = medium }
    end
    ctx.farewellEmitted = true

    -- Always record visit timestamp and clear activeQUD on close.
    local rh = getRepeatHistory()
    if rh and type(rh.RecordVisit) == "function" then
        rh.RecordVisit(charKey, actorID, nowH)
    end
    local WM = getWorkingMemory()
    if WM and ctx.workingMemory and type(WM.ClearQUD) == "function" then
        WM.ClearQUD(ctx.workingMemory)
    elseif type(ctx.workingMemory) == "table" then
        ctx.workingMemory.activeQUD = nil
    end

    local poolID = "core.lifecycle.farewell." .. reason
    local text = selectPoolLine(poolID, ctx)
    if not text then
        if reason == "patience_exhausted" then
            text = medium == "radio" and "I'm done talking. Channel clear."
                or "I've had enough of this. We're done."
        elseif reason == "hostile_cutoff" then
            text = medium == "radio" and "Stay off my frequency."
                or "Get out of my sight."
        elseif reason == "danger" then
            text = medium == "radio" and "Gotta move - talk later."
                or "Heads up, we need to break this off!"
        elseif medium == "radio" then
            text = "Stay safe out there. Over and out."
        else
            text = "Stay safe out there. Catch you later."
        end
    end
    return {
        text = text,
        suppressed = false,
        closeReason = reason,
        medium = medium,
        visitRecorded = rh ~= nil,
    }
end

return Lifecycle
