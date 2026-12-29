-- Unified Save-Switch Unmount Reset for Core Convo & Affect Runtime Caches (E7A).
-- Registers ONE StoreManager unmount callback ("core.convo_runtime_reset") so
-- switching Save A -> Save B leaves zero stale RAM bleed across Feeling,
-- ConvoSessionMemory, ConversationFloor, AmbientBanter, ActorPersonality,
-- BroadcastDigest, and TurnPipeline_Social. Kahlua2-safe Lua 5.1 (<= 75 LOC).

local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Reset = PsychopatzCore.ConvoEngine.RuntimeReset or {}
PsychopatzCore.ConvoEngine.RuntimeReset = Reset

Reset.VERSION = 1
Reset.CALLBACK_ID = "core.convo_runtime_reset"

function Reset.Run()
    local pc = PsychopatzCore or {}
    local ce = type(pc.ConvoEngine) == "table" and pc.ConvoEngine or {}

    if type(pc.Feeling) == "table" and type(pc.Feeling.Reset) == "function" then
        pc.Feeling.Reset()
    end
    local sm = ce.SessionMemory or ce.ConvoSessionMemory
    if type(sm) == "table" and type(sm.ResetAll) == "function" then
        sm.ResetAll()
    end
    if type(ce.ConversationFloor) == "table" and type(ce.ConversationFloor.Reset) == "function" then
        ce.ConversationFloor.Reset()
    end
    if type(ce.AmbientBanter) == "table" and type(ce.AmbientBanter.ResetCooldowns) == "function" then
        ce.AmbientBanter.ResetCooldowns()
    end
    if type(pc.ActorPersonality) == "table" and type(pc.ActorPersonality.ClearCache) == "function" then
        pc.ActorPersonality.ClearCache()
    end
    if type(pc.BroadcastDigest) == "table" and type(pc.BroadcastDigest.Reset) == "function" then
        pc.BroadcastDigest.Reset()
    end
    local tp = ce.TurnPipeline
    if type(tp) == "table" and type(tp.ResetSocialDedup) == "function" then
        tp.ResetSocialDedup()
    end
    return true
end

PsychopatzCore.ConvoEngine.ResetAllRuntime = Reset.Run

function Reset.EnsureRegistered()
    if StoreManager and type(StoreManager.registerUnmountCallback) == "function" then
        StoreManager.registerUnmountCallback(Reset.CALLBACK_ID, Reset.Run, 25)
        Reset._registered = true
        return true
    end
    return false
end

Reset.EnsureRegistered()

return Reset
